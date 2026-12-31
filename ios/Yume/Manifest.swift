import Foundation

/// YouTube offers most videos also as a stream made for Apple devices. This reads what is inside.
struct Manifest {
    let address: URL
    private(set) var live = false
    private(set) var sound: String?   // the sound alone, for the subtitles
    private(set) var picture: String? // the sharpest version that every iPhone decodes in hardware, for mpv
    private(set) var note = ""

    static func attribute(_ line: String, _ name: String) -> String? {
        guard let r = line.range(of: "(?<=[:,])\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return line[r].dropFirst(name.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    private static func text(_ u: URL) async throws -> (String, URL) {
        let (d, r) = try await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 15))
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 || code == 206, let s = String(data: d, encoding: .utf8), s.contains("#EXTM3U") else { throw Failure("the stream answered \(code)") }
        return (s, r.url ?? u)
    }

    init(_ u: URL) async throws {
        address = u
        let (all, base) = try await Self.text(u)
        let lines = all.split(whereSeparator: \.isNewline).map(String.init)
        struct Version { let url, codecs: String; let height, speed: Int; let group: String? }
        let versions = lines.enumerated().compactMap { i, l -> Version? in
            guard l.hasPrefix("#EXT-X-STREAM-INF"), let next = lines[(i + 1)...].first(where: { !$0.hasPrefix("#") }), let v = URL(string: next, relativeTo: base) else { return nil }
            return Version(url: v.absoluteString, codecs: Self.attribute(l, "CODECS") ?? "", height: Self.attribute(l, "RESOLUTION").flatMap { Int($0.split(separator: "x").last ?? "") } ?? 0,
                           speed: Int(Self.attribute(l, "BANDWIDTH") ?? "") ?? 0, group: Self.attribute(l, "AUDIO"))
        }
        guard let smallest = versions.min(by: { $0.speed < $1.speed }) else { live = !Self.finished(all); return }
        let known = versions.filter { $0.codecs.contains("avc1") && $0.height <= 1080 }
        let best = known.max { ($0.height, $0.speed) < ($1.height, $1.speed) }
        picture = best?.url
        let sounds = lines.filter { $0.hasPrefix("#EXT-X-MEDIA") && Self.attribute($0, "TYPE") == "AUDIO" && Self.attribute($0, "URI") != nil }
        let mine = sounds.filter { Self.attribute($0, "GROUP-ID") == (best ?? smallest).group }
        let main = mine.first { Self.attribute($0, "DEFAULT") == "YES" } ?? mine.first ?? sounds.first
        sound = main.flatMap { Self.attribute($0, "URI") }.flatMap { URL(string: $0, relativeTo: base)?.absoluteString } ?? smallest.url
        live = !Self.finished(try await Self.text(URL(string: smallest.url)!).0)
        note = "\(versions.count) versions, up to \(versions.map(\.height).max() ?? 0) lines, \(known.count) for every iPhone, up to \(best?.height ?? 0), \(sounds.count) sounds"
    }

    /// Television never ends, a video does.
    private static func finished(_ s: String) -> Bool { s.contains("#EXT-X-ENDLIST") || s.contains("#EXT-X-PLAYLIST-TYPE:VOD") }
}
