import Foundation

/// YouTube sends picture and sound as two separate files. Both begin with a table of their parts. With that table
/// they can be described as a stream that Apple's player understands, which is the coolest way to play them.
struct PartTable {
    private(set) var head = 0 // the first bytes, which the player needs once
    private(set) var parts: [(at: Int, size: Int, seconds: Double)] = []
    private(set) var codec: String?

    /// `d` is the beginning of the file. Returns nil when there is no table in it.
    init?(_ data: Data) {
        let d = [UInt8](data)
        func n(_ at: Int, _ bytes: Int = 4) -> Int { at >= 0 && at + bytes <= d.count ? d[at ..< at + bytes].reduce(0) { ($0 & 0xFF_FFFF_FFFF_FFFF) << 8 | Int($1) } : 0 }
        var at = 0
        while at + 16 <= d.count {
            var size = n(at)
            if size == 1 { size = n(at + 8, 8) }
            guard size >= 8, size < 1 << 40 else { return nil }
            switch n(at + 4) {
            case 0x6D6F_6F76: // moov
                head = at + size
                if head <= d.count, let r = data.range(of: Data("avcC".utf8)), n(data.distance(from: data.startIndex, to: r.upperBound), 1) == 1 {
                    let p = data.distance(from: data.startIndex, to: r.upperBound)
                    codec = String(format: "avc1.%02x%02x%02x", n(p + 1, 1), n(p + 2, 1), n(p + 3, 1))
                }
            case 0x7369_6478: // sidx
                let wide = n(at + 8, 1) == 0 ? 4 : 8, scale = Double(n(at + 16))
                var p = at + 20 + wide, offset = at + size + n(p, wide)
                p += wide + 2
                let count = n(p, 2)
                p += 2
                guard head > 0, scale > 0, count > 0, p + count * 12 <= d.count else { return nil }
                for _ in 0 ..< count {
                    let bytes = n(p), seconds = Double(n(p + 4)) / scale
                    guard bytes > 0, bytes < 1 << 31 else { return nil } // a table of tables
                    parts.append((offset, bytes, seconds))
                    offset += bytes; p += 12
                }
                return
            default: break
            }
            at += size
        }
        return nil
    }

    func playlist(_ file: String) -> String {
        var s = "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:\(Int((parts.map(\.seconds).max() ?? 1).rounded(.up)))\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-MAP:URI=\"\(file)\",BYTERANGE=\"\(head)@0\"\n"
        for p in parts { s += String(format: "#EXTINF:%.5f,\n", p.seconds) + "#EXT-X-BYTERANGE:\(p.size)@\(p.at)\n\(file)\n" }
        return s + "#EXT-X-ENDLIST\n"
    }

    /// The busiest moment, in bits per second.
    var speed: Int { Int(parts.map { Double($0.size) * 8 / max($0.seconds, 0.5) }.max() ?? 0) }

    static func main(picture: PartTable, sound: PartTable) -> String {
        "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"sound\",NAME=\"Sound\",DEFAULT=YES,AUTOSELECT=YES,URI=\"sound.m3u8\"\n"
            + "#EXT-X-STREAM-INF:BANDWIDTH=\(picture.speed + sound.speed),AUDIO=\"sound\"" + (picture.codec.map { ",CODECS=\"\($0),mp4a.40.2\"" } ?? "") + "\npicture.m3u8\n"
    }
}
