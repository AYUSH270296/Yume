package main

import (
	"os"
	"regexp"
	"strings"
	"sync"
)

// The engines spell names as they sound: "Red Beckies" for the Red Vickies. Lines of words.txt that are written
// in English letters on both sides put that right in the finished subtitles, whichever engine made them.
type spelling struct {
	wrong *regexp.Regexp
	right string
}

var (
	spellings = readSpellings(string(wordList))
	spellLock sync.RWMutex
)

func readSpellings(list string) (found []spelling) {
	for _, l := range strings.Split(list, "\n") {
		wrong, right, ok := strings.Cut(strings.TrimSpace(l), " = ")
		if !ok || strings.HasPrefix(l, "#") || strings.ContainsFunc(l, func(r rune) bool { return r > 126 }) || !hasLetters(right) {
			continue
		}
		if r, err := regexp.Compile(wrong); err == nil {
			found = append(found, spelling{r, right})
		}
	}
	return
}

func hasLetters(s string) bool { return regexp.MustCompile("[A-Za-z]{3}").MatchString(s) }

// learnSpellings adds the viewer's own list.
func learnSpellings(file string) {
	if b, err := os.ReadFile(file); err == nil {
		spellLock.Lock()
		spellings = append(readSpellings(string(wordList)), readSpellings(string(b))...)
		spellLock.Unlock()
	}
}

func spell(s string) string {
	spellLock.RLock()
	defer spellLock.RUnlock()
	for _, w := range spellings {
		s = w.wrong.ReplaceAllString(s, w.right)
	}
	return s
}
