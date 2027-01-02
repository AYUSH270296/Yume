package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"unicode"
)

// The buttons at the sides of the picture: to the next channel of the group, the next file of the
// folder, or back to what was watched before.

// stop is something that was watched since Yume was opened.
type stop struct{ path, title string }

var videoKinds = " mkv mp4 m4v mov avi ts m2ts mts webm flv wmv mpg mpeg vob ogm rmvb 3gp "

// natural compares names the way people sort them: episode 2 comes before episode 10.
func natural(a, b string) bool {
	x, y := []rune(strings.ToLower(a)), []rune(strings.ToLower(b))
	for len(x) > 0 && len(y) > 0 {
		if unicode.IsDigit(x[0]) && unicode.IsDigit(y[0]) {
			number := func(r []rune) (string, []rune) {
				n := 0
				for n < len(r) && unicode.IsDigit(r[n]) {
					n++
				}
				return strings.TrimLeft(string(r[:n]), "0"), r[n:]
			}
			var m, n string
			m, x = number(x)
			n, y = number(y)
			if len(m) != len(n) {
				return len(m) < len(n)
			}
			if m != n {
				return m < n
			}
			continue
		}
		if x[0] != y[0] {
			return x[0] < y[0]
		}
		x, y = x[1:], y[1:]
	}
	if len(x) != len(y) {
		return len(x) < len(y)
	}
	return a < b
}

// siblings lists the videos in the folder of a file, and where the file is among them.
func siblings(path string) ([]string, int) {
	files, err := os.ReadDir(filepath.Dir(path))
	if err != nil {
		return nil, -1
	}
	var names []string
	for _, f := range files {
		ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(f.Name()), "."))
		if !f.IsDir() && !strings.HasPrefix(f.Name(), ".") && ext != "" && strings.Contains(videoKinds, " "+ext+" ") {
			names = append(names, f.Name())
		}
	}
	sort.Slice(names, func(i, j int) bool { return natural(names[i], names[j]) })
	for i, n := range names {
		if n == filepath.Base(path) {
			return names, i
		}
	}
	return nil, -1
}

// channelNow returns the channels to switch through and the place among them, if a channel is playing.
func (a *App) channelNow() (list []Channel, order []int, at int) {
	path := a.mpv.str("path")
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.channel < 0 || a.channel >= len(a.channels) || path != "" && path != a.channels[a.channel].URL {
		return nil, nil, -1
	}
	for i, c := range a.zap {
		if c == a.channel {
			return a.channels, a.zap, i
		}
	}
	for i := range a.channels {
		order = append(order, i)
	}
	return a.channels, order, a.channel
}

// neighbour finds what a button leads to. The name is empty when there is nothing.
func (a *App) neighbour(d int) (string, func()) {
	if list, order, at := a.channelNow(); at >= 0 && len(order) > 1 {
		i := order[(at+d+len(order))%len(order)]
		return list[i].Name, func() { a.playChannel(list, i) }
	}
	if n := int(a.mpv.num("playlist-count")); n > 1 { // several files were opened together
		i := int(a.mpv.num("playlist-pos")) + d
		if i < 0 || i >= n {
			return "", nil
		}
		name := a.mpv.str(fmt.Sprintf("playlist/%d/title", i))
		if name == "" {
			name = filepath.Base(a.mpv.str(fmt.Sprintf("playlist/%d/filename", i)))
		}
		return name, func() { a.mpv.call("set_property", "playlist-pos", i) }
	}
	if path := a.fullPath(); filepath.IsAbs(path) {
		if names, at := siblings(path); len(names) > 1 {
			if at+d < 0 || at+d >= len(names) {
				return "", nil
			}
			name := names[at+d]
			return strings.TrimSuffix(name, filepath.Ext(name)), func() { a.open(filepath.Join(filepath.Dir(path), name)) }
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	from := a.past
	if d > 0 {
		from = a.future
	}
	if len(from) == 0 {
		return "", nil
	}
	s, list := from[len(from)-1], a.channels
	for i, c := range list {
		if c.URL == s.path {
			return s.title, func() { a.playChannel(list, i) }
		}
	}
	return s.title, func() { a.open(s.path) }
}

func (a *App) step(d int) {
	name, do := a.neighbour(d)
	if do == nil {
		if d > 0 {
			a.mpv.osd("There is nothing after this one.")
		} else {
			a.mpv.osd("There is nothing before this one.")
		}
		return
	}
	a.mpv.osd(name)
	do()
}

// watched keeps what was seen, like a browser does for pages.
func (a *App) watched(path, title string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.past, a.future, a.here = visit(a.past, a.future, a.here, stop{path, title})
}

func visit(past, future []stop, old, now stop) ([]stop, []stop, stop) {
	switch n, m := len(past), len(future); {
	case old.path == now.path || old.path == "":
	case n > 0 && past[n-1].path == now.path:
		past, future = past[:n-1], append(future, old)
	case m > 0 && future[m-1].path == now.path:
		past, future = append(past, old), future[:m-1]
	default:
		past, future = append(past, old), nil
	}
	if len(past) > 50 {
		past = past[len(past)-50:]
	}
	return past, future, now
}

// showSides tells the player what the two buttons lead to.
func (a *App) showSides() {
	prev, _ := a.neighbour(-1)
	next, _ := a.neighbour(1)
	a.mpv.call("script-message-to", "yume", "sides", prev, next)
}
