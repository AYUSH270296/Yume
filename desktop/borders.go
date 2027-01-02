package main

import (
	"context"
	"fmt"
	"image"
	_ "image/png"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

// lookAtChannel takes one frame out of a copied piece of a live channel and tells the player how wide its black borders are.
// A channel shows old and new programmes in turn, so the shape found first cannot stay forever.
func (a *App) lookAtChannel(src string) {
	a.mu.Lock()
	due := a.cfg.Trim && time.Since(a.lookedAt) > 25*time.Second
	if due {
		a.lookedAt = time.Now()
	}
	session := a.session
	a.mu.Unlock()
	if !due {
		return
	}
	dir, err := os.MkdirTemp(a.tmp, "look")
	if err != nil {
		return
	}
	clip := filepath.Join(dir, "a.mkv") // a copy, because the player writes the next piece to the same place
	if copyFile(src, clip) != nil {
		os.RemoveAll(dir)
		return
	}
	go func() {
		defer os.RemoveAll(dir)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, a.mpvExe, "--no-config", "--load-scripts=no", "--no-audio", "--sid=no", "--hwdec=no", "--frames=1", "--start=50%",
			"--vo=image", "--vo-image-format=png", "--vo-image-png-compression=1", "--vo-image-outdir="+dir, "--msg-level=all=error", "--", clip)
		hideWindow(cmd)
		if cmd.Run() != nil {
			return
		}
		found, _ := filepath.Glob(filepath.Join(dir, "*.png"))
		if len(found) == 0 {
			return
		}
		f, err := os.Open(found[0])
		if err != nil {
			return
		}
		defer f.Close()
		img, _, err := image.Decode(f)
		if err != nil {
			return
		}
		l, r, t, b, ok := borders(img)
		a.mu.Lock()
		same := a.session == session
		a.mu.Unlock()
		if ok && same {
			n := func(v int) string { return fmt.Sprint(v) }
			a.mpv.call("script-message-to", "bars", "borders", n(l), n(r), n(t), n(b), n(img.Bounds().Dx()), n(img.Bounds().Dy()))
		}
	}()
}

func copyFile(from, to string) error {
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	if e := out.Close(); err == nil {
		err = e
	}
	return err
}

// borders measures the black border on each side. ok is false when the scene is too dark to tell.
func borders(img image.Image) (l, r, t, b int, ok bool) {
	x0, y0, w, h := img.Bounds().Min.X, img.Bounds().Min.Y, img.Bounds().Dx(), img.Bounds().Dy()
	light := func(x, y int) uint32 {
		r, g, b, _ := img.At(x0+x, y0+y).RGBA()
		return max(r, g, b) >> 8
	}
	bright := 0
	for i := 1; i <= 24; i++ {
		for j := 1; j <= 24; j++ {
			if light(w*j/25, h*i/25) > 70 {
				bright++
			}
		}
	}
	if bright < 60 {
		return
	}
	dark := func(at func(int) (int, int)) bool {
		for i := 1; i <= 60; i++ {
			if x, y := at(i); light(x, y) >= 30 {
				return false
			}
		}
		return true
	}
	column := func(x int) bool { return dark(func(i int) (int, int) { return x, h * i / 61 }) }
	line := func(y int) bool { return dark(func(i int) (int, int) { return w * i / 61, y }) }
	for l < w*2/5 && column(l) {
		l += 2
	}
	for r < w*2/5 && column(w-1-r) {
		r += 2
	}
	for t < h*2/5 && line(t) {
		t += 2
	}
	for b < h*2/5 && line(h-1-b) {
		b += 2
	}
	return l, r, t, b, true
}
