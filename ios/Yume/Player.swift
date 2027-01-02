import AVFoundation
import Libmpv
import SwiftUI
import YouTubeKit

/// What to play.
struct Item: Identifiable, Equatable {
    var id: String { key }
    var title: String
    var group = ""             // of an IPTV channel
    var url: String
    var audio: String? = nil      // YouTube sends sound and picture separately
    var key: String               // recognises the video next time
    var headers: [String: String] = [:]
    var scoped: URL? = nil        // a file outside the app needs permission while it plays
    var backup: String? = nil     // the same video, simpler, in case there is no picture
    var ways: [String] = []       // the same video as streams for Apple's player, the best way first
    var courier: Courier? = nil   // fetches it, as long as this item exists
    static func == (a: Item, b: Item) -> Bool { a.key == b.key && a.url == b.url }
    var isLocal: Bool { !url.contains("://") || url.hasPrefix("file://") }
    var isYouTube: Bool { key.hasPrefix("youtube:") }
    /// Streams are listened to through the player's own buffer, because many IPTV accounts allow only one connection.
    var fromBuffer: Bool { !isLocal && audio == nil && !isYouTube }
}

struct AudioTrack: Identifiable, Equatable { let id: Int; let name, lang: String; let selected: Bool; let picture: Bool }

/// Which player to use. Apple's stays coolest, mpv plays nearly everything.
enum PlayerChoice: String, CaseIterable {
    case auto, apple, mpv, fast
    var name: String { ["auto": "Automatic", "apple": "Apple", "mpv": "mpv", "fast": "Low latency"][rawValue]! }
    static var now: PlayerChoice { PlayerChoice(rawValue: UserDefaults.standard.string(forKey: "player") ?? "") ?? .auto }
}

@MainActor
final class Player: ObservableObject {
    @Published private(set) var item: Item?
    @Published private(set) var time = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var wantsToPlay = true
    @Published private(set) var buffering = true
    @Published private(set) var aspect = 0.0
    @Published private(set) var audioTracks: [AudioTrack] = []
    @Published private(set) var problem: String?
    @Published private(set) var bars = Bars()
    private var seen: [Bars] = []
    /// The shape of what is worth seeing, without black bars.
    var shape: Double { aspect * (1 - 2 * bars.x) / (1 - 2 * bars.y) }
    @Published var fill = false // cut off the edges to fill the screen

    @Published private(set) var layer: CALayer = VideoLayer()
    @Published private(set) var usesApple = false
    @Published private(set) var fast = false // closest to live, too fast for subtitles
    private var apple: AVPlayer?
    private(set) var relay: Relay?
    private(set) var liveEnd = 0.0, liveStart = 0.0
    private var beat: Task<Void, Never>?
    private var direct = false
    /// True when the sound has to come from a live buffer, rather than from the video itself.
    var live: Bool { item?.fromBuffer == true && !direct }
    @Published private(set) var subtitleTracks: [AudioTrack] = []
    @Published private(set) var ownText = "" // subtitles that came with the video
    private(set) var ownTrack: Int?
    /// Everything that reads from mpv happens here, never on the main thread.
    nonisolated let queue = DispatchQueue(label: "yume.mpv", qos: .userInitiated)
    private(set) var mpv: MPV?
    private var ticker: DispatchSourceTimer?
    private var holding = false
    private var background = false
    private var blind = 0
    private var again = 0 // how often a channel was asked again
    /// Frames are being dropped, so everything else should take it easy.
    private(set) var strained = false
    private var dropped = 0
    /// Called every five seconds with all frames dropped so far.
    private func count(dropped all: Int) {
        let new = max(0, all - dropped)
        dropped = all
        if new > 2 || strained { Log.write(String(format: "%d frames dropped in 5 s at %.0f, heat %d", new, time, ProcessInfo.processInfo.thermalState.rawValue)) }
        strained = new > 6
    }
    /// Told when the player had to change to another version of the same video.
    var replacing: ((Item) -> Void)?
    @Published private(set) var ended = false
    /// The theatre is in front of the picture.
    var covered = false { didSet { if covered != oldValue { apply() } } }

    func open(_ new: Item) {
        close()
        problem = nil; time = 0; duration = 0; aspect = 0; buffering = true; wantsToPlay = true; holding = false; ended = false; covered = false; audioTracks = []; subtitleTracks = []; ownText = ""; ownTrack = nil; fill = false
        bars = Bars(); seen = []; blind = 0; again = 0; strained = false; dropped = 0
        usesApple = false; fast = false; direct = false; liveEnd = 0; liveStart = 0
        if let u = new.scoped { _ = u.startAccessingSecurityScopedResource() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        item = new
        UIApplication.shared.isIdleTimerDisabled = true
        let choice = PlayerChoice.now, kind = (new.url.components(separatedBy: "?")[0] as NSString).pathExtension.lowercased()
        let simple = new.audio == nil && ["mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav"].contains(kind)
        // Files always play with mpv. The choice of a player is for streams. (The simulator of the automatic check cannot show mpv.)
        if new.isLocal, !Log.testing { return openMPV(new, fast: false) }
        if choice == .auto || choice == .apple, simple || !new.ways.isEmpty || new.fromBuffer { openApple(new, simple: simple || !new.ways.isEmpty) } else { openMPV(new, fast: choice == .fast && new.fromBuffer) }
    }

    // MARK: Apple's player

    /// How bright a frame is, 0 to 255. Tells a black picture from none.
    private static func light(_ f: CVPixelBuffer) -> Int {
        CVPixelBufferLockBaseAddress(f, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(f, .readOnly) }
        guard let d = CVPixelBufferGetBaseAddress(f) else { return -1 }
        let w = CVPixelBufferGetWidth(f), h = CVPixelBufferGetHeight(f), row = CVPixelBufferGetBytesPerRow(f)
        var sum = 0, n = 0
        for y in stride(from: 0, to: h, by: 8) { for x in stride(from: 0, to: w, by: 8) { sum += Int(d.load(fromByteOffset: y * row + x * 4 + 1, as: UInt8.self)); n += 1 } }
        return n > 0 ? sum / n : -1
    }

    private func openApple(_ new: Item, simple: Bool) {
        usesApple = true
        direct = simple
        beat = Task { [weak self] in
            var relay: Relay?
            do {
                var url = new.isLocal ? URL(fileURLWithPath: new.url.replacingOccurrences(of: "file://", with: "")) : URL(string: new.ways.first ?? new.url)
                if !simple {
                    let r = try Relay(new.url, headers: new.headers)
                    relay = r
                    url = try await r.start(behind: UserDefaults.standard.object(forKey: "subs.on") as? Bool == false ? 6 : 24)
                }
                guard let url, let self, !Task.isCancelled, self.item == new else { await relay?.stop(); return }
                self.relay = relay
                for (i, way) in new.ways.dropLast().enumerated() {
                    do { if let u = URL(string: way) { try await self.run(new, u) }; return } catch {
                        guard !Task.isCancelled, self.item == new else { throw error }
                        Log.write("way \(i + 1) failed (\(error.localizedDescription)), trying the next")
                        self.apple?.replaceCurrentItem(with: nil); self.apple = nil; self.audioTracks = []
                    }
                }
                try await self.run(new, new.ways.last.flatMap { URL(string: $0) } ?? url)
            } catch {
                guard let self, !Task.isCancelled, self.item == new else { await relay?.stop(); return }
                Log.write("Apple's player cannot play this (\(error.localizedDescription)), using mpv")
                await relay?.stop()
                if relay != nil { try? await Task.sleep(for: .seconds(1)) } // one connection at a time: give the service a moment to notice
                guard !Task.isCancelled, self.item == new else { return }
                self.relay = nil; self.apple?.replaceCurrentItem(with: nil); self.apple = nil
                self.usesApple = false; self.direct = false; self.time = 0; self.audioTracks = []; self.beat = nil
                self.openMPV(new, fast: false)
            }
        }
    }

    private func run(_ new: Item, _ url: URL) async throws {
        let asset = AVURLAsset(url: url, options: new.headers.isEmpty || relay != nil ? nil : ["AVURLAssetHTTPHeaderFieldsKey": new.headers])
        let media = AVPlayerItem(asset: asset)
        media.preferredForwardBufferDuration = relay == nil ? 0 : 6 // the relay already keeps everything
        media.automaticallyPreservesTimeOffsetFromLive = false
        let frames = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        // Copies of the picture, to find black bars and to notice when there is no picture at all.
        let smooth = !new.ways.isEmpty
        if smooth { media.preferredMaximumResolution = CGSize(width: 1920, height: 1080) } // more would only warm the phone
        if relay != nil || smooth { media.add(frames) }
        let p = AVPlayer()
        p.allowsExternalPlayback = false // otherwise a television takes the bare video, without the lines
        if smooth { p.appliesMediaSelectionCriteriaAutomatically = false } // the original sound, not one translated by a machine. Must come before the video.
        p.replaceCurrentItem(with: media)
        p.automaticallyWaitsToMinimizeStalling = true
        p.preventsDisplaySleepDuringVideoPlayback = false
        apple = p
        let l = AVPlayerLayer(player: p)
        l.videoGravity = .resize // the app gives it the right shape
        layer = l
        Log.write("open with Apple's player: \(relay == nil ? "file" : "live")")
        let saved = UserDefaults.standard.double(forKey: "at.\(new.key)")
        if saved > 20 && relay == nil { await p.seek(to: CMTime(seconds: saved - 3, preferredTimescale: 600)) }
        apply()
        if direct, url.isFileURL { Task { [weak self] in await self?.glance(at: new, url) } }
        if Log.testing, url.isFileURL { Task.detached { Log.write("scout would find: \(findBars(url.path).map { String(format: "%.3f %.3f", $0.x, $0.y) })") } } // mpv itself cannot be shown in the simulator
        var idle = 0, tick = 0, looks = 0, missing = 0, hidden = 0
        let breaks = CommandLine.arguments.contains("-break-apple") // only for the check: does the change to mpv work in the middle of a video?
        while !Task.isCancelled {
            try await Task.sleep(for: .milliseconds(100))
            tick += 1
            if media.status == .failed { throw media.error ?? Failure("unknown reason") }
            if let relay {
                if tick % 5 == 0 {
                    let s = await relay.span
                    (liveStart, liveEnd) = (s.from, s.to)
                    if duration != s.to { duration = s.to }
                    if let why = await relay.problem { throw Failure(why) }
                }
                if let d = media.currentDate() { time = d.timeIntervalSince(Relay.zero) }
            } else {
                time = p.currentTime().seconds.isFinite ? p.currentTime().seconds : 0
                let d = media.duration.seconds
                if d.isFinite, d != duration { duration = d }
                let end = d.isFinite && d > 0 && time >= d - 0.15
                if end != ended { ended = end }
            }
            let due = smooth ? looks < 8 && tick % (looks < 4 ? 20 : 50) == 10 : relay != nil && Self.dueForBars(tick)
            let copy = due && !buffering && p.timeControlStatus == .playing ? frames.copyPixelBuffer(forItemTime: p.currentTime(), itemTimeForDisplay: nil) : nil
            if smooth || relay != nil, due, !background, !buffering, p.timeControlStatus == .playing, looks == 0, copy == nil {
                missing += 1
                if missing > (smooth ? 5 : 2) { throw Failure("there is no picture") }
            }
            // The picture can arrive and still not be shown. Then the other player has to do it.
            if smooth || relay != nil, !background, p.timeControlStatus == .playing, !buffering { hidden = l.isReadyForDisplay ? 0 : hidden + 1 }
            if hidden == 1 || hidden == 60 { Log.write("the picture is not shown yet") }
            if hidden > 100 { throw Failure("the picture arrives but is not shown") }
            if breaks, tick > 80 { throw Failure("broken on purpose") }
            if let f = copy {
                if looks == 0 { Log.write("picture \(Int(media.presentationSize.width))x\(Int(media.presentationSize.height)) arrives, \(l.isReadyForDisplay ? "shown" : "not shown"), layer \(Int(l.frame.width))x\(Int(l.frame.height)), light \(Self.light(f))") }
                looks += 1
                let found: Bars? = await Task.detached(priority: .utility) {
                    CVPixelBufferLockBaseAddress(f, .readOnly)
                    defer { CVPixelBufferUnlockBaseAddress(f, .readOnly) }
                    if Log.testing { Log.write("live picture \(CVPixelBufferGetWidth(f))x\(CVPixelBufferGetHeight(f))") }
                    return CVPixelBufferGetBaseAddress(f).flatMap { Bars.look($0, width: CVPixelBufferGetWidth(f), height: CVPixelBufferGetHeight(f), stride: CVPixelBufferGetBytesPerRow(f)) }
                }.value
                if smooth, found == nil, tick < 1200 { looks = min(looks, 1) } // too dark to tell, look again
                noticed(found)
                if smooth, looks == 8 { media.remove(frames) } // done with looking, so save the work
            }
            if tick % 50 == 0 { count(dropped: media.accessLog()?.events.reduce(0) { $0 + max(0, $1.numberOfDroppedVideoFrames) } ?? 0) }
            let s = media.presentationSize
            if s.height > 0, abs(aspect - s.width / s.height) > 0.01 { aspect = s.width / s.height }
            let waits = p.timeControlStatus == .waitingToPlayAtSpecifiedRate || media.status != .readyToPlay
            if waits != buffering { buffering = waits }
            if media.status == .readyToPlay, audioTracks.isEmpty || tick % 50 == 0 {
                let group = try? await asset.loadMediaSelectionGroup(for: .audible)
                let on = group.flatMap { media.currentMediaSelection.selectedMediaOption(in: $0) }
                let list = (group?.options ?? []).enumerated().map { AudioTrack(id: $0 + 1, name: $1.displayName, lang: $1.extendedLanguageTag ?? "", selected: $1 == on, picture: false) }
                let all = list.isEmpty ? [AudioTrack(id: 1, name: "Sound", lang: "", selected: true, picture: false)] : list
                if all != audioTracks { audioTracks = all }
            }
            // Something it cannot decode often shows as endless waiting, not as an error.
            idle = waits && wantsToPlay && !holding && !covered && !background ? idle + 1 : 0
            if idle > (time > 0 && aspect > 0 ? 400 : smooth ? 150 : relay != nil ? 100 : 200) { throw Failure("it does not start") }
        }
    }

    // MARK: mpv

    private func openMPV(_ new: Item, fast quickly: Bool) {
        fast = quickly
        let layer = VideoLayer() // a new one each time, the old player may still be drawing on its own
        self.layer = layer
        let size = max(UIScreen.main.nativeBounds.width, UIScreen.main.nativeBounds.height)
        // The player never learns about a new size, for example when the phone turns. So it always fills one canvas,
        // and the display stretches that to the right shape and size, which costs next to nothing.
        let canvas = CGSize(width: min(size, 1920), height: (min(size, 1920) * 9 / 16).rounded())
        layer.contentsScale = 1
        layer.bounds = CGRect(origin: .zero, size: canvas)
        layer.drawableSize = canvas
        layer.framebufferOnly = true
        layer.backgroundColor = UIColor.black.cgColor
        var options = [("config", "no"), ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"), ("hwdec", "videotoolbox"), ("profile", "fast"),
                       ("keepaspect", "no"), ("osd-level", "0"), ("sid", "no"), ("sub-auto", "no"), ("idle", "yes"), ("keep-open", "yes"),
                       ("user-agent", new.headers["User-Agent"] ?? agent), ("cache", "yes"), ("demuxer-max-bytes", "96MiB"), ("demuxer-max-back-bytes", "48MiB"),
                       ("demuxer-readahead-secs", "60"), ("network-timeout", "30"), ("cache-pause-initial", new.isLocal ? "no" : "yes"), ("cache-pause-wait", "3"), ("vd-lavc-dr", "yes"), ("audio-channels", "stereo")]
        if quickly { options += [("profile", "low-latency"), ("cache", "no"), ("demuxer-readahead-secs", "0.5"), ("audio-buffer", "0.15")] }
        if let r = new.headers["Referer"] { options.append(("referrer", r)) }
        let saved = UserDefaults.standard.double(forKey: "at.\(new.key)")
        if saved > 20 && !new.fromBuffer { options.append(("start", "\(saved - 3)")) }
        guard let m = MPV(options, wid: UnsafeRawPointer(Unmanaged.passUnretained(layer).toOpaque())) else { problem = "The player did not start."; return }
        mpv = m
        Log.write("open \(new.isLocal ? "file" : new.isYouTube ? "YouTube" : "stream"), screen \(Int(size))")
        apply()
        m.command(["loadfile", new.url], wait: false)
        var added = false, tick = 0
        let tryBars = CommandLine.arguments.contains("-try-bars") // only for the check
        if new.courier != nil { beat = Task { [weak self] in if let u = URL(string: new.url) { await self?.glance(at: new, u) } } }
        else if new.isLocal { beat = Task { [weak self] in await self?.scout(new) } }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1, leeway: .milliseconds(20))
        t.setEventHandler { [weak self] in
            while let e = mpv_wait_event(m.handle, 0)?.pointee, e.event_id != MPV_EVENT_NONE {
                if e.event_id == MPV_EVENT_FILE_LOADED, let a = new.audio, !added { added = true; m.command(["audio-add", a, "select"], wait: false) }
                if e.event_id == MPV_EVENT_END_FILE {
                    let end = e.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                    if end.reason == MPV_END_FILE_REASON_ERROR {
                        let why = String(cString: mpv_error_string(end.error))
                        Task { @MainActor in self?.failed(why, m) }
                    }
                }
            }
            tick += 1
            let now = m.num("time-pos")
            guard tick % 5 == 1 else { Task { @MainActor in if self?.mpv === m { self?.time = now } }; return }
            let length = m.num("duration"), shape = m.num("video-params/aspect"), waits = m.flag("paused-for-cache") || m.flag("seeking") || m.str("time-pos").isEmpty, eof = m.flag("eof-reached")
            let blank = (new.isYouTube || new.fromBuffer) && now > 1 && !waits && m.num("estimated-vf-fps") == 0 && m.num("video-out-params/w") == 0
            let own = m.str("sub-text")
            if tick % 50 == 1 { let n = Int(m.num("frame-drop-count") + m.num("decoder-frame-drop-count")); Task { @MainActor in if self?.mpv === m { self?.count(dropped: n) } } }
            if tryBars, tick % 20 == 11, !waits { let b = m.bars(); Task { @MainActor in if self?.mpv === m { self?.noticed(b) } } }
            let raw = tick % 20 == 1 ? m.json("track-list") as? [[String: Any]] : nil
            func tracks(_ type: String) -> [AudioTrack]? {
                raw?.filter { $0["type"] as? String == type }.map { t in
                    let lang = t["lang"] as? String ?? "", id = t["id"] as? Int ?? 1
                    return AudioTrack(id: id, name: (t["title"] as? String) ?? Languages.name(lang) ?? "Track \(id)", lang: lang, selected: t["selected"] as? Bool ?? false,
                                      picture: ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle"].contains(t["codec"] as? String ?? ""))
                }
            }
            let sounds = tracks("audio"), subs = tracks("sub")
            Task { @MainActor in
                guard let self, self.mpv === m else { return }
                self.time = now
                if self.duration != length { self.duration = length }
                if abs(self.aspect - shape) > 0.01, shape > 0 { self.aspect = shape }
                if self.buffering != waits { self.buffering = waits }
                if self.ended != eof { self.ended = eof }
                // Sound but no picture: take the simpler version.
                self.blind = (shape == 0 || blank) && now > 1 && !waits ? self.blind + 1 : 0
                if self.blind > 8, let b = new.backup {
                    Log.write("no picture, using the simpler version")
                    var simple = new
                    simple.url = b; simple.audio = nil; simple.backup = nil
                    self.replacing?(simple)
                }
                // A television channel with sound but no picture: decode it without the help of the chip.
                if self.blind == 12, new.backup == nil, !self.fast, sounds != nil || !self.audioTracks.isEmpty { Log.write("no picture, decoding in software"); m.set("hwdec", "no") }
                if let sounds, sounds != self.audioTracks { self.audioTracks = sounds }
                if let subs, subs != self.subtitleTracks { self.subtitleTracks = subs }
                if self.ownText != own { self.ownText = own }
            }
        }
        t.resume()
        ticker = t
    }

    /// Collects what single frames show. Only the last few count, so television adapts when the programme changes.
    private func noticed(_ b: Bars?) {
        guard let b else { return }
        seen = (seen + [b]).suffix(5)
        let new = UserDefaults.standard.object(forKey: "trim") as? Bool == false ? Bars() : Bars.agree(seen)
        if abs(new.x - bars.x) > 0.006 || abs(new.y - bars.y) > 0.006 { bars = new; Log.write(String(format: "black bars: %.1f%% at the sides, %.1f%% above and below", new.x * 100, new.y * 100)) }
    }
    /// The same for a file that Apple's tools cannot read, such as an MKV.
    private func scout(_ new: Item) async {
        try? await Task.sleep(for: .seconds(2)) // the player goes first
        guard !Task.isCancelled, item == new else { return }
        let found = await Task.detached(priority: .utility) { findBars(new.url) }.value
        if Log.testing { Log.write("scout: \(found.map { String(format: "%.3f %.3f", $0.x, $0.y) })") }
        guard !Task.isCancelled, item == new else { return }
        for b in found { noticed(b) }
    }
    /// Looks at a few pictures of a YouTube video with Apple's tools, apart from the player.
    private func glance(at new: Item, _ u: URL) async {
        try? await Task.sleep(for: .seconds(4)) // the player goes first
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: u, options: u.isFileURL ? nil : ["AVURLAssetOverrideMIMETypeKey": "video/mp4"]))
        maker.maximumSize = CGSize(width: 480, height: 480)
        for part in [0.12, 0.27, 0.41, 0.58, 0.73, 0.86] {
            guard !Task.isCancelled, item == new, duration > 0 else { return }
            guard let picture = try? await maker.image(at: CMTime(seconds: duration * part, preferredTimescale: 600)).image else { continue }
            let w = picture.width, h = picture.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let found = bytes.withUnsafeMutableBytes { raw -> Bars? in
                guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
                c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
                return Bars.look(raw.baseAddress!, width: w, height: h, stride: w * 4)
            }
            if Log.testing { Log.write("glance \(w)x\(h): \(found.map { "\($0.x) \($0.y)" } ?? "too dark")") }
            if !Task.isCancelled, item == new { noticed(found) }
        }
    }
    /// Often at first, rarely later.
    private nonisolated static func dueForBars(_ tick: Int) -> Bool { tick < 120 ? tick % 20 == 10 : tick % 300 == 10 }

    private func failed(_ why: String, _ m: MPV) {
        guard mpv === m else { return }
        Log.write("could not play: \(why)")
        // A channel may refuse for a moment, for example while it still counts the connection of the last one.
        if let now = item, now.fromBuffer, again < 2 {
            again += 1
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if let self, self.mpv === m, self.item == now { m.command(["loadfile", now.url], wait: false) }
            }
            return
        }
        problem = "This video could not be played (\(why))."
    }

    func close() {
        guard let old = item else { return }
        if duration > 60, !old.fromBuffer || direct { UserDefaults.standard.set(ended || time > duration - 30 ? 0 : time, forKey: "at.\(old.key)") }
        beat?.cancel(); beat = nil
        apple?.pause(); apple?.replaceCurrentItem(with: nil); apple = nil
        if let relay { Task { await relay.stop() } }
        relay = nil
        ticker?.cancel(); ticker = nil
        item = nil
        if let m = mpv {
            mpv = nil
            let drawing = layer
            queue.async { m.close(); _ = drawing; DispatchQueue.main.async { old.scoped?.stopAccessingSecurityScopedResource() } }
        } else { old.scoped?.stopAccessingSecurityScopedResource() }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func send(_ args: String...) { mpv?.command(args, wait: false) }
    private func apply() {
        let go = wantsToPlay && !holding && !covered && !background
        if let apple { if go { apple.play() } else { apple.pause() } }
        send("set", "pause", go ? "no" : "yes")
        UIApplication.shared.isIdleTimerDisabled = wantsToPlay && item != nil
    }

    func toggle() {
        if ended { seek(0); wantsToPlay = true } else { wantsToPlay.toggle() }
        apply()
    }
    /// Pauses until the subtitles are ready, without changing what the viewer asked for.
    func hold(_ on: Bool) {
        guard on != holding else { return }
        holding = on
        if on { held = Date() }
        Log.write(on ? String(format: "waiting for subtitles at %.1f", time) : String(format: "going on after %.1f s", Date().timeIntervalSince(held)))
        apply()
    }
    private var held = Date()
    func seek(_ t: Double) {
        var t = max(0, duration > 0 ? min(t, duration - 0.5) : t)
        if relay != nil { t = min(max(t, liveStart + 1), max(liveEnd - 3, liveStart + 1)) }
        time = t; ended = false
        if let media = apple?.currentItem {
            if relay != nil { media.seek(to: Relay.zero + t, completionHandler: nil) } else { apple?.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        }
        send("seek", "\(t)", "absolute+exact")
    }
    func skip(_ by: Double) { seek(time + by) }
    func choose(_ t: AudioTrack) {
        send("set", "aid", "\(t.id)")
        guard let media = apple?.currentItem else { return }
        Task { if let g = try? await media.asset.loadMediaSelectionGroup(for: .audible), g.options.indices.contains(t.id - 1) { media.select(g.options[t.id - 1], in: g) } }
    }

    /// Shows subtitles that came with the video, or nil for Yume's own.
    func useOwn(_ t: AudioTrack?) {
        ownTrack = t?.id
        send("set", "sub-visibility", t?.picture == true ? "yes" : "no") // text is drawn by the app itself
        send("set", "sid", t.map { "\($0.id)" } ?? "no")
    }

    /// Asks mpv something, away from the main thread.
    func ask<T>(_ f: @escaping (MPV) throws -> T) async throws -> T {
        guard let m = mpv else { throw CancellationError() }
        return try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try f(m) }) } }
    }

    /// iOS takes the screen away in the background, so the picture stops there.
    func scene(active: Bool) {
        guard item != nil, background == active else { return }
        background = !active
        send("set", "vid", active ? "auto" : "no")
        if !active { wantsToPlay = false }
        apply()
    }
}

/// Works around drawables that shrink to 1x1 (github.com/mpv-player/mpv/pull/13651).
final class VideoLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1 && newValue.height > 1 { super.drawableSize = newValue } }
    }
    override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread { super.wantsExtendedDynamicRangeContent = newValue } else { DispatchQueue.main.sync { super.wantsExtendedDynamicRangeContent = newValue } }
        }
    }
}

struct VideoView: UIViewRepresentable {
    let layer: CALayer
    final class Host: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            for l in layer.sublayers ?? [] {
                if l is AVPlayerLayer { l.frame = bounds; continue }
                guard l.bounds.width > 0 else { continue }
                l.position = CGPoint(x: bounds.midX, y: bounds.midY)
                l.setAffineTransform(CGAffineTransform(scaleX: bounds.width / l.bounds.width, y: bounds.height / l.bounds.height))
            }
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> Host { let v = Host(); v.isUserInteractionEnabled = false; v.clipsToBounds = true; v.layer.addSublayer(layer); return v }
    func updateUIView(_ v: Host, context: Context) { if layer.superlayer !== v.layer { v.layer.sublayers?.forEach { $0.removeFromSuperlayer() }; v.layer.addSublayer(layer) }; v.setNeedsLayout() }
}

enum YouTubeLink {
    static func id(_ s: String) -> String? {
        guard let u = URLComponents(string: s), let host = u.host?.lowercased() else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        var v: String?
        if host == "youtu.be" { v = parts.first }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            v = u.queryItems?.first { $0.name == "v" }?.value
            if v == nil, parts.count > 1, ["shorts", "live", "embed"].contains(parts[0]) { v = parts[1] }
        }
        return v.flatMap { $0.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil ? $0 : nil }
    }

    /// Finds the picture and the sound of a video. Only formats this phone decodes in hardware, to stay cool.
    static func resolve(_ id: String) async throws -> Item {
        let video = YouTube(videoID: id, methods: [.local])
        let title = (try? await video.metadata)?.title ?? "YouTube"
        // The stream for Apple devices exists for television and for ordinary videos. Only the first is live.
        var stream: Manifest?
        if let u = try? await video.livestreams.first(where: { $0.streamType == .hls })?.url {
            do {
                let m = try await Manifest(u)
                Log.write("YouTube: \(m.live ? "live" : "a video") as a stream, \(m.note)")
                if m.live { return Item(title: title, url: u.absoluteString, key: "live:\(id)") }
                stream = m
            } catch { Log.write("YouTube: \(error.localizedDescription)") }
        }
        let all: [YouTubeKit.Stream]
        do { all = try await video.streams.filter(\.isNativelyPlayable) } catch { if stream == nil { throw error }; all = [] }
        let picture = all.filter { $0.includesVideoTrack && !$0.includesAudioTrack && $0.videoCodec == .avc1 && ($0.videoResolution ?? 0) <= 1080 }.max { ($0.videoResolution ?? 0, $0.bitrate ?? 0) < ($1.videoResolution ?? 0, $1.bitrate ?? 0) }
        let sound = all.filter { $0.includesAudioTrack && !$0.includesVideoTrack && $0.audioCodec == .mp4a }.max { ($0.bitrate ?? 0) < ($1.bitrate ?? 0) }
        let both = all.filter(\.includesVideoAndAudioTrack).max { ($0.videoResolution ?? 0) < ($1.videoResolution ?? 0) }
        Log.write("YouTube: picture \(picture?.videoResolution ?? 0), sound \(sound != nil), simple \(both?.videoResolution ?? 0)")
        var links: [String: URL] = [:]
        if let picture, let sound { try await picture.waitUntilAvailable(); try await sound.waitUntilAvailable(); links["picture"] = picture.url; links["sound"] = sound.url }
        if let both { if links.isEmpty { try await both.waitUntilAvailable() }; links["both"] = both.url }
        return try await item(links, stream, title: title, key: "youtube:\(id)")
    }

    static func item(_ links: [String: URL], _ stream: Manifest? = nil, title: String, key: String) async throws -> Item {
        var ways = stream.map { [$0.address.absoluteString] } ?? []
        guard !links.isEmpty else {
            guard let stream else { throw Failure("YouTube did not give this video to Yume.") }
            return Item(title: title, url: stream.picture ?? stream.address.absoluteString, audio: stream.sound, key: key, ways: ways)
        }
        let courier = Courier(links), base = try await courier.start(), separate = links["picture"] != nil
        if separate, await courier.smooth() { ways.append(base + "main.m3u8") }
        Log.write("YouTube: \(ways.count) ways for Apple's player")
        return Item(title: title, url: base + (separate ? "picture" : "both"), audio: stream?.sound ?? (separate ? base + "sound" : nil), key: key,
                    backup: separate && links["both"] != nil ? base + "both" : nil, ways: ways, courier: courier)
    }
}

enum Languages {
    static let common = ["ja", "ko", "zh", "en", "es", "fr", "de", "it", "pt", "ru", "hi", "ar", "th", "tr", "id", "vi"]
    static func name(_ code: String) -> String? { code.isEmpty ? nil : Locale(identifier: "en").localizedString(forLanguageCode: code) }
}
