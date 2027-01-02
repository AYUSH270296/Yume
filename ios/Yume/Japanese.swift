import CryptoKit
import Foundation
import TinyASR
import llama

/// Turns sound into subtitles. There are two kinds: Whisper, and the Japanese engine in this file.
protocol Listener: AnyObject, Sendable {
    var choice: ModelChoice { get }
    /// Seconds one piece takes, learned while working.
    var cost: Double { get }
    /// Answers in a row that made no sense.
    var nonsense: Int { get }
    func stillWorks() async -> Bool
    func close() async
    func language(of x: [Float]) async -> (code: String, sure: Double)?
    func transcribe(_ x: [Float], language: String, translate: Bool, hurry: Bool, music: Bool) async throws -> (cues: [Cue], complete: Bool)
}

/// The files of the Japanese engine, at fixed versions.
struct JapaneseFiles {
    static let tiny = "https://raw.githubusercontent.com/dkaraush/tinyasr/82df8aaa266baacd80f54f80459028dd24e55b31/models/"
    static let second = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/"
    static let all: [(name: String, from: String, bytes: Int, sum: String)] = [
        ("ja.tzf", tiny + "ja.tzf.gz", 38_764_152, "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7"),
        ("silero_vad.onnx", tiny + "silero_vad.onnx.gz", 1_936_861, "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
        ("tinylid.bin", tiny + "tinylid.bin.gz", 3_878_012, "3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79"),
        ("translate.gguf", "https://huggingface.co/LiquidAI/LFM2-350M-ENJP-MT-GGUF/resolve/main/LFM2-350M-ENJP-MT-Q5_K_M.gguf", 260_000_000, ""),
    ]

    static func download(to folder: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let total = Double(all.reduce(0) { $0 + $1.bytes })
        var before = 0.0
        for f in all {
            let to = folder.appending(path: f.name), share = Double(f.bytes) / total, start = before
            if !FileManager.default.fileExists(atPath: to.path) {
                let got = try await Fetch.file([f.from] + (f.sum.isEmpty ? [] : [second + f.name + ".gz"]), sum: f.sum) { progress(start + share * $0) }
                defer { try? FileManager.default.removeItem(at: got) }
                let part = folder.appending(path: f.name + ".part")
                try? FileManager.default.removeItem(at: part)
                if f.from.hasSuffix(".gz") { try unzip(Data(contentsOf: got)).write(to: part) } else {
                    let size = (try? FileManager.default.attributesOfItem(atPath: got.path)[.size] as? Int) ?? 0
                    guard size > f.bytes / 2 else { throw Failure("the download of \(f.name) was not complete") }
                    try FileManager.default.moveItem(at: got, to: part)
                }
                try FileManager.default.moveItem(at: part, to: to)
            }
            before += share
            progress(before)
        }
    }

    /// Unpacks a .gz file.
    static func unzip(_ d: Data) throws -> Data {
        let b = [UInt8](d.prefix(4096))
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { throw Failure("a downloaded file is damaged") }
        var at = 10
        if b[3] & 4 != 0 { at += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for bit: UInt8 in [8, 16] where b[3] & bit != 0 { while at < b.count, b[at] != 0 { at += 1 }; at += 1 }
        if b[3] & 2 != 0 { at += 2 }
        let out = try (d.subdata(in: d.startIndex + at ..< d.endIndex - 8) as NSData).decompressed(using: .zlib) as Data
        let size = d.suffix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        guard out.count & 0xFFFF_FFFF == size else { throw Failure("a downloaded file is damaged") }
        return out
    }
}

/// Downloads one file and tells how far it is.
final class Fetch: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let tell: @Sendable (Double) -> Void
    private var done: CheckedContinuation<URL, Error>?
    private init(_ t: @escaping @Sendable (Double) -> Void) { tell = t }
    /// Downloads a file, in turn from each of the places that have it, until it arrives with the right checksum.
    static func file(_ places: [String], sum: String, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        var resume: Data?, last: Error = Failure("no answer")
        for attempt in 0 ..< 10 { // mobile connections break, and servers are sometimes too busy
            let u = URL(string: places[attempt % places.count])!
            if places.count > 1 { resume = nil }
            let f = Fetch(progress), s = URLSession(configuration: .default, delegate: f, delegateQueue: nil)
            defer { s.finishTasksAndInvalidate() }
            do {
                let got: URL = try await withCheckedThrowingContinuation { c in
                    f.done = c
                    (resume.map { s.downloadTask(withResumeData: $0) } ?? s.downloadTask(with: u)).resume()
                }
                if !sum.isEmpty, SHA256.hash(data: try Data(contentsOf: got)).map({ String(format: "%02x", $0) }).joined() != sum {
                    try? FileManager.default.removeItem(at: got)
                    throw Failure("a downloaded file is damaged")
                }
                return got
            } catch {
                last = error
                resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                Log.write("download: \(error.localizedDescription)")
                try await Task.sleep(for: .seconds(min(1 << attempt, 20)))
            }
        }
        throw last
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten n: Int64, totalBytesExpectedToWrite all: Int64) { if all > 0 { tell(Double(n) / Double(all)) } }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo u: URL) {
        let code = (t.response as? HTTPURLResponse)?.statusCode ?? 0
        let keep = FileManager.default.temporaryDirectory.appending(path: "fetch-\(UUID().uuidString)")
        do {
            guard code < 400 else { throw Failure("the server answered with error \(code)") }
            try FileManager.default.moveItem(at: u, to: keep)
            done?.resume(returning: keep)
        } catch { done?.resume(throwing: error) }
        done = nil
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { if let e { done?.resume(throwing: e); done = nil } }
}

/// A small language model that only translates Japanese into English.
/// What words.txt says, and my-words.txt in Yume's folder. The computer app uses the same list.
struct Words: Sendable {
    private(set) var expect = ""
    private var heard: [(String, String)] = [], english: [(String, String)] = []
    static let all: Words = {
        var w = Words()
        for u in [Bundle.main.url(forResource: "words", withExtension: "txt"), URL.documentsDirectory.appending(path: "my-words.txt")] {
            guard let u, let t = try? String(contentsOf: u, encoding: .utf8) else { continue }
            for raw in t.split(whereSeparator: \.isNewline) {
                let l = raw.trimmingCharacters(in: .whitespaces)
                if l.isEmpty || l.hasPrefix("#") { continue }
                let eq = l.components(separatedBy: " = "), to = l.components(separatedBy: " > ")
                if eq.count == 2 { w.heard.append((eq[0], eq[1])) } else if to.count == 2 { w.english.append((to[0], to[1])) } else { w.expect += l + "\n" }
            }
        }
        w.english.sort { $0.0.count > $1.0.count }
        return w
    }()
    /// Names in finished English lines, whichever engine wrote them: rules in English letters only.
    func spelled(_ s: String) -> String { spelling.reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) } }
    private var spelling: [(String, String)] { heard.filter { $0.0.utf8.allSatisfy { $0 < 127 } && $0.1.range(of: "[A-Za-z]{3}", options: .regularExpression) != nil } }
    func meant(_ s: String) -> String { heard.reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) } }
    func named(_ s: String) -> String { english.reduce(s) { $0.contains($1.0) ? $0.replacingOccurrences(of: $1.0, with: " \($1.1) ").trimmingCharacters(in: .whitespaces) : $0 } }
}

final class Translator {
    private let model: OpaquePointer, vocab: OpaquePointer
    private var context: OpaquePointer
    private let sampler: UnsafeMutablePointer<llama_sampler>
    private var known: [String: String] = [:] // what was translated a moment ago, for choruses

    init(_ file: URL, threads: Int32) throws {
        llama_backend_init()
        llama_log_set({ _, _, _ in }, nil)
        var m = llama_model_default_params()
        m.n_gpu_layers = 0 // the processor is fast enough, and it keeps working when iOS takes the graphics away
        guard let model = llama_model_load_from_file(file.path, m) else { throw Failure("The translator could not be loaded.") }
        var c = llama_context_default_params()
        c.n_ctx = 1024; c.n_batch = 512; c.n_threads = threads; c.n_threads_batch = threads
        guard let context = llama_init_from_model(model, c) else { llama_model_free(model); throw Failure("The translator could not be started.") }
        self.model = model; self.context = context
        vocab = llama_model_get_vocab(model)
        sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
        // Only English may come out: no Japanese, Chinese or Korean letters ("circulating" once came as 循ulating).
        var never: [llama_logit_bias] = [], piece = [CChar](repeating: 0, count: 256)
        let all = llama_vocab_n_tokens(vocab)
        for t in 0..<all {
            let c = Int(llama_token_to_piece(vocab, t, &piece, Int32(piece.count), 0, false))
            if c > 0, piece[0..<c].contains(where: { UInt8(bitPattern: $0) >= 0xE3 }) { never.append(llama_logit_bias(token: t, bias: -.infinity)) }
        }
        llama_sampler_chain_add(sampler, llama_sampler_init_logit_bias(all, Int32(never.count), never))
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
    }
    deinit { llama_sampler_free(sampler); llama_free(context); llama_model_free(model) }

    private func tokens(_ s: String) -> [llama_token] {
        let n = Int32(s.utf8.count)
        var t = [llama_token](repeating: 0, count: Int(n) + 8)
        let k = llama_tokenize(vocab, s, n, &t, Int32(t.count), false, true)
        return k > 0 ? Array(t.prefix(Int(k))) : []
    }

    func english(_ text: String) -> String {
        let text = String(text.prefix(300))
        // A line that is already in English, as in many songs.
        let letters = text.filter { $0 != " " }
        if letters.count > 3, letters.filter({ $0.isASCII }).count * 10 > letters.count * 7 { return text.prefix(1).uppercased() + text.dropFirst() }
        if let old = known[text] { return old }
        var input = tokens("<|startoftext|><|im_start|>system\nTranslate to English.<|im_end|>\n<|im_start|>user\n\(Words.all.named(text))<|im_end|>\n<|im_start|>assistant\n")
        guard !input.isEmpty, input.count < 700 else { return "" }
        llama_memory_clear(llama_get_memory(context), true)
        let most = min(240, 30 + text.count * 3)
        var bytes: [UInt8] = [], piece = [CChar](repeating: 0, count: 256)
        guard input.withUnsafeMutableBufferPointer({ llama_decode(context, llama_batch_get_one($0.baseAddress, Int32($0.count))) }) == 0 else { return "" }
        for _ in 0 ..< most {
            var t = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, t) { break }
            let n = llama_token_to_piece(vocab, t, &piece, Int32(piece.count), 0, false)
            if n > 0 { bytes += piece.prefix(Int(n)).map { UInt8(bitPattern: $0) } }
            if llama_decode(context, llama_batch_get_one(&t, 1)) != 0 { break }
        }
        var out = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        while out.hasPrefix("-") || out.hasPrefix(" ") { out.removeFirst() }
        out = out.replacingOccurrences(of: " ,", with: ",") // left by names
        out = out.prefix(1).uppercased() + out.dropFirst()
        out = out.replacingOccurrences(of: #" \([^)]{50,}\)"#, with: "", options: .regularExpression) // long explanations
        for m in [". ", "? ", "! "] { // the translator forgets capital letters
            out = out.components(separatedBy: m).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: m)
        }
        out = out.replacingOccurrences(of: #"(?<![\w.'])i(?=[ ',.!?]|$)"#, with: "I", options: .regularExpression)
        if known.count > 300 { known = [:] }
        known[text] = out
        return out
    }
}

/// Japanese in two steps: TinyASR writes down what is said or sung, and the translator turns it into English.
final class Japanese: Listener, @unchecked Sendable {
    let choice: ModelChoice
    private(set) var cost = 2.0
    let nonsense = 0
    private let ear: OpaquePointer
    private let guide: OpaquePointer? // knows which language is spoken
    private let translator: Translator
    private let queue = DispatchQueue(label: "japanese", qos: .userInitiated)
    private var pieces = 0

    init(_ choice: ModelChoice, folder: URL) async throws {
        self.choice = choice
        var error = [CChar](repeating: 0, count: 512), cores: Int32 = 0, size = MemoryLayout<Int32>.size
        // Only the fast cores of the chip: waiting for the slow ones would take longer.
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) != 0 || cores < 1 { cores = 2 }
        cores = min(cores, 4)
        guard let ear = tinyasr_load_file(folder.appending(path: "ja.tzf").path, folder.appending(path: "silero_vad.onnx").path, &error, error.count) else { throw Failure("The Japanese model could not be loaded: \(String(cString: error))") }
        tinyasr_set_threads(ear, UInt32(cores))
        self.ear = ear
        let lid = (try? Data(contentsOf: folder.appending(path: "tinylid.bin"))) ?? Data()
        guide = lid.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, lid.count) }
        if let guide, let vad = try? Data(contentsOf: folder.appending(path: "silero_vad.onnx")) { _ = vad.withUnsafeBytes { tinylid_set_vad(guide, $0.bindMemory(to: UInt8.self).baseAddress, vad.count) } }
        translator = try Translator(folder.appending(path: "translate.gguf"), threads: cores)
        let began = Date()
        let check = await run { $0.translator.english("今日はとても寒いですね。") }
        Log.write(String(format: "Japanese engine: %d fast cores, test took %.1f s", cores, Date().timeIntervalSince(began)))
        guard check.lowercased().contains("cold") else { throw Failure("The translator gives no sensible answer on this phone.") }
    }
    deinit { tinyasr_free(ear); if let guide { tinylid_free(guide) } }

    private func run<T: Sendable>(_ work: @escaping @Sendable (Japanese) -> T) async -> T {
        await withCheckedContinuation { c in queue.async { c.resume(returning: work(self)) } }
    }
    func stillWorks() async -> Bool { true }
    func close() async { await run { _ in } } // the memory is given back when nobody uses it any more

    func language(of x: [Float]) async -> (code: String, sure: Double)? {
        await run { me in
            guard let guide = me.guide else { return nil }
            var name = [CChar](repeating: 0, count: 32), p: Float = 0
            guard tinylid_detect(guide, x, x.count, "ja,en,ko,zh,es,fr,de,it,pt,ru,hi,th,vi,id", &name, name.count, &p) == 1 else { return nil }
            return (String(cString: name), Double(p))
        }
    }

    struct Line { var text: String; let start: Double; var end: Double }

    /// Several sentences in one go confuse the translator, so each gets its own line and its share of the time.
    private static func apart(_ text: String, _ start: Double, _ end: Double) -> [Line] {
        let marks = "。！？!?…", all = Double(max(text.count, 1))
        var out: [Line] = [], part = "", done = 0
        let c = Array(text)
        for i in c.indices {
            part.append(c[i])
            if i + 1 < c.count, !marks.contains(c[i]) || marks.contains(c[i + 1]) || "」』".contains(c[i + 1]) { continue }
            let s = part.trimmingCharacters(in: .whitespaces)
            if !s.isEmpty { out.append(Line(text: s, start: start + (end - start) * Double(done) / all, end: start + (end - start) * Double(i + 1) / all)) }
            done = i + 1; part = ""
        }
        return out
    }

    /// What TinyASR returns, put together into sentences.
    private struct Word: Decodable { let text: String; let start, end: Double }
    private static func sentences(_ words: [Word], music: Bool) -> [Line] {
        var out: [Line] = []
        for w in words {
            let t = Words.all.meant(w.text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")))
            for w in apart(t, w.start, w.end) {
            let t = w.text
            if var l = out.last, let c = l.text.last, !"。！？!?…".contains(c), w.start - l.end < 0.8, l.text.count + t.count < 60 {
                if let a = l.text.last, let b = t.first, a.isASCII, b.isASCII, b.isLetter || b.isNumber, a.isLetter || a.isNumber || a == "," || a == "'" { l.text += " " } // English words in a song
                l.text += t; l.end = w.end; out[out.count - 1] = l
            } else { out.append(w) }
            }
        }
        // From music without a voice it writes "yes" or "mm", and nothing else. Someone who says it needs more than a moment.
        out.removeAll { (music || $0.end - $0.start < 0.15) && ["はい", "うん", "ん", "はいはい", "うんうん", "ああ", "あ"].contains($0.text.filter { !"。、！？!?….".contains($0) }) }
        return out
    }

    private func words(_ x: [Float], _ parts: [Range<Int>], _ hurry: Bool) throws -> [Word] {
        var out: [Word] = [], error = [CChar](repeating: 0, count: 512)
        for p in parts where !p.isEmpty {
            guard let f = tinyasr_file_new(ear, "ja", hurry ? 1 : 0, &error, error.count) else { throw Failure(String(cString: error)) }
            defer { tinyasr_file_free(f) }
            if !Words.all.expect.isEmpty { tinyasr_file_set_phrases(f, Words.all.expect, 2) }
            var json: [String] = []
            x.withUnsafeBufferPointer { b in _ = tinyasr_file_push(f, b.baseAddress! + p.lowerBound, p.count) }
            while let w = tinyasr_file_next(f) { json.append(String(cString: w)) }
            tinyasr_file_finish(f)
            while let w = tinyasr_file_next(f) { json.append(String(cString: w)) }
            let from = Double(p.lowerBound) / Double(rate), to = Double(p.upperBound) / Double(rate)
            for w in json.flatMap({ (try? JSONDecoder().decode([Word].self, from: Data($0.utf8))) ?? [] }) {
                out.append(Word(text: w.text, start: from + w.start, end: min(from + w.end, to)))
            }
        }
        return out
    }

    func transcribe(_ x: [Float], language: String, translate: Bool, hurry: Bool, music: Bool) async throws -> (cues: [Cue], complete: Bool) {
        let began = Date()
        let (lines, heard) = try await run { me -> Result<([Line], Double), Failure> in
            // With several short sentences and pauses in one go TinyASR sometimes skips some of them. But songs, and talk in
            // a crowd, are understood better in one go. So everything is heard both ways, and the pieces are used only when
            // they have clearly more words. The voice detector does not know singing, so it is off for music.
            var cuts = [UInt32](repeating: 0, count: 200)
            let most: Float = music ? 10 : 12, all: Int32 = music ? 1 : 0
            let n = Int(tinyasr_utterances(me.ear, x, x.count, 0.3, 0.2, 0.4, most, all, &cuts, 100))
            var parts: [Range<Int>] = []
            for i in 0..<n {
                let a = Int(cuts[2 * i]), b = min(Int(cuts[2 * i + 1]), x.count)
                if b > a { parts.append(a..<b) }
            }
            tinyasr_set_vad(me.ear, music ? 0 : 0.1, music ? 0 : 0.05)
            func length(_ w: [Word]) -> Double { Double(w.map(\.text.count).reduce(0, +)) }
            var words: [Word] = []
            do {
                words = try me.words(x, [0..<x.count], hurry)
                if parts.count > 1 {
                    let other = try me.words(x, parts, hurry)
                    if length(other) > length(words) * 1.5 + 3 { words = other }
                }
            } catch { return .failure(error as? Failure ?? Failure(error.localizedDescription)) }
            return .success((Self.sentences(words, music: music), Date().timeIntervalSince(began)))
        }.get()
        let limit = Double(x.count) / Double(rate)
        var cues: [Cue] = []
        for l in lines {
            try Task.checkCancellation()
            let text = Words.all.spelled(cleanText(translate ? await run { $0.translator.english(l.text) } : l.text))
            if Log.testing { Log.write("  raw: [\(l.start)-\(l.end)] \(l.text)") }
            if text.isEmpty || cues.suffix(2).filter({ $0.text == text }).count == 2 { continue }
            cues += split(settle(Cue(start: min(l.start, limit), end: min(max(l.end, l.start + 0.6), limit + 1), text: text), x, music: music))
        }
        let took = Date().timeIntervalSince(began)
        pieces += 1
        if x.count > rate * 7 { cost = pieces == 1 ? took : cost * 0.5 + took * 0.5 }
        Log.write(String(format: "  Japanese: %.1f s for %.0f s of sound, %.1f listening, %d sentences%@", took, limit, heard, lines.count, music ? ", music" : ""))
        return (cues, true)
    }
}
