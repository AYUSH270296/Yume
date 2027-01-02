// Yume: a video and IPTV player that writes subtitles from speech.
// Playback is done by mpv, speech recognition by whisper.cpp. This program connects them.
package main

import (
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"runtime/debug"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

//go:embed assets/silero-vad.bin
var vadModel []byte

//go:embed assets/check.wav
var checkWAV []byte

const trackTitle = "AI subtitles"

type Config struct {
	Version   int
	Auto      string             // model the automatic quality uses now
	Tuned     bool               // automatic quality has settled
	Engines   map[string]string  // fastest engine for each model
	Speed     map[string]float64 // seconds it took for the check recording
	NoGPU     bool
	Power     string // auto, light, balanced or max
	Subs      bool
	Lang      string
	Translate bool
	Model     string
	Sync      bool
	Both      bool // the Japanese that was heard under the English
	Top       bool // subtitles at the top, clear of any that are part of the picture
	Playlist  string
	Theme     string // auto, yume or rakugo
	Cheeky    bool
	Trim      bool   // take off black bars that are part of the video
	Frame     string // what surrounds pictures that do not fill the screen: auto, glow, room or black
	Guests    bool   // small greetings for everyday shows
	Quiet     bool   // no wooden clack when Yume opens
}

func yesNo(b bool) string {
	if b {
		return "yes"
	}
	return "no"
}

type App struct {
	mpv                   *MPV
	mpvExe                string
	whisperExes           []string
	dir, models, tmp, srt string
	log                   *os.File
	quit, engineDone      chan struct{}
	menuPick              map[string]func(int) // used only by the event loop

	mu           sync.Mutex
	cfg          Config
	session      int // changes whenever finished work would no longer be valid
	playing      bool
	network      bool
	holding      bool
	holdFrom     time.Time
	flowing      bool      // the video has started and does not stop for subtitles again
	flowShort    bool      // the next start follows a jump
	lookedAt     time.Time // when the shape of a live channel was last checked
	flowPos      float64   // where the video was a moment ago
	track        Track
	current      piece
	cancel       context.CancelFunc
	dirty        bool
	shown        time.Time // last time the player got new subtitles
	native       bool      // the video has its own subtitles
	nowait       bool      // the viewer pressed play while we were waiting
	ready        bool      // the speech engine is running
	modelHere    bool
	foreign      bool    // this video is not in Japanese, so the Japanese engine is no use
	quickCost    float64 // the same for the small model, when both are loaded
	madeWith     string  // model of the first subtitles of this video
	pc           machine
	powerChanged chan struct{}
	battery      bool // running on battery now
	fetching     bool
	ytMu         sync.Mutex
	ytTry        string // YouTube link being opened, for one more try with fresh tools
	media        int    // counts opened videos; session also changes with settings
	source       string // file with the sound of a YouTube video
	waiting      bool   // that file is still being downloaded
	sound        Sound
	cost         float64 // seconds a normal piece takes
	memory       string  // where the subtitles of this video are remembered
	channels     []Channel
	channel      int
	zap          []int // the channels the buttons switch through, those of the chosen group
	past, future []stop
	here         stop
}

var languages = [][2]string{{"auto", "Detect automatically"}, {"ja", "Japanese"}, {"en", "English"}, {"hi", "Hindi"}, {"ko", "Korean"},
	{"zh", "Chinese"}, {"ta", "Tamil"}, {"te", "Telugu"}, {"kn", "Kannada"}, {"ml", "Malayalam"}, {"mr", "Marathi"}, {"bn", "Bengali"},
	{"gu", "Gujarati"}, {"pa", "Punjabi"}, {"ur", "Urdu"}, {"ar", "Arabic"}, {"fa", "Persian"}, {"tr", "Turkish"}, {"ru", "Russian"},
	{"uk", "Ukrainian"}, {"pl", "Polish"}, {"es", "Spanish"}, {"fr", "French"}, {"de", "German"}, {"it", "Italian"}, {"pt", "Portuguese"},
	{"nl", "Dutch"}, {"th", "Thai"}, {"vi", "Vietnamese"}, {"id", "Indonesian"}}

func main() {
	killWithParent()
	exe, err := os.Executable()
	if err != nil {
		fatal(err.Error())
	}
	if e, err := filepath.EvalSymlinks(exe); err == nil {
		exe = e
	}
	a := &App{dir: dataDir(), quit: make(chan struct{}), engineDone: make(chan struct{}), menuPick: map[string]func(int){}, powerChanged: make(chan struct{}, 1), channel: -1,
		cfg: Config{Subs: true, Lang: "auto", Translate: true, Model: "auto", Power: "auto", Auto: smallModel, Theme: "auto", Cheeky: true, Guests: true, Frame: "auto", Trim: true}}
	a.mpvExe, a.whisperExes = tools(filepath.Dir(exe))
	if d := os.Getenv("YUME_DATA"); d != "" { // for trying things out, as in the window
		a.dir = d
	}
	a.models = filepath.Join(a.dir, "models")
	learnSpellings(filepath.Join(a.models, japaneseModel, "my-words.txt"))
	pipe := ""
	for i, v := range os.Args {
		if v == "--pipe" && i+1 < len(os.Args) {
			pipe = os.Args[i+1]
		}
	}
	if pipe == "" {
		fatal("This is a part of Yume. Please start Yume itself.")
	}
	if err := os.MkdirAll(a.models, 0o755); err != nil {
		fatal("Could not create the settings folder: " + err.Error())
	}
	if err := os.WriteFile(filepath.Join(a.models, "silero-vad.bin"), vadModel, 0o644); err != nil {
		fatal("Could not write settings: " + err.Error())
	}
	if b, err := os.ReadFile(filepath.Join(a.dir, "settings.json")); err == nil {
		json.Unmarshal(b, &a.cfg)
	}
	if a.cfg.Version < 2 { // earlier versions had no automatic quality
		a.cfg.Version, a.cfg.Model, a.cfg.Subs = 2, "auto", true
	}
	if a.cfg.Version < 3 { // version 2 could give up on the good model too early
		a.cfg.Version = 3
		if t := a.cfg.Speed[goodModel]; t > 0 && t < 13 {
			a.cfg.Auto, a.cfg.Tuned = goodModel, true
		}
	}
	if a.cfg.Version < 4 { // videos no longer stop for subtitles, unless the viewer wants that
		a.cfg.Version, a.cfg.Sync = 4, false
	}
	if a.cfg.Engines == nil {
		a.cfg.Engines = map[string]string{}
	}
	if a.cfg.Speed == nil {
		a.cfg.Speed = map[string]float64{}
	}
	os.MkdirAll(filepath.Join(a.dir, "subtitles"), 0o755)
	pruneSaved(filepath.Join(a.dir, "subtitles"))
	a.log, _ = os.Create(filepath.Join(a.dir, "log.txt"))
	a.pc = look()
	a.battery = a.pc.portable
	fmt.Fprintln(a.log, "computer:", a.pc)
	if a.cfg.Speed[a.cfg.Auto] == 0 && !a.roomFor(a.cfg.Auto) {
		a.cfg.Auto = fastModel // little memory: begin with the smallest model
	}
	if a.tmp, err = os.MkdirTemp("", "yume"); err != nil {
		fatal(err.Error())
	}
	defer os.RemoveAll(a.tmp)
	a.srt = filepath.Join(a.tmp, "ai.srt")

	os.RemoveAll(filepath.Join(a.dir, "art")) // from Yume 1
	for i := 0; a.mpv == nil; i++ {
		if c, err := dialIPC(pipe); err == nil {
			a.mpv = newMPV(c)
			break
		}
		if i > 600 {
			fatal("The player did not respond while starting.")
		}
		time.Sleep(50 * time.Millisecond)
	}
	if a.cfg.Playlist != "" {
		go a.loadPlaylist(a.cfg.Playlist, false)
	}
	if a.mpv.flag("seekable") || a.mpv.num("time-pos") > 0 { // a file given at launch may already be open
		a.fileLoaded()
	}
	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)
	go func() { <-stop; a.mpv.call("quit") }()
	debug.FreeOSMemory() // the pictures are on disk now
	go a.powerLoop()
	go a.fetchLoop()
	go a.engineLoop()
	go a.gateLoop()
	a.eventLoop()
	close(a.quit)
	a.interrupt()
	select {
	case <-a.engineDone:
	case <-time.After(5 * time.Second):
	}
}

func (a *App) save() {
	b, _ := json.MarshalIndent(a.cfg, "", "  ")
	os.WriteFile(filepath.Join(a.dir, "settings.json"), b, 0o600)
}

func (a *App) interrupt() {
	a.mu.Lock()
	if a.cancel != nil {
		a.cancel()
	}
	a.mu.Unlock()
}

// restart throws away the subtitles made so far, for a new file or new settings.
func (a *App) restart() {
	a.mu.Lock()
	a.session++
	a.track = Track{}
	a.dirty, a.memory = false, ""
	os.WriteFile(a.srt, nil, 0o644)
	if a.cancel != nil {
		a.cancel()
	}
	a.mu.Unlock()
}

func (a *App) eventLoop() {
	for {
		select {
		case <-a.mpv.closed:
			return
		case e := <-a.mpv.events:
			switch e.Event {
			case "start-file", "end-file":
				if e.Reason == "error" {
					a.mu.Lock()
					again := a.ytTry
					a.ytTry = ""
					a.mu.Unlock()
					if again != "" {
						go a.openYouTube(again, true)
					} else {
						a.mpv.osd("Could not open this video or channel.")
					}
				}
				a.mu.Lock()
				a.playing, a.holding = false, false
				a.mu.Unlock()
				a.restart()
			case "file-loaded":
				a.fileLoaded()
			case "seek":
				a.seeked()
			case "client-message":
				if len(e.Args) > 1 && e.Args[0] == "yume" {
					a.command(e.Args[1], e.Args[2:])
				}
			}
		}
	}
}

func (a *App) fileLoaded() {
	network := a.mpv.flag("demuxer-via-network")
	path := a.fullPath()
	a.restart()
	a.mu.Lock()
	a.playing, a.network, a.native, a.nowait, a.foreign = true, network, false, false, false
	a.holding = false
	a.flowing, a.flowShort, a.flowPos = false, false, 0
	a.mu.Unlock()
	a.mu.Lock()
	a.media++
	media, old := a.media, a.source
	a.source, a.waiting, a.ytTry = "", false, ""
	a.mu.Unlock()
	if old != "" {
		os.Remove(old)
	}
	a.checkTracks()
	link := a.mpv.str("path")
	seen := link
	if !network {
		seen = path
	}
	a.watched(seen, a.mpv.str("media-title"))
	go a.showSides()
	if yt := network && isYouTube(link) && a.mpv.num("duration") > 0; yt || !network {
		if yt {
			path = link
		}
		a.useMemory(path)
		if yt {
			dur := a.mpv.num("duration")
			a.mu.Lock()
			if a.track.next(0) >= dur-1 {
				a.network = false // everything is remembered from last time
			} else {
				a.waiting = true
				go a.fetchAudio(link, media)
			}
			a.mu.Unlock()
		}
	}
	here := a.have(a.modelFor(network))
	a.mu.Lock()
	a.modelHere = here
	hold := a.cfg.Subs && a.modelHere && !a.native && len(a.track.done) == 0
	a.mu.Unlock()
	var tracks []mpvTrack
	a.mpv.get("track-list", &tracks)
	for _, t := range tracks {
		if hold && t.Type == "audio" {
			a.hold("start")
			break
		}
	}
}

func (a *App) useMemory(path string) {
	file := a.cacheFile(path)
	if file == "" {
		return
	}
	a.recall(file)
	a.mu.Lock()
	a.memory = file
	a.mu.Unlock()
}

// seeked drops the current piece if the viewer jumped somewhere it does not help.
func (a *App) seeked() {
	pos := a.mpv.num("time-pos")
	a.mu.Lock()
	defer a.mu.Unlock()
	a.nowait = false // pressing play while waiting counts only until the next jump
	want := a.track.next(pos)
	if c := a.current; c.to > 0 && (want < c.from-gap || want >= c.to) && a.cancel != nil {
		a.cancel()
	}
}

func (a *App) removeSubs() {
	var tracks []mpvTrack
	a.mpv.get("track-list", &tracks)
	for _, t := range tracks {
		if a.ours(t) {
			a.mpv.call("sub-remove", t.ID)
		}
	}
}

func (a *App) setSubs(on bool) {
	a.mu.Lock()
	a.cfg.Subs = on
	a.save()
	a.mu.Unlock()
	a.restart()
	if p := a.mpv.str("path"); on && p != "" && (isYouTube(p) || !a.mpv.flag("demuxer-via-network")) {
		a.useMemory(a.fullPath())
	}
	if !on {
		a.hold("")
		a.removeSubs()
	}
}

func (a *App) change(f func(*Config)) {
	a.mu.Lock()
	f(&a.cfg)
	a.cfg.Subs = true
	a.save()
	a.mu.Unlock()
	a.removeSubs()
	a.restart()
	a.mu.Lock()
	network, playing := a.network, a.playing
	a.nowait, a.native = false, false
	a.mu.Unlock()
	if playing && (!network || isYouTube(a.mpv.str("path"))) {
		a.useMemory(a.fullPath())
	}
}

func (a *App) fullPath() string {
	p := a.mpv.str("path")
	if !filepath.IsAbs(p) && !strings.Contains(p, "://") {
		p = filepath.Join(a.mpv.str("working-directory"), p)
	}
	return p
}

// Item is a row of a menu: what it is, the same in Japanese, and how it is set now.
type Item struct {
	Text  string  `json:"t"`
	Kana  string  `json:"j,omitempty"`
	Value string  `json:"v,omitempty"`
	Tick  *bool   `json:"c,omitempty"`
	Bytes float64 `json:"b,omitempty"`
	Key   string  `json:"k,omitempty"`
}

type sheet struct {
	id, title, kana, note string
	search                bool
	items                 []Item
	def                   int // the chosen row, from 1
}

func (a *App) menu(m sheet, pick func(int)) {
	a.menuPick[m.id] = pick
	b, _ := json.Marshal(map[string]any{"id": m.id, "title": m.title, "jp": m.kana, "note": m.note, "search": m.search, "items": m.items, "default": max(1, m.def)})
	// Large channel lists go through a file; the player limits message size.
	f := filepath.Join(a.tmp, "menu.json")
	os.WriteFile(f, b, 0o600)
	a.mpv.call("script-message-to", "yume", "show-menu-file", f)
}

// choices turns a list of names into rows and marks the one in use.
func choices(list [][2]string, now string) (items []Item, def int) {
	for i, l := range list {
		v := ""
		if l[0] == now {
			def, v = i+1, "●"
		}
		items = append(items, Item{Text: l[1], Value: v})
	}
	return
}

func onOff(b bool) string {
	if b {
		return "On"
	}
	return "Off"
}

func (a *App) command(name string, args []string) {
	switch name {
	case "pick":
		if len(args) == 2 {
			if i, err := strconv.Atoi(args[1]); err == nil && a.menuPick[args[0]] != nil && i > 0 {
				a.menuPick[args[0]](i - 1)
			}
		}
	case "ticked":
		if len(args) > 1 && args[0] == "clean" {
			a.deleteEngines(args[1:])
		}
	case "reopen": // back from a menu to the one before
		if f := map[string]func(){"main": a.mainMenu, "subs": a.subsMenu, "picture": a.pictureMenu, "look": a.lookMenu, "groups": a.groupMenu}[strings.Join(args, "")]; f != nil {
			f()
		}
	case "menu":
		a.mainMenu()
	case "open":
		go func() {
			if f := pickFile(); f != "" {
				a.open(f)
			}
		}()
	case "link":
		a.mpv.call("script-message-to", "yume", "ask-link", "")
	case "link-entered":
		if len(args) > 0 && strings.TrimSpace(args[0]) != "" {
			go a.open(strings.Trim(strings.TrimSpace(args[0]), `"`))
		}
	case "channels":
		a.groupMenu()
	case "next":
		a.step(1)
	case "prev":
		a.step(-1)
	case "subs":
		a.subsMenu()
	case "toggle":
		a.mu.Lock()
		on := !a.cfg.Subs || a.native // with the video's own subtitles showing, A means "use AI instead"
		a.native = false
		a.mu.Unlock()
		a.setSubs(on)
		a.mpv.osd("AI subtitles: " + onOff(on))
	case "place": // to the other end of the picture
		a.mu.Lock()
		a.cfg.Top = !a.cfg.Top
		top := a.cfg.Top
		a.save()
		a.mu.Unlock()
		a.mpv.call("script-message-to", "yume", "place", yesNo(top))
		a.mpv.osd("Subtitles: at the " + place(top))
	case "japanese": // what was heard, under the translation
		a.mu.Lock()
		a.cfg.Both = !a.cfg.Both
		both, known := a.cfg.Both, len(a.track.heard) > 0
		a.dirty, a.shown = a.dirty || len(a.track.cues) > 0, time.Time{}
		a.save()
		a.mu.Unlock()
		text := "The Japanese under the English: " + onOff(both)
		if both && !known {
			text += "\nIt appears with new lines, when Quality is set to Japanese."
		}
		a.mpv.osd(text)
	case "room": // the kotatsu room, or a larger picture with a soft glow around it
		a.mu.Lock()
		if a.cfg.Frame == "auto" || a.cfg.Frame == "room" {
			a.cfg.Frame = "glow"
		} else {
			a.cfg.Frame = "auto"
		}
		frame := a.cfg.Frame
		a.save()
		a.mu.Unlock()
		a.mpv.call("script-message-to", "yume", "frame", frame)
	case "nowait":
		a.mu.Lock()
		a.nowait = true
		a.mu.Unlock()
		a.hold("")
	case "save":
		a.export()
	case "quit": // the player says goodbye and quits by itself; this is only a safety net
		time.AfterFunc(5*time.Second, func() { a.mpv.call("quit") })
	}
}

func place(top bool) string {
	if top {
		return "top"
	}
	return "bottom"
}

// powerLoop notices when the computer is plugged in or unplugged.
func (a *App) powerLoop() {
	for {
		b := onBattery()
		a.mu.Lock()
		a.battery = b
		light, max := a.power() == "light", a.power() == "max"
		a.mu.Unlock()
		a.mpv.call("script-message-to", "yume", "power", map[bool]string{true: "light", false: map[bool]string{true: "max", false: "balanced"}[max]}[light])
		select {
		case <-a.quit:
			return
		case <-a.powerChanged:
		case <-time.After(30 * time.Second):
		}
	}
}

// open plays a file or link, or loads it as a channel list.
func (a *App) open(src string) {
	if isYouTube(src) {
		a.openYouTube(src, false)
		return
	}
	low := strings.ToLower(src)
	if looksRemote(src) || strings.HasSuffix(low, ".m3u") || strings.HasSuffix(low, ".m3u8") {
		if a.loadPlaylist(src, true) {
			return
		}
	}
	a.noChannel()
	a.mpv.call("script-message-to", "yume", "group", "")
	a.mpv.call("loadfile", src)
	a.mpv.set("pause", false)
}

func (a *App) noChannel() {
	a.mu.Lock()
	a.channel = -1
	a.mu.Unlock()
}

func (a *App) loadPlaylist(src string, show bool) bool {
	if show {
		a.mpv.osd("Opening...")
	}
	text, err := readList(src)
	if err != nil {
		fmt.Fprintln(a.log, "playlist:", err)
		return false
	}
	if !isChannelList(text) {
		return false
	}
	list := parseM3U(text)
	if len(list) == 0 {
		return false
	}
	a.mu.Lock()
	a.channels, a.channel, a.zap = list, -1, nil
	a.cfg.Playlist = src
	a.save()
	a.mu.Unlock()
	if show {
		a.mpv.osd(fmt.Sprintf("%d channels loaded", len(list)))
		a.mpv.call("script-message", "yume", "channels")
	}
	return true
}

func (a *App) playChannel(list []Channel, i int) {
	if i < 0 || i >= len(list) {
		return
	}
	a.mu.Lock()
	a.channel = i
	a.mu.Unlock()
	c := list[i]
	opts := map[string]string{"force-media-title": c.Name, "save-position-on-quit": "no"}
	if c.UserAgent != "" {
		opts["user-agent"] = c.UserAgent
	}
	if c.Referrer != "" {
		opts["referrer"] = c.Referrer
	}
	a.mpv.osd(c.Name)
	a.mpv.call("script-message-to", "yume", "group", c.Group)
	a.mpv.call("loadfile", c.URL, "replace", -1, opts)
	a.mpv.set("pause", false)
	go a.showSides()
}

func (a *App) export() {
	path := a.mpv.str("path")
	title := a.mpv.str("media-title")
	a.mu.Lock()
	clean := a.track
	clean.late, clean.both = Cue{}, a.cfg.Both
	n, text, done, network := len(a.track.cues), clean.srt(), a.track.done, a.network
	a.mu.Unlock()
	if n == 0 {
		a.mpv.osd("There are no AI subtitles to save yet.")
		return
	}
	home, _ := os.UserHomeDir()
	name := strings.Map(func(r rune) rune {
		if strings.ContainsRune(`<>:"/\|?*`, r) || r < 32 {
			return '_'
		}
		return r
	}, title)
	targets := []string{filepath.Join(home, "Downloads", name+".ai.srt"), filepath.Join(home, name+".ai.srt")}
	if !network && filepath.IsAbs(path) {
		targets = append([]string{strings.TrimSuffix(path, filepath.Ext(path)) + ".ai.srt"}, targets...)
	}
	for _, t := range targets {
		if os.WriteFile(t, []byte(text), 0o644) == nil {
			msg := "Saved " + t
			if dur := a.mpv.num("duration"); !network && (len(done) != 1 || done[0].a > 1 || done[0].b < dur-1) {
				msg += "\nThe rest of the video is still being processed. Save again later for all of it."
			}
			a.mpv.osd(msg)
			return
		}
	}
	a.mpv.osd("Could not save the subtitles.")
}
