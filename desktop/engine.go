package main

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const (
	rate     = 16000
	firstLen = 15.0 // a shorter first piece makes subtitles appear sooner
	pieceLen = 28.0 // Whisper listens to at most 30 seconds at a time
	liveMin  = 8.0
	liveLong = 20.0
)

// piece is one stretch of audio to turn into subtitles.
type piece struct {
	from, to float64
	live     bool // audio comes from the player's buffer
	last     bool // nothing follows, so keep the final sentence as it is
	path     string
	aid      int
}

type mpvTrack struct {
	ID       int    `json:"id"`
	Type     string `json:"type"`
	Title    string `json:"title"`
	Selected bool   `json:"selected"`
	External bool   `json:"external"`
	Forced   bool   `json:"forced"`
	Lang     string `json:"lang"`
	File     string `json:"external-filename"`
}

type cacheState struct {
	EOF    bool `json:"eof-cached"`
	Ranges []struct {
		Start float64 `json:"start"`
		End   float64 `json:"end"`
	} `json:"seekable-ranges"`
}

// plan decides what to listen to next. ok is false when there is nothing to do yet.
func (a *App) plan() (p piece, ok bool) {
	a.mu.Lock()
	waiting, source, network := a.waiting, a.source, a.network
	a.mu.Unlock()
	if waiting {
		return
	}
	pos := a.mpv.num("time-pos")
	var tracks []mpvTrack
	if a.mpv.get("track-list", &tracks) != nil {
		return
	}
	found := false
	path := a.fullPath()
	for _, t := range tracks {
		if t.Type == "audio" && (t.Selected || !found) { // the selected track, or the first when sound is off
			found, p.aid, p.path = true, t.ID, path
			if t.External {
				p.aid, p.path = 1, t.File
			}
		}
	}
	if !found {
		return
	}
	if source != "" {
		p.aid, p.path = 1, source
	}
	dur := a.mpv.num("duration")
	a.mu.Lock()
	defer a.mu.Unlock()
	first := len(a.track.done) == 0

	if network {
		var cs cacheState
		a.mu.Unlock()
		err := a.mpv.get("demuxer-cache-state", &cs)
		a.mu.Lock()
		if err != nil {
			return
		}
		for _, r := range cs.Ranges {
			if pos < r.Start-1 || pos > r.End+1 {
				continue
			}
			p.live = true
			p.from = max(r.Start, a.track.next(max(r.Start, pos)))
			long, least := pieceLen, liveMin
			switch lead := p.from - pos; {
			case lead < 3: // somebody is waiting for the words: a short piece brings them sooner
				long, least = 10, 5
			case lead > a.cost*1.8+4: // more context means better subtitles
				least = liveLong
			}
			p.to = min(p.from+long, r.End)
			p.last = cs.EOF && p.to >= r.End
			if n := p.to - p.from; n >= least || (first && n >= 5) || (p.last && n > 0.5) {
				return p, true
			}
		}
		return
	}

	if dur <= 0 {
		return
	}
	p.from = a.track.next(pos)
	if p.from-pos > a.ahead() && p.from < dur-0.5 {
		return // far enough ahead: rest, and stay cool
	}
	if p.from >= dur-0.5 && a.power() == "light" {
		return
	}
	if p.from >= dur-0.5 {
		p.from = a.track.next(0) // finished ahead: fill in what was skipped
	}
	if p.from >= dur-0.5 {
		return
	}
	n := pieceLen
	if p.from < pos+gap && p.from >= pos-gap { // nothing ready here, for example after a jump
		n = firstLen
	}
	p.to = min(p.from+n, dur)
	p.last = p.to >= dur
	if l := a.track.limit(p.from+gap, p.to); l < p.to {
		p.to, p.last = l, true
	}
	return p, true
}

// audio returns 16 kHz mono samples for the piece and the time of the first sample.
func (a *App) audio(ctx context.Context, p piece) ([]byte, float64, error) {
	if !p.live {
		pcm, err := a.listen(ctx, p)
		return pcm, p.from, err
	}
	// Copy from the player's buffer, so an IPTV account with one allowed connection still works.
	src := filepath.Join(a.tmp, "live.mkv")
	if _, err := a.mpv.callTimeout(30*time.Second, "dump-cache", p.from, p.to, src); err != nil {
		return nil, 0, err
	}
	pcm, err := a.decode(ctx, src)
	if err != nil {
		return nil, 0, err
	}
	a.lookAtChannel(src)
	// The copy starts at a video keyframe before p.from, but always ends at p.to.
	if want := int((p.to-p.from)*rate) * 2; len(pcm) > want {
		pcm = pcm[len(pcm)-want:]
	}
	return pcm, p.to - float64(len(pcm))/2/rate, nil
}

func pcmData(b []byte) []byte {
	for i := 12; i+8 <= len(b); {
		n := int(binary.LittleEndian.Uint32(b[i+4:]))
		if string(b[i:i+4]) == "data" {
			d := b[i+8:]
			if n > 0 && n < len(d) {
				d = d[:n]
			}
			return d[:len(d)&^1]
		}
		i += 8 + n + n&1
	}
	return nil
}

func wavFile(pcm []byte) []byte {
	h := make([]byte, 44, 44+len(pcm))
	le := binary.LittleEndian
	copy(h, "RIFF")
	le.PutUint32(h[4:], uint32(36+len(pcm)))
	copy(h[8:], "WAVEfmt ")
	le.PutUint32(h[16:], 16)
	le.PutUint16(h[20:], 1)
	le.PutUint16(h[22:], 1)
	le.PutUint32(h[24:], rate)
	le.PutUint32(h[28:], rate*2)
	le.PutUint16(h[32:], 2)
	le.PutUint16(h[34:], 16)
	copy(h[36:], "data")
	le.PutUint32(h[40:], uint32(len(pcm)))
	return append(h, pcm...)
}

// run handles one piece from sound to subtitles.
func (a *App) run(ctx context.Context, w *Whisper, p piece, lang string, translate bool) (span, []Cue, float64, error) {
	pcm, start, err := a.audio(ctx, p)
	if err != nil {
		return span{}, nil, 0, err
	}
	s := span{p.from, p.to}
	if len(pcm) < rate { // under half a second
		return s, nil, 0, nil
	}
	if p.live {
		s.a = min(s.a, start)
	}
	began := time.Now()
	loud := wavFile(level(pcm))
	// The voice detector knows talking, not singing: from a song it may leave half a second. So music goes in whole.
	music := isMusic(pcm)
	cues, err := w.transcribe(ctx, loud, lang, translate, !music)
	if err == nil && len(cues) == 0 && !music && !quiet(pcm) { // the detector also misses voices over music, as in a show
		cues, err = w.transcribe(ctx, loud, lang, translate, false)
	}
	if err != nil {
		return span{}, nil, 0, err
	}
	first := time.Since(began).Seconds()
	for i := range cues {
		cues[i] = settle(cues[i], pcm, music)
	}
	// Stretches with sound but without a line get a second try, when the video is far enough behind.
	if len(cues) > 0 {
		all := loudness(pcm)
		left := p.from - a.mpv.num("time-pos") - first*1.5 - 4
		for _, h := range holes(cues, float64(len(pcm))/2/rate) {
			part := pcm[int(h.a*rate)*2 : min(len(pcm), int(h.b*rate)*2)]
			if left < first || quiet(part) || loudness(part) < all*0.5 {
				continue
			}
			left -= first
			more, err := w.transcribe(ctx, wavFile(level(part)), lang, translate, false)
			if err != nil {
				break
			}
			for _, c := range more {
				c = settle(c, part, music)
				cues = append(cues, Cue{c.Start + h.a, min(c.End+h.a, h.b+0.5), c.Text})
			}
		}
		sort.SliceStable(cues, func(i, j int) bool { return cues[i].Start < cues[j].Start })
	}
	took := first                // second tries only happen when there is time, so they say nothing about the speed
	if len(cues) == 0 && music { // a sign that Yume is listening during songs
		return s, []Cue{{p.from + 0.2, p.from + 5, "♪"}}, took, nil
	}
	for i := range cues {
		cues[i].Start += start
		cues[i].End += start
	}
	// The last sentence may be cut off. Leave it for the next piece, which starts there.
	if n := len(cues); !p.last && n > 1 && cues[n-1].End > p.to-1 && cues[n-1].Start > p.from+4 {
		s.b = cues[n-1].Start
		cues = cues[:n-1]
	}
	return s, cues, took, nil
}

var rank = map[string]int{fastModel: 0, smallModel: 1, goodModel: 2, bestModel: 3, japaneseModel: 4}

// engineLoop runs for the life of the app.
func (a *App) engineLoop() {
	var w *Whisper
	var quick *Whisper // the small model, kept ready beside the good one for starts and jumps
	stopQuick := func() {
		if quick != nil {
			quick.stop()
			quick = nil
		}
		a.mu.Lock()
		a.quickCost = 0
		a.mu.Unlock()
	}
	var loaded string
	failures, slow, video := 0, 0, 0
	var rest time.Time // until then the engine has a break
	var quickTried time.Time
	stop := func() {
		if w != nil {
			w.stop()
			w = nil
		}
		a.mu.Lock()
		a.ready = false
		a.mu.Unlock()
	}
	for {
		select {
		case <-a.quit:
			stop()
			stopQuick()
			close(a.engineDone)
			return
		case <-time.After(100 * time.Millisecond):
		}
		a.mu.Lock()
		on, playing, cfg, session, network := a.cfg.Subs && !a.native, a.playing, a.cfg, a.session, a.network && !a.waiting
		ctx, cancel := context.WithCancel(context.Background())
		a.cancel = cancel
		a.mu.Unlock()
		if !on || !playing {
			cancel()
			continue
		}
		a.mu.Lock()
		if video != a.media {
			if video = a.media; w != nil {
				w.forJa, w.forOther = 0, 0
			}
		}
		a.mu.Unlock()
		if w != nil {
			select {
			case <-w.dead:
				fmt.Fprintln(a.log, "engine stopped by itself:", w.name)
				a.mu.Lock()
				delete(a.cfg.Engines, loaded)
				if strings.Contains(w.name, "gpu") {
					a.cfg.NoGPU = true // the graphics driver could not cope
				}
				a.save()
				a.mu.Unlock()
				w = nil
			default:
			}
		}
		model := a.modelFor(network)
		if !a.have(model) { // still on its way, see fetchLoop: use what is here until then
			if model = loaded; w == nil {
				model = ""
				most := a.modelFor(network)
				if most == japaneseModel {
					a.mu.Lock()
					most = a.cfg.Auto
					a.mu.Unlock()
				}
				for _, m := range []string{bestModel, goodModel, smallModel, fastModel} {
					if model == "" && a.have(m) && rank[m] <= max(rank[most], rank[smallModel]) {
						model = m
					}
				}
			}
			if model == "" {
				cancel()
				continue
			}
		}
		better := false
		if w != nil && rank[model] > rank[loaded] {
			// Change to the better model only with enough subtitles in hand, so nobody notices.
			pos, dur := a.mpv.num("time-pos"), a.mpv.num("duration")
			a.mu.Lock()
			ahead := a.track.next(pos)
			fresh := len(a.track.done) == 0
			a.mu.Unlock()
			better = fresh || ahead-pos > 75 || (dur > 0 && ahead > dur-1) || model == japaneseModel // that one starts in a second
			if !better {
				model = loaded
			}
		}
		if w == nil || loaded != model {
			stop()
			var err error
			w, err = a.startBest(ctx, model)
			a.mpv.note("")
			if err != nil {
				w = nil
				if ctx.Err() == nil {
					fmt.Fprintln(a.log, "engine:", err)
					a.setSubs(false)
					a.mpv.osd("Subtitles are off: " + err.Error() + "\nPress A to try again")
				}
				cancel()
				continue
			}
			loaded = model
			a.mu.Lock()
			a.ready, a.cost, slow = true, a.cfg.Speed[model]*1.3, 0
			a.mu.Unlock()
			fmt.Fprintf(a.log, "using %s with %s, check took %.2fs\n", w.name, model, a.cost/1.3)
			if better {
				pos := a.mpv.num("time-pos")
				a.mu.Lock()
				a.track.cut(pos + 60)
				a.dirty = true
				a.mu.Unlock()
			}
			a.tune(model)
			cancel()
			continue
		}
		if quick != nil {
			select {
			case <-quick.dead:
				stopQuick()
			default:
			}
		}
		_, have := os.Stat(filepath.Join(a.models, smallModel))
		if want := rank[loaded] > rank[smallModel] && loaded != japaneseModel && have == nil && a.pc.ram >= 7; want && quick == nil && cfg.Engines[smallModel] != "" && time.Since(quickTried) > time.Minute {
			quickTried = time.Now()
			if q, err := a.startBest(ctx, smallModel); err == nil {
				quick = q
				a.mu.Lock()
				a.quickCost = max(a.cfg.Speed[smallModel]*1.6, 1)
				a.mu.Unlock()
			} else {
				fmt.Fprintln(a.log, "quick engine:", err)
			}
			a.mpv.note("")
		} else if !want {
			stopQuick()
		}
		p, ok := a.plan()
		if ok && !p.live && time.Now().Before(rest) {
			lead := p.from - a.mpv.num("time-pos")
			ok = lead > -5 && lead < 60 // somebody is waiting after all, for example after a jump
		}
		if !ok {
			cancel()
			continue
		}
		a.mu.Lock()
		if a.session != session {
			a.mu.Unlock()
			cancel()
			continue
		}
		a.current = p
		a.mu.Unlock()
		// Where there is no time to lose, the small model covers the next moments, and the
		// good one takes over once it can stay ahead.
		use := w
		pos := a.mpv.num("time-pos")
		a.mu.Lock()
		cost := a.cost
		a.mu.Unlock()
		if lead := p.from - pos; quick != nil && lead > -5 && lead < cost*1.3+4 {
			use = quick
		}
		a.mu.Lock()
		hurry := p.live || a.power() == "max" || p.from-pos < 60
		a.mu.Unlock()
		use.relax(!hurry)
		use.said = map[string]string{}
		began := time.Now()
		s, cues, took, err := a.run(ctx, use, p, cfg.Lang, cfg.Translate)
		cancelled := ctx.Err() != nil
		cancel()
		fmt.Fprintf(a.log, "piece %.1f-%.1f at %.1f live=%v quick=%v cues=%d took=%.1fs err=%v\n", p.from, p.to, a.mpv.num("time-pos"), p.live, use != w, len(cues), took, err)
		now := a.mpv.num("time-pos")
		a.mu.Lock()
		a.current = piece{}
		if a.session != session || cancelled {
			a.mu.Unlock()
			continue
		}
		if errors.Is(err, errForeign) { // Whisper takes over for this video
			a.foreign = true
			a.mu.Unlock()
			fmt.Fprintln(a.log, "not Japanese")
			continue
		}
		if err != nil {
			failures++
			if failures >= 3 { // skip a part that cannot be read instead of getting stuck on it
				failures = 0
				a.track.add(span{p.from, p.to}, nil)
			}
			a.mu.Unlock()
			continue
		}
		failures = 0
		if n := p.to - p.from; n > 7 && len(cues) > 0 {
			ema := func(old float64) float64 { return max(old*0.6, old*0.5+took*0.5, took*0.8) }
			if use != w {
				a.quickCost = ema(a.quickCost)
			} else if n > 20 || p.live { // short pieces say little about the usual speed
				a.cost = ema(a.cost)
				if took > n*0.85 {
					slow++
				} else {
					slow = 0
				}
			}
		}
		if len(a.track.done) == 0 {
			a.madeWith = loaded
		}
		a.track.add(s, cues)
		for en, ja := range use.said {
			if a.track.heard == nil {
				a.track.heard = map[string]string{}
			}
			a.track.heard[en] = ja
		}
		if a.track.late = (Cue{}); !a.cfg.Sync {
			a.catchUp(now, cues)
		}
		a.dirty = a.dirty || len(cues) > 0
		a.remember()
		if !p.live {
			rest = time.Now().Add(a.pause(a.track.next(now)-now, time.Since(began).Seconds()))
		}
		a.mu.Unlock()
		if slow >= 4 {
			slow = 0
			a.slower(model)
		}
	}
}
