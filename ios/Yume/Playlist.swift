import Foundation

struct Channel: Codable, Identifiable, Hashable {
    var id: String { group + name + url }
    var name = "", group = "", url = "", agent = "", referrer = ""
    var item: Item {
        var h: [String: String] = [:]
        if !agent.isEmpty { h["User-Agent"] = agent }
        if !referrer.isEmpty { h["Referer"] = referrer }
        return Item(title: name, group: group, url: url, key: "stream:" + url, headers: h)
    }
}

enum Playlist {
    static func parse(_ text: String) -> [Channel] {
        var list: [Channel] = [], c = Channel()
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{feff}")))
            if line.hasPrefix("#EXTINF") {
                // The name follows the first comma outside quotes.
                var quoted = false, name = ""
                for (i, ch) in zip(line.indices, line) {
                    if ch == "\"" { quoted.toggle() }
                    if ch == "," && !quoted { name = String(line[line.index(after: i)...]); break }
                }
                c.name = name.trimmingCharacters(in: .whitespaces)
                if let r = line.range(of: #"group-title="[^"]*""#, options: .regularExpression) { c.group = String(line[r].dropFirst(13).dropLast()) }
            } else if line.hasPrefix("#EXTGRP:") { c.group = line.dropFirst(8).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#EXTVLCOPT:http-user-agent=") { c.agent = String(line.dropFirst(27))
            } else if line.hasPrefix("#EXTVLCOPT:http-referrer=") { c.referrer = String(line.dropFirst(25))
            } else if !line.isEmpty && !line.hasPrefix("#") {
                // Only network streams: a downloaded list must not open files on the phone.
                if let r = line.range(of: "://"), line[..<r.lowerBound].lowercased() != "file" {
                    c.url = line
                    if c.name.isEmpty { c.name = line }
                    if c.group.isEmpty { c.group = "Other" }
                    list.append(c)
                }
                c = Channel()
            }
        }
        return list
    }

    /// Tells a list of channels from the manifest of a single stream.
    static func isList(_ t: String) -> Bool { t.contains("#EXTINF") && !t.contains("#EXT-X-TARGETDURATION") && !t.contains("#EXT-X-STREAM-INF") }

    /// The channels behind a link, or nil if it is a video or stream.
    static func fetch(_ link: String) async throws -> [Channel]? {
        guard let u = URL(string: link), ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        var r = URLRequest(url: u, timeoutInterval: 60)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        let (bytes, reply) = try await URLSession.shared.bytes(for: r)
        if let h = reply as? HTTPURLResponse, h.statusCode >= 400 { throw Failure("The server answered with error \(h.statusCode).") }
        var data = Data()
        for try await b in bytes {
            data.append(b)
            if data.count == 64, !String(decoding: data, as: UTF8.self).contains("#EXT") { bytes.task.cancel(); return nil }
            if data.count > 60_000_000 { break }
        }
        let text = String(decoding: data, as: UTF8.self)
        return isList(text) ? parse(text) : nil
    }

    private static let file = URL.applicationSupportDirectory.appending(path: "channels.json")
    static func load() -> [Channel] { (try? JSONDecoder().decode([Channel].self, from: Data(contentsOf: file))) ?? [] }
    static func save(_ list: [Channel]) {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: file)
    }
}
