package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestSiblings(t *testing.T) {
	d := t.TempDir()
	for _, n := range []string{"Show 10.mkv", "Show 2.mkv", "show 1.MP4", "notes.txt", ".hidden.mkv", "Show 02b.mkv"} {
		os.WriteFile(filepath.Join(d, n), nil, 0o600)
	}
	names, at := siblings(filepath.Join(d, "Show 2.mkv"))
	want := []string{"show 1.MP4", "Show 2.mkv", "Show 02b.mkv", "Show 10.mkv"}
	if len(names) != len(want) || at != 1 && names[at] != "Show 2.mkv" {
		t.Fatal(names, at)
	}
	if names[0] != want[0] || names[3] != want[3] {
		t.Fatal(names)
	}
}

// The iPhone app has its own copy of the word list.
func TestWords(t *testing.T) {
	b, err := os.ReadFile("../ios/Yume/words.txt")
	if err != nil || string(b) != string(wordList) {
		t.Fatal("ios/Yume/words.txt is not the same as desktop/assets/words.txt", err)
	}
}

func TestVisit(t *testing.T) {
	var past, future []stop
	var here stop
	go1 := func(p string) { past, future, here = visit(past, future, here, stop{p, p}) }
	for _, p := range []string{"a", "b", "c", "b", "a"} { // back twice
		go1(p)
	}
	if here.path != "a" || len(past) != 0 || len(future) != 2 || future[1].path != "b" {
		t.Fatal(past, future, here)
	}
	go1("b") // forward again
	go1("x") // something new
	if len(future) != 0 || len(past) != 2 || past[1].path != "b" {
		t.Fatal(past, future, here)
	}
}
