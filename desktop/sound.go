package main

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"sort"
	"strconv"
	"sync"
	"time"
)

// Sound keeps long stretches of a video's audio in memory. Opening the video for every
// piece took seconds each time; now it happens once per ten minutes, ahead of time.
type Sound struct {
	mu    sync.Mutex
	key   string
	parts []*soundPart
}

type soundPart struct {
	from, to float64
	pcm      []byte
	err      error
	ready    chan struct{}
	cancel   context.CancelFunc
}

const (
	firstStretch = 60.0
	longStretch  = 600.0
)

func (a *App) stretch(key string, p piece, from, length float64) *soundPart {
	ctx, cancel := context.WithCancel(context.Background())
	s := &soundPart{from: from, to: from + length, ready: make(chan struct{}), cancel: cancel}
	a.sound.parts = append(a.sound.parts, s)
	for len(a.sound.parts) > 3 {
		a.sound.parts[0].cancel()
		a.sound.parts = a.sound.parts[1:]
	}
	go func() {
		defer close(s.ready)
		began := time.Now()
		s.pcm, s.err = a.decode(ctx, p.path, "--start="+fmt.Sprintf("%.3f", from), "--length="+fmt.Sprintf("%.3f", length), "--aid="+strconv.Itoa(p.aid))
		fmt.Fprintf(a.log, "audio %.0f-%.0f read in %.1fs err=%v\n", from, from+length, time.Since(began).Seconds(), s.err)
	}()
	return s
}

// listen returns the samples of a piece of a local file.
func (a *App) listen(ctx context.Context, p piece) ([]byte, error) {
	key := fmt.Sprint(p.path, p.aid)
	a.sound.mu.Lock()
	if a.sound.key != key {
		for _, s := range a.sound.parts {
			s.cancel()
		}
		a.sound.key, a.sound.parts = key, nil
	}
	var s *soundPart
	for _, x := range a.sound.parts {
		if p.from >= x.from && p.to <= x.to+0.001 {
			s = x
		}
	}
	if s == nil {
		n := longStretch
		if len(a.sound.parts) == 0 || a.jumped(p.from) {
			n = firstStretch // be quick at the start and after a jump
		}
		s = a.stretch(key, p, p.from, n)
	}
	last := a.sound.parts[len(a.sound.parts)-1]
	if next := s.to - 30; last == s && p.to > s.to-longStretch/3 { // fetch the following stretch early
		a.stretch(key, p, next, longStretch)
	}
	a.sound.mu.Unlock()
	select {
	case <-ctx.Done():
		return nil, ctx.Err()
	case <-s.ready:
	}
	if s.err != nil {
		a.sound.mu.Lock()
		a.sound.key = "" // read it again next time
		a.sound.mu.Unlock()
		return nil, s.err
	}
	i, j := int((p.from-s.from)*rate)*2, int((p.to-s.from)*rate)*2
	i = min(max(i, 0), len(s.pcm))
	return s.pcm[i:min(j, len(s.pcm))], nil
}

// decode turns the audio of a file into 16 kHz mono samples.
func (a *App) decode(ctx context.Context, src string, extra ...string) ([]byte, error) {
	f, err := os.CreateTemp(a.tmp, "a*.wav")
	if err != nil {
		return nil, err
	}
	wav := f.Name()
	f.Close()
	defer os.Remove(wav)
	args := []string{"--no-config", "--load-scripts=no", "--vid=no", "--sid=no", "--ao=pcm", "--ao-pcm-file=" + wav, "--untimed",
		"--audio-format=s16", "--audio-samplerate=16000", "--audio-channels=mono", "--msg-level=all=error"}
	cmd := exec.CommandContext(ctx, a.mpvExe, append(append(args, extra...), "--", src)...)
	hideWindow(cmd)
	cmd.Stdout, cmd.Stderr = a.log, a.log
	if err := cmd.Run(); err != nil && ctx.Err() != nil {
		return nil, ctx.Err()
	}
	b, err := os.ReadFile(wav)
	if err != nil || len(b) < 44 {
		return nil, errors.New("could not read the audio")
	}
	return pcmData(b), nil
}

// level makes quiet voices as loud as normal speech, without letting loud moments distort.
// Old films are often so quiet that the speech detector hears nothing.
func level(pcm []byte) []byte {
	n := len(pcm) / 2
	x := make([]float64, n)
	for i := range x {
		x[i] = float64(int16(binary.LittleEndian.Uint16(pcm[i*2:]))) / 32768
	}
	const win = rate / 4
	var loud []float64
	for i := 0; i+win <= n; i += win {
		var s float64
		for _, v := range x[i : i+win] {
			s += v * v
		}
		loud = append(loud, math.Sqrt(s/win))
	}
	if len(loud) == 0 {
		return pcm
	}
	ordered := append([]float64(nil), loud...)
	sort.Float64s(ordered)
	voice := ordered[len(ordered)*85/100] // roughly the level of the talking
	if voice < 0.0008 {                   // really silent
		return pcm
	}
	gain := min(max(0.1/voice, 0.5), 25)
	out := make([]byte, n*2)
	for i, v := range x {
		binary.LittleEndian.PutUint16(out[i*2:], uint16(int16(math.Tanh(v*gain)*32000)))
	}
	return out
}

// quiet is true when there is nothing to hear at all.
func quiet(pcm []byte) bool { return loudness(pcm) < 0.003 }

func loudness(pcm []byte) float64 {
	var s float64
	for i := 0; i+1 < len(pcm); i += 2 {
		v := float64(int16(binary.LittleEndian.Uint16(pcm[i:]))) / 32768
		s += v * v
	}
	return math.Sqrt(s / float64(len(pcm)/2+1))
}

// isMusic is true for sound without the little gaps that talking always has.
func isMusic(pcm []byte) bool {
	const win = rate / 5
	var loud []float64
	for i := 0; (i+win)*2 <= len(pcm); i += win {
		var s float64
		for k := i; k < i+win; k++ {
			v := float64(int16(binary.LittleEndian.Uint16(pcm[k*2:]))) / 32768
			s += v * v
		}
		loud = append(loud, math.Sqrt(s/win))
	}
	if len(loud) < 40 {
		return false
	}
	sort.Float64s(loud)
	high, low := loud[len(loud)*85/100], loud[len(loud)*8/100]
	return high > 0.02 && low > high*0.18
}

// jumped tells whether subtitles are wanted here and now, rather than far ahead.
func (a *App) jumped(from float64) bool {
	d := from - a.mpv.num("time-pos")
	return d < 5 && d > -5
}
