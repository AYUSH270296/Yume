import Combine
import CryptoKit
import SwiftUI

enum Power: String, CaseIterable { case auto, cool, full
    var name: String { ["auto": "Automatic", "cool": "Stay cool", "full": "Full speed"][rawValue]! }
}

/// How hard to work. The further ahead the subtitles are, the longer the phone may rest.
struct Pace: Equatable {
    var ahead, resume, rest: Double // seconds of subtitles to make, when to start again, rest per second of work
    var lightOnly = false
    static let steps = [Pace(ahead: 600, resume: 240, rest: 0), Pace(ahead: 300, resume: 120, rest: 1),
                        Pace(ahead: 120, resume: 45, rest: 2, lightOnly: true), Pace(ahead: 40, resume: 15, rest: 2, lightOnly: true)]

    static func now(_ power: Power, heat: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState, saving: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled) -> Pace {
        var step = [.nominal: 0, .fair: 1, .serious: 2, .critical: 3][heat] ?? 1
        if (saving || power == .cool) && power != .full { step = max(step, 1) }
        return steps[step]
    }
}

/// Downloads and loads the speech models.
@MainActor
final class Models: ObservableObject {
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var loading: String?
    @Published private(set) var problem: String?
    @Published private(set) var here: Set<String> = Set(ModelChoice.all.filter(\.isHere).map(\.id))
    @AppStorage("model") var chosenID = ""
    private(set) var main: Engine?
    private(set) var quick: Engine?   // a small model for starts and jumps, while the big one works ahead
    private var busy = false
    var chosen: ModelChoice { ModelChoice.find(chosenID) ?? .recommended }
    var hasAny: Bool { !here.isEmpty }

    /// Fetches a model and makes it the chosen one. The small one comes first, so there is something to watch with soon.
    func get(_ c: ModelChoice) {
        chosenID = c.id
        problem = nil
        guard progress.isEmpty else { return }
        let list = (c.rank > ModelChoice.small.rank ? [ModelChoice.small, c] : [c]).filter { !$0.isHere }
        guard !list.isEmpty else { Task { await load() }; return }
        list.forEach { progress[$0.id] = 0 }
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            for m in list {
                do {
                    try await m.download { p in Task { @MainActor in if self.progress[m.id] != nil { self.progress[m.id] = p } } }
                    here.insert(m.id)
                    progress[m.id] = nil
                    Task { await load() }
                } catch {
                    problem = "The \(m.name) model could not be downloaded: \(error.localizedDescription)"
                    progress = [:]
                    break
                }
            }
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func remove(_ c: ModelChoice) {
        guard !busy else { problem = "Please wait until the models are ready."; return }
        let old = [main, quick].compactMap { $0 }.filter { $0.choice == c }
        if main?.choice == c { main = nil }
        if quick?.choice == c { quick = nil }
        here.remove(c.id)
        Task { for e in old { await e.close() }; c.remove() }
    }

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; loading = nil }
        let small = ModelChoice.small
        while true {
            let want = chosen.isHere ? chosen : ModelChoice.all.filter(\.isHere).max { $0.rank < $1.rank }
            guard let want else { return }
            do {
                if want.rank > small.rank, small.isHere, quick == nil, main?.choice != small { loading = small.name; quick = try await Engine(small) }
                if main?.choice == want { return }
                let old = main
                if old?.choice == small { quick = old; main = nil } else if let old { main = nil; await old.close() }
                loading = want.name
                main = try await Engine(want)
                if want.rank <= small.rank, let q = quick { quick = nil; await q.close() }
            } catch {
                Log.write("model: \(error)")
                problem = "The \(want.name) model could not be started. Choosing a lighter one may help."
                return
            }
        }
    }

    /// iOS is short of memory: keep only one model.
    func shrink() {
        Log.write("memory warning")
        guard main != nil, let q = quick else { return }
        quick = nil
        Task { await q.close() }
    }
}

@MainActor
final class Subtitler: ObservableObject {
    @Published private(set) var text = ""
    @Published private(set) var note: String?
    @Published private(set) var done: [Span] = []
    @AppStorage("subs.on") var on = true { didSet { changed() } }
    @AppStorage("subs.language") var language = "auto" { didSet { changed(restart: true) } }
    @AppStorage("subs.translate") var translate = true { didSet { changed(restart: true) } }
    @AppStorage("subs.wait") var wait = true { didSet { changed() } }
    @AppStorage("power") var power = Power.auto { didSet { changed() } }

    let player: Player, models: Models
    private var track = Track()
    private var item: Item?
    private var loop: Task<Void, Never>?
    private var watch: Set<AnyCancellable> = []
    private let sound = Sound()
    private var heard: String?          // the language recognised in this video
    private var holding = false, heldSince = Date(), patience = true
    private var working = false         // in a burst, rather than resting
    private var bufferEnd = 0.0, bufferComplete = false
    private var madeWith = 0
    private var active = true
    private var ownChecked = false

    init(player: Player, models: Models) {
        self.player = player
        self.models = models
        player.$time.sink { [weak self] t in self?.tick(t) }.store(in: &watch)
    }

    var srt: URL? {
        guard !track.cues.isEmpty, let item else { return nil }
        let name = item.title.replacingOccurrences(of: #"[/\\:]"#, with: "-", options: .regularExpression)
        let u = FileManager.default.temporaryDirectory.appending(path: "\(name).srt")
        return (try? track.srt.write(to: u, atomically: true, encoding: .utf8)) == nil ? nil : u
    }

    func start(_ item: Item) {
        stop()
        self.item = item
        patience = true; heard = nil; working = false; bufferEnd = 0; bufferComplete = false; ownChecked = false
        track = Track(); madeWith = 0
        recall()
        done = track.done
        Task { await models.load() }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let worked = await self.step(item)
                try? await Task.sleep(for: .milliseconds(worked ? 20 : 300))
            }
        }
    }

    func stop() {
        loop?.cancel(); loop = nil
        remember()
        item = nil; text = ""; note = nil; done = []
        release()
        Task { await sound.reset() }
    }

    func scene(active: Bool) { self.active = active; if !active { remember() } }

    private func changed(restart: Bool = false) {
        objectWillChange.send()
        guard restart, let item else { return }
        start(item)
    }

    // MARK: Showing

    private func tick(_ t: Double) {
        guard let item, player.item == item else { return }
        if player.ownTrack != nil { text = player.ownText; release(); return }
        let new = on ? track.text(at: t) : ""
        if new != text { text = new }
        gate(t)
    }

    /// Keeps the picture from overtaking the subtitles, the way a player waits for a slow connection.
    private func gate(_ t: Double) {
        let ready = models.main != nil || models.quick != nil
        guard on, wait, patience, active, ready, player.duration > 0 || item?.fromBuffer == true, !player.audioTracks.isEmpty else { release(); return }
        let lead = track.next(t) - t
        let finished = item?.fromBuffer == true ? bufferComplete && track.next(t) >= bufferEnd - 0.6 : track.next(t) >= player.duration - 0.5
        let cost = min(models.main?.cost ?? 99, models.quick?.cost ?? 99)
        if !holding {
            if lead < 0.4 && !finished && player.wantsToPlay && !player.ended { holding = true; heldSince = Date(); player.hold(true); note = "Listening ahead…" }
            return
        }
        var enough = lead >= min(cost * 1.25 + 1.5, 25)
        if item?.fromBuffer == true && !bufferComplete { enough = lead >= 2 && bufferEnd - t >= 8 + cost * 0.9 + 2 }
        if enough || finished { release() } else if Date().timeIntervalSince(heldSince) > 75 {
            patience = false
            release()
            note = "Subtitles are taking too long, so the video goes on without waiting."
            Task { try? await Task.sleep(for: .seconds(6)); note = nil }
        }
    }

    private func release() {
        guard holding else { return }
        holding = false
        note = nil
        player.hold(false)
    }

    // MARK: Making

    private struct Piece { var from, to: Double; var last = false, live = false, soon = false }

    /// Does one piece of work. Returns false when there is nothing to do right now.
    private func step(_ item: Item) async -> Bool {
        guard on, active, player.item == item, player.ownTrack == nil, !player.audioTracks.isEmpty else { return false }
        if !ownChecked {
            ownChecked = true
            let lang = translate ? "en" : language
            if let own = player.subtitleTracks.first(where: { t in t.lang.hasPrefix(lang) && !["sign", "song", "forced"].contains { t.name.lowercased().contains($0) } }) {
                player.useOwn(own)
                note = "Using the subtitles that came with this video."
                Task { try? await Task.sleep(for: .seconds(4)); note = nil }
                return false
            }
        }
        guard models.main != nil || models.quick != nil else {
            if models.hasAny, models.loading == nil { await models.load() }
            return false
        }
        upgrade()
        let pace = Pace.now(power)
        let t = player.time, lead = track.next(t) - t
        guard let p = try? await plan(item, t, lead, pace) else { return false }
        // The small model is for moments when the viewer is waiting, and for a phone that needs to cool down.
        let main = models.main, quick = models.quick
        let urgent = lead < (main?.cost ?? 0) * 1.3 + 2
        guard let engine = (urgent || pace.lightOnly) ? quick ?? main : main ?? quick else { return false }
        let began = Date()
        do {
            let x = try await samples(item, p)
            let translate = translate, said = language == "auto" ? heard : language
            let r = try await Self.recognise(x, engine, said, translate)
            guard !Task.isCancelled, self.item == item else { return false }
            if heard == nil, !r.cues.isEmpty { heard = r.language }
            var cues = r.cues.map { Cue(start: $0.start + p.from, end: $0.end + p.from, text: $0.text) }
            var span = Span(a: p.from, b: p.to)
            // The last sentence may be cut off. Leave it for the next piece, which starts there.
            if !p.last, cues.count > 1, let l = cues.last, l.end > p.to - 1, l.start > p.from + 4 { span.b = l.start; cues.removeLast() }
            track.add(span, cues)
            madeWith = max(madeWith, engine.choice.rank)
            done = track.done
            let took = Date().timeIntervalSince(began)
            Log.write(String(format: "piece %.1f-%.1f at %.1f with %@: %d lines in %.1f s, heat %d", p.from, p.to, player.time, engine.choice.name, cues.count, took, ProcessInfo.processInfo.thermalState.rawValue))
            if !Set(CommandLine.arguments).isDisjoint(with: ["-demo", "-link"]) { cues.forEach { Log.write("  \($0.text)") } } // never for real videos
            if pace.rest > 0, track.next(player.time) - player.time > 25 { try? await Task.sleep(for: .seconds(took * pace.rest)) }
            if Int(p.from / 120) != Int(p.to / 120) { remember() }
            return true
        } catch {
            if !(error is CancellationError) { Log.write("piece: \(error.localizedDescription)"); try? await Task.sleep(for: .seconds(2)) }
            return false
        }
    }

    private nonisolated static func recognise(_ x: [Float], _ e: Engine, _ language: String?, _ translate: Bool) async throws -> (cues: [Cue], language: String) {
        guard x.count > rate / 2, let loud = level(x) else { return ([], "") }
        let r = try await e.transcribe(loud, language: language, translate: translate)
        if r.cues.isEmpty && isMusic(x) { return ([Cue(start: 0.2, end: 5, text: "♪")], "") }
        return r
    }

    /// Once the better model is ready, it takes over a minute ahead, where nobody notices.
    private func upgrade() {
        guard let main = models.main, main.choice.rank > madeWith, madeWith > 0 || !track.done.isEmpty else { return }
        madeWith = main.choice.rank
        track.cut(player.time + 60)
        done = track.done
    }

    private func plan(_ item: Item, _ t: Double, _ lead: Double, _ pace: Pace) async throws -> Piece? {
        if item.fromBuffer {
            let state = try await player.ask { $0.json("demuxer-cache-state") as? [String: Any] ?? [:] }
            bufferComplete = state["eof-cached"] as? Bool ?? false
            for r in state["seekable-ranges"] as? [[String: Any]] ?? [] {
                guard let a = r["start"] as? Double, let b = r["end"] as? Double, t >= a - 1, t <= b + 1 else { continue }
                bufferEnd = b
                let from = max(a, track.next(max(a, t))), to = min(from + 28, b), last = bufferComplete && to >= b
                let least = track.done.isEmpty ? 5.0 : from - t > (models.main?.cost ?? 3) * 1.3 + 3 ? 20 : 8 // longer pieces give better subtitles
                if to - from >= least || (last && to - from > 0.5) { return Piece(from: from, to: to, last: last, live: true) }
            }
            return nil
        }
        let end = player.duration, from = track.next(t)
        guard end > 0, from < end - 0.5 else { return nil }
        if lead > pace.ahead { working = false } else if lead < pace.resume { working = true }
        guard working else { return nil } // far enough ahead: rest, and stay cool
        let soon = abs(from - t) < Track.gap
        var p = Piece(from: from, to: min(from + (soon ? 15 : 28), end), soon: soon)
        p.last = p.to >= end
        let l = track.limit(from + Track.gap, p.to)
        if l < p.to { p.to = l; p.last = true }
        return p
    }

    private func samples(_ item: Item, _ p: Piece) async throws -> [Float] {
        let aid = player.audioTracks.first(where: \.selected)?.id ?? 1
        if !p.live {
            return try await sound.listen(item.audio ?? item.url, aid: item.audio == nil ? aid : 1, from: p.from, to: p.to, end: player.duration, soon: p.soon)
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "live-\(UUID().uuidString).mkv")
        defer { try? FileManager.default.removeItem(at: file) }
        try await player.ask { if $0.command(["dump-cache", "\(p.from)", "\(p.to)", file.path], wait: true) < 0 { throw Failure("The buffer could not be copied.") } }
        let pcm = try await Task.detached(priority: .utility) { try decode(file.path) }.value
        // The copy starts at an earlier keyframe, but always ends where the piece ends.
        let want = Int((p.to - p.from) * Double(rate))
        var x = pcm.suffix(want).map { Float($0) / 32768 }
        if x.count < want { x = [Float](repeating: 0, count: want - x.count) + x }
        return x
    }

    // MARK: Remembering

    private struct Saved: Codable { var rank: Int; var track: Track; var language: String? }
    private static let folder = URL.applicationSupportDirectory.appending(path: "subtitles")
    private var memory: URL? {
        guard let item, !item.fromBuffer else { return nil }
        let name = SHA256.hash(data: Data("\(item.key)|\(language)|\(translate)".utf8)).map { String(format: "%02x", $0) }.joined()
        return Self.folder.appending(path: name + ".json")
    }

    private func remember() {
        guard let memory, !track.done.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(rank: madeWith, track: track, language: heard)).write(to: memory, options: .atomic)
    }

    private func recall() {
        guard let memory, let s = try? JSONDecoder().decode(Saved.self, from: Data(contentsOf: memory)) else { return }
        if models.chosen.isHere && models.chosen.rank > s.rank { return } // a better model is here now: do it again
        track = s.track; madeWith = s.rank; heard = s.language
    }
}
