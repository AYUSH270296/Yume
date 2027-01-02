import AVFoundation
import Foundation

// Tries the little web server of the iPhone app on a Mac: the same code, with every step printed.
struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
let rate = 16000, agent = "Yume test"
func decode(_ f: String) throws -> [Int16] { [] } // the sound is checked on the iPhone
enum Log { static func write(_ s: String) { print("LOG", s) } }

setvbuf(stdout, nil, _IONBF, 0)
// What the engine writes for songs: the notes go, the words stay.
for (line, want) in ["♪ Beyond the snow ♪": "Beyond the snow", "*♪ On a good day ♪*": "On a good day", "♪♪ I set out": "I set out", "♪": "", "♪ ♪": "", "[Music]": "", "(applause)": "",
                     "*music*": "", "...": "", "♪ [Music playing] ♪": "", "It is cold.": "It is cold.", "I'm sorry, I'm sorry, I'm sorry, I'm sorry, I'm sorry,": "I'm sorry", "No, no, no!": "No, no, no!", "Translated by Releska": "", "(I miss you) so much": "(I miss you) so much"] where cleanText(line) != want {
    print("CLEAN", line, "became", cleanText(line)); exit(1)
}
print("CLEAN ok")
let a = CommandLine.arguments
let courier = Courier(["picture": URL(string: a[1])!, "sound": URL(string: a[2])!])
let base = try await courier.start()
print("BASE", base, "smooth", await courier.smooth())
func run(_ tool: String, _ args: [String]) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = [tool] + args
    try? p.run(); p.waitUntilExit(); print("->", tool, p.terminationStatus)
}
run("curl", ["-sS", "-i", base + "main.m3u8"])
run("curl", ["-sS", "-D", "-", "-m", "5", "-r", "100-131", "-o", "part.mp4", base + "picture.mp4"])
run("curl", ["-sS", "-m", "10", "-D", "-", "-o", "whole.mp4", base + "picture"])
run("curl", ["-sS", "-m", "10", "-D", "-", "-H", "Range: bytes=0-", "-o", "ranged.mp4", base + "picture", "-f", "null", "-"])
run("ffmpeg", ["-hide_banner", "-t", "1", "-i", base + "picture", "-f", "null", "-"])
run("ffmpeg", ["-hide_banner", "-t", "1", "-i", base + "main.m3u8", "-f", "null", "-"])
func watch(_ name: String, _ u: String) async throws -> Bool {
    let item = AVPlayerItem(url: URL(string: u)!), player = AVPlayer()
    player.appliesMediaSelectionCriteriaAutomatically = false // must come before the video
    player.replaceCurrentItem(with: item)
    let frames = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    item.add(frames)
    item.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
    player.play()
    var pictures = 0
    for _ in 0 ..< 20 {
        try await Task.sleep(for: .milliseconds(500))
        if frames.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil) != nil { pictures += 1 }
        if item.status == .failed { break }
    }
    print("APPLE", name, "status", item.status.rawValue, "time", player.currentTime().seconds, "size", item.presentationSize, "pictures", pictures, "error", item.error.map { ($0 as NSError).description } ?? "none")
    for e in item.errorLog()?.events ?? [] { print("APPLE", name, e.errorStatusCode, e.errorDomain, e.errorComment ?? "") }
    return item.status == .readyToPlay && player.currentTime().seconds > 3 && pictures > 3
}
let pair = try await watch("pair", base + "main.m3u8")
let m = try await Manifest(URL(string: a[3])!)
print("MANIFEST live", m.live, "sound", m.sound ?? "-", "picture", m.picture ?? "-", "|", m.note)
var tube = true
for n in 1 ... 6 { if try await !watch("tube \(n)", a[3]) { tube = false } } // several times: the dubbed sound was sometimes taken
// Television: channels that Apple's player can show must show a picture, for the others Yume has to change to mpv.
var tv = true
func channel(_ name: String, _ address: String, shows: Bool) async {
    let began = Date()
    do {
        let r = try Relay("http://127.0.0.1:8126/" + address, headers: [:])
        do {
            let u = try await r.start(behind: 24), waited = Date().timeIntervalSince(began)
            let good = try await watch("channel \(name), ready after \(String(format: "%.1f", waited)) s,", u.absoluteString)
            if good != shows { tv = false; print("WRONG", name) }
        } catch {
            print("APPLE channel \(name): given to mpv after \(String(format: "%.1f", Date().timeIntervalSince(began))) s, \(error.localizedDescription)")
            if shows { tv = false; print("WRONG", name) }
        }
        await r.stop()
    } catch { tv = false; print("WRONG", name, error) }
}
for k in ["hevc", "mpeg2"] { print("DIRECT \(k), what Apple's player does without Yume's check:"); _ = try await watch(k, "http://127.0.0.1:8126/\(k)/live.m3u8") }
await channel("h264 HLS", "h264/live.m3u8", shows: true)
await channel("interlaced HLS", "interlaced/live.m3u8", shows: true)
await channel("hevc HLS", "hevc/live.m3u8", shows: false)
await channel("mpeg2 HLS", "mpeg2/live.m3u8", shows: false)
await channel("mp2 sound HLS", "mp2sound/live.m3u8", shows: false)
await channel("h264 TS", "h264.ts", shows: true)
await channel("h264 TS, again at once", "h264.ts", shows: true)
await channel("interlaced TS", "interlaced.ts", shows: true)
await channel("hevc TS", "hevc.ts", shows: false)
await channel("mpeg2 TS", "mpeg2.ts", shows: false)
await channel("missing", "nothing.ts", shows: false)
exit(tv && pair && tube && !m.live && m.sound?.hasSuffix("tube-a.m3u8") == true && m.picture?.hasSuffix("tube-v.m3u8") == true ? 0 : 1)
