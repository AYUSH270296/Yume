package main

import (
	"bytes"
	"crypto/sha1"
	"encoding/hex"
	"fmt"
	"image"
	"image/color"
	_ "image/jpeg"
	"image/png"
	"os"
	"path/filepath"
)

const artScale = 3 // enlarge here with hard edges, so the pixels stay crisp

// prepareArt unpacks the pictures once and keeps them, so later starts are quicker.
func prepareArt(dir string) error {
	h := sha1.New()
	for _, b := range [][]byte{sceneJPG, plainJPG, blinkPNG, burstsPNG, menuPNG, panelsPNG, stagePNG, castPNG, bubblesPNG, cameoPNG, notesPNG, curtainPNG, roomJPG, glowJPG, panesPNG, roomGLSL} {
		h.Write(b)
	}
	id := hex.EncodeToString(h.Sum(nil))
	stamp := filepath.Join(dir, "version.txt")
	old, _ := filepath.Glob(filepath.Join(dir, "own*.bgra"))
	for _, f := range old {
		os.Remove(f)
	}
	if b, err := os.ReadFile(stamp); err == nil && string(b) == id {
		return nil
	}
	os.Remove(stamp)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	if err := writeArt(dir); err != nil {
		return err
	}
	return os.WriteFile(stamp, []byte(id), 0o644)
}

// writeArt unpacks the start screen into the raw format the player draws from.
func writeArt(dir string) error {
	for name, data := range map[string][]byte{"scene.bgra": sceneJPG, "blink.bgra": blinkPNG, "bursts.bgra": burstsPNG, "menu.bgra": menuPNG, "panels.bgra": panelsPNG, "stage.bgra": stagePNG, "curtain.bgra": curtainPNG, "cast.bgra": castPNG, "bubbles.bgra": bubblesPNG, "cameo.bgra": cameoPNG, "notes.bgra": notesPNG} {
		img, _, err := image.Decode(bytes.NewReader(data))
		if err != nil {
			return err
		}
		b := img.Bounds()
		w, h := b.Dx(), b.Dy()
		artScale := artScale
		if name == "scene.bgra" || name == "blink.bgra" || name == "bursts.bgra" || name == "menu.bgra" {
			artScale = 1 // painted at full size
		}
		out := make([]byte, 0, w*h*4*artScale*artScale)
		row := make([]byte, 0, w*4*artScale)
		for y := 0; y < h; y++ {
			row = row[:0]
			for x := 0; x < w; x++ {
				c := color.RGBAModel.Convert(img.At(x, y)).(color.RGBA)
				for i := 0; i < artScale; i++ {
					row = append(row, c.B, c.G, c.R, c.A)
				}
			}
			for i := 0; i < artScale; i++ {
				out = append(out, row...)
			}
		}
		if err := os.WriteFile(filepath.Join(dir, name), out, 0o600); err != nil {
			return err
		}
	}
	return writeRoom(dir)
}

// writeRoom puts the pictures of the evening room into the small program that the graphics
// card runs, see assets/room.glsl. The window panes travel in the alpha channel.
func writeRoom(dir string) error {
	room, _, err := image.Decode(bytes.NewReader(roomJPG))
	if err != nil {
		return err
	}
	glow, _, err := image.Decode(bytes.NewReader(glowJPG))
	if err != nil {
		return err
	}
	panes, err := png.Decode(bytes.NewReader(panesPNG))
	if err != nil {
		return err
	}
	var out bytes.Buffer
	texture := func(name string, img image.Image, alpha func(x, y int) byte) {
		w, h := img.Bounds().Dx(), img.Bounds().Dy()
		raw := make([]byte, 0, w*h*4)
		for y := 0; y < h; y++ {
			for x := 0; x < w; x++ {
				c := color.RGBAModel.Convert(img.At(x, y)).(color.RGBA)
				raw = append(raw, c.R, c.G, c.B, alpha(x, y))
			}
		}
		fmt.Fprintf(&out, "//!TEXTURE %s\n//!SIZE %d %d\n//!FORMAT rgba8\n//!FILTER LINEAR\n//!BORDER CLAMP\n%s\n\n", name, w, h, hex.EncodeToString(raw))
	}
	out.Write(roomGLSL[bytes.Index(roomGLSL, []byte("//!PARAM")):])
	out.WriteString("\n")
	texture("ROOM", room, func(x, y int) byte { return color.GrayModel.Convert(panes.At(x/2, y/2)).(color.Gray).Y })
	texture("GLOW", glow, func(x, y int) byte { return 255 })
	return os.WriteFile(filepath.Join(dir, "room.glsl"), out.Bytes(), 0o600)
}

// ownPicture is where a start picture chosen by the viewer is kept.
func ownPicture(dir string) string {
	for _, e := range []string{".png", ".jpg"} {
		if p := filepath.Join(dir, "start"+e); fileExists(p) {
			return p
		}
	}
	return ""
}

func fileExists(p string) bool { st, err := os.Stat(p); return err == nil && !st.IsDir() }

// writeOwnScene draws the viewer's picture on the start screen, in place of the maiko.
// Cut-out figures stand on the evening sky; ordinary photographs fill the left half.
func writeOwnScene(picture, dst string) error {
	f, err := os.Open(picture)
	if err != nil {
		return err
	}
	defer f.Close()
	src, _, err := image.Decode(f)
	if err != nil {
		return err
	}
	base, _, err := image.Decode(bytes.NewReader(plainJPG))
	if err != nil {
		return err
	}
	W, H := base.Bounds().Dx(), base.Bounds().Dy()
	out := make([]byte, W*H*4)
	for y := 0; y < H; y++ {
		for x := 0; x < W; x++ {
			c := color.RGBAModel.Convert(base.At(x, y)).(color.RGBA)
			copy(out[(y*W+x)*4:], []byte{c.B, c.G, c.R, 255})
		}
	}
	b := src.Bounds()
	sw, sh := float64(b.Dx()), float64(b.Dy())
	if sw < 1 || sh < 1 {
		return fmt.Errorf("the picture is empty")
	}
	cut := false // does it have see-through corners?
	for _, p := range []image.Point{{b.Min.X, b.Min.Y}, {b.Max.X - 1, b.Min.Y}} {
		if _, _, _, al := src.At(p.X, p.Y).RGBA(); al < 0x8000 {
			cut = true
		}
	}
	const boxW, boxH = 800.0, 900.0
	k := max(boxW/sw, boxH/sh)
	if cut {
		k = min(boxW/sw, boxH*0.97/sh)
	}
	left, top := boxW/2+10-sw*k/2, boxH-sh*k
	if !cut {
		left, top = 0, 0
	}
	offX, offY := 0.0, 0.0
	if !cut { // show the middle of a photograph that is larger than its place
		offX, offY = (sw*k-boxW)/2, (sh*k-boxH)/4
	}
	n := max(1, int(1/k+0.5)) // average several source pixels when making it smaller
	for y := max(0, int(top)); y < H; y++ {
		for x := max(0, int(left)); x < int(boxW)+20; x++ {
			u, v := (float64(x)-left+offX)/k, (float64(y)-top+offY)/k
			if u < 0 || v < 0 || u >= sw || v >= sh || (!cut && x >= int(boxW)) {
				continue
			}
			var r, g, bl, al, cnt uint64
			for j := 0; j < n; j++ {
				for i := 0; i < n; i++ {
					X, Y := b.Min.X+int(u)+i, b.Min.Y+int(v)+j
					if X < b.Max.X && Y < b.Max.Y {
						cr, cg, cb, ca := src.At(X, Y).RGBA()
						r, g, bl, al, cnt = r+uint64(cr), g+uint64(cg), bl+uint64(cb), al+uint64(ca), cnt+1
					}
				}
			}
			keep := 65535 - al/cnt
			o := out[(y*W+x)*4:]
			for i, c := range []uint64{bl / cnt, g / cnt, r / cnt} {
				o[i] = byte((c + uint64(o[i])*257*keep/65535) / 257)
			}
		}
	}
	return os.WriteFile(dst, out, 0o600)
}
