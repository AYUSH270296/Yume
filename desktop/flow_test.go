package main

import (
	"image"
	"image/color"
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

// A short sentence that got the time of a long pause has to go when it is over.
func TestSettle(t *testing.T) {
	pcm := make([]byte, 28*rate*2)
	for i := 12 * rate; i < 14*rate; i++ { // somebody talks from 12 to 14 seconds
		pcm[i*2+1] = byte(32 * (i % 2))
	}
	c := settle(Cue{0, 28, "It is cold."}, pcm, false)
	if c.Start < 10 || c.Start > 12 || c.End < 13.9 || c.End > 16 {
		t.Fatal(c)
	}
	if c := settle(Cue{3, 6, "It is cold."}, pcm, false); c.Start != 3 || c.End != 6 {
		t.Fatal(c)
	}
	if h := holes([]Cue{{1, 3, "a"}, {12, 14, "b"}}, 28); len(h) != 2 || h[0] != (span{3, 12}) || h[1] != (span{14, 28}) {
		t.Fatal(h)
	}
}

func TestInventedCredits(t *testing.T) {
	for _, s := range []string{"Translated by Releska", "Subtitles by the Amara.org community", "Translation: Releska", "(Subbed by Somebody)", "English subtitles by Someone", "字幕:誰か", "Releska"} {
		if cleanText(s) != "" {
			t.Error("kept", s)
		}
	}
	for _, s := range []string{"I read it with subtitles.", "The translation is difficult.", "Submit it by tomorrow.", "The timing was bad.", "This letter was translated by my father.", "字幕を見てください"} {
		if cleanText(s) != s {
			t.Error("lost", s)
		}
	}
}

func TestBorders(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 1280, 720))
	for y := 0; y < 720; y++ {
		for x := 0; x < 1280; x++ {
			c := color.RGBA{16, 16, 16, 255}
			if x >= 160 && x < 1120 {
				c = color.RGBA{200, 150, 100, 255}
			}
			img.SetRGBA(x, y, c)
		}
	}
	if l, r, up, down, ok := borders(img); !ok || l != 160 || r != 160 || up != 0 || down != 0 {
		t.Fatal(l, r, up, down, ok)
	}
}

// Whisper puts what is sung between notes. The notes may go, the words must stay.
func TestLyrics(t *testing.T) {
	for in, want := range map[string]string{
		"♪ Beyond the snow ♪": "Beyond the snow", "♪♪ I set out on a journey": "I set out on a journey", "*♪ On a good day ♪*": "On a good day",
		"♪": "", "♪♪♪": "", "♪ ♪": "", "...": "", "[Music]": "", "(applause)": "", "♪ (music) ♪": "", "【拍手】": "", "*music*": "", "♪ [Music playing] ♪": "",
		"(I miss you) so much": "(I miss you) so much", "Music": "Music",
	} {
		if got := cleanText(in); got != want {
			t.Errorf("%q: %q, not %q", in, got, want)
		}
	}
}

func TestUnloop(t *testing.T) {
	for in, want := range map[string]string{
		"I'm sorry, I'm sorry, I'm sorry, I'm sorry, I'm sorry,": "I'm sorry", "No, no, no!": "No, no, no!",
		"Well, the sky is blue. The sky is blue. The sky is blue. The sky is blue. Goodbye.": "Well, the sky is blue. Goodbye.",
		"It is very, very cold.": "It is very, very cold.", "ha ha ha ha ha ha": "ha", "": "",
	} {
		if got := cleanText(in); got != want {
			t.Errorf("%q: %q, not %q", in, got, want)
		}
	}
}

func TestBoth(t *testing.T) {
	tr := Track{heard: map[string]string{"It is cold.": "寒いですね。", "Yes, very.": "ええ、とても。"}}
	tr.add(span{0, 20}, []Cue{{1, 1.5, "It is cold."}, {1.6, 2, "Yes, very."}, {9, 10, "Nobody knows."}})
	if s := tr.srt(); strings.Contains(s, "寒い") {
		t.Errorf("Japanese without being asked:\n%s", s)
	}
	tr.both = true
	if s := tr.srt(); !strings.Contains(s, "It is cold.\nYes, very.\n<font size=\"14\">寒いですね。ええ、とても。</font>") || !strings.Contains(s, "Nobody knows.\n\n") {
		t.Errorf("wrong pair:\n%s", s)
	}
}

func TestBrokenWord(t *testing.T) {
	if s := cleanText("Isn't it a come -from-behind win?! Yes - it is."); s != "Isn't it a come-from-behind win?! Yes - it is." {
		t.Error(s)
	}
}
