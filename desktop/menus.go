package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"
)

// What the menus say and do. How they look is up to the window.

type entry struct {
	Item
	do func()
}

func (a *App) entries(m sheet, list []entry) {
	for _, e := range list {
		m.items = append(m.items, e.Item)
	}
	a.menu(m, func(i int) {
		if i < len(list) && list[i].do != nil {
			list[i].do()
		}
	})
}

func (a *App) config() Config { a.mu.Lock(); defer a.mu.Unlock(); return a.cfg }

// keep changes a setting that does not touch the subtitles made so far.
func (a *App) keep(f func(*Config)) Config {
	a.mu.Lock()
	defer a.mu.Unlock()
	f(&a.cfg)
	a.save()
	return a.cfg
}

func named(list [][2]string, key string) string {
	for _, l := range list {
		if l[0] == key {
			return l[1]
		}
	}
	return ""
}

func (a *App) mainMenu() {
	c := a.config()
	a.mu.Lock()
	playing, channels := a.playing, len(a.channels)
	a.mu.Unlock()
	row := func(t, j, v string, do func()) entry { return entry{Item{Text: t, Kana: j, Value: v}, do} }
	open := row("Open a video", "開く", "O", func() { a.command("open", nil) })
	link := row("Open a link", "リンク", "U", func() { a.command("link", nil) })
	subs := row("Subtitles", "字幕", onOff(c.Subs), a.subsMenu)
	engines := row("Subtitle engines", "整理", sizeText(a.engineBytes()), a.cleanMenu)
	power := row("Performance", "性能", named(powers, c.Power), a.powerMenu)
	look := row("Look and greetings", "景色", "", a.lookMenu)
	recent := row("Recent videos", "履歴", "", a.recentMenu)
	help := row("Keyboard shortcuts", "早見表", "", a.helpMenu)
	if !playing {
		a.entries(sheet{id: "main", title: "Settings", kana: "設定"}, []entry{subs, engines, power, look, recent, help})
		return
	}
	full, list := onOff(a.mpv.flag("fullscreen")), []entry{subs}
	if channels > 0 {
		list = append(list, row("Channels", "番組", "C", a.groupMenu))
	}
	list = append(list, open, link, recent)
	audio, text := a.tracks("audio"), a.tracks("sub")
	if len(audio) > 1 {
		list = append(list, row("Sound track", "音声", chosen(audio), func() { a.trackMenu("audio") }))
	}
	if len(text) > 0 {
		list = append(list, row("Other subtitles", "別の字幕", chosen(text), func() { a.trackMenu("sub") }))
	}
	list = append(list, row("Add a subtitle file", "字幕を足す", "", func() {
		go func() {
			if f := pickFile(); f != "" {
				a.mpv.call("sub-add", f, "select")
			}
		}()
	}))
	if a.mpv.num("chapters") > 1 {
		list = append(list, row("Chapters", "章", "", a.chapterMenu))
	}
	if a.mpv.num("playlist-count") > 1 {
		list = append(list, row("Playlist", "一覧", fmt.Sprintf("%.0f of %.0f", a.mpv.num("playlist-pos-1"), a.mpv.num("playlist-count")), a.playlistMenu))
	}
	list = append(list,
		row("Speed", "速さ", speedText(a.mpv.num("speed")), a.speedMenu),
		row("Picture", "画面", named(frames, c.Frame), a.pictureMenu),
		row("Full screen", "全画面", full, func() { a.mpv.call("cycle", "fullscreen") }),
		row("Sound output", "出力", "", a.deviceMenu),
		row("Save the subtitles", "保存", "Ctrl+S", a.export),
		row("Take a picture", "写真", "S", func() { a.mpv.call("screenshot") }),
		power, look, engines, help,
		row("Close the video", "閉じる", "", func() { a.mpv.call("script-message", "yume", "close") }))
	a.entries(sheet{id: "main", title: "Menu", kana: "お品書き"}, list)
}

// ---------- subtitles

func (a *App) qualities() []Model {
	list := []Model{{File: "auto", Name: "Automatic", Kana: "自動", Note: "the best your computer keeps up with"}}
	for _, m := range models {
		if m.File != japaneseModel || a.japaneseExe() != "" {
			list = append(list, m)
		}
	}
	return list
}

func (a *App) subsMenu() {
	c := a.config()
	show, quality := "Same as spoken", ""
	if c.Translate {
		show = "English"
	}
	for _, m := range a.qualities() {
		if m.File == c.Model {
			quality = m.Name
		}
	}
	again := func(name string) func() { return func() { a.command(name, nil); a.subsMenu() } }
	a.entries(sheet{id: "subs", title: "Subtitles", kana: "字幕"}, []entry{
		{Item{Text: "Write subtitles", Kana: "字幕を書く", Value: onOff(c.Subs)}, again("toggle")},
		{Item{Text: "Spoken language", Kana: "話す言葉", Value: named(languages, c.Lang)}, a.langMenu},
		{Item{Text: "Show", Kana: "表示", Value: show}, func() { a.change(func(c *Config) { c.Translate = !c.Translate }); a.subsMenu() }},
		{Item{Text: "Quality", Kana: "品質", Value: quality}, a.qualityMenu},
		{Item{Text: "Show the Japanese too", Kana: "日本語も見る", Value: onOff(c.Both)}, again("japanese")},
		{Item{Text: "Place on the screen", Kana: "位置", Value: strings.ToUpper(place(c.Top)[:1]) + place(c.Top)[1:]}, again("place")},
		{Item{Text: "Wait for the subtitles", Kana: "待つ", Value: onOff(c.Sync)}, func() { a.keep(func(c *Config) { c.Sync = !c.Sync }); a.subsMenu() }},
		{Item{Text: "Save as a file", Kana: "保存"}, a.export},
	})
}

func (a *App) langMenu() {
	items, def := choices(languages, a.config().Lang)
	a.menu(sheet{id: "lang", title: "Spoken language", kana: "話す言葉", search: true, items: items, def: def}, func(i int) {
		a.change(func(c *Config) { c.Lang = languages[i][0] })
		a.subsMenu()
	})
}

func (a *App) qualityMenu() {
	now, list := a.config().Model, a.qualities()
	m := sheet{id: "model", title: "Quality", kana: "品質", note: "Yume downloads what it needs, one time"}
	for i, q := range list {
		if q.File == now {
			m.def = i + 1
		}
		v := "" // automatic is not a download
		if q.MB > 0 {
			v = q.size()
			if a.have(q.File) {
				v = "Ready"
			}
		}
		t := q.Name
		if q.Note != "" {
			t += ", " + q.Note
		}
		m.items = append(m.items, Item{Text: t, Kana: q.Kana, Value: v})
	}
	a.menu(m, func(i int) { a.change(func(c *Config) { c.Model = list[i].File }); a.subsMenu() })
}

// ---------- engines that take up space

func (a *App) enginePath(model string) string { return filepath.Join(a.models, model) }

func diskSize(p string) (n int64) {
	filepath.WalkDir(p, func(_ string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			if i, err := d.Info(); err == nil {
				n += i.Size()
			}
		}
		return nil
	})
	return
}

func sizeText(b int64) string {
	if b >= 1e9 {
		return fmt.Sprintf("%.1f GB", float64(b)/1e9)
	}
	return fmt.Sprintf("%.0f MB", float64(b)/1e6)
}

func (a *App) engineBytes() (n int64) {
	for _, m := range models {
		n += diskSize(a.enginePath(m.File))
	}
	return
}

// inUse tells which engines Yume needs at the moment. It would only download them again.
func (a *App) inUse(model string) bool {
	return model == a.modelFor(false) || model == a.modelFor(true)
}

func (a *App) cleanMenu() {
	no, m := false, sheet{id: "clean", title: "Subtitle engines", kana: "整理", note: "Tick the ones you no longer need"}
	others := 0
	for _, q := range models {
		b := diskSize(a.enginePath(q.File))
		if b == 0 {
			continue
		}
		i := Item{Text: q.Name, Value: sizeText(b), Bytes: float64(b), Key: q.File}
		if a.inUse(q.File) {
			i.Kana = "in use now"
		} else {
			tick := no
			i.Tick = &tick
			others++
		}
		m.items = append(m.items, i)
	}
	if others == 0 {
		a.mpv.osd("There is nothing to clean up. Yume only keeps the engine it uses.")
		return
	}
	a.menu(m, func(int) {})
}

func (a *App) deleteEngines(files []string) {
	var freed int64
	n := 0
	for _, f := range files {
		for _, m := range models { // only names from Yume's own list
			if m.File != f || a.inUse(f) {
				continue
			}
			b := diskSize(a.enginePath(f))
			if err := os.RemoveAll(a.enginePath(f)); err != nil {
				a.mpv.osd(m.Name + " could not be deleted: " + err.Error())
				return
			}
			freed += b
			n++
		}
	}
	word := "engines"
	if n == 1 {
		word = "engine"
	}
	a.mpv.osd(fmt.Sprintf("Deleted %d %s. %s are free again.", n, word, sizeText(freed)))
}

// ---------- look

var frames = [][2]string{{"auto", "Automatic"}, {"glow", "Soft glow"}, {"room", "Kotatsu room"}, {"black", "Plain black"}}

func (a *App) pictureMenu() {
	c, zoom := a.config(), a.mpv.num("panscan") > 0
	aspect := a.mpv.str("video-aspect-override")
	shape := func(name, v string) entry {
		now := ""
		if v == aspect || v == "no" && (strings.HasPrefix(aspect, "-") || aspect == "no" || aspect == "0.000000") {
			now = "●"
		}
		return entry{Item{Text: name, Value: now}, func() { a.mpv.set("video-aspect-override", v) }}
	}
	a.entries(sheet{id: "picture", title: "Picture", kana: "画面"}, []entry{
		{Item{Text: "Around the picture", Kana: "まわり", Value: named(frames, c.Frame)}, a.frameMenu},
		{Item{Text: "Fill the screen", Kana: "拡大", Value: onOff(zoom)}, func() { a.mpv.call("cycle-values", "panscan", "1", "0") }},
		{Item{Text: "Take off black bars", Kana: "黒い帯を取る", Value: onOff(c.Trim)}, func() {
			c := a.keep(func(c *Config) { c.Trim = !c.Trim })
			a.mpv.call("script-message-to", "bars", "trim", yesNo(c.Trim))
			a.pictureMenu()
		}},
		shape("Shape as intended", "no"), shape("Shape 4:3", "4:3"), shape("Shape 16:9", "16:9"), shape("Shape 2.35:1", "2.35:1"),
	})
}

func (a *App) frameMenu() {
	items, def := choices(frames, a.config().Frame)
	items[0].Text = "Automatic, the room for 4:3"
	a.menu(sheet{id: "frame", title: "Around the picture", kana: "まわり", items: items, def: def}, func(i int) {
		a.keep(func(c *Config) { c.Frame = frames[i][0] })
		a.mpv.call("script-message-to", "yume", "frame", frames[i][0])
	})
}

var stages = [][2]string{{"auto", "For samurai and rakugo"}, {"rakugo", "Always"}, {"yume", "Never"}}

func (a *App) lookMenu() {
	c := a.config()
	send := func(c Config) {
		a.mpv.call("script-message-to", "yume", "config", c.Theme, yesNo(c.Cheeky), yesNo(c.Guests))
		a.lookMenu()
	}
	list := []entry{
		{Item{Text: "Story stage", Kana: "寄席", Value: named(stages, c.Theme)}, func() {
			items, def := choices(stages, c.Theme)
			a.menu(sheet{id: "stage", title: "Story stage", kana: "寄席", items: items, def: def}, func(i int) { send(a.keep(func(c *Config) { c.Theme = stages[i][0] })) })
		}},
		{Item{Text: "Little greetings", Kana: "挨拶", Value: onOff(c.Guests)}, func() { send(a.keep(func(c *Config) { c.Guests = !c.Guests })) }},
		{Item{Text: "The lady who winks", Kana: "ウインク", Value: onOff(c.Cheeky)}, func() { send(a.keep(func(c *Config) { c.Cheeky = !c.Cheeky })) }},
		{Item{Text: "Wooden clack at the start", Kana: "拍子木", Value: onOff(!c.Quiet)}, func() { a.keep(func(c *Config) { c.Quiet = !c.Quiet }); a.lookMenu() }},
		{Item{Text: "My own start picture", Kana: "写真を選ぶ"}, func() { go a.choosePicture() }},
	}
	if own := ownPicture(a.dir); own != "" {
		list = append(list, entry{Item{Text: "Bring back the garden", Kana: "庭に戻す"}, func() { os.Remove(own); a.mpv.call("script-message-to", "yume", "scene") }})
	}
	a.entries(sheet{id: "look", title: "Look and greetings", kana: "景色"}, list)
}

// choosePicture puts a picture of the viewer's own behind the start screen.
func (a *App) choosePicture() {
	f := pickFile()
	if f == "" {
		return
	}
	ext := strings.ToLower(filepath.Ext(f))
	if ext == ".jpeg" {
		ext = ".jpg"
	}
	if ext != ".png" && ext != ".jpg" {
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
		a.mpv.osd("That picture could not be used: " + err.Error())
		return
	}
	a.mpv.call("script-message-to", "yume", "scene")
	a.mpv.osd("Your picture is on the start screen now.")
}

func (a *App) powerMenu() {
	a.mu.Lock()
	now, level := a.cfg.Power, a.power()
	a.mu.Unlock()
	items, def := choices(powers, now)
	items[0].Value = "Now: " + level
	a.menu(sheet{id: "power", title: "Performance", kana: "性能", items: items, def: def}, func(i int) {
		a.keep(func(c *Config) {
			c.Power = powers[i][0]
			if c.Power == "max" {
				c.Tuned = false // allow a look at the best model
			}
		})
		select {
		case a.powerChanged <- struct{}{}:
		default:
		}
		a.mpv.osd("Performance: " + powers[i][1])
	})
}

// ---------- this video

func (a *App) tracks(kind string) (out []mpvTrack) {
	var all []mpvTrack
	a.mpv.get("track-list", &all)
	for _, t := range all {
		if t.Type == kind && !(kind == "sub" && a.ours(t)) {
			out = append(out, t)
		}
	}
	return
}

func trackName(t mpvTrack) string {
	n := strings.TrimSpace(t.Title)
	l := named(languages, t.Lang)
	if l == "" {
		l = map[string]string{"jpn": "Japanese", "eng": "English", "hin": "Hindi", "kor": "Korean", "chi": "Chinese", "zho": "Chinese"}[t.Lang]
	}
	if l == "" {
		l = t.Lang
	}
	switch {
	case n == "" && l == "":
		return fmt.Sprintf("Number %d", t.ID)
	case n == "":
		return l
	case l == "" || strings.Contains(strings.ToLower(n), strings.ToLower(l)):
		return n
	}
	return l + ", " + n
}

func chosen(list []mpvTrack) string {
	for _, t := range list {
		if t.Selected {
			return trackName(t)
		}
	}
	return "Off"
}

func (a *App) trackMenu(kind string) {
	list := a.tracks(kind)
	prop, m := "aid", sheet{id: "track", title: "Sound track", kana: "音声"}
	if kind == "sub" {
		prop, m.title, m.kana = "sid", "Other subtitles", "別の字幕"
	}
	for i, t := range list {
		v := ""
		if t.Selected {
			v, m.def = "●", i+1
		}
		m.items = append(m.items, Item{Text: trackName(t), Value: v})
	}
	m.items = append(m.items, Item{Text: "Off"})
	a.menu(m, func(i int) {
		if i >= len(list) {
			a.mpv.set(prop, "no")
			return
		}
		a.mpv.set(prop, list[i].ID)
	})
}

func speedText(f float64) string { return strconv.FormatFloat(f, 'f', -1, 64) + " x" }

func (a *App) speedMenu() {
	s, now := []float64{0.5, 0.75, 1, 1.25, 1.5, 1.75, 2}, a.mpv.num("speed")
	m := sheet{id: "speed", title: "Speed", kana: "速さ", def: 3}
	for i, f := range s {
		if f == now {
			m.def = i + 1
		}
		m.items = append(m.items, Item{Text: speedText(f)})
	}
	a.menu(m, func(i int) { a.mpv.set("speed", s[i]) })
}

func clock(s float64) string {
	t := int(s)
	if t >= 3600 {
		return fmt.Sprintf("%d:%02d:%02d", t/3600, t/60%60, t%60)
	}
	return fmt.Sprintf("%d:%02d", t/60, t%60)
}

func (a *App) chapterMenu() {
	var list []struct {
		Title string  `json:"title"`
		Time  float64 `json:"time"`
	}
	a.mpv.get("chapter-list", &list)
	m := sheet{id: "chapters", title: "Chapters", kana: "章", def: int(a.mpv.num("chapter")) + 1}
	for i, c := range list {
		if c.Title == "" {
			c.Title = fmt.Sprintf("Chapter %d", i+1)
		}
		m.items = append(m.items, Item{Text: c.Title, Value: clock(c.Time)})
	}
	a.menu(m, func(i int) { a.mpv.set("chapter", i) })
}

func (a *App) playlistMenu() {
	var list []struct {
		File  string `json:"filename"`
		Title string `json:"title"`
	}
	a.mpv.get("playlist", &list)
	m := sheet{id: "playlist", title: "Playlist", kana: "一覧", search: true, def: int(a.mpv.num("playlist-pos-1"))}
	for _, p := range list {
		if p.Title == "" {
			p.Title = filepath.Base(p.File)
		}
		m.items = append(m.items, Item{Text: p.Title})
	}
	a.menu(m, func(i int) { a.mpv.set("playlist-pos", i) })
}

func (a *App) deviceMenu() {
	var list []struct {
		Name string `json:"name"`
		Text string `json:"description"`
	}
	a.mpv.get("audio-device-list", &list)
	now := a.mpv.str("audio-device")
	m := sheet{id: "device", title: "Sound output", kana: "出力"}
	for i, d := range list {
		v := ""
		if d.Name == now {
			v, m.def = "●", i+1
		}
		if d.Name == "auto" {
			d.Text = "Automatic"
		}
		m.items = append(m.items, Item{Text: d.Text, Value: v})
	}
	a.menu(m, func(i int) { a.mpv.set("audio-device", list[i].Name) })
}

// ---------- recent videos

type seen struct {
	Time  float64 `json:"time"`
	Path  string  `json:"path"`
	Title string  `json:"title"`
}

func readRecent(file string) (out []seen) {
	f, err := os.Open(file)
	if err != nil {
		return
	}
	defer f.Close()
	var all []seen
	for r := bufio.NewScanner(f); r.Scan(); {
		var s seen
		if json.Unmarshal(r.Bytes(), &s) == nil && s.Path != "" {
			all = append(all, s)
		}
	}
	known := map[string]bool{}
	for i := len(all) - 1; i >= 0 && len(out) < 60; i-- { // the latest first, every video once
		if !known[all[i].Path] {
			known[all[i].Path] = true
			out = append(out, all[i])
		}
	}
	return
}

func (a *App) recentMenu() {
	var file string
	a.mpv.get("watch-history-path", &file)
	var full string
	if d, err := a.mpv.callTimeout(5*time.Second, "expand-path", file); err == nil {
		json.Unmarshal(d, &full)
	}
	list := readRecent(full)
	m := sheet{id: "recent", title: "Recent videos", kana: "履歴", search: true}
	for _, s := range list {
		t := s.Title
		if t == "" {
			t = filepath.Base(s.Path)
		}
		m.items = append(m.items, Item{Text: t, Value: ago(time.Since(time.Unix(int64(s.Time), 0)))})
	}
	a.menu(m, func(i int) { go a.open(list[i].Path) })
}

func ago(d time.Duration) string {
	switch {
	case d < time.Hour:
		return "just now"
	case d < 24*time.Hour:
		return "today"
	case d < 48*time.Hour:
		return "yesterday"
	}
	return fmt.Sprintf("%d days ago", int(d.Hours()/24))
}

// ---------- channels

func (a *App) groupMenu() {
	a.mu.Lock()
	list := a.channels
	a.mu.Unlock()
	if len(list) == 0 {
		a.mpv.osd("No channels yet. Paste the link of your IPTV playlist.")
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
	m := sheet{id: "groups", title: "Channels", kana: "番組", search: true, items: []Item{{Text: "All channels", Value: strconv.Itoa(len(list))}}}
	for _, g := range groups {
		n := g
		if n == "" {
			n = "Other"
		}
		m.items = append(m.items, Item{Text: n, Value: strconv.Itoa(count[g])})
	}
	a.menu(m, func(i int) {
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
	title := group
	if title == "" {
		title = "All channels"
	}
	m := sheet{id: "channels", title: title, kana: "番組", search: true}
	var index []int
	for i, c := range list {
		if group == "" || c.Group == group {
			v := ""
			if i == now {
				v, m.def = "●", len(index)+1
			}
			m.items, index = append(m.items, Item{Text: c.Name, Value: v}), append(index, i)
		}
	}
	a.menu(m, func(i int) {
		a.mu.Lock()
		a.zap = index
		a.mu.Unlock()
		a.playChannel(list, index[i])
	})
}

func (a *App) helpMenu() {
	m := sheet{id: "help", title: "Keyboard shortcuts", kana: "早見表", search: true}
	for _, k := range [][2]string{{"Play or pause", "Space"}, {"Back and forward", "← →"}, {"Louder and quieter", "9 0"}, {"Full screen", "F"}, {"Menu", "M"}, {"Open a video", "O"}, {"Open a link", "U"}, {"Channels", "C"},
		{"Next or previous channel", "Page up, Page down"}, {"Subtitles on or off", "A"}, {"Subtitle settings", "Shift+A"}, {"Show the Japanese too", "J"}, {"Subtitles to the top or bottom", "T"}, {"Save the subtitles", "Ctrl+S"},
		{"Kotatsu room on or off", "K"}, {"Fill the screen", "Z"}, {"Slower and faster", "[ ]"}, {"Sound off", "Shift+M"}, {"Take a picture", "S"}, {"Close Yume", "Q"}} {
		m.items = append(m.items, Item{Text: k[0], Value: k[1]})
	}
	a.menu(m, func(int) {})
}
