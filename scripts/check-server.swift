import AVFoundation
import Foundation

// Tries the little web server of the iPhone app on a Mac: the same code, with every step printed.
struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
enum Log { static func write(_ s: String) { print("LOG", s) } }

setvbuf(stdout, nil, _IONBF, 0)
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
let item = AVPlayerItem(url: URL(string: base + "main.m3u8")!), player = AVPlayer(playerItem: item)
player.play()
for _ in 0 ..< 20 {
    try await Task.sleep(for: .milliseconds(500))
    if item.status == .failed { break }
}
print("APPLE status", item.status.rawValue, "time", player.currentTime().seconds, "size", item.presentationSize, "error", item.error.map { ($0 as NSError).description } ?? "none")
for e in item.errorLog()?.events ?? [] { print("APPLE", e.errorStatusCode, e.errorDomain, e.errorComment ?? "", e.uri ?? "") }
exit(item.status == .readyToPlay && player.currentTime().seconds > 3 ? 0 : 1)
