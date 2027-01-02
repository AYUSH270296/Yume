package main

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// gateLoop keeps the picture from overtaking the subtitles, the way a player waits for a slow
// connection, and hands new subtitles to the player.
func (a *App) gateLoop() {
	for {
		select {
		case <-a.quit:
			return
		case <-time.After(200 * time.Millisecond):
		}
		a.mu.Lock()
		playing := a.playing && a.cfg.Subs && !a.native
		wait := a.cfg.Sync && !a.nowait && (a.ready || a.modelHere)
		flow := !a.cfg.Sync && (a.ready || a.modelHere)
		holding, since, network, session := a.holding, a.holdFrom, a.network, a.session
		cost := a.cost
		if a.quickCost > 0 {
			cost = min(cost, a.quickCost)
		}
		a.mu.Unlock()
		if !playing {
			a.hold("")
			continue
		}
		var tracks []mpvTrack
		if a.mpv.get("track-list", &tracks) != nil {
			continue
		}
		audio, other := false, false
		for _, t := range tracks {
			audio = audio || t.Type == "audio"
			other = other || (t.Type == "sub" && t.Selected && !a.ours(t))
		}
		pos, dur := a.mpv.num("time-pos"), a.mpv.num("duration")
		a.mu.Lock()
		covered := a.track.next(pos)
		a.mu.Unlock()
		lead := covered - pos
		finished := !network && dur > 0 && covered >= dur-0.5
		a.refreshSubs(tracks, lead < 3 || finished)
		if flow && audio && !other {
			room := true
			if network { // television has to start far enough behind to listen, translate and still be in time
				room = a.mpv.num("demuxer-cache-time")-pos >= min(liveMin+cost*1.8+4, 22)
			}
			a.flow(lead, pos, room, finished)
			continue
		}
		if !wait || !audio || other {
			a.hold("")
			continue
		}
		if network && a.mpv.flag("demuxer-cache-idle") && a.mpv.num("demuxer-cache-time")-covered < 0.6 && !a.mpv.flag("paused-for-cache") {
			var cs cacheState
			finished = a.mpv.get("demuxer-cache-state", &cs) == nil && cs.EOF
		}
		if !holding {
			if lead < 0.4 && !finished && !a.mpv.flag("pause") && !a.mpv.flag("eof-reached") {
				a.hold("wait")
			}
			continue
		}
		enough := lead >= min(cost*1.25+1.5, 25)
		if network { // stay far enough behind the live edge to listen to a piece and finish it in time
			short := cost * 0.6
			enough = lead >= 2 && a.mpv.num("demuxer-cache-time")-pos >= liveMin+short*1.5+2
		}
		if enough || finished {
			a.hold("")
		} else if time.Since(since) > 75*time.Second {
			a.mu.Lock()
			if a.session == session {
				a.nowait = true
			}
			a.mu.Unlock()
			a.hold("")
			a.mpv.osd("Subtitles are taking too long, so the video goes on without waiting.\nA faster quality setting may help: Shift+A.")
		}
	}
}

// flow is the usual way: one short start, and then the video never stops for subtitles again. Files can be
// listened to far ahead, and live channels start a little behind, so there is a reserve nobody notices.
// The speed is never touched: the eye sees that as dropped frames.
func (a *App) flow(lead, pos float64, room, finished bool) {
	a.mu.Lock()
	jumped := pos-a.flowPos > 5 || a.flowPos-pos > 5
	a.flowPos = pos
	if jumped && a.flowing && lead < 1 {
		a.flowing, a.flowShort = false, true // a jump is a new start, but a shorter one
	}
	if a.nowait { // the viewer pressed play
		a.flowing = true
	}
	flowing, holding, since, limit := a.flowing, a.holding, time.Since(a.holdFrom), 14*time.Second
	if a.flowShort {
		limit = 5 * time.Second
	}
	a.mu.Unlock()
	if !flowing {
		switch {
		case lead >= 2 && room || finished || (holding && since > limit):
			a.mu.Lock()
			a.flowing = true
			a.mu.Unlock()
			a.hold("")
		case !holding && !a.mpv.flag("pause") && !a.mpv.flag("eof-reached"):
			a.hold("wait")
		}
		return
	}
	a.hold("")
}

// catchUp shows a line that was ready only after it was said, as live captions on television do.
// It is called with the lock held.
func (a *App) catchUp(now float64, cues []Cue) {
	var text, ja []string
	for _, c := range cues {
		if c.End+0.3 < now && c.End > now-12 && c.Text != "♪" {
			text, ja = append(text, c.Text), append(ja, a.track.heard[c.Text])
		}
	}
	if len(text) == 0 {
		return
	}
	line := strings.Join(text[max(0, len(text)-2):], " ")
	if h := strings.Join(ja[max(0, len(ja)-2):], ""); h != "" {
		a.track.heard[line] = h
	}
	a.track.late = Cue{now + 0.4, now + 0.4 + min(max(1.8, float64(len([]rune(line)))/20), 5), line}
}

// hold pauses for subtitles: "start" shows the loading screen, "wait" only a note, "" goes on.
func (a *App) hold(kind string) {
	a.mu.Lock()
	if a.holding == (kind != "") {
		a.mu.Unlock()
		return
	}
	a.holding, a.holdFrom = kind != "", time.Now()
	a.mu.Unlock()
	if kind == "" {
		a.mpv.call("script-message-to", "yume", "hold", "no")
		a.mpv.note("")
		return
	}
	a.mpv.call("script-message-to", "yume", "hold", kind)
	if kind == "start" {
		a.mpv.note("Preparing subtitles...")
	} else {
		a.mpv.note("Waiting for subtitles to catch up...")
	}
}

func (a *App) ours(t mpvTrack) bool {
	return t.Type == "sub" && t.External && filepath.Base(filepath.FromSlash(strings.ReplaceAll(t.File, `\`, "/"))) == filepath.Base(a.srt)
}

// refreshSubs shows the newest subtitles, unless the viewer picked another subtitle track.
// The player renames the track on every reload, so it is recognised by its file.
func (a *App) refreshSubs(tracks []mpvTrack, urgent bool) {
	a.mu.Lock()
	if !a.dirty || (!urgent && time.Since(a.shown) < 6*time.Second) {
		a.mu.Unlock()
		return
	}
	a.track.both = a.cfg.Both
	err := a.track.write(a.srt)
	a.mu.Unlock()
	if err != nil {
		fmt.Fprintln(a.log, "srt:", err)
		return
	}
	done := func() {
		a.mu.Lock()
		a.dirty, a.shown = false, time.Now()
		a.mu.Unlock()
	}
	found := false
	for _, t := range tracks {
		if !a.ours(t) {
			continue
		}
		if found { // never more than one
			a.mpv.call("sub-remove", t.ID)
			continue
		}
		found = true
		if t.Selected {
			a.mpv.call("sub-reload", t.ID)
			done()
		}
	}
	if !found {
		a.mpv.call("sub-add", a.srt, "select", trackTitle)
		done()
	}
}

// checkTracks looks at the subtitles a video came with.
func (a *App) checkTracks() {
	var tracks []mpvTrack
	a.mpv.get("track-list", &tracks)
	a.mu.Lock()
	translate, lang := a.cfg.Translate, a.cfg.Lang
	a.mu.Unlock()
	for _, t := range tracks {
		if t.Type != "sub" {
			continue
		}
		if t.External && strings.HasSuffix(strings.ToLower(t.File), ".ai.srt") {
			a.mpv.call("sub-remove", t.ID) // saved earlier by Yume; it would show up twice
			continue
		}
		l, title := strings.ToLower(t.Lang), strings.ToLower(t.Title)
		partial := t.Forced || strings.Contains(title, "sign") || strings.Contains(title, "song") || strings.Contains(title, "forced")
		good := (translate && strings.HasPrefix(l, "en")) || (!translate && lang != "auto" && strings.HasPrefix(l, lang))
		if good && !partial {
			a.mu.Lock()
			a.native = true
			a.mu.Unlock()
			a.mpv.call("set_property", "sid", t.ID)
			a.mpv.osd("Using the subtitles that came with this video.\nPress A for AI subtitles instead.")
			return
		}
	}
}

// Finished subtitles are remembered, so a video that was watched before has them at once.
type saved struct {
	Version int // 4: older ones had whole paragraphs translated at once
	Model   string
	Cues    []Cue
	Done    [][2]float64
	Heard   map[string]string `json:",omitempty"`
}

func (a *App) cacheFile(path string) string {
	size, changed := int64(0), int64(0)
	if !isYouTube(path) {
		st, err := os.Stat(path)
		if err != nil || st.IsDir() {
			return ""
		}
		size, changed = st.Size(), st.ModTime().Unix()
	}
	a.mu.Lock()
	key := fmt.Sprint(path, size, changed, a.cfg.Lang, a.cfg.Translate, a.cfg.Model, a.mpv.str("aid"))
	a.mu.Unlock()
	h := sha1.Sum([]byte(key))
	return filepath.Join(a.dir, "subtitles", hex.EncodeToString(h[:])+".json")
}

func (a *App) recall(file string) {
	b, err := os.ReadFile(file)
	if err != nil {
		return
	}
	var s saved
	if json.Unmarshal(b, &s) != nil || s.Version != 4 {
		return
	}
	a.mu.Lock()
	if a.cfg.Model == "auto" && rank[a.cfg.Auto] >= rank[goodModel] && rank[s.Model] < rank[goodModel] && a.power() != "light" {
		a.mu.Unlock()
		return // made by a weaker model or an older version: do it again, better
	}
	a.madeWith = s.Model
	for i, c := range s.Cues { // names that the list has learned since
		if t := spell(c.Text); t != c.Text {
			if ja, ok := s.Heard[c.Text]; ok {
				s.Heard[t] = ja
			}
			s.Cues[i].Text = t
		}
	}
	a.track = Track{cues: s.Cues, heard: s.Heard}
	for _, d := range s.Done {
		a.track.done = append(a.track.done, span{d[0], d[1]})
	}
	a.dirty = len(s.Cues) > 0
	a.mu.Unlock()
}

// remember is called with the lock held.
func (a *App) remember() {
	if a.memory == "" {
		return
	}
	s := saved{Version: 4, Model: a.madeWith, Cues: a.track.cues, Heard: a.track.heard}
	for _, d := range a.track.done {
		s.Done = append(s.Done, [2]float64{d.a, d.b})
	}
	b, _ := json.Marshal(s)
	os.WriteFile(a.memory, b, 0o644)
}

func pruneSaved(dir string) {
	list, _ := os.ReadDir(dir)
	if len(list) <= 300 {
		return
	}
	age := func(i int) time.Time {
		if f, err := list[i].Info(); err == nil {
			return f.ModTime()
		}
		return time.Time{}
	}
	sort.Slice(list, func(i, j int) bool { return age(i).Before(age(j)) })
	for _, f := range list[:len(list)-300] {
		os.Remove(filepath.Join(dir, f.Name()))
	}
}
