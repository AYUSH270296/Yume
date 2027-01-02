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
    private(set) var main: (any Listener)?
    private(set) var quick: (any Listener)?   // a small model for starts and jumps, while the big one works ahead
    /// Whisper for other languages, while the Japanese engine is the main one. Loaded only when it is needed.
    private(set) var other: (any Listener)?
    private var wantsOther = false
    private var busy = false
    private var broken: Set<String> = [] // models that failed their test since Yume was opened
    var hasUsable: Bool { !here.subtracting(broken).isEmpty }
    /// A model that passed its test but now returns nothing is put aside.
    func putAside(_ e: any Listener) {
        broken.insert(e.choice.id)
        if main === e { main = nil }
        if quick === e { quick = nil }
        if other === e { other = nil }
        problem = "The \(e.choice.name) model stopped giving answers, so Yume uses another one."
        Task { await e.close(); await load() }
    }
    var chosen: ModelChoice { ModelChoice.find(chosenID) ?? .recommended }
    var hasAny: Bool { !here.isEmpty }

    /// Fetches a model and makes it the chosen one. The small one comes first, so there is something to watch with soon.
    func get(_ c: ModelChoice) {
        chosenID = c.id
        problem = nil
        guard progress.isEmpty else { return }
        let list = (c.rank > ModelChoice.small.rank && !c.isJapanese ? [ModelChoice.small, c] : [c]).filter { !$0.isHere }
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
        let old = [main, quick, other].compactMap { $0 }.filter { $0.choice == c }
        if main?.choice == c { main = nil }
        if quick?.choice == c { quick = nil }
        if other?.choice == c { other = nil }
        here.remove(c.id)
        Task { for e in old { await e.close() }; c.remove() }
    }

    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; loading = nil }
        let small = ModelChoice.small
        if chosen.isJapanese, chosen.isHere, !broken.contains(chosen.id) {
            do {
                if main?.choice != chosen {
                    let old = [main, quick].compactMap { $0 }
                    main = nil; quick = nil
                    for e in old { await e.close() }
                    loading = chosen.name
                    main = try await Japanese(chosen, folder: ModelChoice.folder.appending(path: chosen.id))
                }
                if wantsOther, other == nil {
                    // Best takes long to get ready, so the quicker one goes first here.
                    let usable = ModelChoice.all.filter { !$0.isJapanese && $0.translates && $0.isHere && !broken.contains($0.id) }
                    if let w = usable.first(where: { $0 == .best }) ?? usable.max(by: { $0.rank < $1.rank }) {
                        loading = w.name
                        do { other = try await Engine(w) } catch { broken.insert(w.id); Log.write("model: \(error.localizedDescription)") }
                    }
                }
                return
            } catch {
                Log.write("model: \(error.localizedDescription)")
                problem = "\(error.localizedDescription) Yume uses another one if there is one."
                broken.insert(chosen.id)
            }
        }
        if let o = other { other = nil; await o.close() }
        while true {
            let usable = ModelChoice.all.filter { !$0.isJapanese && $0.isHere && !broken.contains($0.id) }
            let want = usable.first { $0 == chosen } ?? usable.max { $0.rank < $1.rank }
            guard let want else { return }
            do {
                if want.rank > small.rank, usable.contains(small), quick == nil, main?.choice != small {
                    loading = small.name
                    do { quick = try await Engine(small) } catch { broken.insert(small.id); Log.write("model: \(error.localizedDescription)") }
                }
                if main?.choice == want { return }
                if main == nil, let q = quick, q.choice == want { main = q; quick = nil; return }
                let old = main
                if old?.choice == small { quick = old; main = nil } else if let old { main = nil; await old.close() }
                loading = want.name
                main = try await Engine(want)
                if want.rank <= small.rank, let q = quick { quick = nil; await q.close() }
            } catch {
                Log.write("model: \(error.localizedDescription)")
                problem = "\(error.localizedDescription) Yume uses another one if there is one."
                broken.insert(want.id) // and try the next best
            }
        }
    }

    /// The video is not in Japanese. Returns false when there is no model for it on this phone.
    func needOther() -> Bool {
        guard ModelChoice.all.contains(where: { !$0.isJapanese && $0.translates && $0.isHere && !broken.contains($0.id) }) else { return false }
        if !wantsOther || other == nil { wantsOther = true; Task { await load() } }
        return true
    }

    /// iOS is short of memory: keep only one model.
    func shrink() {
        Log.write("memory warning")
        if let o = other { other = nil; wantsOther = false; Task { await o.close() } }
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
    /// Off: the video never stops for subtitles once it has started. On: it waits, so that no line is ever late.
    @AppStorage("subs.pause") var wait = false { didSet { changed() } }
    @AppStorage("power") var power = Power.auto { didSet { changed() } }

    let player: Player, models: Models
    private var track = Track()
    private var item: Item?
    private var loop: Task<Void, Never>?
    private var watch: Set<AnyCancellable> = []
    private let sound = Sound()
    private var heard: String?          // the language recognised in this video
    private var votes: [String: Double] = [:]
    private var flowing = false         // the video has started, and does not stop again
    private var before = 0.0            // where the video was a moment ago
    private var listening: Int?         // the sound track the subtitles are made from
    private var late = "", lateUntil = Date.distantPast
    private var longest = 28.0          // shorter while people talk fast
    private var holds = 0               // how often this video had to wait
    private var holding = false, heldSince = Date(), patience = true
    private var working = false         // in a burst, rather than resting
    private var bufferEnd = 0.0, bufferComplete = false
    private var madeWith = 0
    private var deaf = false            // the Japanese engine met another language, and there is no other model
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
        patience = true; heard = nil; votes = [:]; holds = 0; longest = 28; flowing = false; late = ""; before = 0; listening = nil; working = false; bufferEnd = 0; bufferComplete = false; ownChecked = false
        track = Track(); madeWith = 0; deaf = false
        recall()
        done = track.done
        Task { await models.load() }
        loop = Task(priority: .utility) { [weak self] in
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
        var new = on ? track.text(at: t) : ""
        if new.isEmpty, on, Date() < lateUntil { new = late }
        if new != text { text = new }
        if wait { gate(t) } else { flow(t) }
    }

    /// One short start, then no more pauses. Files can be listened to far ahead, and a live channel hands over its last half minute
    /// at once, so there is a reserve nobody notices. The speed is never touched: the eye sees that as dropped frames.
    private func flow(_ t: Double) {
        if player.relay != nil { bufferEnd = player.liveEnd; bufferComplete = false }
        let jumped = abs(t - before) > 5
        if jumped { lateUntil = .distantPast }
        before = t
        let ready = models.main != nil || models.quick != nil
        guard on, active, !player.fast, ready || models.hasUsable, player.ownTrack == nil else { release(); return }
        guard !player.audioTracks.isEmpty else { return }
        let next = track.next(t), lead = next - t
        let finished = !player.live && player.duration > 0 && next >= player.duration - 0.5
        if jumped, flowing, lead < 1 { flowing = false; patience = false } // a jump is a new start, but a shorter one
        if !flowing {
            // Television has to start far enough behind to listen, translate and still be in time. Without that, every line is late.
            let costs = [models.main, models.quick].compactMap { $0?.cost }, cost = costs.first { $0 <= 9 } ?? costs.min() ?? 3
            let room = !player.live || bufferComplete || bufferEnd - t >= min(10 + cost * 1.5, 18)
            if (lead >= 2 && room) || finished {
                if player.live { Log.write(String(format: "start %.0f s behind live, %.1f s of lines ready", bufferEnd - t, lead)) }
                flowing = true; release(); return
            }
            if !holding, player.wantsToPlay { holding = true; heldSince = Date(); player.hold(true); note = patience ? "Starting…" : nil }
            if holding, Date().timeIntervalSince(heldSince) > (!patience ? 4 : player.live ? 8 : ready ? 9 : 14) { flowing = true; release() }
        }
    }

    /// A line that is ready only after it was said still appears, as live captions on television do.
    private func catchUp(_ cues: [Cue]) {
        let now = player.time
        let missed = cues.filter { $0.text != "♪" && $0.end + 0.3 < now && $0.end > now - 12 }.suffix(3).map(\.text)
        guard !missed.isEmpty else { return }
        late = missed.joined(separator: "\n")
        lateUntil = Date().addingTimeInterval(min(max(1.8, Double(late.count) / 20), 6))
    }

    /// Keeps the picture from overtaking the subtitles, the way a player waits for a slow connection.
    private func gate(_ t: Double) {
        let ready = models.main != nil || models.quick != nil
        // At the very start, give a model that is just loading a moment.
        if !ready, on, wait, patience, active, !player.fast, models.hasUsable, track.done.isEmpty, !player.audioTracks.isEmpty, player.ownTrack == nil {
            if !holding { holding = true; heldSince = Date(); player.hold(true); note = "Preparing the subtitles…" }
            else if Date().timeIntervalSince(heldSince) > 20 { patience = false; release() }
            return
        }
        guard on, wait, patience, active, ready, !player.fast, player.duration > 0 || player.live, !player.audioTracks.isEmpty else { release(); return }
        if player.relay != nil { bufferEnd = player.liveEnd; bufferComplete = false }
        let lead = track.next(t) - t
        let finished = player.live ? bufferComplete && track.next(t) >= bufferEnd - 0.6 : track.next(t) >= player.duration - 0.5
        let cost = min(models.main?.cost ?? 99, models.quick?.cost ?? 99)
        if !holding {
            if lead < 0.4 && !finished && player.wantsToPlay && !player.ended { holding = true; holds += 1; heldSince = Date(); player.hold(true); note = "Listening ahead…" }
            return
        }
        // Like any player on a slow connection: every pause builds up a larger reserve, so that the next one comes later or never.
        let extra = Double(max(holds - 1, 0)) * 8
        var enough = lead >= min(cost * 1.25 + 1.5 + extra, 40)
        if player.live && !bufferComplete { enough = lead >= 2 && bufferEnd - t >= min(10 + cost * 1.5 + extra, 45) }
        if enough || finished { release() } else if holds > 4 || Date().timeIntervalSince(heldSince) > 40 {
            patience = false
            release()
            note = "This phone needs more time for the subtitles, so the video goes on without waiting."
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
        guard on, active, player.item == item, !player.fast, player.ownTrack == nil, !player.audioTracks.isEmpty else { return false }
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
            if models.hasUsable, models.loading == nil { await models.load() }
            return false
        }
        let heardTrack = player.audioTracks.first(where: \.selected)
        if let id = heardTrack?.id {
            if let old = listening, old != id { Log.write("other sound track"); start(item); listening = id; return false }
            listening = id
        }
        upgrade()
        let pace = Pace.now(power)
        let t = player.time, lead = track.next(t) - t
        guard let p = try? await plan(item, t, lead, pace) else { return false }
        // The small model is for moments when the viewer is waiting, and for a phone that needs to cool down.
        let main = models.main, quick = models.quick
        // It also takes over when the large one could not keep up with the video.
        let slow = (main?.cost ?? 0) > (player.live ? 9 : 16)
        let urgent = lead < (main?.cost ?? 0) * 1.3 + 2 || slow
        guard let engine = (urgent || pace.lightOnly) ? quick ?? main : main ?? quick else { return false }
        let began = Date()
        do {
            let x = try await samples(item, p)
            guard !Task.isCancelled, self.item == item else { return false }
            let (found, complete) = try await recognise(x, engine, hurry: engine.choice.rank <= ModelChoice.small.rank || !engine.choice.isJapanese && lead < engine.cost * 2.5 + 3, lead: p.from - player.time)
            guard !Task.isCancelled, self.item == item else { return false }
            if engine.nonsense >= 3, await !engine.stillWorks() { models.putAside(engine); return false }
            var cues = found.map { Cue(start: $0.start + p.from, end: $0.end + p.from, text: $0.text) }
            var span = Span(a: p.from, b: p.to)
            let short = p.to - (cues.last?.end ?? p.to)
            if !complete, let l = cues.last, l.start > p.from + 2 {
                // Too many words for one go: the next piece starts with the last sentence, and pieces get shorter for a while.
                span.b = l.start; cues.removeLast()
                longest = max(9, min(longest, p.to - p.from) * 0.6)
            } else if !p.last, cues.count > 1, let l = cues.last, l.end > p.to - 1, l.start > p.from + 4 {
                // The last sentence may be cut off. Leave it for the next piece, which starts there.
                span.b = l.start; cues.removeLast()
            } else if short > 3.5, lead > 5, let l = cues.last, l.end > p.from + 4 {
                // The engine stopped early although somebody still talks: go on right there.
                let tail = x.suffix(Int(short * Double(rate)))
                if voice(tail) > voice(x[...]) * 0.6, !isMusic(Array(tail)) { span.b = l.end }
            }
            if complete { longest = min(28, longest * 1.15) }
            track.add(span, cues)
            if !wait { catchUp(cues) }
            madeWith = max(madeWith, engine.choice.rank)
            done = track.done
            let took = Date().timeIntervalSince(began)
            if p.to < player.time { Log.write(String(format: "  late by %.1f s, cost %.1f", player.time - p.from, engine.cost)) }
            Log.write(String(format: "piece %.1f-%.1f at %.1f with %@: %d lines in %.1f s, heat %d", p.from, p.to, player.time, engine.choice.name, cues.count, took, ProcessInfo.processInfo.thermalState.rawValue))
            if Log.testing { cues.forEach { Log.write(String(format: "  [%.1f-%.1f] ", $0.start, $0.end) + $0.text) } } // never for real videos
            // The picture comes first: when frames are dropped, take breaks.
            if player.strained, track.next(player.time) - player.time > 8 { try? await Task.sleep(for: .seconds(min(took, 6))) }
            if pace.rest > 0, track.next(player.time) - player.time > 25 { try? await Task.sleep(for: .seconds(took * pace.rest)) }
            if Int(p.from / 120) != Int(p.to / 120) { remember() }
            return true
        } catch {
            if !(error is CancellationError) { Log.write("piece: \(error.localizedDescription)"); try? await Task.sleep(for: .seconds(2)) }
            return false
        }
    }

    private func recognise(_ x: [Float], _ first: any Listener, hurry: Bool, lead: Double) async throws -> ([Cue], Bool) {
        guard let (loud, music) = await Self.prepare(x) else { return ([], true) }
        var e = first
        // Whoever chose the Japanese engine mostly watches Japanese. Another language has to be quite certain.
        if e.choice.isJapanese, votes.isEmpty { votes["ja"] = 0.85 }
        var said = language == "auto" ? heard : language
        // A video with several sound tracks usually says which language each one is.
        if said == nil, let tag = player.audioTracks.first(where: \.selected)?.lang, !tag.isEmpty,
           let code = Locale.Language(identifier: tag).languageCode?.identifier(.alpha2), Languages.common.contains(code) { said = code }
        if said == nil, let guess = await e.language(of: loud) {
            // One guess over music can be wrong, so the language is settled only after enough evidence.
            votes[guess.code, default: 0] += e.choice.isJapanese && music ? guess.sure * 0.4 : guess.sure
            let best = votes.max { $0.value < $1.value }
            if let best, best.value > (e.choice.isJapanese ? 1.6 : 1.4) { heard = best.key; Log.write("language: \(best.key)") }
            said = best?.key ?? guess.code
        }
        if e.choice.isJapanese, let said, said != "ja" {
            guard models.needOther() else {
                deaf = true
                note = "This is not Japanese. Choose Balanced or Best for it, under Models."
                return ([], true)
            }
            guard let o = models.other else { throw Failure("waiting for the model for other languages") }
            e = o
        }
        var (cues, complete) = try await e.transcribe(loud, language: said ?? "ja", translate: translate, hurry: hurry, music: music)
        // Nothing came back for a stretch where there is something to hear. A second try with another beginning often finds the
        // words, so there is one when the video is far enough behind.
        let whole = voice(x[...])
        var left = lead - e.cost * 1.5 - 4
        for h in holes(cues, Double(x.count) / Double(rate)).prefix(2) where complete && left > e.cost {
            let part = Array(x[Int(h.a * Double(rate)) ..< min(x.count, Int(h.b * Double(rate)))])
            guard voice(part[...]) > whole * 0.5, cues.isEmpty || !isMusic(part), let (again, _) = await Self.prepare(part) else { continue }
            let more = try await e.transcribe(again, language: said ?? "ja", translate: translate, hurry: hurry, music: music).cues
            left -= e.cost
            Log.write(String(format: "  listened again to %.0f s: %d lines", h.b - h.a, more.count))
            cues += more.map { Cue(start: $0.start + h.a, end: min($0.end + h.a, h.b + 0.5), text: $0.text) }
        }
        cues.sort { $0.start < $1.start }
        return (cues.isEmpty && music ? [Cue(start: 0.2, end: 5, text: "♪")] : cues, complete)
    }

    private nonisolated static func prepare(_ x: [Float]) async -> ([Float], Bool)? {
        guard x.count > rate / 2, let loud = level(x) else { return nil }
        return (loud, isMusic(x))
    }

    /// Once the better model is ready, it takes over a minute ahead, where nobody notices.
    private func upgrade() {
        if deaf, let m = models.main, !m.choice.isJapanese { deaf = false; note = nil; madeWith = m.choice.rank; track.cut(0); done = track.done }
        guard let main = models.main, main.choice.rank > madeWith, madeWith > 0 || !track.done.isEmpty else { return }
        madeWith = main.choice.rank
        track.cut(player.time + 60)
        done = track.done
    }

    private func plan(_ item: Item, _ t: Double, _ lead: Double, _ pace: Pace) async throws -> Piece? {
        if player.live {
            if let relay = player.relay {
                let s = await relay.span
                bufferEnd = s.to; bufferComplete = false
                let from = max(s.from, track.next(max(s.from, t))), to = min(from + most(from - t), s.to)
                return to - from >= least(from - t) ? Piece(from: from, to: to, live: true) : nil
            }
            let state = try await player.ask { $0.json("demuxer-cache-state") as? [String: Any] ?? [:] }
            bufferComplete = state["eof-cached"] as? Bool ?? false
            for r in state["seekable-ranges"] as? [[String: Any]] ?? [] {
                guard let a = r["start"] as? Double, let b = r["end"] as? Double, t >= a - 1, t <= b + 1 else { continue }
                bufferEnd = b
                let from = max(a, track.next(max(a, t))), to = min(from + most(from - t), b), last = bufferComplete && to >= b
                if to - from >= least(from - t) || (last && to - from > 0.5) { return Piece(from: from, to: to, last: last, live: true) }
            }
            return nil
        }
        let end = player.duration, from = track.next(t)
        guard end > 0, from < end - 0.5 else { return nil }
        if lead > pace.ahead { working = false } else if lead < pace.resume { working = true }
        guard working else { return nil } // far enough ahead: rest, and stay cool
        let soon = abs(from - t) < Track.gap
        var p = Piece(from: from, to: min(from + min(soon ? 15 : 28, longest), end), soon: soon)
        p.last = p.to >= end
        let l = track.limit(from + Track.gap, p.to)
        if l < p.to { p.to = l; p.last = true }
        return p
    }

    /// How much new sound a live piece needs. Longer pieces give better subtitles, when there is time.
    private func least(_ lead: Double) -> Double { track.done.isEmpty ? 4 : lead < 4 ? 5 : lead > (models.main?.cost ?? 3) * 1.8 + 4 ? min(20, longest) : min(8, longest) }

    /// When somebody is waiting for the words, a short piece brings them sooner.
    private func most(_ lead: Double) -> Double { min(lead < 3 ? 10 : 28, longest) }

    private func samples(_ item: Item, _ p: Piece) async throws -> [Float] {
        let aid = player.audioTracks.first(where: \.selected)?.id ?? 1
        if !p.live {
            return try await sound.listen(item.audio ?? item.url, aid: item.audio == nil ? aid : 1, from: p.from, to: p.to, end: player.duration, soon: p.soon)
        }
        if let relay = player.relay { return try await relay.samples(p.from, p.to) }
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

    private struct Saved: Codable { var rank: Int; var track: Track; var language: String?; var version: Int? }
    private static let version = 3 // older ones kept lines too long, and had lost what is sung
    private static let folder = URL.applicationSupportDirectory.appending(path: "subtitles")
    private var memory: URL? {
        guard let item, !item.fromBuffer else { return nil }
        let name = SHA256.hash(data: Data("\(item.key)|\(language)|\(translate)|\(listening ?? player.audioTracks.first(where: \.selected)?.id ?? 1)".utf8)).map { String(format: "%02x", $0) }.joined()
        return Self.folder.appending(path: name + ".json")
    }

    private func remember() {
        guard let memory, !track.done.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(rank: madeWith, track: track, language: heard, version: Self.version)).write(to: memory, options: .atomic)
    }

    private func recall() {
        guard let memory, let s = try? JSONDecoder().decode(Saved.self, from: Data(contentsOf: memory)) else { return }
        if s.version != Self.version { return }
        if models.chosen.isHere && models.chosen.rank > s.rank { return } // a better model is here now: do it again
        track = s.track; madeWith = s.rank; heard = s.language
    }
}
