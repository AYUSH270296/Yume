import Foundation

let rate = 16000

private func loudness(_ x: ArraySlice<Float>, _ win: Int) -> [Float] {
    stride(from: x.startIndex, to: x.endIndex - win + 1, by: win).map { i in
        var s: Float = 0
        for k in i ..< i + win { s += x[k] * x[k] }
        return (s / Float(win)).squareRoot()
    }.sorted()
}

/// Makes quiet voices as loud as normal speech. Returns nil when there is nothing to hear.
func level(_ x: [Float]) -> [Float]? {
    let loud = loudness(x[...], rate / 4)
    guard !loud.isEmpty else { return nil }
    let voice = loud[loud.count * 85 / 100]
    guard voice > 0.0008 else { return nil }
    let gain = min(max(0.1 / voice, 0.5), 25)
    return x.map { tanhf($0 * gain) }
}

/// Roughly how loud the talking is.
func voice(_ x: ArraySlice<Float>) -> Float {
    let loud = loudness(x, rate / 4)
    return loud.isEmpty ? 0 : loud[loud.count * 85 / 100]
}

/// True for sound without the little gaps that talking always has.
func isMusic(_ x: [Float]) -> Bool {
    let loud = loudness(x[...], rate / 5)
    guard loud.count >= 40 else { return false }
    let high = loud[loud.count * 85 / 100], low = loud[loud.count * 8 / 100]
    return high > 0.02 && low > high * 0.18
}

/// Keeps stretches of a video's audio in memory, so the video is not opened again for every piece.
actor Sound {
    private struct Part { let from, to: Double; let task: Task<[Int16], Error> }
    private var key = ""
    private var parts: [Part] = []

    func reset() { parts.forEach { $0.task.cancel() }; parts = []; key = "" }

    /// `soon` means the viewer is waiting for this very moment, so only a short stretch is read.
    func listen(_ source: String, aid: Int, from: Double, to: Double, end: Double, soon: Bool) async throws -> [Float] {
        if key != "\(source)#\(aid)" { reset(); key = "\(source)#\(aid)" }
        var part = parts.first { from >= $0.from && to <= $0.to + 0.001 }
        if part == nil { part = read(source, aid, from, soon || parts.isEmpty ? 60 : 300) }
        guard let p = part else { return [] }
        if parts.last?.from == p.from, p.to < end - 1, to > p.to - (p.to - p.from) / 3 { _ = read(source, aid, p.to - 30, 300) }
        do {
            let pcm = try await p.task.value
            let i = min(max(Int((from - p.from) * Double(rate)), 0), pcm.count), j = min(Int((to - p.from) * Double(rate)), pcm.count)
            return pcm[i ..< max(i, j)].map { Float($0) / 32768 }
        } catch {
            parts.removeAll { $0.from == p.from } // read it again next time
            throw error
        }
    }

    private func read(_ source: String, _ aid: Int, _ from: Double, _ length: Double) -> Part {
        let p = Part(from: from, to: from + length, task: Task.detached(priority: .utility) { try decode(source, aid: aid, start: from, length: length) })
        parts.append(p)
        while parts.count > 3 { parts.removeFirst().task.cancel() }
        return p
    }
}
