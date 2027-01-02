package main

import (
	"regexp"
	"strings"
	"testing"
)

func TestSpelling(t *testing.T) {
	for _, s := range []string{"Red Vickies", "BedBicky", "Red Vickie", "Red Beckies", "Red Biggs", "Red beekids", "Red Bickies", "Red Vicky's", "Detopix", "Red Bix"} {
		if got := cleanText("Go, " + s + "!"); got != "Go, Red Vickies!" {
			t.Errorf("%s became %s", s, got)
		}
	}
	for _, s := range []string{"A red bike and a red bag.", "He led big teams.", "The red beak of a bird.", "Go to bed, Becky.", "Let Vicky play.", "I read big books.", "A Red Bull, please.", "Dead pigs.", "Red pixels."} {
		if got := cleanText(s); got != s {
			t.Errorf("%s became %s", s, got)
		}
	}
}

// Every line of the list has to be readable, and the Japanese names have to survive their own rules.
func TestWordList(t *testing.T) {
	heard := func(s string) string {
		for _, l := range strings.Split(string(wordList), "\n") {
			if a, b, ok := strings.Cut(strings.TrimSpace(l), " = "); ok && !strings.HasPrefix(l, "#") && !strings.Contains(a, "(?!") {
				s = regexp.MustCompile(a).ReplaceAllString(s, regexp.MustCompile(`\$(\d)`).ReplaceAllString(b, "$${$1}"))
			}
		}
		return s
	}
	for _, s := range []string{"レッドビッキーズ", "レッドビッグス", "ベッドビッキー", "レッドベッキーズ", "レッドビーキッズ", "レッドビッキーズット", "デトピックス"} {
		if got := heard("がんばれ、" + s + "!"); got != "がんばれ、レッドビッキーズ!" {
			t.Errorf("%s became %s", s, got)
		}
	}
}
