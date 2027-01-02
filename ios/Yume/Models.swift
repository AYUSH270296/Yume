import CoreML
import Foundation
import UIKit
import WhisperKit

/// The speech models to choose from, lightest first. Names are folders in huggingface.co/argmaxinc/whisperkit-coreml.
struct ModelChoice: Identifiable, Equatable {
    let id, name, note: String
    let megabytes, rank: Int
    var translates = true
    /// The engine for Japanese only, see Japanese.swift.
    var isJapanese: Bool { id == "yume-japanese" }

    static let all = [
        ModelChoice(id: "yume-japanese", name: "Japanese", note: "New. Quick and cool, and about as accurate as Best. Understands only Japanese; for other languages Yume uses Balanced or Best, if you have them.", megabytes: 305, rank: 4),
        ModelChoice(id: "openai_whisper-base", name: "Light", note: "For older iPhones. Rough translations.", megabytes: 150, rank: 0),
        ModelChoice(id: "openai_whisper-small_216MB", name: "Balanced", note: "Quick and cool. Gets the gist.", megabytes: 216, rank: 1),
        ModelChoice(id: "openai_whisper-large-v3_947MB", name: "Best", note: "The most accurate. Recommended for iPhone 14 and newer.", megabytes: 947, rank: 3),
        ModelChoice(id: "openai_whisper-large-v3-v20240930_626MB", name: "Original language only", note: "Fast and accurate, but it cannot translate.", megabytes: 626, rank: 2, translates: false),
    ]
    static let japanese = all[0], light = all[1], small = all[2], best = all[3]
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
        if isJapanese {
            let to = base.appending(path: id)
            try await JapaneseFiles.download(to: to, progress)
            UserDefaults.standard.set(id, forKey: key)
            return
        }
        let u = try await WhisperKit.download(variant: id, downloadBase: base) { progress($0.fractionCompleted) }
        let root = base.standardizedFileURL.path, full = u.standardizedFileURL.path
        guard full.hasPrefix(root) else { throw Failure("The model was saved in an unexpected place.") }
        UserDefaults.standard.set(String(full.dropFirst(root.count + 1)), forKey: key)
    }

    func remove() {
        if let path { try? FileManager.default.removeItem(at: path) }
        UserDefaults.standard.removeObject(forKey: key)
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("way.\(id)") { UserDefaults.standard.removeObject(forKey: k) }
    }
}

/// One loaded model.
final class Engine: Listener, @unchecked Sendable {
    let choice: ModelChoice
    private let kit: WhisperKit
    /// Seconds one piece takes, learned while working.
    private(set) var cost: Double
    private var pieces = 0

    /// Which parts of the chip do the work, coolest first. Not every model works everywhere: some load without
    /// complaint and then return nothing, so each one has to pass a test first.
    private static let ways: [(name: String, units: ModelComputeOptions)] = [
        ("Neural Engine", ModelComputeOptions(audioEncoderCompute: .cpuAndNeuralEngine, textDecoderCompute: .cpuAndNeuralEngine)),
        ("Neural Engine and graphics", ModelComputeOptions(audioEncoderCompute: .cpuAndNeuralEngine, textDecoderCompute: .cpuAndGPU)),
        ("graphics", ModelComputeOptions(audioEncoderCompute: .cpuAndGPU, textDecoderCompute: .cpuAndGPU)),
    ]
    /// The engine cannot write more than this in one go. Fast dialogue needs shorter pieces.
    private static let most = 220
    /// Answers in a row that made no sense.
    private(set) var nonsense = 0

    init(_ choice: ModelChoice) async throws {
        guard let path = choice.path else { throw Failure("The \(choice.name) model is not on this phone yet.") }
        self.choice = choice
        let system = await UIDevice.current.systemVersion
        let key = "way.\(choice.id).\(system)" // test again after every iOS update
        let known = UserDefaults.standard.object(forKey: key) as? Int
        var ready: (WhisperKit, Double)?
        for (n, way) in Self.ways.enumerated() where known == nil || known == n {
            let began = Date()
            do {
                // The first time, iOS translates the model for this phone, one part at a time.
                let k = try await WhisperKit(WhisperKitConfig(modelFolder: path.path, tokenizerFolder: ModelChoice.folder, computeOptions: way.units,
                                                              verbose: false, prewarm: known == nil, load: true, download: false))
                let loaded = Date().timeIntervalSince(began)
                if let took = await Self.test(k, rounds: known == nil ? 2 : 1) {
                    Log.write(String(format: "%@ works on the %@: ready in %.0f s, test took %.1f s", choice.id, way.name, loaded, took))
                    UserDefaults.standard.set(n, forKey: key)
                    ready = (k, took)
                    break
                }
                Log.write("\(choice.id) gives no sensible answer on the \(way.name)")
                await k.unloadModels()
            } catch { Log.write("\(choice.id) does not start on the \(way.name): \(error.localizedDescription)") }
        }
        guard let ready else {
            UserDefaults.standard.removeObject(forKey: key)
            throw Failure("The \(choice.name) model does not work on this phone.")
        }
        kit = ready.0
        // The speed is measured when a model is new; later starts only make sure that it still works.
        let speed = "speed." + key
        if known == nil { UserDefaults.standard.set(ready.1, forKey: speed) }
        let took = UserDefaults.standard.double(forKey: speed)
        cost = (took > 0 ? took : ready.1) * 1.4 // real pieces hold more words than the test
    }

    /// Has it stopped working? Only the known recording can tell; music alone can also give many empty answers.
    func stillWorks() async -> Bool {
        nonsense = 0
        return await Self.test(kit, rounds: 1) != nil
    }

    /// Listens to a short known recording. Returns the seconds it took, or nil if the answer was wrong.
    private static func test(_ k: WhisperKit, rounds: Int) async -> Double? {
        guard let u = Bundle.main.url(forResource: "check", withExtension: "wav"), let d = try? Data(contentsOf: u), let mark = d.range(of: Data("data".utf8)), d.count > mark.upperBound + 4 else { return nil }
        let x = d[(mark.upperBound + 4)...].withUnsafeBytes { raw in stride(from: 0, to: raw.count - 1, by: 2).map { Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32768 } }
        var took = 0.0
        for _ in 0 ..< rounds { // the first round includes warming up
            let began = Date()
            let r = try? await k.transcribe(audioArray: x, decodeOptions: DecodingOptions(task: .transcribe, language: "en", temperatureFallbackCount: 0, sampleLength: 100, detectLanguage: false, skipSpecialTokens: true, windowClipTime: 30))
            took = Date().timeIntervalSince(began)
            guard r?.map(\.text).joined().lowercased().contains("country") == true else { return nil }
        }
        return took
    }

    func close() async { await kit.unloadModels() }

    /// The language spoken, and how sure the model is of it (0 to 1).
    func language(of x: [Float]) async -> (code: String, sure: Double)? {
        guard let r = try? await kit.detectLangauge(audioArray: x) else { return nil }
        return (r.language, Double(exp(r.langProbs[r.language] ?? -9)))
    }

    /// The times returned start at the beginning of the samples. `hurry` takes the first answer, without second tries.
    func transcribe(_ x: [Float], language: String, translate: Bool, hurry: Bool, music: Bool) async throws -> (cues: [Cue], complete: Bool) {
        // Each piece is listened to once (that is what windowClipTime does here). Normally the engine starts again after its last
        // sentence and tries again when it is unsure. Over music that never ends, and takes many times as long.
        let options = DecodingOptions(task: translate && choice.translates ? .translate : .transcribe, language: language, temperatureFallbackCount: hurry ? 0 : 1,
                                      sampleLength: Self.most, usePrefillPrompt: true, detectLanguage: false, skipSpecialTokens: true, windowClipTime: 30, suppressBlank: true)
        let began = Date()
        let results = try await kit.transcribe(audioArray: x, decodeOptions: options)
        let took = Date().timeIntervalSince(began)
        pieces += 1
        if pieces > 1, x.count > rate * 7 { cost = cost * 0.5 + took * 0.5 } // the first one includes warming up
        if let t = results.first?.timings {
            Log.write(String(format: "  %@: %.1f s for %.0f s of sound, %.1f listening, %.0f words at %.0f a second, %.0f tries, %.0f rounds", choice.name, took, Double(x.count) / Double(rate),
                             t.encoding, t.totalDecodingLoops, t.totalDecodingLoops / max(t.decodingLoop - t.encoding, 0.1), t.totalDecodingFallbacks + 1, t.totalDecodingWindows))
        }
        // Nothing at all, with perfect confidence and without calling it silence, is what a broken calculation looks like.
        let all = results.flatMap(\.segments)
        nonsense = !all.isEmpty && all.allSatisfy { $0.avgLogprob == 0 && $0.noSpeechProb < 0.6 && cleanText($0.text).isEmpty } ? nonsense + 1 : 0
        let limit = Double(x.count) / Double(rate)
        if Log.testing {
            let loud = x.reduce(Float(0)) { max($0, abs($1)) }
            Log.write("  raw: language \(results.first?.language ?? "-"), peak \(loud), \(results.flatMap(\.segments).map { "[\($0.start)-\($0.end) silence \($0.noSpeechProb) sure \($0.avgLogprob)] \($0.text)" }.joined(separator: " "))")
        }
        var cues: [Cue] = []
        for s in results.flatMap(\.segments) {
            let text = Words.all.spelled(cleanText(s.text))
            let a = min(Double(s.start), limit), b = min(Double(s.end), limit + 1)
            if text.isEmpty || b <= a || (s.noSpeechProb > 0.6 && s.avgLogprob < (music ? -1.1 : -0.8)) { continue }
            if cues.suffix(2).filter({ $0.text == text }).count == 2 { continue } // stuck in a loop
            cues += split(settle(Cue(start: a, end: b, text: text), x, music: music))
        }
        let full = all.flatMap(\.tokens).count >= Self.most - 12
        if full { Log.write("  more words than fit") }
        return (cues, !full)
    }
}
