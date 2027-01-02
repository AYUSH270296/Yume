package main

import "testing"

func TestPause(t *testing.T) {
	a := &App{cfg: Config{Power: "balanced"}}
	if a.pause(30, 5) != 0 || a.pause(119, 5) != 0 {
		t.Error("no break while the lead is small")
	}
	if p := a.pause(300, 5).Seconds(); p != 10 {
		t.Errorf("a break of %v seconds", p)
	}
	if p := a.pause(130, 60).Seconds(); p > 10.1 {
		t.Errorf("a break of %v seconds eats the lead", p)
	}
	a.cfg.Power = "max"
	if a.pause(300, 5) != 0 {
		t.Error("maximum never rests")
	}
}
