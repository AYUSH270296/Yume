import Foundation
import Network

/// A tiny web server that only this phone can reach. It hands streams to the players.
final class LocalServer: @unchecked Sendable {
    struct Source { let type: String; let size: Int; let read: (Range<Int>) async throws -> Data }
    private var listener: NWListener?
    private let answer: (String) async -> Source?
    private let secret = UUID().uuidString // other apps on the phone cannot guess the address
    init(_ answer: @escaping (String) async -> Source?) { self.answer = answer }
    deinit { listener?.cancel() }
    func stop() { listener?.cancel(); listener = nil }

    /// Returns the address to put in front of a name.
    func start() async throws -> String {
        let options = NWParameters.tcp
        options.requiredInterfaceType = .loopback // never visible to the network
        let l = try NWListener(using: options)
        listener = l
        l.newConnectionHandler = { [weak self] c in c.start(queue: .global(qos: .userInitiated)); self?.converse(c, Data()) }
        l.start(queue: .global(qos: .userInitiated))
        for _ in 0 ..< 100 {
            if let p = l.port?.rawValue, p > 0 { return "http://127.0.0.1:\(p)/\(secret)/" }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw Failure("the local server did not start")
    }

    private func converse(_ c: NWConnection, _ before: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, done, error in
            guard let self, error == nil, let d, !d.isEmpty || !done else { c.cancel(); return }
            let all = before + d
            guard let stop = all.range(of: Data("\r\n\r\n".utf8)) else { if all.count < 65536 { self.converse(c, all) } else { c.cancel() }; return }
            let text = String(decoding: all[..<stop.lowerBound], as: UTF8.self), rest = Data(all[stop.upperBound...])
            Task { [weak self] in
                guard let self else { c.cancel(); return }
                if await self.reply(c, text) { self.converse(c, rest) } else { c.cancel() }
            }
        }
    }

    private func reply(_ c: NWConnection, _ request: String) async -> Bool {
        func send(_ d: Data) async -> Bool { await withCheckedContinuation { k in c.send(content: d, completion: .contentProcessed { k.resume(returning: $0 == nil) }) } }
        let lines = request.components(separatedBy: "\r\n") // to Swift these two are one character, so never look for one of them alone
        let words = lines[0].split(separator: " "), path = words.count > 1 ? String(words[1]) : ""
        guard path.hasPrefix("/\(secret)/"), let s = await answer(String(path.dropFirst(secret.count + 2).prefix { $0 != "?" })) else {
            return await send(Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8))
        }
        var from = 0, to = s.size, status = "200 OK", more = ""
        if let line = lines.first(where: { $0.range(of: #"^range: *bytes=\d+-\d*$"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
            let v = line.split(separator: "=").last!.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            from = v[0] ?? 0
            if v.count > 1, let b = v[1] { to = min(b + 1, s.size) }
            guard from < s.size, from < to else { return await send(Data("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(s.size)\r\nContent-Length: 0\r\n\r\n".utf8)) }
            status = "206 Partial Content"; more = "Content-Range: bytes \(from)-\(to - 1)/\(s.size)\r\n"
        }
        guard await send(Data("HTTP/1.1 \(status)\r\nContent-Type: \(s.type)\r\nContent-Length: \(to - from)\r\nAccept-Ranges: bytes\r\nCache-Control: no-cache\r\n\(more)\r\n".utf8)) else { return false }
        if words.first == "HEAD" { return true }
        while from < to {
            let end = min(from + 262_144, to)
            guard let d = try? await s.read(from ..< end), d.count == end - from, await send(d) else { return false }
            from = end
        }
        return true
    }
}

/// Fetches videos from sites that dislike endless downloads: in portions, several ahead, and again when one fails.
actor Courier {
    private let links: [String: URL]
    private var sizes: [String: Int] = [:]
    private var portions: [String: Task<Data, Error>] = [:], order: [String] = []
    private var server: LocalServer?
    private static let portion = 1 << 20
    private(set) var refused = 0

    init(_ links: [String: URL]) { self.links = links }

    func start() async throws -> String {
        let s = LocalServer { [weak self] name in await self?.source(name) }
        server = s
        return try await s.start()
    }

    private var tables: [String: PartTable] = [:]
    private func table(_ name: String) async throws -> PartTable {
        if let t = tables[name] { return t }
        guard let s = await source(name) else { throw Failure("no \(name)") }
        guard let t = PartTable(try await s.read(0 ..< min(Self.portion, s.size))) else { throw Failure("the \(name) has no table") }
        Log.write("courier: \(name) \(t.codec ?? ""), \(t.parts.count) parts, \(t.speed / 1000) kbit/s")
        tables[name] = t
        return t
    }
    /// True when picture and sound can go to Apple's player as one stream.
    func smooth() async -> Bool {
        do { _ = try await (table("picture"), table("sound")); return true } catch { Log.write("courier: \(error.localizedDescription)"); return false }
    }

    private func source(_ file: String) async -> LocalServer.Source? {
        if file.hasSuffix(".m3u8") {
            let name = String(file.dropLast(5))
            guard let text = try? await (name == "main" ? PartTable.main(picture: table("picture"), sound: table("sound")) : table(name).playlist(name + ".mp4")) else { return nil }
            let d = Data(text.utf8)
            return LocalServer.Source(type: "application/vnd.apple.mpegurl", size: d.count) { d.subdata(in: $0) }
        }
        let name = file.hasSuffix(".mp4") ? String(file.dropLast(4)) : file
        guard let u = links[name] else { return nil }
        if sizes[name] == nil {
            if let n = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "clen" })?.value.flatMap({ Int($0) }) { sizes[name] = n
            } else if let (_, r) = try? await URLSession.shared.data(for: request(u, 0 ..< 1)), let h = r as? HTTPURLResponse, let all = h.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last { sizes[name] = Int(all) }
        }
        guard let size = sizes[name] else { Log.write("courier: \(name) has no size"); return nil }
        return LocalServer.Source(type: name.hasPrefix("sound") ? "audio/mp4" : "video/mp4", size: size) { [weak self] r in
            guard let self else { throw CancellationError() }
            return try await self.read(name, r, size)
        }
    }

    private nonisolated func request(_ u: URL, _ r: Range<Int>) -> URLRequest {
        var q = URLRequest(url: u, timeoutInterval: 15)
        q.setValue("bytes=\(r.lowerBound)-\(r.upperBound - 1)", forHTTPHeaderField: "Range")
        return q
    }

    private func read(_ name: String, _ r: Range<Int>, _ size: Int) async throws -> Data {
        var out = Data()
        var at = r.lowerBound
        while at < r.upperBound {
            let n = at / Self.portion
            for k in 1 ... 4 where (n + k) * Self.portion < size { _ = get(name, n + k, size) }
            let d: Data
            do { d = try await get(name, n, size).value } catch { portions["\(name)#\(n)"] = nil; throw error }
            let a = at - n * Self.portion, b = min(d.count, r.upperBound - n * Self.portion)
            guard a < b else { throw Failure("short answer") }
            out += d.subdata(in: a ..< b)
            at += b - a
        }
        return out
    }

    private func get(_ name: String, _ n: Int, _ size: Int) -> Task<Data, Error> {
        let key = "\(name)#\(n)"
        if let t = portions[key] { return t }
        let q = request(links[name]!, n * Self.portion ..< min((n + 1) * Self.portion, size))
        let t = Task.detached(priority: .userInitiated) { [weak self] () throws -> Data in
            var last: Error = Failure("no answer")
            for attempt in 0 ..< 4 {
                do {
                    let (d, r) = try await URLSession.shared.data(for: q)
                    let code = (r as? HTTPURLResponse)?.statusCode ?? 0
                    if code == 206 || code == 200 { return d }
                    last = Failure("answer \(code)")
                    if attempt == 0 { Log.write("courier: \(key) \(code)"); await self?.count() }
                } catch { last = error }
                try await Task.sleep(for: .milliseconds(300 << attempt))
            }
            throw last
        }
        portions[key] = t; order.append(key)
        while order.count > 32 { portions[order.removeFirst()] = nil }
        return t
    }
    private func count() { refused += 1 }
}
