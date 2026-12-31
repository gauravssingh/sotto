import Foundation
import Darwin

struct ASRWord: Equatable, Sendable, Codable {
    let text: String
    let start: Double
    let end: Double
    let join: Bool
}

struct ASREvent {
    enum Kind {
        case commit([ASRWord])
        case replace([ASRWord])
        case partial(open: [ASRWord], tail: [ASRWord])
        case eou(at: Double, p: Double)
    }
    let kind: Kind
}

enum TinyASRError: LocalizedError {
    case loadFailed(String)
    case sessionFailed(String)
    case modelNotFound(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .loadFailed(let msg): return "Failed to load model: \(msg)"
        case .sessionFailed(let msg): return "Failed to start session: \(msg)"
        case .modelNotFound(let msg): return "Model not found: \(msg)"
        case .cancelled: return "Transcription cancelled."
        }
    }
}

final class TinyASREngine {
    private var models: OpaquePointer?
    private var session: OpaquePointer?
    private var lidModel: OpaquePointer?
    private(set) var loadedModelPath: String?
    private(set) var supportedLanguages: [String] = []
    private(set) var isLIDReady: Bool = false
    let queue = DispatchQueue(label: "dev.tinyasr.engine", qos: .userInitiated)

    static func performanceCoreCount() -> UInt32 {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 {
            return UInt32(count)
        }
        return UInt32(max(1, min(4, ProcessInfo.processInfo.activeProcessorCount)))
    }

    static func formatWords(_ words: [ASRWord]) -> String {
        var out = ""
        for w in words {
            if w.join || out.isEmpty || out.hasSuffix("\n") {
                out.append(w.text)
            } else {
                out.append(" ")
                out.append(w.text)
            }
        }
        return out
    }

    func loadModel(asrPath: String, vadPath: String, paraPath: String?) throws {
        freeSession()
        if let m = models {
            tinyasr_free(m)
            models = nil
        }
        supportedLanguages = []
        loadedModelPath = nil

        var errBuf = [CChar](repeating: 0, count: 512)
        guard let m = tinyasr_load_file(asrPath, vadPath, &errBuf, errBuf.count) else {
            let msg = String(cString: errBuf)
            throw TinyASRError.loadFailed(msg.isEmpty ? "Unknown error" : msg)
        }

        if let paraPath, FileManager.default.fileExists(atPath: paraPath) {
            var pErr = [CChar](repeating: 0, count: 512)
            let ok = tinyasr_set_para_file(m, paraPath, &pErr, pErr.count)
            if ok != 1 {
                fputs("Warning: failed to load tinypar: \(String(cString: pErr))\n", stderr)
            }
        }

        tinyasr_set_threads(m, Self.performanceCoreCount())

        let count = tinyasr_lang_count(m)
        var langs: [String] = []
        langs.reserveCapacity(Int(count))
        for i in 0..<count {
            if let cstr = tinyasr_lang(m, i) {
                langs.append(String(cString: cstr))
            }
        }

        self.models = m
        self.supportedLanguages = langs
        self.loadedModelPath = asrPath
    }

    func startSession(language: String, beam: UInt32 = 0, context: String? = nil, contextScore: Float = 1.5) throws {
        freeSession()
        guard let m = models else {
            throw TinyASRError.modelNotFound("No model loaded")
        }
        var errBuf = [CChar](repeating: 0, count: 512)
        guard let s = tinyasr_session_new(m, language, nil, beam, 0, &errBuf, errBuf.count) else {
            let msg = String(cString: errBuf)
            throw TinyASRError.sessionFailed(msg.isEmpty ? "Unknown error" : msg)
        }
        if let ctx = context?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty {
            ctx.withCString { cCtx in
                tinyasr_session_set_context(s, cCtx, nil, nil, contextScore)
            }
        }
        self.session = s
    }

    func pushSession(pcm: [Float]) -> [ASREvent] {
        guard let s = session, !pcm.isEmpty else { return [] }
        guard let cstr = pcm.withUnsafeBufferPointer({ buf in
            tinyasr_session_push(s, buf.baseAddress, buf.count)
        }) else {
            return []
        }
        return Self.parseEvents(json: String(cString: cstr))
    }

    func finishSession() -> [ASREvent] {
        guard let s = session else { return [] }
        var events: [ASREvent] = []
        if let cstr = tinyasr_session_finish(s) {
            events = Self.parseEvents(json: String(cString: cstr))
        }
        freeSession()
        return events
    }

    func loadLID(lidPath: String, vadPath: String) {
        if let l = lidModel {
            tinylid_free(l)
            lidModel = nil
        }
        isLIDReady = false

        guard let lidData = try? Data(contentsOf: URL(fileURLWithPath: lidPath)) else {
            return
        }
        let loaded = lidData.withUnsafeBytes { raw -> OpaquePointer? in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return tinylid_load(base, raw.count)
        }
        guard let m = loaded else { return }

        if let vadData = try? Data(contentsOf: URL(fileURLWithPath: vadPath)) {
            vadData.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                _ = tinylid_set_vad(m, base, raw.count)
            }
        }
        tinylid_set_threads(m, Self.performanceCoreCount())
        lidModel = m
        isLIDReady = true
    }

    func detectLanguage(pcm: [Float], candidates: [String]) -> (code: String, probability: Float)? {
        guard let m = lidModel, !pcm.isEmpty else { return nil }
        let list = candidates.joined(separator: ",")
        var langBuf = [CChar](repeating: 0, count: 32)
        var prob: Float = 0
        let rc = pcm.withUnsafeBufferPointer { buf in
            list.withCString { cList in
                tinylid_detect(m, buf.baseAddress, buf.count, cList, &langBuf, langBuf.count, &prob)
            }
        }
        guard rc == 1 else { return nil }
        let code = String(cString: langBuf)
        return code.isEmpty ? nil : (code, prob)
    }

    func freeSession() {
        if let s = session {
            tinyasr_session_free(s)
            session = nil
        }
    }

    func transcribeFile(
        pcm: [Float],
        language: String,
        beam: UInt32 = 0,
        context: String? = nil,
        contextScore: Float = 1.5,
        shouldCancel: (() -> Bool)? = nil,
        onProgress: ((Float, String) -> Void)? = nil
    ) throws -> [ASRWord] {
        guard let m = models else {
            throw TinyASRError.modelNotFound("No model loaded")
        }
        var errBuf = [CChar](repeating: 0, count: 512)
        guard let f = tinyasr_file_new(m, language, beam, &errBuf, errBuf.count) else {
            let msg = String(cString: errBuf)
            throw TinyASRError.sessionFailed(msg.isEmpty ? "Unknown error" : msg)
        }
        defer { tinyasr_file_free(f) }
        if let ctx = context?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty {
            ctx.withCString { cCtx in
                tinyasr_file_set_context(f, cCtx, nil, nil, contextScore)
            }
        }

        var allWords: [ASRWord] = []
        let chunkSize = 16000 * 10 // 10 s chunks
        var offset = 0

        func drain() {
            while let cstr = tinyasr_file_next(f) {
                let words = Self.parseWordsArray(json: String(cString: cstr))
                if !words.isEmpty {
                    allWords.append(contentsOf: words)
                    onProgress?(tinyasr_file_progress(f), Self.formatWords(allWords))
                }
            }
        }

        while offset < pcm.count {
            if shouldCancel?() == true {
                throw TinyASRError.cancelled
            }
            let end = min(offset + chunkSize, pcm.count)
            pcm.withUnsafeBufferPointer { buf in
                if let base = buf.baseAddress {
                    tinyasr_file_push(f, base + offset, end - offset)
                }
            }
            drain()
            offset = end
        }

        if shouldCancel?() == true {
            throw TinyASRError.cancelled
        }
        tinyasr_file_finish(f)
        drain()
        onProgress?(1.0, Self.formatWords(allWords))
        return allWords
    }

    deinit {
        freeSession()
        if let l = lidModel {
            tinylid_free(l)
        }
        if let m = models {
            tinyasr_free(m)
        }
    }

    private static func parseWords(from raw: [[String: Any]]) -> [ASRWord] {
        raw.compactMap { item in
            guard let text = item["text"] as? String else { return nil }
            let start = (item["start"] as? NSNumber)?.doubleValue ?? 0
            let end = (item["end"] as? NSNumber)?.doubleValue ?? 0
            let join = (item["join"] as? Bool) ?? false
            return ASRWord(text: text, start: start, end: end, join: join)
        }
    }

    private static func parseWordsArray(json: String) -> [ASRWord] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return parseWords(from: arr)
    }

    private static func parseEvents(json: String) -> [ASREvent] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        var out: [ASREvent] = []
        out.reserveCapacity(arr.count)
        for obj in arr {
            guard let type = obj["type"] as? String else { continue }
            switch type {
            case "commit":
                if let raw = obj["words"] as? [[String: Any]] {
                    out.append(ASREvent(kind: .commit(parseWords(from: raw))))
                }
            case "replace":
                if let raw = obj["words"] as? [[String: Any]] {
                    out.append(ASREvent(kind: .replace(parseWords(from: raw))))
                }
            case "partial":
                let open = (obj["open"] as? [[String: Any]]).map(parseWords(from:)) ?? []
                let tail = (obj["tail"] as? [[String: Any]]).map(parseWords(from:)) ?? []
                out.append(ASREvent(kind: .partial(open: open, tail: tail)))
            case "eou":
                let at = (obj["at"] as? NSNumber)?.doubleValue ?? 0
                let p = (obj["p"] as? NSNumber)?.doubleValue ?? 0
                out.append(ASREvent(kind: .eou(at: at, p: p)))
            default:
                break
            }
        }
        return out
    }
}
