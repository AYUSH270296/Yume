import Foundation

struct Cue: Codable, Equatable { var start, end: Double; var text: String }
struct Span: Codable { var a, b: Double }

/// The subtitles made so far, and which parts of the video they cover.
struct Track: Codable {
    var cues: [Cue] = []
    var done: [Span] = []
    static let gap = 0.3 // uncovered slivers shorter than this do not matter

    mutating func add(_ s: Span, _ new: [Cue]) {
        cues.removeAll { $0.start >= s.a - 0.01 && $0.start < s.b }
        cues = (cues + new).sorted { $0.start < $1.start }
        var out: [Span] = []
        for x in (done + [s]).sorted(by: { $0.a < $1.a }) {
            if let l = out.last, x.a <= l.b + Track.gap { out[out.count - 1].b = max(l.b, x.b) } else { out.append(x) }
        }
        done = out
    }

    /// Forgets everything after a moment, so that a better model can do it again.
    mutating func cut(_ at: Double) {
        cues.removeAll { $0.start >= at }
        done = done.filter { $0.a < at }.map { Span(a: $0.a, b: min($0.b, at)) }
    }

    /// The first moment at or after `pos` without subtitles.
    func next(_ pos: Double) -> Double { done.first { pos >= $0.a - Track.gap && pos < $0.b }?.b ?? pos }

    /// Where the next finished part begins after `pos`.
    func limit(_ pos: Double, _ end: Double) -> Double { done.first { $0.a > pos && $0.a < end }?.a ?? end }

    /// How long a line has to stay to be read.
    static func reading(_ text: String) -> Double { min(1 + Double(text.count) / 20, 4.5) }

    /// What to show now. When people talk fast, the line before stays above the new one until it can have been read.
    func text(at t: Double) -> String {
        guard let i = cues.lastIndex(where: { $0.start <= t }) else { return "" }
        let c = cues[i]
        guard t < max(c.end + 0.3, c.start + Track.reading(c.text)) else { return "" }
        if i > 0, case let b = cues[i - 1], t < b.start + Track.reading(b.text), b.text != c.text, b.text != "♪", c.text != "♪" { return b.text + "\n" + c.text }
        return c.text
    }

    var srt: String {
        func stamp(_ t: Double) -> String {
            let ms = Int((max(0, t) * 1000).rounded())
            return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
        }
        return cues.enumerated().map { "\($0 + 1)\n\(stamp($1.start)) --> \(stamp($1.end))\n\($1.text)\n" }.joined(separator: "\n")
    }
}

/// The engine sometimes gives a short sentence the time of the whole pause after it, or before it. This finds the
/// moment within that time when somebody talks, and lets the line go when it must be over.
func settle(_ c: Cue, _ x: [Float], music: Bool) -> Cue {
    let size = c.text.unicodeScalars.reduce(0.0) { $0 + ($1.value > 0x2E80 ? 2 : 1) }
    let most = music ? min(max(size / 5 + 2, 4), 12) : min(max(size / 9 + 2, 3), 10)
    guard c.end - c.start > most + 1 else { return c }
    let win = rate / 4, first = max(0, Int(c.start * 4)), last = min(x.count / win, Int(c.end * 4)), n = Int(most * 4)
    guard last - first > n else { return Cue(start: c.start, end: c.start + most, text: c.text) }
    let loud = (first ..< last).map { i in (x[i * win ..< (i + 1) * win].reduce(Float(0)) { $0 + $1 * $1 } / Float(win)).squareRoot() }
    var sums = [Float](repeating: 0, count: loud.count + 1)
    for (i, v) in loud.enumerated() { sums[i + 1] = sums[i] + v }
    let all = (0 ... loud.count - n).map { sums[$0 + n] - sums[$0] }, best = all.max() ?? 0
    let at = all.firstIndex { $0 >= best * 0.85 } ?? 0 // the earliest place that is about as good as the best
    let start = max(c.start, Double(first + at) / 4)
    return Cue(start: start, end: start + most, text: c.text)
}

/// Stretches of at least six seconds without a line, up to the last line, or all of it when there is none.
func holes(_ cues: [Cue], _ length: Double) -> [Span] {
    guard !cues.isEmpty else { return length >= 12 ? [Span(a: 0, b: length / 2), Span(a: length / 2, b: length)] : [Span(a: 0, b: length)] }
    var at = 0.0, out: [Span] = []
    for c in cues {
        if c.start - at >= 6 { out.append(Span(a: at, b: c.start)) }
        at = max(at, c.end)
    }
    return out
}

/// Breaks a long subtitle where a reader would pause, sharing its time by length.
func split(_ c: Cue) -> [Cue] {
    let r = Array(c.text)
    guard r.count > 84 else { return [c] }
    var best = r.count / 2, score = -1.0
    for i in r.count / 4 ..< r.count * 3 / 4 {
        var s: Double
        if ".!?。！？".contains(r[i]) { s = 3 } else if ",;:、".contains(r[i]) { s = 2 } else if r[i] == " " { s = 1 } else { continue }
        s -= abs(Double(i - r.count / 2)) / Double(r.count) * 4
        if s > score { best = i + 1; score = s }
    }
    let mid = c.start + (c.end - c.start) * Double(best) / Double(r.count)
    let a = String(r[..<best]).trimmingCharacters(in: .whitespaces), b = String(r[best...]).trimmingCharacters(in: .whitespaces)
    return split(Cue(start: c.start, end: mid, text: a)) + split(Cue(start: mid, end: c.end, text: b))
}

/// Shortens what the engine writes when it is stuck: "I'm sorry, I'm sorry, I'm sorry, I'm sorry" becomes "I'm sorry".
func unloop(_ s: String) -> String {
    var words = s.split(separator: " ").map(String.init)
    var bare = words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?…")) }
    for n in 1 ... 12 {
        var i = 0
        while i + 4 * n <= words.count {
            var j = i + n
            while j < words.count, bare[j] == bare[j - n] { j += 1 }
            if (j - i) / n >= 4 {
                let rest = i + (j - i) / n * n, last = words[rest - 1]
                words.removeSubrange(i + n ..< rest); bare.removeSubrange(i + n ..< rest)
                words[i + n - 1] = last
            }
            i += 1
        }
    }
    return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ", "))
}

/// Removes engine marks, sound descriptions, and sentences Whisper invents over music.
func cleanText(_ raw: String) -> String {
    var s = raw.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
    s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let invented: Set = ["thank you for watching", "thanks for watching", "please subscribe", "please subscribe to my channel",
                         "ご視聴ありがとうございました", "チャンネル登録お願いします", "subtitles by the amara.org community"]
    if invented.contains(s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!。！"))) { return "" }
    // Names of subtitle writers, learned from films the engine was trained with. Nobody says them.
    if s.count < 90, s.range(of: #"(?i)^\W*(english |japanese )?(sub(s|bed|titles?|titled|titling)?|translat(ed|ions?|or)|transcri(bed|pts?|ption)|captions?|captioned|timed|timing)( (and|&) \w+)?( (created|made|provided))? ?(by\b|:).{1,50}$|amara\.org|\breleska\b|^\W*(字幕|翻訳)(制作|作成|翻訳)?(者)?\s*(by|[:：]).{1,30}$"#, options: .regularExpression) != nil { return "" }
    // Descriptions such as [Music] or (applause) are not speech. What is sung often stands between notes: the notes go, the words stay.
    func isSound(_ s: String) -> Bool { s.isEmpty || s.range(of: #"^\s*([\[(（【][^\])）】]*[\])）】]\s*)+$|^\s*\*[^♪]*\*\s*$"#, options: .regularExpression) != nil }
    if isSound(s) { return "" }
    if s.contains(where: { "♪♫♬".contains($0) }) { s = s.trimmingCharacters(in: CharacterSet(charactersIn: "♪♫♬* ")) }
    if isSound(s) || s.allSatisfy({ ".… ".contains($0) }) { return "" }
    return unloop(s)
}
