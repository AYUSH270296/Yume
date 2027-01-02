package main

import (
	"archive/zip"
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"
)

// YouTube links are opened with yt-dlp, which needs Deno to run YouTube's own scripts.
// Both are fetched from their official release pages the first time they are needed.

func isYouTube(link string) bool {
	u, err := url.Parse(link)
	if err != nil {
		return false
	}
	h := strings.TrimPrefix(strings.ToLower(u.Hostname()), "www.")
	return h == "youtu.be" || h == "youtube.com" || strings.HasSuffix(h, ".youtube.com") || h == "youtube-nocookie.com"
}

func (a *App) toolPath(name string) string { return filepath.Join(a.dir, "tools", name+exeSuffix) }

func (a *App) fetch(ctx context.Context, link, what string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", link, nil)
	if err != nil {
		return nil, err
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("%s: %s", what, resp.Status)
	}
	var out bytes.Buffer
	last := -1
	for {
		if _, err := io.CopyN(&out, resp.Body, 1<<18); err == io.EOF {
			return out.Bytes(), nil
		} else if err != nil {
			return nil, err
		}
		if p := int(int64(out.Len()) * 100 / max(resp.ContentLength, 1)); p != last && resp.ContentLength > 1<<20 {
			last = p
			a.mpv.note(fmt.Sprintf("Getting ready for YouTube: %s %d%%", what, p))
		}
	}
}

var hash256 = regexp.MustCompile(`(?i)\b[0-9a-f]{64}\b`)

// ytTools makes sure the two helpers are there. YouTube changes often, so yt-dlp is renewed
// once a week, or at once when renew is set because a video would not open.
func (a *App) ytTools(ctx context.Context, renew bool) error {
	a.ytMu.Lock()
	defer a.ytMu.Unlock()
	defer a.mpv.note("")
	if err := os.MkdirAll(filepath.Join(a.dir, "tools"), 0o755); err != nil {
		return err
	}
	base := "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
	file := map[string]string{"windows": "yt-dlp.exe", "darwin": "yt-dlp_macos"}[runtime.GOOS]
	target := map[string]string{"windows": "x86_64-pc-windows-msvc", "darwin": "x86_64-apple-darwin"}[runtime.GOOS]
	if file == "" {
		return nil // testing on Linux: put the tools there by hand
	}
	st, err := os.Stat(a.toolPath("yt-dlp"))
	if err != nil || time.Since(st.ModTime()) > 7*24*time.Hour || (renew && time.Since(st.ModTime()) > 2*time.Hour) {
		sums, e := a.fetch(ctx, base+"SHA2-256SUMS", "checksums")
		want := ""
		for s := bufio.NewScanner(bytes.NewReader(sums)); s.Scan(); {
			if f := strings.Fields(s.Text()); len(f) == 2 && f[1] == file {
				want = f[0]
			}
		}
		if e == nil && want == "" {
			e = errors.New("no checksum for yt-dlp")
		}
		var b []byte
		if e == nil {
			b, e = a.fetch(ctx, base+file, "yt-dlp")
		}
		if e == nil {
			e = install(b, want, a.toolPath("yt-dlp"))
		}
		if e != nil && err != nil {
			return e // nothing to fall back on
		}
	}
	if _, err := os.Stat(a.toolPath("deno")); err != nil {
		link := "https://github.com/denoland/deno/releases/latest/download/deno-" + target + ".zip"
		sum, err := a.fetch(ctx, link+".sha256sum", "checksums")
		if err != nil {
			return err
		}
		b, err := a.fetch(ctx, link, "Deno")
		if err != nil {
			return err
		}
		if got := sha256.Sum256(b); !strings.EqualFold(hex.EncodeToString(got[:]), string(hash256.Find(sum))) {
			return errors.New("the Deno download was damaged")
		}
		z, err := zip.NewReader(bytes.NewReader(b), int64(len(b)))
		if err != nil {
			return err
		}
		for _, f := range z.File {
			if f.Name == "deno"+exeSuffix {
				r, err := f.Open()
				if err != nil {
					return err
				}
				exe, err := io.ReadAll(r)
				r.Close()
				if err != nil {
					return err
				}
				return install(exe, "", a.toolPath("deno"))
			}
		}
		return errors.New("Deno is missing from its download")
	}
	return nil
}

func install(b []byte, want, dst string) error {
	if got := sha256.Sum256(b); want != "" && !strings.EqualFold(hex.EncodeToString(got[:]), want) {
		return errors.New("the download was damaged")
	}
	tmp := dst + ".new"
	if err := os.WriteFile(tmp, b, 0o755); err != nil {
		return err
	}
	return os.Rename(tmp, dst)
}

func (a *App) openYouTube(link string, renew bool) {
	a.mpv.osd("Opening YouTube...")
	if err := a.ytTools(context.Background(), renew); err != nil {
		fmt.Fprintln(a.log, "youtube tools:", err)
		a.mpv.osd("Could not get ready for YouTube: " + err.Error())
		return
	}
	a.mu.Lock()
	a.ytTry = link
	a.mu.Unlock()
	a.noChannel()
	a.mpv.call("script-message-to", "yume", "group", "")
	a.mpv.call("loadfile", link)
	a.mpv.set("pause", false)
}

// fetchAudio downloads the small sound track of a YouTube video, so that subtitles can be
// made far ahead of the picture, just like for a file on this computer.
func (a *App) fetchAudio(link string, session int) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	began := time.Now()
	base := filepath.Join(a.tmp, fmt.Sprintf("yt%d", session))
	args := []string{"--no-playlist", "--no-progress", "--no-part", "-f", "ba/b", "-S", "lang,+size", "-o", base + ".%(ext)s"}
	if _, err := os.Stat(a.toolPath("deno")); err == nil {
		args = append(args, "--js-runtimes", "deno:"+a.toolPath("deno"))
	}
	cmd := exec.CommandContext(ctx, a.toolPath("yt-dlp"), append(args, "--", link)...)
	hideWindow(cmd)
	cmd.Stdout, cmd.Stderr = a.log, a.log
	err := cmd.Run()
	found, _ := filepath.Glob(base + ".*")
	fmt.Fprintf(a.log, "youtube audio: %.1fs err=%v files=%d\n", time.Since(began).Seconds(), err, len(found))
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.media != session {
		for _, f := range found {
			os.Remove(f)
		}
		return
	}
	a.waiting = false
	if err == nil && len(found) == 1 {
		a.source, a.network = found[0], false
	} // otherwise carry on with the player's own buffer, like for live TV
}
