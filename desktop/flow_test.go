package main

import (
	"strings"
	"testing"
)

func TestLateLine(t *testing.T) {
	a := &App{}
	a.track.add(span{0, 10}, []Cue{{1, 2, "Said long ago."}, {6, 7, "Just missed."}, {9, 10, "In time."}})
	a.catchUp(8, []Cue{{1, 2, "Said long ago."}, {6, 7, "Just missed."}, {9, 10, "In time."}})
	if a.track.late.Text != "Said long ago. Just missed." || a.track.late.Start < 8 {
		t.Errorf("wrong late line: %+v", a.track.late)
	}
	if s := a.track.srt(); strings.Count(s, "Just missed.") != 2 {
		t.Error("the late line is not shown:\n" + s)
	}
	a.track.late = Cue{}
	a.catchUp(30, []Cue{{6, 7, "Just missed."}}) // too old to be of use
	if a.track.late.Text != "" {
		t.Error("showed an old line")
	}
}
