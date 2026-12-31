import AVFoundation
import Libmpv

/// Finds black bars that are part of the video itself, as in old programmes uploaded to a widescreen site.
struct Bars: Equatable {
    var x = 0.0, y = 0.0 // width of the bar on each side, as a part of the picture

    /// Looks at one frame (blue, green, red, one spare byte). Returns nil when the scene is too dark to tell.
    static func look(_ data: UnsafeRawPointer, width: Int, height: Int, stride: Int) -> Bars? {
        guard width > 64, height > 64 else { return nil }
        func light(_ x: Int, _ y: Int) -> Int { let p = data + y * stride + x * 4; return (Int(p.load(as: UInt8.self)) + 2 * Int(p.load(fromByteOffset: 1, as: UInt8.self)) + Int(p.load(fromByteOffset: 2, as: UInt8.self))) / 4 }
        let across = Swift.stride(from: 0, to: width, by: max(1, width / 160)), down = Swift.stride(from: 0, to: height, by: max(1, height / 90))
        var sum = 0, n = 0
        for y in Swift.stride(from: height / 3, to: height * 2 / 3, by: 8) { for x in Swift.stride(from: width / 3, to: width * 2 / 3, by: 8) { sum += light(x, y); n += 1 } }
        guard n > 0, sum / n > 28 else { return nil }
        // A line belongs to a bar when at most one point in fifty is brighter than nearly black.
        func dark(column x: Int) -> Bool { var c = 0, bright = 0; for y in down { c += 1; if light(x, y) > 26 { bright += 1 } }; return bright * 50 <= c }
        func dark(row y: Int) -> Bool { var c = 0, bright = 0; for x in across { c += 1; if light(x, y) > 26 { bright += 1 } }; return bright * 50 <= c }
        func count(_ limit: Int, _ f: (Int) -> Bool) -> Int { var i = 0; while i < limit && f(i) { i += 1 }; return i }
        let l = count(width * 3 / 10) { dark(column: $0) }, r = count(width * 3 / 10) { dark(column: width - 1 - $0) }
        let t = count(height * 3 / 10) { dark(row: $0) }, b = count(height * 3 / 10) { dark(row: height - 1 - $0) }
        return Bars(x: Double(min(l, r)) / Double(width), y: Double(min(t, b)) / Double(height))
    }

    /// Several frames have to agree. A dark corner in one scene is not a bar.
    static func agree(_ seen: [Bars]) -> Bars {
        guard seen.count >= 3 else { return Bars() }
        let x = seen.map(\.x).min()!, y = seen.map(\.y).min()!
        // Thin edges are left alone; a hair more is cut off so that no dark line stays.
        return Bars(x: x > 0.035 ? x + 0.002 : 0, y: y > 0.035 ? y + 0.003 : 0)
    }
}

extension MPV {
    /// The current frame as mpv sees it.
    func bars() -> Bars? {
        var result = mpv_node()
        let words: [String] = ["screenshot-raw", "video"]
        var args: [UnsafePointer<CChar>?] = words.map { (w: String) -> UnsafePointer<CChar>? in UnsafePointer(strdup(w)) }
        args.append(nil)
        defer { for a in args { free(UnsafeMutablePointer(mutating: a)) } }
        guard mpv_command_ret(handle, &args, &result) >= 0 else { return nil }
        defer { mpv_free_node_contents(&result) }
        guard result.format == MPV_FORMAT_NODE_MAP, let map = result.u.list?.pointee else { return nil }
        var size = [String: Int](), bytes: mpv_byte_array?
        for i in 0 ..< Int(map.num) {
            let v = map.values[i], k = String(cString: map.keys[i]!)
            if v.format == MPV_FORMAT_INT64 { size[k] = Int(v.u.int64) }
            if v.format == MPV_FORMAT_BYTE_ARRAY { bytes = v.u.ba?.pointee }
        }
        guard let bytes, let data = bytes.data, let w = size["w"], let h = size["h"], let s = size["stride"], s >= w * 4, bytes.size >= s * h else { return nil }
        return Bars.look(data, width: w, height: h, stride: s)
    }
}
