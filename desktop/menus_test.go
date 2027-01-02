package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"testing"
)

func TestDeleteEngines(t *testing.T) {
	a := testApp(t)
	a.models = t.TempDir()
	for _, f := range []string{fastModel, smallModel, goodModel} {
		os.WriteFile(filepath.Join(a.models, f), make([]byte, 1000), 0o644)
	}
	os.WriteFile(filepath.Join(a.models, "other.txt"), []byte("x"), 0o644)
	a.cfg.Model = smallModel
	a.deleteEngines([]string{fastModel, smallModel, "other.txt", "../" + filepath.Base(a.models)})
	for f, want := range map[string]bool{fastModel: false, smallModel: true, goodModel: true, "other.txt": true} {
		if fileExists(filepath.Join(a.models, f)) != want {
			t.Errorf("%s: want there=%v", f, want)
		}
	}
	if n := a.engineBytes(); n != 2000 {
		t.Errorf("%d bytes left", n)
	}
}

func TestRecent(t *testing.T) {
	f := filepath.Join(t.TempDir(), "h.jsonl")
	os.WriteFile(f, []byte(`{"time":1,"path":"/a.mkv","title":"A"}
{"time":2,"path":"/b.mkv"}
broken
{"time":3,"path":"/a.mkv","title":"A"}
`), 0o644)
	l := readRecent(f)
	if len(l) != 2 || l[0].Path != "/a.mkv" || l[0].Time != 3 || l[1].Path != "/b.mkv" {
		t.Fatal(l)
	}
}

func TestTrackName(t *testing.T) {
	for want, x := range map[string]mpvTrack{"Japanese": {Lang: "jpn"}, "Japanese, Commentary": {Lang: "ja", Title: "Commentary"}, "English (SDH)": {Lang: "eng", Title: "English (SDH)"}, "Number 3": {ID: 3}} {
		if got := trackName(x); got != want {
			t.Errorf("%q, want %q", got, want)
		}
	}
}

// testApp is connected to a player that says yes to everything.
func testApp(t *testing.T) *App {
	here, there := net.Pipe()
	go func() {
		for r := bufio.NewScanner(there); r.Scan(); {
			var m struct {
				ID int `json:"request_id"`
			}
			json.Unmarshal(r.Bytes(), &m)
			fmt.Fprintf(there, `{"error":"success","request_id":%d}`+"\n", m.ID)
		}
	}()
	t.Cleanup(func() { here.Close() })
	return &App{mpv: newMPV(here), dir: t.TempDir(), menuPick: map[string]func(int){}}
}
