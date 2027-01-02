package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type Model struct {
	File, Name, Kana, Note string
	MB                     int
}

var models = []Model{
	{japaneseModel, "Japanese", "日本語", "quick and good, only Japanese", 305},
	{"ggml-base-q8_0.bin", "Fast", "速い", "rough translations", 78},
	{"ggml-small-q8_0.bin", "Balanced", "普通", "", 252},
	{"ggml-medium-q5_0.bin", "Good", "良い", "much better for Japanese", 514},
	{"ggml-large-v3-q5_0.bin", "Best", "最高", "slow, not for live TV", 1081},
}

// size in words, as people write it.
func (m Model) size() string {
	if m.MB >= 1000 {
		return fmt.Sprintf("%.1f GB", float64(m.MB)/1000)
	}
	return fmt.Sprintf("%d MB", m.MB)
}

const (
	fastModel  = "ggml-base-q8_0.bin"
	smallModel = "ggml-small-q8_0.bin"
	goodModel  = "ggml-medium-q5_0.bin"
	bestModel  = "ggml-large-v3-q5_0.bin"
)

var modelURL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"

// Tuned on Japanese speech under music: hear quiet lines, and keep whole exchanges together
// instead of cutting them into snippets that make no sense on their own.
var tuning = map[string]string{
	"max_len":                     "400", // the engine would otherwise cut lines at 60 letters, even inside a word
	"split_on_word":               "true",
	"vad_threshold":               "0.2",
	"vad_min_speech_duration_ms":  "150",
	"vad_min_silence_duration_ms": "2000",
	"vad_speech_pad_ms":           "400",
}

// Whisper is the speech engine, kept running so the model loads only once.
type Whisper struct {
	name string
	cmd  *exec.Cmd
	base string
	dead chan struct{}
	calm bool // works on the slow, cool cores
	// only for the Japanese engine:
	in              io.WriteCloser
	out             chan string
	forJa, forOther float64           // what speaks for Japanese in this video, and for another language
	said            map[string]string // the Japanese behind the English lines of the last piece
}

// relax moves the engine to the processor's efficient cores, or back to the fast ones.
func (w *Whisper) relax(on bool) {
	if w.calm != on && w.cmd != nil && w.cmd.Process != nil {
		w.calm = on
		efficient(w.cmd.Process.Pid, on)
	}
}

func startWhisper(ctx context.Context, exe, dir, model string, threads int, log io.Writer) (*Whisper, error) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	port := l.Addr().(*net.TCPAddr).Port
	l.Close()
	key := make([]byte, 16)
	rand.Read(key)
	path := "/" + hex.EncodeToString(key) // keeps web pages from reaching the engine
	cmd := exec.Command(exe, "-m", model, "--host", "127.0.0.1", "--port", strconv.Itoa(port), "--request-path", path,
		"-t", strconv.Itoa(threads), "--vad", "-vm", "silero-vad.bin", "-vsd", "300", "-vmsd", "12")
	cmd.Dir = dir // relative names also work when the user name has non-English letters
	cmd.Stdout, cmd.Stderr = log, log
	gently(cmd)
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	w := &Whisper{name: filepath.Base(exe), cmd: cmd, base: fmt.Sprintf("http://127.0.0.1:%d%s", port, path), dead: make(chan struct{})}
	go func() { cmd.Wait(); close(w.dead) }()
	for deadline := time.Now().Add(3 * time.Minute); time.Now().Before(deadline); {
		if r, err := http.Get(w.base + "/health"); err == nil {
			r.Body.Close()
			if r.StatusCode == 200 {
				return w, nil
			}
		}
		select {
		case <-w.dead:
			return nil, errors.New("the speech engine could not start")
		case <-ctx.Done():
			w.stop()
			return nil, ctx.Err()
		case <-time.After(200 * time.Millisecond):
		}
	}
	w.stop()
	return nil, errors.New("the speech engine took too long to start")
}

// check times the engine on a short known recording and makes sure the answer is right,
// because some graphics drivers are fast but wrong.
func (w *Whisper) check(ctx context.Context, rounds int) (float64, error) {
	ctx, cancel := context.WithTimeout(ctx, 90*time.Second)
	defer cancel()
	var took float64
	for i := 0; i < rounds; i++ { // the first round on a graphics card includes one-time preparation
		began := time.Now()
		cues, err := w.transcribe(ctx, checkWAV, "en", false, true)
		if err != nil {
			return 0, err
		}
		took = time.Since(began).Seconds()
		text := ""
		for _, c := range cues {
			text += strings.ToLower(c.Text) + " "
		}
		if !strings.Contains(text, "country") {
			return 0, fmt.Errorf("wrong answer from %s: %q", w.name, text)
		}
	}
	return took, nil
}

// startBest starts the fastest engine for this computer. It compares graphics card and
// processor once per model and remembers the winner.
func (a *App) startBest(ctx context.Context, model string) (*Whisper, error) {
	err := download(ctx, a.models, model, func(p int) {
		a.mpv.note(fmt.Sprintf("Downloading subtitle model: %d%% (one time only)", p))
	})
	if err != nil {
		return nil, err
	}
	a.mu.Lock()
	a.modelHere = true
	known, noGPU, threads := a.cfg.Engines[model], a.cfg.NoGPU, a.threads()
	a.mu.Unlock()
	if model == japaneseModel {
		w, err := startJapanese(ctx, a.japaneseExe(), a.models, threads, a.log)
		if err == nil {
			a.mu.Lock()
			a.cfg.Speed[model] = 1
			a.mu.Unlock()
		}
		return w, err
	}
	var list []string
	for _, e := range a.whisperExes {
		if _, err := os.Stat(e); err == nil && (strings.Contains(e, "gpu") && a.pc.modern && !noGPU || !strings.Contains(e, "gpu") && a.usable(e)) {
			list = append(list, e)
		}
	}
	for _, e := range list {
		if filepath.Base(e) == known {
			if w, err := startWhisper(ctx, e, a.models, model, threads, a.log); err == nil {
				return w, nil
			}
		}
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	// An engine that already won with another model is good enough; no need to compare again.
	a.mu.Lock()
	var winner string
	for _, e := range a.cfg.Engines {
		winner = e
	}
	quiet := len(a.track.done) > 0
	a.mu.Unlock()
	if winner != "" {
		for _, e := range list {
			if filepath.Base(e) == winner {
				rest := []string{e}
				for _, o := range list {
					if o != e {
						rest = append(rest, o)
					}
				}
				list = rest
				break
			}
		}
	}
	if !quiet { // with subtitles already on screen, this happens unseen
		a.mpv.note("Checking how fast this computer makes subtitles (one time only)...")
	}
	var best *Whisper
	var fastest float64
	last := errors.New("the speech engine is missing")
	for _, e := range list {
		w, err := startWhisper(ctx, e, a.models, model, threads, a.log)
		if err == nil {
			rounds := 1
			if strings.Contains(w.name, "gpu") {
				rounds = 2
			}
			var t float64
			if t, err = w.check(ctx, rounds); err == nil {
				fmt.Fprintf(a.log, "check %s %s: %.2fs\n", w.name, model, t)
				if best == nil || t < fastest {
					if best != nil {
						best.stop()
					}
					best, fastest = w, t
				} else {
					w.stop()
				}
				if fastest < 1.2 || (w.name == winner && best == w && t < 10) {
					break
				}
				continue
			}
			w.stop()
		}
		fmt.Fprintln(a.log, "engine", filepath.Base(e), err)
		last = err
		if ctx.Err() != nil {
			break
		}
	}
	if best == nil {
		return nil, last
	}
	a.mu.Lock()
	a.cfg.Engines[model], a.cfg.Speed[model] = best.name, fastest
	a.save()
	a.mu.Unlock()
	return best, nil
}

// modelFor is the model to use now. "auto" means the best one this computer keeps up with.
func (a *App) modelFor(network bool) string {
	a.mu.Lock()
	defer a.mu.Unlock()
	// The Japanese engine is the automatic choice, too, once the spoken language is set to Japanese.
	wanted := a.cfg.Model == japaneseModel && (a.cfg.Lang == "auto" || a.cfg.Lang == "ja") || a.cfg.Model == "auto" && a.cfg.Lang == "ja"
	if wanted && !a.foreign && a.japaneseExe() != "" {
		return japaneseModel
	}
	if a.cfg.Model != "auto" && a.cfg.Model != japaneseModel {
		return a.cfg.Model
	}
	model := a.cfg.Auto
	if network && model == bestModel && a.cfg.Speed[bestModel] > 4.5 { // live TV leaves less time
		model = goodModel
	}
	if network && model == goodModel && a.cfg.Speed[goodModel] > 4.5 {
		model = smallModel
	}
	if a.power() == "light" && (model == goodModel || model == bestModel) && a.cfg.Speed[model] > 3 {
		model = smallModel // stay cool on battery
	}
	for _, lower := range []string{bestModel, goodModel, smallModel} {
		if model == lower && !a.roomFor(model) {
			model = map[string]string{bestModel: goodModel, goodModel: smallModel, smallModel: fastModel}[model]
		}
	}
	return model
}

// tune moves the automatic quality up or down after the speed is known.
func (a *App) tune(model string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.cfg.Model != "auto" || model != a.cfg.Auto {
		return
	}
	t := a.cfg.Speed[model]
	next, limit := "", 0.0 // the next better model, and the time this one may take for that to make sense
	switch {
	case model == fastModel:
		next, limit = smallModel, 1.5
	case model == smallModel:
		next, limit = goodModel, 4
	case model == goodModel && a.cfg.Power == "max":
		next, limit = bestModel, 5
	case model == goodModel:
		next, limit = bestModel, 1.8
	}
	switch {
	case next != "" && t < limit && !a.cfg.Tuned && !a.fetching && a.roomFor(next) && a.power() != "light":
		a.fetching = true
		go a.improve(next)
	case model == smallModel && t > 11:
		a.cfg.Auto, a.cfg.Tuned = fastModel, true
	case model == goodModel && t > 13:
		a.cfg.Auto, a.cfg.Tuned = smallModel, true
	case model == bestModel && t > 11:
		a.cfg.Auto, a.cfg.Tuned = goodModel, true
	default:
		return
	}
	a.save()
}

// improve fetches a better model while the present one keeps working.
func (a *App) improve(model string) {
	err := download(context.Background(), a.models, model, func(p int) {
		if p%25 == 0 {
			fmt.Fprintf(a.log, "better model %s: %d%%\n", model, p)
		}
	})
	a.mu.Lock()
	defer a.mu.Unlock()
	a.fetching = false
	if err != nil {
		fmt.Fprintln(a.log, "better model:", err)
		return
	}
	a.cfg.Auto = model
	a.save()
}

// slower is called when real work turns out to be too slow for smooth playback.
func (a *App) slower(model string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.cfg.Model != "auto" || model != a.cfg.Auto {
		return
	}
	switch model {
	case bestModel:
		a.cfg.Auto = goodModel
	case goodModel:
		a.cfg.Auto = smallModel
	case smallModel:
		a.cfg.Auto = fastModel
	default:
		return
	}
	a.cfg.Tuned = true
	fmt.Fprintln(a.log, "too slow, changing to", a.cfg.Auto)
	a.save()
}

func (w *Whisper) stop() { w.cmd.Process.Kill(); <-w.dead }

// transcribe turns sound into subtitles. The detector finds the speech first, which keeps the engine from
// repeating itself. Without it the engine hears everything, also singing and talking over loud music.
func (w *Whisper) transcribe(ctx context.Context, wav []byte, lang string, translate, detector bool) ([]Cue, error) {
	if w.in != nil {
		return w.japanese(ctx, wav, lang, translate, !detector)
	}
	var body bytes.Buffer
	f := multipart.NewWriter(&body)
	p, _ := f.CreateFormFile("file", "a.wav")
	p.Write(wav)
	f.WriteField("language", lang)
	f.WriteField("translate", strconv.FormatBool(translate))
	f.WriteField("response_format", "verbose_json")
	f.WriteField("suppress_nst", "true")
	for k, v := range tuning {
		f.WriteField(k, v)
	}
	f.WriteField("vad", strconv.FormatBool(detector))
	f.Close()
	req, _ := http.NewRequestWithContext(ctx, "POST", w.base+"/inference", &body)
	req.Header.Set("Content-Type", f.FormDataContentType())
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("speech engine: %s", resp.Status)
	}
	var out struct {
		Segments []struct {
			Text       string
			Start, End float64
			Confidence float64 `json:"avg_logprob"`
			Silence    float64 `json:"no_speech_prob"`
		}
	}
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return nil, err
	}
	var cues []Cue
	for _, s := range out.Segments {
		// Nobody speaks 45 letters a second: the engine sometimes repeats a sentence in a tiny gap.
		tooFast := s.End-s.Start < 1 && float64(len([]rune(s.Text))) > 45*(s.End-s.Start)+10
		if !detector && (s.Confidence < -1 || s.Silence > 0.6 && s.Confidence < -0.7) { // a guess rather than something heard
			continue
		}
		if t := cleanText(s.Text); t != "" && !tooFast {
			if n := len(cues); !detector && n > 0 && cues[n-1].Text == t {
				cues[n-1].End = s.End // over music the engine tends to repeat a line
				continue
			}
			cues = append(cues, Cue{s.Start, s.End, t})
		}
	}
	return cues, nil
}
