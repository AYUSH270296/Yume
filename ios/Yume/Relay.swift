import CommonCrypto
import Foundation

/// Receives a live channel once, and passes it on inside the phone: to Apple's player as a tidy HLS stream, and to the
/// subtitles as sound. Raw TS channels are cut into pieces on the way. One connection is enough for both.
actor Relay {
    struct Part { let n: Int; let start, length: Double; let file: URL; let fresh: Bool } // fresh: the clock of the channel jumped before it
    static let keep = 180.0 // seconds one can go back

    private let source: URL
    private let headers: [String: String]
    private let folder = FileManager.default.temporaryDirectory.appending(path: "relay-\(UUID().uuidString)")
    private var parts: [Part] = []
    private var header: URL? // the start of fMP4 streams
    private var kind = "ts"
    private var end = 0.0, count = 0
    private var server: LocalServer?
    private var work: Task<Void, Never>?
    private(set) var problem: String?
    private var behind = 0.0, raw = false
    private var checked = false // whether Apple's player knows the kinds of picture and sound
    private var seen = -1, keys: [URL: Data] = [:]
    /// Our own clock: second 0 of the channel is this moment.
    static let zero = Date(timeIntervalSince1970: 1_700_000_000)

    init(_ link: String, headers: [String: String]) throws {
        guard let u = URL(string: link), ["http", "https"].contains(u.scheme?.lowercased()) else { throw Failure("not a web stream") }
        source = u
        var h = headers
        if h["User-Agent"] == nil { h["User-Agent"] = agent }
        self.headers = h
    }

    var span: (from: Double, to: Double) { (parts.first?.start ?? 0, end) }

    /// Starts receiving. Returns the local address once there is enough to play, or throws if Apple's player cannot handle the channel.
    func start(behind: Double) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.behind = behind
        // One connection for everything: many services refuse a second one, even right after the first.
        var line = Chunks.open(request(source)), head = Data(), playlist = false
        for attempt in 1 ... 4 {
            head = Data()
            for try await chunk in line.stream {
                if line.status >= 400 { break }
                head.append(chunk)
                playlist = String(decoding: head.prefix(16), as: UTF8.self).contains("#EXTM3U")
                if playlist ? head.count > 5_000_000 : head.count >= 1024 { break } // a playlist is read to its end
            }
            if line.status < 400 { break }
            // After a change of channel the service may still count the old connection for a moment.
            Log.write("relay: the server answered with error \(line.status)")
            if attempt == 4 || line.status == 404 { throw Failure("the server answered with error \(line.status)") }
            try await Task.sleep(for: .seconds(Double(attempt) * 0.8))
            line = Chunks.open(request(source))
        }
        if playlist {
            try await follow(String(decoding: head, as: UTF8.self), line.reply?.url ?? source)
        } else if TS.offset(head) != nil {
            raw = true
            receive(head, line)
        } else {
            throw Failure(head.isEmpty ? "nothing arrived" : "neither HLS nor TS")
        }
        let local = LocalServer { [weak self] name in await self?.answer(name) }
        server = local
        let base = try await local.start()
        for _ in 0 ..< 200 { // up to 20 seconds
            if let problem { stop(); throw Failure(problem) }
            if end - (parts.first?.start ?? 0) >= min(behind, raw ? 8 : 12), parts.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !parts.isEmpty else { stop(); throw Failure("nothing arrived") }
        return URL(string: base + "live.m3u8")!
    }

    func stop() {
        work?.cancel(); server?.stop(); server = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func request(_ u: URL) -> URLRequest {
        var r = URLRequest(url: u, timeoutInterval: 20)
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        return r
    }

    private func fetch(_ u: URL, range: String? = nil) async throws -> (Data, URL) {
        var last: Error = Failure("no answer")
        for attempt in 0 ..< 3 {
            do {
                var r = request(u)
                if let range { r.setValue("bytes=\(range)", forHTTPHeaderField: "Range") }
                let (d, reply) = try await URLSession.shared.data(for: r)
                if let h = reply as? HTTPURLResponse, h.statusCode >= 400 { throw Failure("the server answered with error \(h.statusCode)") }
                return (d, reply.url ?? u)
            } catch { last = error; try await Task.sleep(for: .milliseconds(400 * (attempt + 1))) }
        }
        throw last
    }

    // MARK: HLS

    private func attribute(_ line: String, _ name: String) -> String? {
        guard let r = line.range(of: "(?<=[:,])\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return line[r].dropFirst(name.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    private func follow(_ first: String, _ from: URL) async throws {
        var text = first, address = from
        if text.contains("#EXT-X-STREAM-INF") {
            // The sharpest picture up to 1080 lines; more would only warm the phone.
            let lines = text.split(whereSeparator: \.isNewline).map(String.init)
            var best: (score: Int, url: String, line: String)?
            for (i, l) in lines.enumerated() where l.hasPrefix("#EXT-X-STREAM-INF") {
                guard let next = lines[(i + 1)...].first(where: { !$0.hasPrefix("#") }) else { continue }
                let height = attribute(l, "RESOLUTION").flatMap { Int($0.split(separator: "x").last ?? "") } ?? 0
                let score = (height > 1080 ? -height : height) * 1000 + (Int(attribute(l, "BANDWIDTH") ?? "") ?? 0) / 100_000
                if best == nil || score > best!.score { best = (score, next, l) }
            }
            guard let best, let u = URL(string: best.url, relativeTo: address) else { throw Failure("empty channel") }
            if let group = attribute(best.line, "AUDIO"), lines.contains(where: { $0.hasPrefix("#EXT-X-MEDIA") && attribute($0, "GROUP-ID") == group && attribute($0, "URI") != nil }) {
                throw Failure("sound and picture come separately") // mpv handles these
            }
            let (d, real) = try await fetch(u)
            text = String(decoding: d, as: UTF8.self); address = real
        }
        guard text.contains("#EXTINF") else { throw Failure("empty channel") }
        if text.contains("#EXT-X-ENDLIST") { throw Failure("not live") }
        if text.contains("METHOD=SAMPLE-AES") { throw Failure("protected channel") }
        work = Task { [weak self] in
            var text = text, misses = 0
            while !Task.isCancelled {
                guard let self else { return }
                let began = Date()
                do {
                    try await self.take(text, address)
                    misses = 0
                } catch let e as Unknown { await self.fail(e.what); return
                } catch { misses += 1; Log.write("relay: \(error.localizedDescription)") }
                if misses > 8 { await self.fail("the channel stopped"); return }
                let every = Double(text.range(of: "#EXT-X-TARGETDURATION:").flatMap { Int(text[$0.upperBound...].prefix { $0.isNumber }) } ?? 6)
                try? await Task.sleep(for: .seconds(max(0.5, min(every, 8) / 2 - Date().timeIntervalSince(began))))
                if let (d, _) = try? await self.fetch(address) { text = String(decoding: d, as: UTF8.self) } else { misses += 1 }
            }
        }
    }

    private func fail(_ s: String) { if problem == nil { problem = s } }

    /// Downloads what is new in a playlist.
    private func take(_ text: String, _ base: URL) async throws {
        var n = 0, length = 0.0, fresh = false, key: (URL, String?)?, map: String?, mapRange: String?, range: String?, at = 0
        var list: [(n: Int, length: Double, url: URL, fresh: Bool, key: (URL, String?)?, range: String?)] = []
        for l in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if l.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") { n = Int(l.dropFirst(22)) ?? 0
            } else if l.hasPrefix("#EXTINF:") { length = Double(l.dropFirst(8).prefix { $0 != "," }) ?? 0
            } else if l.hasPrefix("#EXT-X-DISCONTINUITY") && !l.hasPrefix("#EXT-X-DISCONTINUITY-") { fresh = true
            } else if l.hasPrefix("#EXT-X-KEY:") {
                key = attribute(l, "METHOD") == "AES-128" ? attribute(l, "URI").flatMap { URL(string: $0, relativeTo: base) }.map { ($0, attribute(l, "IV")) } : nil
            } else if l.hasPrefix("#EXT-X-MAP:") { map = attribute(l, "URI"); mapRange = attribute(l, "BYTERANGE").map(span(of:))
            } else if l.hasPrefix("#EXT-X-BYTERANGE:") {
                let v = l.dropFirst(17).split(separator: "@").compactMap { Int($0) }
                if v.count > 1 { at = v[1] }
                if let size = v.first { range = "\(at)-\(at + size - 1)"; at += size }
            } else if !l.hasPrefix("#"), !l.isEmpty, let u = URL(string: l, relativeTo: base) {
                list.append((n, length, u, fresh, key, range))
                n += 1; fresh = false; range = nil
            }
        }
        if let map, header == nil, let u = URL(string: map, relativeTo: base) {
            let f = folder.appending(path: "head.mp4")
            try await fetch(u, range: mapRange).0.write(to: f)
            header = f; kind = "m4s"
        }
        if let last = list.last, last.n < seen - 50 { seen = -1 } // the channel started counting again
        if seen < 0 { list = Array(list.suffix(8)) } // enough for a good start
        for p in list where p.n > seen {
            try Task.checkCancellation()
            var d = try await fetch(p.url, range: p.range).0
            if let (u, iv) = p.key {
                if keys[u] == nil { keys[u] = try await fetch(u).0 }
                d = try Self.decrypt(d, key: keys[u]!, iv: iv, n: p.n)
            }
            if !checked { checked = true; if kind == "ts" { try TS.check(d) } }
            let gap = seen >= 0 && p.n > seen + 1
            seen = p.n
            try add(d, length: p.length, fresh: p.fresh || gap)
        }
    }

    private func span(of r: String) -> String {
        let v = r.split(separator: "@").compactMap { Int($0) }, from = v.count > 1 ? v[1] : 0
        return "\(from)-\(from + (v.first ?? 1) - 1)"
    }

    private static func decrypt(_ d: Data, key: Data, iv: String?, n: Int) throws -> Data {
        var v = [UInt8](repeating: 0, count: 16)
        if let hex = iv?.dropFirst(2) {
            let digits = String(repeating: "0", count: max(0, 32 - hex.count)) + hex
            for i in 0 ..< 16 { v[i] = UInt8(digits.dropFirst(i * 2).prefix(2), radix: 16) ?? 0 }
        } else { for i in 0 ..< 8 { v[15 - i] = UInt8(truncatingIfNeeded: n >> (8 * i)) } }
        var out = [UInt8](repeating: 0, count: d.count + 16), size = 0
        let r = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), [UInt8](key), key.count, v, [UInt8](d), d.count, &out, out.count, &size)
        guard r == kCCSuccess else { throw Failure("the channel could not be unlocked") }
        return Data(out[0 ..< size])
    }

    private func add(_ d: Data, length: Double, fresh: Bool) throws {
        let f = folder.appending(path: "\(count).\(kind)")
        try d.write(to: f)
        parts.append(Part(n: count, start: end, length: length, file: f, fresh: fresh))
        count += 1
        end += length
        while let p = parts.first, p.start + p.length < end - Self.keep { try? FileManager.default.removeItem(at: p.file); parts.removeFirst() }
    }

    // MARK: TS

    private func receive(_ head: Data, _ open: Chunks.Line) {
        let request = request(source)
        work = Task { [weak self] in
            var tries = 0, head = head, line: Chunks.Line? = open
            while !Task.isCancelled, tries < 8 {
                let cutter = TS(), now = line ?? Chunks.open(request)
                line = nil
                do {
                    for piece in try cutter.feed(head) { try await self?.add(piece.data, length: piece.length, fresh: false) }
                    head = Data()
                    for try await chunk in now.stream {
                        guard let self else { return }
                        for piece in try cutter.feed(chunk) { try await self.add(piece.data, length: piece.length, fresh: piece.first && tries > 0); tries = min(tries, 1) }
                    }
                    if now.status >= 400 { Log.write("relay: the server answered with error \(now.status)") }
                } catch let e as Unknown { await self?.fail(e.what); return
                } catch let e as Failure { await self?.fail(e.localizedDescription); return
                } catch { Log.write("relay: \(error.localizedDescription)") }
                tries += 1 // the connection ended: ask again
                try? await Task.sleep(for: .seconds(Double(tries) * 0.7))
            }
            if !Task.isCancelled { await self?.fail("the channel stopped") }
        }
    }

    // MARK: Sound

    /// The sound of a stretch, for the subtitles.
    func samples(_ from: Double, _ to: Double) async throws -> [Float] {
        let need = parts.filter { $0.start + $0.length > from && $0.start < to }
        guard let first = need.first else { throw Failure("this part is gone") }
        var all = try header.map { try Data(contentsOf: $0) } ?? Data()
        for p in need { all += try Data(contentsOf: p.file) }
        let f = folder.appending(path: "listen-\(UUID().uuidString).\(kind == "ts" ? "ts" : "mp4")")
        try all.write(to: f)
        defer { try? FileManager.default.removeItem(at: f) }
        let pcm = try await Task.detached(priority: .userInitiated) { try decode(f.path) }.value
        let i = min(max(0, Int((from - first.start) * Double(rate))), pcm.count), j = min(max(i, Int((to - first.start) * Double(rate))), pcm.count)
        return pcm[i ..< j].map { Float($0) / 32768 }
    }

    // MARK: Passing on

    private func playlist() -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var s = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:\(Int((parts.map(\.length).max() ?? 6).rounded(.up)))\n#EXT-X-MEDIA-SEQUENCE:\(parts.first?.n ?? 0)\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-START:TIME-OFFSET=-\(String(format: "%.1f", min(behind, max(1, end - (parts.first?.start ?? 0) - 0.5))))\n"
        if header != nil { s += "#EXT-X-MAP:URI=\"head.mp4\"\n" }
        for p in parts {
            if p.fresh { s += "#EXT-X-DISCONTINUITY\n" }
            s += "#EXT-X-PROGRAM-DATE-TIME:\(format.string(from: Self.zero + p.start))\n#EXTINF:\(String(format: "%.3f", p.length)),\n\(p.n).\(kind)\n"
        }
        return s
    }

    private func answer(_ name: String) -> LocalServer.Source? {
        func whole(_ d: Data, _ type: String) -> LocalServer.Source { LocalServer.Source(type: type, size: d.count) { d.subdata(in: $0) } }
        if name == "live.m3u8" { return whole(Data(playlist().utf8), "application/vnd.apple.mpegurl") }
        if name == "head.mp4", let header, let d = try? Data(contentsOf: header) { return whole(d, "video/mp4") }
        guard let p = parts.first(where: { "\($0.n).\(kind)" == name }), let d = try? Data(contentsOf: p.file) else { return nil }
        return whole(d, kind == "ts" ? "video/mp2t" : "video/iso.segment")
    }
}

/// A kind of picture or sound that Apple's player does not know. Trying again will not help.
struct Unknown: Error { let what: String }

/// Bytes as they arrive, in chunks.
final class Chunks: NSObject, URLSessionDataDelegate {
    final class Line: @unchecked Sendable {
        var status: Int { (reply as? HTTPURLResponse)?.statusCode ?? 0 }
        fileprivate(set) var reply: URLResponse?; fileprivate(set) var stream: AsyncThrowingStream<Data, Error>! }
    private let out: AsyncThrowingStream<Data, Error>.Continuation
    private weak var line: Line?
    private init(_ c: AsyncThrowingStream<Data, Error>.Continuation, _ l: Line) { out = c; line = l }
    static func open(_ r: URLRequest) -> Line {
        let line = Line()
        line.stream = AsyncThrowingStream { c in
            let s = URLSession(configuration: .ephemeral, delegate: Chunks(c, line), delegateQueue: nil)
            let t = s.dataTask(with: r)
            c.onTermination = { _ in t.cancel(); s.invalidateAndCancel() }
            t.resume()
        }
        return line
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        line?.reply = response
        completionHandler(.allow)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { out.yield(data) }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { if let e { out.finish(throwing: e) } else { out.finish() } }
}

/// Cuts a raw TS channel into pieces that each start with a complete picture.
final class TS {
    struct Piece { let data: Data; let length: Double; let first: Bool }
    private var rest = [UInt8](), now = [UInt8](), pat = [UInt8](), pmt = [UInt8]()
    private var pmtID = -1, video = -1, sort: UInt8 = 0
    private var began: Double?, latest = 0.0, first = true, packets = 0

    static func offset(_ d: Data) -> Int? {
        let b = [UInt8](d.prefix(1024))
        return (0 ..< 188).first { i in stride(from: i, to: b.count, by: 188).allSatisfy { b[$0] == 0x47 } && b.count > i + 188 }
    }

    /// Looks into a piece of an HLS channel. Throws when Apple's player would show no picture or give no sound.
    static func check(_ d: Data) throws { _ = try TS().feed(d.prefix(400_000)) }

    func feed(_ d: Data) throws -> [Piece] {
        rest += d
        var out: [Piece] = [], i = 0
        while i + 188 <= rest.count {
            if rest[i] != 0x47 { i += 1; continue }
            let p = Array(rest[i ..< i + 188])
            i += 188
            if let piece = try packet(p) { out.append(piece) }
        }
        rest.removeFirst(i)
        return out
    }

    private func packet(_ p: [UInt8]) throws -> Piece? {
        packets += 1
        let id = Int(p[1] & 0x1F) << 8 | Int(p[2]), starts = p[1] & 0x40 != 0, adaptation = p[3] & 0x20 != 0
        let body = adaptation ? 5 + Int(p[4]) : 4
        var piece: Piece?
        if id == 0 {
            pat = p
            if starts, body < 170 { // the first programme
                let t = body + 1 + Int(p[body]) + 8
                if t + 3 < 188 { var k = t; if Int(p[k]) << 8 | Int(p[k + 1]) == 0, k + 7 < 188 { k += 4 }; pmtID = Int(p[k + 2] & 0x1F) << 8 | Int(p[k + 3]) }
            }
        } else if id == pmtID {
            pmt = p
            if starts, video < 0, body < 170 {
                let t = body + 1 + Int(p[body]), size = Int(p[t + 1] & 0x0F) << 8 | Int(p[t + 2])
                var k = t + 12 + (Int(p[t + 10] & 0x0F) << 8 | Int(p[t + 11]))
                var sounds: Set<UInt8> = []
                while k + 4 < min(188, t + 3 + size - 4) {
                    if [0x1B, 0x24].contains(p[k]) { sort = p[k]; video = Int(p[k + 1] & 0x1F) << 8 | Int(p[k + 2]) }
                    if [0x03, 0x04, 0x06, 0x0F, 0x11, 0x81, 0x87].contains(p[k]) { sounds.insert(p[k]) }
                    // In this packaging Apple's player knows H.264 only. Of HEVC and MPEG-2 channels it plays nothing but the sound.
                    if [0x01, 0x02, 0x10, 0x24, 0x33, 0x42, 0xD1, 0xEA].contains(p[k]) { throw Unknown(what: String(format: "Apple's player does not know this kind of picture, %02x", p[k])) }
                    k += 5 + (Int(p[k + 3] & 0x0F) << 8 | Int(p[k + 4]))
                }
                if !sounds.isEmpty, sounds.isDisjoint(with: [0x0F, 0x81, 0x87]) { throw Unknown(what: "Apple's player does not know this kind of sound, " + sounds.map { String(format: "%02x", $0) }.joined(separator: " ")) }
                if video >= 0 { Log.write("channel: picture \(String(sort, radix: 16)), sound \(sounds.map { String($0, radix: 16) }.joined(separator: " "))") }
            }
        } else if id == video, starts, body + 14 < 188, p[body] == 0, p[body + 1] == 0, p[body + 2] == 1, p[body + 7] & 0x80 != 0 {
            let q = body + 9
            var ticks = UInt64(p[q] >> 1 & 7)
            ticks = ticks << 8 | UInt64(p[q + 1])
            ticks = ticks << 7 | UInt64(p[q + 2] >> 1)
            ticks = ticks << 8 | UInt64(p[q + 3])
            ticks = ticks << 7 | UInt64(p[q + 4] >> 1)
            let t = Double(ticks) / 90000
            if whole(p, body + 9 + Int(p[body + 8])) || (adaptation && p[4] > 0 && p[5] & 0x40 != 0) {
                if let b = began {
                    let length = t - b
                    if length < 0 || length > 30 { // the clock jumped
                        piece = Piece(data: Data(now), length: max(0.5, latest - b), first: first); first = false; begin(t)
                    } else if length >= 3.5 { piece = Piece(data: Data(now), length: length, first: first); first = false; begin(t) }
                } else { begin(t) }
            }
            latest = max(latest, t)
        }
        if packets > 40_000, video < 0 { throw Failure("no picture found") }
        if packets > 400_000, began == nil { throw Failure("no complete picture found") }
        if began != nil { now += p }
        return piece
    }

    private func begin(_ t: Double) { began = t; latest = t; now = pat + pmt }

    /// Does a complete picture begin here?
    private func whole(_ p: [UInt8], _ from: Int) -> Bool {
        var k = from
        while k + 4 < 188 {
            if p[k] == 0, p[k + 1] == 0, p[k + 2] == 1 {
                let n = sort == 0x1B ? p[k + 3] & 0x1F : p[k + 3] >> 1 & 0x3F
                if sort == 0x1B ? n == 7 || n == 5 : n == 32 || n == 33 || (16 ... 21).contains(n) { return true }
                k += 3
            } else { k += 1 }
        }
        return false
    }
}
