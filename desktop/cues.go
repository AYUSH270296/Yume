package main

import (
	"fmt"
	"os"
	"regexp"
	"sort"
	"strings"
)

type Cue struct {
	Start, End float64
	Text       string
}
type span struct{ a, b float64 }

// Track holds the subtitles made so far and which parts of the video they cover.
type Track struct {
	cues []Cue
	done []span
	late Cue // a line said a moment ago, shown now because it was not ready in time

	heard map[string]string // the Japanese behind each English line
	both  bool              // show it too
}

const gap = 0.3 // ignore uncovered slivers shorter than this

func (t *Track) add(s span, cues []Cue) {
	kept := t.cues[:0:0]
	for _, c := range t.cues {
		if c.Start < s.a-0.01 || c.Start >= s.b {
			kept = append(kept, c)
		}
	}
	t.cues = append(kept, cues...)
	sort.SliceStable(t.cues, func(i, j int) bool { return t.cues[i].Start < t.cues[j].Start })
	all := append(t.done, s)
	sort.Slice(all, func(i, j int) bool { return all[i].a < all[j].a })
	out := all[:1:1]
	for _, x := range all[1:] {
		if l := &out[len(out)-1]; x.a <= l.b+gap {
			l.b = max(l.b, x.b)
		} else {
			out = append(out, x)
		}
	}
	t.done = out
}

// cut forgets everything after t, so that a better model can do it again.
func (t *Track) cut(at float64) {
	var cues []Cue
	for _, c := range t.cues {
		if c.Start < at {
			cues = append(cues, c)
		}
	}
	var done []span
	for _, s := range t.done {
		if s.a < at {
			done = append(done, span{s.a, min(s.b, at)})
		}
	}
	t.cues, t.done = cues, done
}

// next is the first moment at or after pos that has no subtitles yet.
func (t *Track) next(pos float64) float64 {
	for _, s := range t.done {
		if pos >= s.a-gap && pos < s.b {
			return s.b
		}
	}
	return pos
}

// limit is where the next finished part begins after pos.
func (t *Track) limit(pos, end float64) float64 {
	for _, s := range t.done {
		if s.a > pos && s.a < end {
			return s.a
		}
	}
	return end
}

func stamp(t float64) string {
	ms := int64(max(0, t)*1000 + 0.5)
	return fmt.Sprintf("%02d:%02d:%02d,%03d", ms/3600000, ms/60000%60, ms/1000%60, ms%1000)
}

const maxCue = 84 // two comfortable lines

// settle corrects lines that got the time of a whole pause. It finds the moment within that time when somebody
// talks, and lets the line go when it must be over. Times are seconds from the beginning of the sound.
func settle(c Cue, pcm []byte, music bool) Cue {
	size := 0.0
	for _, r := range c.Text {
		if size++; r > 0x2E80 {
			size++
		}
	}
	most := min(max(size/9+2, 3), 10)
	if music {
		most = min(max(size/5+2, 4), 12)
	}
	if c.End-c.Start <= most+1 {
		return c
	}
	const win = rate / 4
	n, first := int(most*4), max(0, int(c.Start*4))
	last := min(len(pcm)/2/win, int(c.End*4))
	at := c.Start
	if last-first > n {
		sums := []float64{0}
		for i := first; i < last; i++ {
			sums = append(sums, sums[len(sums)-1]+loudness(pcm[i*win*2:(i+1)*win*2]))
		}
		best := 0.0
		for i := 0; i+n < len(sums); i++ {
			best = max(best, sums[i+n]-sums[i])
		}
		for i := 0; i+n < len(sums); i++ {
			if sums[i+n]-sums[i] >= best*0.85 { // the earliest place that is about as good as the best
				at = max(at, float64(first+i)/4)
				break
			}
		}
	}
	return Cue{at, at + most, c.Text}
}

// holes are stretches of at least six seconds without a line, up to the end.
func holes(cues []Cue, length float64) []span {
	var out []span
	at := 0.0
	for _, c := range append(cues[:len(cues):len(cues)], Cue{Start: length, End: length}) {
		if c.Start-at >= 6 {
			out = append(out, span{at, c.Start})
		}
		at = max(at, c.End)
	}
	return out
}

// split breaks a long subtitle where a reader would pause, sharing its time by length.
func split(c Cue) []Cue {
	r := []rune(c.Text)
	if len(r) <= maxCue {
		return []Cue{c}
	}
	best, score := len(r)/2, -1.0
	for i := len(r) / 4; i < len(r)*3/4; i++ {
		s := -1.0
		switch {
		case strings.ContainsRune(".!?。！？", r[i]):
			s = 3
		case strings.ContainsRune(",;:、-", r[i]):
			s = 2
		case r[i] == ' ':
			s = 1
		}
		if s > 0 {
			d := float64(i-len(r)/2) / float64(len(r))
			if s -= max(d, -d) * 4; s > score {
				best, score = i+1, s
			}
		}
	}
	mid := c.Start + (c.End-c.Start)*float64(best)/float64(len(r))
	a := Cue{c.Start, mid, strings.TrimSpace(string(r[:best]))}
	b := Cue{mid, c.End, strings.TrimSpace(string(r[best:]))}
	return append(split(a), split(b)...)
}

// join puts two lines on the screen together when people talk faster than one can read.
func join(all []Cue) []Cue {
	var out []Cue
	two := false // the last one already holds two lines
	for _, c := range all {
		if n := len(out); n > 0 && !two {
			l := &out[n-1]
			size := len([]rune(l.Text))
			need := min(1+float64(size)/20, 4.5)
			if c.Start-l.Start < need*0.6 && size <= maxCue && len([]rune(c.Text)) <= maxCue && l.Text != c.Text && l.Text != "♪" && c.Text != "♪" {
				l.Text, l.End, two = l.Text+"\n"+c.Text, max(l.End, c.End), true
				continue
			}
		}
		out, two = append(out, c), false
	}
	return out
}

func (t *Track) srt() string {
	var all []Cue
	under := map[string]string{}
	same := 0
	for i, c := range t.cues {
		if i > 0 && c.Text == t.cues[i-1].Text && c.Start-t.cues[i-1].End < 2 {
			if same++; same >= 2 { // the engine is stuck in a loop
				continue
			}
		} else {
			same = 0
		}
		parts := split(c)
		if ja := t.heard[c.Text]; ja != "" && t.both {
			under[parts[len(parts)-1].Text] = ja
		}
		all = append(all, parts...)
	}
	if t.late.Text != "" {
		if t.both {
			under[t.late.Text] = t.heard[t.late.Text]
		}
		all = append(all, t.late)
		sort.SliceStable(all, func(i, j int) bool { return all[i].Start < all[j].Start })
	}
	all = join(all)
	var b strings.Builder
	for i, c := range all {
		// Stay long enough to read, but never into the next one.
		read := min(1+float64(len([]rune(c.Text)))/22, 5)
		end := max(c.End+0.3, c.Start+read)
		if i+1 < len(all) && end > all[i+1].Start-0.04 {
			end = max(all[i+1].Start-0.04, c.Start+0.2)
		}
		text := c.Text
		if t.both {
			ja := ""
			for _, l := range strings.Split(c.Text, "\n") {
				ja += under[l]
			}
			if ja != "" {
				text += "\n<font size=\"14\">" + ja + "</font>"
			}
		}
		fmt.Fprintf(&b, "%d\n%s --> %s\n%s\n\n", i+1, stamp(c.Start), stamp(end), text)
	}
	return b.String()
}

func (t *Track) write(path string) error { return os.WriteFile(path, []byte(t.srt()), 0o644) }

// Sound descriptions such as [Music] or (applause) are not speech.
var notSpeech = regexp.MustCompile(`^[\s.…♪♫♬]*$|^\s*([\[(（【][^\])）】]*[\])）】]\s*)+$|^\s*\*[^♪]*\*\s*$`)

// Names of subtitle writers, learned from films the engine was trained with. Nobody says them.
var credits = regexp.MustCompile(`(?i)^\W*(english |japanese )?(sub(s|bed|titles?|titled|titling)?|translat(ed|ions?|or)|transcri(bed|pts?|ption)|captions?|captioned|timed|timing)( (and|&) \w+)?( (created|made|provided))? ?(by\b|:).{1,50}$|amara\.org|\breleska\b|^\W*(字幕|翻訳)(制作|作成|翻訳)?(者)?\s*(by|[:：]).{1,30}$`)

// unloop shortens what the engine writes when it is stuck: "I'm sorry, I'm sorry, I'm sorry, I'm sorry" becomes "I'm sorry".
func unloop(s string) string {
	words := strings.Fields(s)
	bare := make([]string, len(words))
	for i, w := range words {
		bare[i] = strings.ToLower(strings.Trim(w, ",.!?…"))
	}
	for n := 1; n <= 12; n++ {
		for i := 0; i+4*n <= len(words); i++ {
			j := i + n
			for j < len(words) && bare[j] == bare[j-n] {
				j++
			}
			if (j-i)/n >= 4 {
				rest := i + (j-i)/n*n
				last := words[rest-1]
				words = append(words[:i+n:i+n], words[rest:]...)
				bare = append(bare[:i+n:i+n], bare[rest:]...)
				words[i+n-1] = last
			}
		}
	}
	return strings.Trim(strings.Join(words, " "), ", ")
}

var brokenWord = regexp.MustCompile(`(\pL) -(\pL)`)

func cleanText(s string) string {
	s = brokenWord.ReplaceAllString(strings.Join(strings.Fields(s), " "), "$1-$2") // come -from-behind
	switch strings.ToLower(strings.Trim(s, " .!。！")) {                             // invented by the engine over music, never really said
	case "thank you for watching", "thanks for watching", "please subscribe", "please subscribe to my channel", "ご視聴ありがとうございました", "チャンネル登録お願いします", "subtitles by the amara.org community":
		return ""
	}
	if notSpeech.MatchString(s) {
		return ""
	}
	// What is sung often stands between notes. The notes go, the words stay.
	if strings.ContainsAny(s, "♪♫♬") {
		s = strings.Trim(s, "♪♫♬* ")
	}
	if notSpeech.MatchString(s) || len([]rune(s)) < 90 && credits.MatchString(s) {
		return ""
	}
	return spell(unloop(s))
}
