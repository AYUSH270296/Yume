package main

import (
	"bufio"
	"compress/gzip"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

// The Japanese engine: a small program beside the speech engines writes down the Japanese, and a small
// model translates it. About as good as the largest Whisper model, in a fraction of the time.
// See japanese/main.cpp.

const japaneseModel = "yume-japanese"

//go:embed assets/words.txt
var wordList []byte

var errForeign = errors.New("this is not Japanese")

const (
	tinyURL  = "https://raw.githubusercontent.com/dkaraush/tinyasr/82df8aaa266baacd80f54f80459028dd24e55b31/models/"
	tinyURL2 = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/"
)

var japaneseFiles = []struct {
	name string
	from []string
	sum  string // of the packed file
	mb   int
}{
	{"ja.tzf", []string{tinyURL + "ja.tzf.gz", tinyURL2 + "ja.tzf.gz"}, "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7", 39},
	{"silero_vad.onnx", []string{tinyURL + "silero_vad.onnx.gz", tinyURL2 + "silero_vad.onnx.gz"}, "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13", 2},
	{"tinylid.bin", []string{tinyURL + "tinylid.bin.gz", tinyURL2 + "tinylid.bin.gz"}, "3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79", 4},
	{"translate.gguf", []string{"https://huggingface.co/LiquidAI/LFM2-350M-ENJP-MT-GGUF/resolve/main/LFM2-350M-ENJP-MT-Q5_K_M.gguf"}, "", 260},
}

func haveJapanese(dir string) bool {
	for _, f := range japaneseFiles {
		if _, err := os.Stat(filepath.Join(dir, japaneseModel, f.name)); err != nil {
			return false
		}
	}
	return true
}

func downloadJapanese(ctx context.Context, dir string, progress func(int)) error {
	to := filepath.Join(dir, japaneseModel)
	if err := os.MkdirAll(to, 0o755); err != nil {
		return err
	}
	all, before := 0, 0
	for _, f := range japaneseFiles {
		all += f.mb
	}
	for _, f := range japaneseFiles {
		dst := filepath.Join(to, f.name)
		share := func(p int) { progress((before*100 + f.mb*p) / all) }
		if _, err := os.Stat(dst); err != nil {
			if f.sum == "" {
				err = fetchFile(ctx, f.from[0], dst, share)
			} else {
				for _, url := range f.from { // one of the two servers may be too busy
					if err = fetchFile(ctx, url, dst+".gz", share); err == nil {
						err = unpack(dst+".gz", dst, f.sum)
					}
					if err == nil || ctx.Err() != nil {
						break
					}
				}
			}
			if err != nil {
				return err
			}
		}
		before += f.mb
	}
	return nil
}

func unpack(packed, dst, sum string) error {
	defer os.Remove(packed)
	in, err := os.Open(packed)
	if err != nil {
		return err
	}
	defer in.Close()
	h := sha256.New()
	z, err := gzip.NewReader(io.TeeReader(in, h))
	if err != nil {
		return err
	}
	out, err := os.Create(dst + ".new")
	if err != nil {
		return err
	}
	_, err = io.Copy(out, z)
	if e := out.Close(); err == nil {
		err = e
	}
	io.Copy(h, in)
	if err == nil && hex.EncodeToString(h.Sum(nil)) != sum {
		err = errors.New("the download was damaged, please try again")
	}
	if err != nil {
		os.Remove(dst + ".new")
		return err
	}
	return os.Rename(dst+".new", dst)
}

// japaneseExe is the program, or "" when this computer cannot use it.
func (a *App) japaneseExe() string {
	if len(a.whisperExes) == 0 || runtime.GOARCH == "amd64" && !a.pc.modern {
		return ""
	}
	exe := filepath.Join(filepath.Dir(a.whisperExes[0]), "japanese"+filepath.Ext(a.whisperExes[0]))
	if _, err := os.Stat(exe); err != nil {
		return ""
	}
	return exe
}

func startJapanese(ctx context.Context, exe, dir string, threads int, log io.Writer) (*Whisper, error) {
	os.WriteFile(filepath.Join(dir, japaneseModel, "words.txt"), wordList, 0o644)
	cmd := exec.Command(exe, fmt.Sprint(threads))
	cmd.Dir = filepath.Join(dir, japaneseModel)
	cmd.Stderr = log
	in, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	gently(cmd)
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	w := &Whisper{name: filepath.Base(exe), cmd: cmd, dead: make(chan struct{}), in: in, out: make(chan string, 8)}
	go func() {
		r := bufio.NewReader(out)
		for {
			line, err := r.ReadString('\n')
			if err != nil {
				break
			}
			w.out <- line
		}
		cmd.Wait()
		close(w.dead)
	}()
	select {
	case line := <-w.out:
		if strings.TrimSpace(line) == "ready" {
			return w, nil
		}
		err = errors.New("the Japanese engine gave a strange answer")
	case <-w.dead:
		return nil, errors.New("the Japanese engine could not start")
	case <-ctx.Done():
		err = ctx.Err()
	case <-time.After(2 * time.Minute):
		err = errors.New("the Japanese engine took too long to start")
	}
	w.stop()
	return nil, err
}

// japanese is transcribe for the Japanese engine. An answer takes a second or two, so it is not interrupted.
func (w *Whisper) japanese(ctx context.Context, wav []byte, lang string, translate, music bool) ([]Cue, error) {
	flag := map[bool]int{true: 1}
	pcm := wav[44:]
	if _, err := fmt.Fprintf(w.in, "%d %d %d %d\n", len(pcm)/2, flag[music], flag[translate], flag[lang == "auto"]); err != nil {
		return nil, err
	}
	if _, err := w.in.Write(pcm[:len(pcm)/2*2]); err != nil {
		return nil, err
	}
	var line string
	select {
	case line = <-w.out:
	case <-w.dead:
		return nil, errors.New("the Japanese engine stopped")
	case <-time.After(90 * time.Second):
		w.cmd.Process.Kill()
		return nil, errors.New("the Japanese engine does not answer")
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	var out struct {
		Lang  string
		Sure  float64
		Lines []struct {
			S, E   float64
			Ja, En string
		}
	}
	if err := json.Unmarshal([]byte(line), &out); err != nil {
		return nil, err
	}
	// Whoever chose this engine mostly watches Japanese, so another language has to be quite certain. Songs say little.
	if out.Lang != "" {
		weight := out.Sure
		if music {
			weight *= 0.4
		}
		if out.Lang == "ja" {
			w.forJa += weight
		} else if w.forOther += weight; w.forOther > w.forJa+0.85 {
			return nil, errForeign
		}
	}
	var cues []Cue
	for _, l := range out.Lines {
		text := l.Ja
		if translate {
			text = l.En
		}
		if text = cleanText(text); text == "" {
			continue
		}
		if translate && w.said != nil {
			w.said[text] = l.Ja
		}
		if n := len(cues); n > 1 && cues[n-1].Text == text && cues[n-2].Text == text {
			cues[n-1].End = l.E
			continue
		}
		cues = append(cues, Cue{l.S, max(l.E, l.S+0.6), text})
	}
	return cues, nil
}
