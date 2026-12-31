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

/// Removes engine marks, sound descriptions, and sentences Whisper invents over music.
func cleanText(_ raw: String) -> String {
    var s = raw.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
    s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let invented: Set = ["thank you for watching", "thanks for watching", "please subscribe", "please subscribe to my channel",
                         "ご視聴ありがとうございました", "チャンネル登録お願いします", "subtitles by the amara.org community"]
    if invented.contains(s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!。！"))) { return "" }
    if s.range(of: #"^\s*([\[(（【♪*].*[\])）】♪*]|[♪\s.…]*)\s*$"#, options: .regularExpression) != nil { return "" }
    return s
}
