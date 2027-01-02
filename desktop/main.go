// Yume: a video and IPTV player that writes subtitles from speech.
// Playback is done by mpv, speech recognition by whisper.cpp. This program connects them.
package main

import (
	"context"
	"crypto/rand"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

//go:embed assets/mpv.conf
var mpvConf []byte

//go:embed assets/input.conf
var inputConf []byte

//go:embed assets/yume.lua
var luaUI []byte

//go:embed assets/silero-vad.bin
var vadModel []byte

//go:embed assets/scene.jpg
var sceneJPG []byte

//go:embed assets/plain.jpg
var plainJPG []byte

//go:embed assets/blink.png
var blinkPNG []byte

//go:embed assets/bursts.png
var burstsPNG []byte

//go:embed assets/menu.png
var menuPNG []byte

//go:embed assets/panels.png
var panelsPNG []byte

//go:embed assets/stage.png
var stagePNG []byte

//go:embed assets/room.jpg
var roomJPG []byte

//go:embed assets/glow.jpg
var glowJPG []byte

//go:embed assets/panes.png
var panesPNG []byte

//go:embed assets/room.glsl
var roomGLSL []byte

//go:embed assets/autocrop.lua
var cropUI []byte

//go:embed assets/curtain.png
var curtainPNG []byte

//go:embed assets/cast.png
var castPNG []byte

//go:embed assets/bubbles.png
var bubblesPNG []byte

//go:embed assets/cameo.png
var cameoPNG []byte

//go:embed assets/notes.png
var notesPNG []byte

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
}

var themes = [][2]string{{"auto", "Automatic - rakugo theatre for samurai and jidaigeki, Yume for the rest"}, {"yume", "Yume - the maiko and the moon"}, {"rakugo", "Rakugo theatre - always"}}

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
	battery      bool   // running on battery now
	art          string // unpacked pictures
	pictures     int    // start pictures chosen since the start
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

func randomHex() string { b := make([]byte, 8); rand.Read(b); return hex.EncodeToString(b) }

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
	a.models = filepath.Join(a.dir, "models")
	conf := filepath.Join(a.dir, "player")
	for _, d := range []string{a.models, filepath.Join(conf, "scripts")} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			fatal("Could not create the settings folder: " + err.Error())
		}
	}
	for name, data := range map[string][]byte{
		filepath.Join(conf, "mpv.conf"): mpvConf, filepath.Join(conf, "input.conf"): inputConf,
		filepath.Join(conf, "scripts", "yume.lua"): luaUI, filepath.Join(conf, "scripts", "autocrop.lua"): cropUI, filepath.Join(a.models, "silero-vad.bin"): vadModel,
	} {
		if err := os.WriteFile(name, data, 0o644); err != nil {
			fatal("Could not write settings: " + err.Error())
		}
	}
	if f, err := os.OpenFile(filepath.Join(conf, "user.conf"), os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
		f.Close()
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

	pipe := ipcName(a.tmp)
	args := []string{"--config-dir=" + conf, "--input-ipc-server=" + pipe, "--no-terminal",
		"--script-opts-append=ytdl_hook-ytdl_path=" + a.toolPath("yt-dlp"),
		"--ytdl-raw-options-append=js-runtimes=deno:" + a.toolPath("deno"),
		"--ytdl-format=bestvideo[height<=1080]+bestaudio/best"}
	if f := map[string]string{"windows": "Segoe UI Semibold", "darwin": "Avenir Next Demi Bold"}[runtime.GOOS]; f != "" {
		args = append(args, "--sub-font="+f, "--osd-font="+f)
	}
	a.art = filepath.Join(a.dir, "art")
	if err := prepareArt(a.art); err == nil {
		if p := ownPicture(a.dir); p != "" && writeOwnScene(p, filepath.Join(a.art, "own0.bgra")) == nil {
			args = append(args, "--script-opts-append=yume-scene=own0")
		}
		args = append(args, "--script-opts-append=yume-art="+a.art, "--script-opts-append=yume-theme="+a.cfg.Theme, "--script-opts-append=yume-cheeky="+yesNo(a.cfg.Cheeky), "--script-opts-append=yume-guests="+yesNo(a.cfg.Guests), "--script-opts-append=yume-frame="+a.cfg.Frame, "--script-opts-append=yume-trim="+yesNo(a.cfg.Trim), "--script-opts-append=yume-top="+yesNo(a.cfg.Top))
	}
	cmd := exec.Command(a.mpvExe, append(append(args, "--"), os.Args[1:]...)...)
	if err := cmd.Start(); err != nil {
		fatal("Could not start the player engine. Please unpack the whole folder and try again.\n\n" + err.Error())
	}
	gone := make(chan struct{})
	go func() { cmd.Wait(); close(gone) }()
	go brandWindow(cmd.Process.Pid, gone)
	for i := 0; a.mpv == nil; i++ {
		if c, err := dialIPC(pipe); err == nil {
			a.mpv = newMPV(c)
			break
		}
		select {
		case <-gone:
			fatal("The player closed while starting.")
		case <-time.After(100 * time.Millisecond):
		}
		if i > 600 {
			cmd.Process.Kill()
			fatal("The player did not respond while starting.")
		}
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
	<-gone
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

func (a *App) menu(id, title string, items []string, def int, pick func(int)) {
	a.menuPick[id] = pick
	b, _ := json.Marshal(map[string]any{"id": id, "title": title, "items": items, "default": max(1, def)})
	// Large channel lists go through a file; the player limits message size.
	f := filepath.Join(a.tmp, "menu.json")
	os.WriteFile(f, b, 0o600)
	a.mpv.call("script-message-to", "yume", "show-menu-file", f)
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

func (a *App) pictureMenu() {
	frames := [][2]string{{"auto", "Automatic - kotatsu room for 4:3, soft glow for the rest"}, {"glow", "Soft glow from the picture"},
		{"room", "Kotatsu room, whenever the picture fits   (K)"}, {"black", "Plain black"}}
	a.mu.Lock()
	now, trim := a.cfg.Frame, a.cfg.Trim
	a.mu.Unlock()
	items, def := []string{}, 1
	for i, f := range frames {
		items = append(items, "Around the picture: "+f[1])
		if f[0] == now {
			def = i + 1
		}
	}
	shapes := []string{"no", "4:3", "16:9", "2.35:1"}
	items = append(items, "Zoom to fill the screen: "+onOff(a.mpv.num("panscan") > 0)+"   (Z)", "Take off black bars inside the video: "+onOff(trim),
		"Shape: as intended", "Shape: force 4:3", "Shape: force 16:9", "Shape: force 2.35:1")
	n := len(frames)
	a.menu("picture", "Picture:", items, def, func(i int) {
		switch {
		case i < n:
			a.mu.Lock()
			a.cfg.Frame = frames[i][0]
			a.save()
			a.mu.Unlock()
			a.mpv.call("script-message-to", "yume", "frame", frames[i][0])
		case i == n:
			a.mpv.call("cycle-values", "panscan", "1", "0")
		case i == n+1:
			a.mu.Lock()
			a.cfg.Trim = !trim
			a.save()
			a.mu.Unlock()
			a.mpv.call("script-message-to", "yume", "trim", yesNo(!trim))
		default:
			a.mpv.set("video-aspect-override", shapes[i-n-2])
		}
	})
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

func (a *App) powerMenu() {
	a.mu.Lock()
	now, level := a.cfg.Power, a.power()
	a.mu.Unlock()
	items, def := []string{}, 1
	for i, p := range powers {
		s := p[1]
		if p[0] == "auto" {
			s += " (now: " + level + ")"
		}
		items = append(items, s)
		if p[0] == now {
			def = i + 1
		}
	}
	a.menu("power", "Performance:", items, def, func(i int) {
		a.mu.Lock()
		a.cfg.Power = powers[i][0]
		if powers[i][0] == "max" {
			a.cfg.Tuned = false // allow a look at the best model
		}
		a.save()
		a.mu.Unlock()
		select {
		case a.powerChanged <- struct{}{}:
		default:
		}
		a.mpv.osd("Performance: " + powers[i][1])
	})
}

// choosePicture puts a picture of the viewer's own on the start screen.
func (a *App) choosePicture() {
	f := pickFile()
	if f == "" {
		return
	}
	a.mu.Lock()
	a.pictures++
	name := fmt.Sprintf("own%d", a.pictures)
	a.mu.Unlock()
	ext := strings.ToLower(filepath.Ext(f))
	if ext == ".jpeg" {
		ext = ".jpg"
	}
	err := writeOwnScene(f, filepath.Join(a.art, name+".bgra"))
	if err != nil || (ext != ".png" && ext != ".jpg") {
		a.mpv.osd("Please choose a PNG or JPG picture.")
		return
	}
	b, err := os.ReadFile(f)
	if err == nil {
		os.Remove(filepath.Join(a.dir, "start.png"))
		os.Remove(filepath.Join(a.dir, "start.jpg"))
		err = os.WriteFile(filepath.Join(a.dir, "start"+ext), b, 0o644)
	}
	if err != nil {
		fmt.Fprintln(a.log, "picture:", err)
	}
	a.mpv.call("script-message-to", "yume", "scene", name)
	a.mpv.osd("Your picture is on the start screen now.")
}

func (a *App) themeMenu() {
	a.mu.Lock()
	c := a.cfg
	a.mu.Unlock()
	items, def := []string{}, 1
	for i, t := range themes {
		items = append(items, t[1])
		if t[0] == c.Theme {
			def = i + 1
		}
	}
	items = append(items, "Little greetings for everyday shows: "+onOff(c.Guests), "Cheeky visitor for naughty titles: "+onOff(c.Cheeky))
	own := ownPicture(a.dir)
	items = append(items, "Use my own start picture...   (PNG or JPG)")
	if own != "" {
		items = append(items, "Bring back the maiko")
	}
	a.menu("theme", "Theme:", items, def, func(i int) {
		if n := len(themes) + 2; i == n {
			go a.choosePicture()
			return
		} else if i == n+1 {
			os.Remove(own)
			a.mpv.call("script-message-to", "yume", "scene", "scene")
			return
		}
		a.mu.Lock()
		if i < len(themes) {
			a.cfg.Theme = themes[i][0]
		} else if i == len(themes) {
			a.cfg.Guests = !a.cfg.Guests
		} else {
			a.cfg.Cheeky = !a.cfg.Cheeky
		}
		theme, cheeky, guests := a.cfg.Theme, yesNo(a.cfg.Cheeky), yesNo(a.cfg.Guests)
		a.save()
		a.mu.Unlock()
		a.mpv.call("script-message-to", "yume", "config", theme, cheeky, guests)
	})
}

func (a *App) mainMenu() {
	binding := func(s string) func() { return func() { a.mpv.call("script-binding", s) } }
	entries := []struct {
		label string
		do    func()
	}{
		{"Open video or playlist file...   (O)", func() { a.command("open", nil) }},
		{"Open YouTube link, web link or IPTV playlist...   (U)", func() { a.command("link", nil) }},
		{"Channels   (C)", a.groupMenu},
		{"AI subtitle settings   (Shift+A)", a.subsMenu},
		{"Save AI subtitles as .srt   (Ctrl+S)", a.export},
		{"Recent videos", binding("select/select-watch-history")},
		{"Audio track", binding("select/select-aid")},
		{"Subtitle track", binding("select/select-sid")},
		{"Add subtitle file...", func() {
			go func() {
				if f := pickFile(); f != "" {
					a.mpv.call("sub-add", f, "select")
				}
			}()
		}},
		{"Chapters", binding("select/select-chapter")},
		{"Playlist", binding("select/select-playlist")},
		{"Playback speed", a.speedMenu},
		{"Audio output device", binding("select/select-audio-device")},
		{"Take a screenshot   (S)", func() { a.mpv.call("screenshot") }},
		{"Fullscreen   (F)", func() { a.mpv.call("cycle", "fullscreen") }},
		{"Picture: shape and surroundings", a.pictureMenu},
		{"Performance: light, balanced or maximum", a.powerMenu},
		{"Theme", a.themeMenu},
		{"Close video", func() { a.mpv.call("script-message", "yume", "close") }},
		{"All keyboard shortcuts", binding("select/select-binding")},
	}
	items := make([]string, len(entries))
	for i, e := range entries {
		items[i] = e.label
	}
	a.menu("main", "Menu:", items, 1, func(i int) { entries[i].do() })
}

func (a *App) qualities() []Model {
	list := []Model{{"auto", "Automatic - the best your computer keeps up with"}}
	for _, m := range models {
		if m.File != japaneseModel || a.japaneseExe() != "" {
			list = append(list, m)
		}
	}
	return list
}

func (a *App) speedMenu() {
	s := []string{"0.5", "0.75", "1", "1.25", "1.5", "1.75", "2"}
	a.menu("speed", "Playback speed:", s, 3, func(i int) { f, _ := strconv.ParseFloat(s[i], 64); a.mpv.set("speed", f) })
}

func (a *App) subsMenu() {
	a.mu.Lock()
	c := a.cfg
	a.mu.Unlock()
	lang, model, out := c.Lang, c.Model, "same language as the speech"
	for _, l := range languages {
		if l[0] == c.Lang {
			lang = l[1]
		}
	}
	for _, m := range a.qualities() {
		if m.File == c.Model {
			model = m.Label
		}
	}
	if c.Translate {
		out = "English translation"
	}
	a.menu("subs", "AI subtitles:", []string{
		"AI subtitles: " + onOff(c.Subs), "Spoken language: " + lang, "Show: " + out, "Quality: " + model,
		"Pause the video when subtitles are not ready: " + onOff(c.Sync), "Place: at the " + place(c.Top) + "   (T)", "Show the Japanese too: " + onOff(c.Both) + "   (J)", "Save as .srt",
	}, 1, func(i int) {
		switch i {
		case 0:
			a.command("toggle", nil)
		case 1:
			var names []string
			def := 1
			for i, l := range languages {
				names = append(names, l[1])
				if l[0] == c.Lang {
					def = i + 1
				}
			}
			a.menu("lang", "Language spoken in the video:", names, def, func(i int) {
				a.change(func(c *Config) { c.Lang = languages[i][0] })
				a.subsMenu()
			})
		case 2:
			a.change(func(c *Config) { c.Translate = !c.Translate })
			a.subsMenu()
		case 3:
			var names []string
			def := 1
			for i, m := range a.qualities() {
				names = append(names, m.Label)
				if m.File == c.Model {
					def = i + 1
				}
			}
			a.menu("model", "Subtitle quality:", names, def, func(i int) {
				a.change(func(c *Config) { c.Model = a.qualities()[i].File })
			})
		case 4:
			a.mu.Lock()
			a.cfg.Sync = !a.cfg.Sync
			a.save()
			a.mu.Unlock()
			a.subsMenu()
		case 5:
			a.command("place", nil)
			a.subsMenu()
		case 6:
			a.command("japanese", nil)
			a.subsMenu()
		case 7:
			a.export()
		}
	})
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

func (a *App) groupMenu() {
	a.mu.Lock()
	list := a.channels
	a.mu.Unlock()
	if len(list) == 0 {
		a.mpv.osd("No channels yet. Paste your IPTV playlist link.")
		a.command("link", nil)
		return
	}
	count := map[string]int{}
	for _, c := range list {
		count[c.Group]++
	}
	if len(count) == 1 {
		a.channelMenu("")
		return
	}
	var groups []string
	for g := range count {
		groups = append(groups, g)
	}
	sort.Strings(groups)
	items := []string{fmt.Sprintf("All channels (%d)", len(list))}
	for _, g := range groups {
		items = append(items, fmt.Sprintf("%s (%d)", g, count[g]))
	}
	a.menu("groups", "Channel group (type to search):", items, 1, func(i int) {
		if i == 0 {
			a.channelMenu("")
		} else {
			a.channelMenu(groups[i-1])
		}
	})
}

func (a *App) channelMenu(group string) {
	a.mu.Lock()
	list, now := a.channels, a.channel
	a.mu.Unlock()
	var names []string
	var index []int
	def := 1
	for i, c := range list {
		if group == "" || c.Group == group {
			if i == now {
				def = len(names) + 1
			}
			names, index = append(names, c.Name), append(index, i)
		}
	}
	a.menu("channels", "Channel (type to search):", names, def, func(i int) {
		a.mu.Lock()
		a.zap = index
		a.mu.Unlock()
		a.playChannel(list, index[i])
	})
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
