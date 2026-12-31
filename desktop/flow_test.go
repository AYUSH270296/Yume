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

func TestFastTalk(t *testing.T) {
	var tr Track
	tr.add(span{0, 20}, []Cue{{1, 1.6, "What are you doing here?"}, {1.7, 2.4, "Nothing at all, I promise."}, {2.5, 3.2, "Then leave at once!"}, {10, 12, "Silence at last."}})
	s := tr.srt()
	if !strings.Contains(s, "What are you doing here?\nNothing at all, I promise.") || strings.Count(s, "-->") != 3 {
		t.Error("fast lines should be joined in pairs:\n" + s)
	}
	for _, line := range []string{"Then leave at once!", "Silence at last."} {
		if strings.Count(s, line) != 1 {
			t.Error("lost: " + line)
		}
	}
}
