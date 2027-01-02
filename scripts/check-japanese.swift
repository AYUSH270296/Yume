import Foundation

// Runs the Japanese engine of the iPhone app on a Mac: download, unpack, listen, translate. Usage: japanese file.wav...
struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
enum Log { static let testing = true; static func write(_ s: String) { print("LOG", s) } }
struct ModelChoice: Equatable { let name: String }
let rate = 16000
setvbuf(stdout, nil, _IONBF, 0)
let folder = URL(fileURLWithPath: "models-japanese")
var last = 0
try await JapaneseFiles.download(to: folder) { p in if Int(p * 10) > last { last = Int(p * 10); print("DOWNLOAD", last * 10, "%") } }
let e = try await Japanese(ModelChoice(name: "Japanese"), folder: folder)
var bad = false
for f in CommandLine.arguments.dropFirst() {
    let d = try Data(contentsOf: URL(fileURLWithPath: f)).dropFirst(44)
    let x = d.withUnsafeBytes { raw in stride(from: 0, to: raw.count - 1, by: 2).map { Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32768 } }
    let who = await e.language(of: x)
    for music in [false, true] {
        let (cues, _) = try await e.transcribe(x, language: "ja", translate: true, hurry: false, music: music)
        print("FILE", f, "music", music, "language", who?.code ?? "-", who?.sure ?? 0)
        for c in cues { print(String(format: "CUE   [%.1f-%.1f] ", c.start, c.end) + c.text) }
        if f.contains("speech") && !cues.contains(where: { $0.text.contains("Kyoto") }) { bad = true }
        if f.contains("music") && !cues.isEmpty { bad = true }
    }
}
exit(bad ? 1 : 0)
