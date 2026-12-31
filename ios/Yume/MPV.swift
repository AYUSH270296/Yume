import Foundation
import Libmpv

/// A thin wrapper around one instance of mpv. Reading a property waits for the player, and the player
/// sometimes waits for the main thread, so never read from the main thread.
final class MPV: @unchecked Sendable {
    let handle: OpaquePointer
    private var closed = false

    init?(_ options: [(String, String)], wid: UnsafeRawPointer? = nil) {
        guard let h = mpv_create() else { return nil }
        handle = h
        if let wid {
            var id = Int64(Int(bitPattern: wid))
            mpv_set_option(h, "wid", MPV_FORMAT_INT64, &id)
        }
        for (name, value) in options where mpv_set_option_string(h, name, value) < 0 { Log.write("option refused: \(name)=\(value)") }
        if mpv_initialize(h) < 0 { mpv_terminate_destroy(h); return nil }
    }

    func close() { if !closed { closed = true; mpv_terminate_destroy(handle) } }

    func num(_ name: String) -> Double {
        var v = 0.0
        return mpv_get_property(handle, name, MPV_FORMAT_DOUBLE, &v) >= 0 ? v : 0
    }

    func flag(_ name: String) -> Bool {
        var v: Int32 = 0
        return mpv_get_property(handle, name, MPV_FORMAT_FLAG, &v) >= 0 && v != 0
    }

    func str(_ name: String) -> String {
        guard let c = mpv_get_property_string(handle, name) else { return "" }
        defer { mpv_free(c) }
        return String(cString: c)
    }

    /// Lists such as track-list come back as JSON.
    func json(_ name: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(str(name).utf8)) }

    func set(_ name: String, _ value: String) { command(["set", name, value], wait: false) }

    @discardableResult
    func command(_ args: [String], wait: Bool) -> Int32 {
        var c: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
        c.append(nil)
        defer { for p in c { free(UnsafeMutablePointer(mutating: p)) } }
        return wait ? mpv_command(handle, &c) : mpv_command_async(handle, 0, &c)
    }
}

struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

/// Turns the audio of a video into 16 kHz samples with a second, silent and invisible mpv.
func decode(_ source: String, aid: Int = 1, start: Double = 0, length: Double? = nil) throws -> [Int16] {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pcm")
    defer { try? FileManager.default.removeItem(at: file) }
    var options = [("config", "no"), ("vid", "no"), ("sid", "no"), ("aid", "\(aid)"), ("ao", "pcm"), ("ao-pcm-file", file.path), ("ao-pcm-waveheader", "no"),
                   ("untimed", "yes"), ("audio-format", "s16"), ("audio-samplerate", "\(rate)"), ("audio-channels", "mono"), ("start", String(format: "%.3f", start)),
                   ("user-agent", agent), ("demuxer-max-bytes", "16MiB"), ("demuxer-max-back-bytes", "0")]
    if let length { options.append(("length", String(format: "%.3f", length))) }
    guard let m = MPV(options) else { throw Failure("The audio reader did not start.") }
    defer { m.close() }
    m.command(["loadfile", source], wait: true)
    while true {
        if Task.isCancelled { throw CancellationError() }
        guard let e = mpv_wait_event(m.handle, 0.2)?.pointee else { continue }
        if e.event_id == MPV_EVENT_SHUTDOWN { break }
        if e.event_id == MPV_EVENT_END_FILE {
            let end = e.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
            if end.reason == MPV_END_FILE_REASON_ERROR { throw Failure("The audio could not be read: " + String(cString: mpv_error_string(end.error))) }
            break
        }
    }
    m.close() // also writes the last samples to the file
    let data = try Data(contentsOf: file)
    return data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
}

let agent = "VLC/3.0.20 LibVLC/3.0.20"

/// A small log in the app's folder, readable in the Files app. It stays on the phone.
enum Log {
    static let url = URL.documentsDirectory.appending(path: "log.txt")
    private static let queue = DispatchQueue(label: "log")
    /// Only for the automatic check, which plays its own clips. What people really watch never goes into the log.
    static let testing = !Set(CommandLine.arguments).isDisjoint(with: ["-demo", "-link", "-pair", "-tube"])
    /// What happened before the last start, in case Yume was opened again before the log was sent.
    static let before = URL.documentsDirectory.appending(path: "log-before.txt")
    static func begin() {
        try? FileManager.default.removeItem(at: before)
        try? FileManager.default.moveItem(at: url, to: before)
        try? Data().write(to: url)
    }
    static func write(_ s: String) {
        queue.async {
            guard let f = try? FileHandle(forWritingTo: url) else { return }
            defer { try? f.close() }
            _ = try? f.seekToEnd()
            try? f.write(contentsOf: Data("\(Date().formatted(.iso8601.time(includingFractionalSeconds: false))) \(s)\n".utf8))
        }
    }
}
