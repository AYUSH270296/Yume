import Foundation
import WhisperKit

/// The speech models to choose from, lightest first. Names are folders in huggingface.co/argmaxinc/whisperkit-coreml.
struct ModelChoice: Identifiable, Equatable {
    let id, name, note: String
    let megabytes, rank: Int
    var translates = true

    static let all = [
        ModelChoice(id: "openai_whisper-base", name: "Light", note: "For older iPhones. Rough translations.", megabytes: 150, rank: 0),
        ModelChoice(id: "openai_whisper-small_216MB", name: "Balanced", note: "Quick and cool. Gets the gist.", megabytes: 216, rank: 1),
        ModelChoice(id: "openai_whisper-large-v3_947MB", name: "Best", note: "The most accurate. Recommended for iPhone 14 and newer.", megabytes: 947, rank: 3),
        ModelChoice(id: "openai_whisper-large-v3-v20240930_626MB", name: "Original language only", note: "Fast and accurate, but it cannot translate.", megabytes: 626, rank: 2, translates: false),
    ]
    static let light = all[0], small = all[1], best = all[2]
    static func find(_ id: String) -> ModelChoice? { all.first { $0.id == id } }

    /// The model this phone gets unless its owner chooses another.
    static var recommended: ModelChoice {
        let known = WhisperKit.recommendedModels().supported
        let memory = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        if known.contains(best.id) && memory > 5 { return best }
        return memory > 3.5 ? small : light
    }

    static let folder = URL.applicationSupportDirectory.appending(path: "models")
    private var key: String { "model.\(id)" }
    /// The path relative to the models folder: the app's own path changes with every update.
    var path: URL? {
        guard let p = UserDefaults.standard.string(forKey: key) else { return nil }
        let u = ModelChoice.folder.appending(path: p)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    var isHere: Bool { path != nil }

    func download(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        var base = ModelChoice.folder
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? base.setResourceValues(v)
        let free = (try? base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
        if free < Int64(megabytes) * 2_500_000 { throw Failure("Not enough free space for the \(name) model. It needs about \(megabytes * 5 / 2) MB while it is set up.") }
        let u = try await WhisperKit.download(variant: id, downloadBase: base) { progress($0.fractionCompleted) }
        let root = base.standardizedFileURL.path, full = u.standardizedFileURL.path
        guard full.hasPrefix(root) else { throw Failure("The model was saved in an unexpected place.") }
        UserDefaults.standard.set(String(full.dropFirst(root.count + 1)), forKey: key)
    }

    func remove() {
        if let path { try? FileManager.default.removeItem(at: path) }
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: "ready.\(id)")
    }
}

/// One loaded model.
final class Engine: @unchecked Sendable {
    let choice: ModelChoice
    private let kit: WhisperKit
    /// Seconds one piece takes, learned while working.
    var cost: Double

    init(_ choice: ModelChoice) async throws {
        guard let path = choice.path else { throw Failure("The \(choice.name) model is not on this phone yet.") }
        self.choice = choice
        let prepared = UserDefaults.standard.bool(forKey: "ready.\(choice.id)")
        let began = Date()
        // The first time, iOS translates the model for this phone's Neural Engine, one part at a time.
        kit = try await WhisperKit(WhisperKitConfig(modelFolder: path.path, tokenizerFolder: ModelChoice.folder, verbose: false, prewarm: !prepared, load: true, download: false))
        cost = choice.rank >= 2 ? 8 : 3
        UserDefaults.standard.set(true, forKey: "ready.\(choice.id)")
        Log.write("\(choice.id) ready in \(Int(Date().timeIntervalSince(began))) s")
    }

    func close() async { await kit.unloadModels() }

    /// `language` is nil while it is still unknown. The times returned start at the beginning of the samples.
    func transcribe(_ x: [Float], language: String?, translate: Bool) async throws -> (cues: [Cue], language: String) {
        let options = DecodingOptions(task: translate && choice.translates ? .translate : .transcribe, language: language, temperatureFallbackCount: 2,
                                      usePrefillPrompt: true, detectLanguage: language == nil, skipSpecialTokens: true, suppressBlank: true)
        let began = Date()
        let results = try await kit.transcribe(audioArray: x, decodeOptions: options)
        let took = Date().timeIntervalSince(began)
        if x.count > 20 * rate { cost = cost * 0.6 + took * 0.4 }
        let limit = Double(x.count) / Double(rate)
        if Log.testing {
            let loud = x.reduce(Float(0)) { max($0, abs($1)) }
            Log.write("  raw: language \(results.first?.language ?? "-"), peak \(loud), \(results.flatMap(\.segments).map { "[\($0.start)-\($0.end) silence \($0.noSpeechProb) sure \($0.avgLogprob)] \($0.text)" }.joined(separator: " "))")
        }
        var cues: [Cue] = []
        for s in results.flatMap(\.segments) {
            let text = cleanText(s.text)
            let a = min(Double(s.start), limit), b = min(Double(s.end), limit + 1)
            if text.isEmpty || b <= a || (s.noSpeechProb > 0.6 && s.avgLogprob < -0.8) { continue }
            if cues.suffix(2).filter({ $0.text == text }).count == 2 { continue } // stuck in a loop
            cues += split(Cue(start: a, end: b, text: text))
        }
        return (cues, results.first?.language ?? language ?? "")
    }
}
