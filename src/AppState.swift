import Foundation
import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import Darwin
import ServiceManagement

struct PerfMetricEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let label: String
    let source: TranscriptRecord.Source
    let audioSeconds: Double
    let inferenceMs: Double
    let wordCount: Int
    let speedX: Double
    let avgChunkMs: Double?
    let peakChunkMs: Double?
    let ttfwMs: Double?
}

struct ModelPack: Identifiable, Hashable {
    let id: String
    let displayName: String
    let shortName: String
    let fileName: String // without .gz
    let sizeHint: String
}

struct SelectedFileInfo: Equatable {
    let url: URL
    let name: String
    let durationSeconds: Double
    let fileSizeBytes: Int64
    let fileExtension: String

    var formattedDuration: String {
        let s = max(0, Int(durationSeconds.rounded()))
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

struct AppErrorInfo: Equatable {
    enum RecoveryAction: Equatable {
        case dismiss
        case openMicSettings
        case retryLastFile
        case reloadModel
    }

    let title: String
    let message: String
    let recovery: RecoveryAction
    let recoveryLabel: String
}

enum AppPhase: Equatable {
    case loading
    case ready
    case recording
    case processing
    case completed
    case error
}

final class AppState: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let availablePacks: [ModelPack] = [
        ModelPack(id: "en-ru-uk", displayName: "English / Russian / Ukrainian", shortName: "English, RU, UK", fileName: "en-ru-uk.tzf", sizeHint: "32 MiB"),
        ModelPack(id: "hi-mr-ur", displayName: "Hindi / Marathi / Urdu", shortName: "Hindi, MR, UR", fileName: "hi-mr-ur.tzf", sizeHint: "30 MiB"),
        ModelPack(id: "en-es-it-pt", displayName: "English / Spanish / Italian / Portuguese", shortName: "English, ES, IT, PT", fileName: "en-es-it-pt.tzf", sizeHint: "31 MiB"),
        ModelPack(id: "fr-de", displayName: "French / German", shortName: "French, DE", fileName: "fr-de.tzf", sizeHint: "31 MiB"),
        ModelPack(id: "ta-te-kn-ml", displayName: "Tamil / Telugu / Kannada / Malayalam", shortName: "TA, TE, KN, ML", fileName: "ta-te-kn-ml.tzf", sizeHint: "37 MiB"),
        ModelPack(id: "gu-bn-pa-si-or-as", displayName: "Gujarati / Bengali / Punjabi / Sinhala / Odia / Assamese", shortName: "GU, BN, PA, OR, AS", fileName: "gu-bn-pa-si-or-as.tzf", sizeHint: "37 MiB"),
        ModelPack(id: "zh", displayName: "Chinese (Simplified / Traditional)", shortName: "Chinese", fileName: "zh.tzf", sizeHint: "36 MiB"),
        ModelPack(id: "ja", displayName: "Japanese", shortName: "Japanese", fileName: "ja.tzf", sizeHint: "37 MiB"),
        ModelPack(id: "ko", displayName: "Korean", shortName: "Korean", fileName: "ko.tzf", sizeHint: "36 MiB"),
        ModelPack(id: "ar", displayName: "Arabic", shortName: "Arabic", fileName: "ar.tzf", sizeHint: "30 MiB"),
    ]

    private enum DefaultsKey {
        static let selectedPackID = "tinyasr.selectedPackID"
        static let selectedLanguage = "tinyasr.selectedLanguage"
        static let autoDetectLanguage = "tinyasr.autoDetectLanguage"
        static let autoPaste = "tinyasr.autoPaste"
        static let showTimestamps = "tinyasr.showTimestamps"
        static let hotkeyPreset = "tinyasr.hotkeyPreset"
        static let dictationMode = "tinyasr.dictationMode"
        static let inputDeviceUID = "tinyasr.inputDeviceUID"
        static let showHUD = "tinyasr.showHUD"
        static let startInMenuBarOnly = "tinyasr.startInMenuBarOnly"
        static let customVocabulary = "tinyasr.customVocabulary"
        static let contextBiasScore = "tinyasr.contextBiasScore"
        static let replaceRules = "tinyasr.replaceRules"
        static let stripFillerWords = "tinyasr.stripFillerWords"
        static let aiCleanupConfig = "tinyasr.aiCleanupConfig"
    }

    // Core UI state
    @Published var phase: AppPhase = .loading
    @Published var selectedPack: ModelPack
    @Published var languages: [String] = []
    @Published var selectedLanguage: String {
        didSet { UserDefaults.standard.set(selectedLanguage, forKey: DefaultsKey.selectedLanguage) }
    }
    @Published var autoDetectLanguage: Bool {
        didSet { UserDefaults.standard.set(autoDetectLanguage, forKey: DefaultsKey.autoDetectLanguage) }
    }
    @Published var autoPaste: Bool {
        didSet { UserDefaults.standard.set(autoPaste, forKey: DefaultsKey.autoPaste) }
    }
    @Published var showTimestamps: Bool {
        didSet { UserDefaults.standard.set(showTimestamps, forKey: DefaultsKey.showTimestamps) }
    }
    @Published var hotkeyPreset: HotkeyPreset {
        didSet {
            UserDefaults.standard.set(hotkeyPreset.rawValue, forKey: DefaultsKey.hotkeyPreset)
            registerGlobalHotkey()
        }
    }
    @Published var dictationMode: DictationMode {
        didSet { UserDefaults.standard.set(dictationMode.rawValue, forKey: DefaultsKey.dictationMode) }
    }
    @Published var selectedInputUID: String {
        didSet {
            UserDefaults.standard.set(selectedInputUID, forKey: DefaultsKey.inputDeviceUID)
            audio.selectedDeviceUID = selectedInputUID.isEmpty ? nil : selectedInputUID
        }
    }
    @Published var availableInputDevices: [AudioInputDevice] = []
    @Published var showHUD: Bool {
        didSet { UserDefaults.standard.set(showHUD, forKey: DefaultsKey.showHUD) }
    }
    @Published var startInMenuBarOnly: Bool {
        didSet { UserDefaults.standard.set(startInMenuBarOnly, forKey: DefaultsKey.startInMenuBarOnly) }
    }
    @Published var customVocabulary: String {
        didSet { UserDefaults.standard.set(customVocabulary, forKey: DefaultsKey.customVocabulary) }
    }
    @Published var contextBiasScore: Double {
        didSet { UserDefaults.standard.set(contextBiasScore, forKey: DefaultsKey.contextBiasScore) }
    }
    @Published var replaceRules: [ReplaceRule] {
        didSet {
            if let data = try? JSONEncoder().encode(replaceRules) {
                UserDefaults.standard.set(data, forKey: DefaultsKey.replaceRules)
            }
        }
    }
    @Published var stripFillerWords: Bool {
        didSet { UserDefaults.standard.set(stripFillerWords, forKey: DefaultsKey.stripFillerWords) }
    }
    @Published var aiCleanupConfig: AICleanupConfig {
        didSet {
            if let data = try? JSONEncoder().encode(aiCleanupConfig) {
                UserDefaults.standard.set(data, forKey: DefaultsKey.aiCleanupConfig)
            }
        }
    }
    @Published var aiTestStatus: String?
    @Published var isTestingAI: Bool = false
    @Published var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @Published var hudStatusMessage: String?
    @Published var showHistorySidebar: Bool = false

    // Engine & permission status
    @Published var isLIDReady: Bool = false
    @Published var isModelReady: Bool = false
    @Published var isLoadingModel: Bool = false
    @Published var isRecording: Bool = false
    @Published var isTranscribingFile: Bool = false
    @Published var micPermission: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @Published var accessibilityTrusted: Bool = AutoPasteHelper.isAccessibilityTrusted(prompt: false)

    // Audio level & waveform history (real RMS values)
    @Published var audioLevel: Float = 0
    @Published var audioHistoryLevels: [Float] = Array(repeating: 0.04, count: 36)
    @Published var recordingElapsed: TimeInterval = 0

    // File processing & playback
    @Published var stagedFile: SelectedFileInfo?
    @Published var activeFile: SelectedFileInfo?
    @Published var fileProgress: Float = 0
    @Published var processingElapsed: TimeInterval = 0
    @Published var lastInferenceSpeedX: Double?
    @Published var lastInferenceMs: Double?
    @Published var modelLoadMs: Double?
    @Published var liveAvgChunkMs: Double?
    @Published var livePeakChunkMs: Double?
    @Published var liveTTFWMs: Double?
    @Published var memoryMB: Double = 0
    @Published var recentMetrics: [PerfMetricEntry] = []
    @Published var isPlaying: Bool = false
    @Published var playbackTime: TimeInterval = 0
    @Published var playbackDuration: TimeInterval = 0

    // Transcript & history
    @Published var committedWords: [ASRWord] = []
    @Published var partialText: String = ""
    @Published var editableTranscript: String = ""
    @Published var activeRecordID: UUID?
    @Published var lastSource: TranscriptRecord.Source = .dictation
    @Published var lastDurationSeconds: Double = 0
    @Published var statusText: String = "Initializing…"
    @Published var toastMessage: String?
    @Published var errorInfo: AppErrorInfo?

    let history = HistoryStore()
    let perfCores: UInt32 = TinyASREngine.performanceCoreCount()
    let appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"

    let modelsDir: URL
    let unpackedDir: URL

    private let engine = TinyASREngine()
    private let audio = AudioCapture()
    private lazy var hudController = DictationHUDController(state: self)
    private var audioPlayer: AVAudioPlayer?
    private var playbackTimer: Timer?
    private var recordingTimer: Timer?
    private var processingTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var recordingFromHotkey = false
    private var recordingStartCommittedCount = 0
    private var pendingAutoDetectPCM: [Float] = []
    private var liveSessionStarted = false
    private var livePushCount = 0
    private var liveTotalPushMs: Double = 0
    private var livePeakPushMs: Double = 0
    private var liveSessionStartWall: CFAbsoluteTime = 0
    private var liveRecordedTTFW = false
    private let cancelLock = NSLock()
    private var _cancelRequested = false

    private var isCancelRequested: Bool {
        get {
            cancelLock.lock()
            defer { cancelLock.unlock() }
            return _cancelRequested
        }
        set {
            cancelLock.lock()
            _cancelRequested = newValue
            cancelLock.unlock()
        }
    }

    var committedText: String {
        TinyASREngine.formatWords(committedWords)
    }

    var liveTranscriptPreview: String {
        let c = committedText
        if partialText.isEmpty { return c }
        if c.isEmpty { return partialText }
        return c.hasSuffix("\n") ? (c + partialText) : (c + " " + partialText)
    }

    var wordCount: Int {
        let text = (phase == .completed ? editableTranscript : liveTranscriptPreview)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return 0 }
        return text.split { $0.isWhitespace || $0.isNewline }.count
    }

    var timestampSegments: [(start: Double, text: String)] {
        guard !committedWords.isEmpty else { return [] }
        var segments: [(start: Double, text: String)] = []
        var bucketWords: [ASRWord] = []
        var bucketStart: Double = committedWords[0].start

        for word in committedWords {
            if bucketWords.isEmpty {
                bucketStart = word.start
            }
            bucketWords.append(word)
            let isBreak = word.text.hasSuffix(".") || word.text.hasSuffix("?") || word.text.hasSuffix("!") || word.text.contains("\n") || bucketWords.count >= 18
            if isBreak {
                let text = TinyASREngine.formatWords(bucketWords).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    segments.append((bucketStart, text))
                }
                bucketWords.removeAll(keepingCapacity: true)
            }
        }
        if !bucketWords.isEmpty {
            let text = TinyASREngine.formatWords(bucketWords).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                segments.append((bucketStart, text))
            }
        }
        return segments
    }

    static func displayName(for code: String) -> String {
        let locale = Locale(identifier: "en")
        let base = code.split(separator: "-").first.map(String.init) ?? code
        if let name = locale.localizedString(forLanguageCode: base) {
            return code.contains("-") ? "\(name) (\(code))" : name
        }
        return code.uppercased()
    }

    override init() {
        let defaults = UserDefaults.standard
        let savedPackID = defaults.string(forKey: DefaultsKey.selectedPackID)
        self.selectedPack = Self.availablePacks.first(where: { $0.id == savedPackID }) ?? Self.availablePacks[0]
        self.selectedLanguage = defaults.string(forKey: DefaultsKey.selectedLanguage) ?? "en"
        self.autoDetectLanguage = defaults.bool(forKey: DefaultsKey.autoDetectLanguage)
        if defaults.object(forKey: DefaultsKey.autoPaste) == nil {
            self.autoPaste = true
        } else {
            self.autoPaste = defaults.bool(forKey: DefaultsKey.autoPaste)
        }
        self.showTimestamps = defaults.bool(forKey: DefaultsKey.showTimestamps)
        self.hotkeyPreset = HotkeyPreset(rawValue: defaults.string(forKey: DefaultsKey.hotkeyPreset) ?? "") ?? .optionSpace
        self.dictationMode = DictationMode(rawValue: defaults.string(forKey: DefaultsKey.dictationMode) ?? "") ?? .toggle
        self.selectedInputUID = defaults.string(forKey: DefaultsKey.inputDeviceUID) ?? ""
        self.showHUD = defaults.object(forKey: DefaultsKey.showHUD) == nil ? true : defaults.bool(forKey: DefaultsKey.showHUD)
        self.startInMenuBarOnly = defaults.bool(forKey: DefaultsKey.startInMenuBarOnly)
        self.customVocabulary = defaults.string(forKey: DefaultsKey.customVocabulary) ?? ""
        let savedScore = defaults.double(forKey: DefaultsKey.contextBiasScore)
        self.contextBiasScore = savedScore > 0 ? savedScore : 1.5
        if let rulesData = defaults.data(forKey: DefaultsKey.replaceRules),
           let decoded = try? JSONDecoder().decode([ReplaceRule].self, from: rulesData) {
            self.replaceRules = decoded
        } else {
            self.replaceRules = TextPostProcessor.defaultRules
        }
        self.stripFillerWords = defaults.bool(forKey: DefaultsKey.stripFillerWords)
        if let aiData = defaults.data(forKey: DefaultsKey.aiCleanupConfig),
           let decoded = try? JSONDecoder().decode(AICleanupConfig.self, from: aiData) {
            self.aiCleanupConfig = decoded
        } else {
            self.aiCleanupConfig = AICleanupConfig()
        }

        let base = Self.resolveProjectRoot()
        self.modelsDir = base.appendingPathComponent("models")
        self.unpackedDir = base.appendingPathComponent("models-unpacked")
        super.init()

        self.audio.selectedDeviceUID = self.selectedInputUID.isEmpty ? nil : self.selectedInputUID
        self.refreshInputDevices()

        try? FileManager.default.createDirectory(at: unpackedDir, withIntermediateDirectories: true)

        audio.onLevel = { [weak self] level in
            DispatchQueue.main.async {
                guard let self else { return }
                self.audioLevel = level
                var next = self.audioHistoryLevels
                next.append(max(0.04, level))
                if next.count > 36 {
                    next.removeFirst(next.count - 36)
                }
                self.audioHistoryLevels = next
            }
        }

        audio.onSamples = { [weak self] samples in
            guard let self else { return }
            self.engine.queue.async {
                if !self.liveSessionStarted {
                    self.pendingAutoDetectPCM.append(contentsOf: samples)
                    if self.pendingAutoDetectPCM.count >= 32000 {
                        let detected = self.engine.detectLanguage(
                            pcm: self.pendingAutoDetectPCM,
                            candidates: self.engine.supportedLanguages
                        )
                        let chosen = detected?.code ?? self.selectedLanguage
                        do {
                            try self.engine.startSession(
                                language: chosen,
                                beam: 0,
                                context: self.customVocabulary,
                                contextScore: Float(self.contextBiasScore)
                            )
                            self.liveSessionStarted = true
                            let events = self.engine.pushSession(pcm: self.pendingAutoDetectPCM)
                            self.pendingAutoDetectPCM.removeAll(keepingCapacity: false)
                            DispatchQueue.main.async {
                                self.selectedLanguage = chosen
                                if let prob = detected?.probability {
                                    self.statusText = String(format: "Listening (%@ %.0f%%)…", Self.displayName(for: chosen), prob * 100)
                                } else {
                                    self.statusText = "Listening (\(Self.displayName(for: chosen)))…"
                                }
                            }
                            if !events.isEmpty {
                                self.handle(events: events)
                            }
                        } catch {
                            DispatchQueue.main.async {
                                self.setError(
                                    title: "Could not start live recognition",
                                    message: error.localizedDescription,
                                    recovery: .dismiss,
                                    label: "Dismiss"
                                )
                            }
                        }
                    }
                    return
                }

                let tPushStart = CFAbsoluteTimeGetCurrent()
                let events = self.engine.pushSession(pcm: samples)
                let pushMs = (CFAbsoluteTimeGetCurrent() - tPushStart) * 1000.0
                self.livePushCount += 1
                self.liveTotalPushMs += pushMs
                if pushMs > self.livePeakPushMs { self.livePeakPushMs = pushMs }
                let avgMs = self.liveTotalPushMs / Double(self.livePushCount)
                let peakMs = self.livePeakPushMs
                let hasWords = events.contains {
                    switch $0.kind {
                    case .commit(let w): return !w.isEmpty
                    case .partial(let o, let t): return !o.isEmpty || !t.isEmpty
                    case .replace(let w): return !w.isEmpty
                    case .eou: return false
                    }
                }
                var ttfwUpdate: Double? = nil
                if hasWords && !self.liveRecordedTTFW && self.liveSessionStartWall > 0 {
                    self.liveRecordedTTFW = true
                    ttfwUpdate = (CFAbsoluteTimeGetCurrent() - self.liveSessionStartWall) * 1000.0
                }
                DispatchQueue.main.async {
                    self.liveAvgChunkMs = avgMs
                    self.livePeakChunkMs = peakMs
                    if let ttfwUpdate {
                        self.liveTTFWMs = ttfwUpdate
                    }
                }
                if !events.isEmpty {
                    self.handle(events: events)
                }
            }
        }

        registerGlobalHotkey()

        loadPack(selectedPack)
    }

    func registerGlobalHotkey() {
        HotkeyManager.shared.register(
            preset: hotkeyPreset,
            onKeyDown: { [weak self] in
                guard let self else { return }
                switch self.dictationMode {
                case .toggle:
                    self.toggleRecording(fromHotkey: true)
                case .pushToTalk:
                    if !self.isRecording {
                        self.startRecording(fromHotkey: true)
                    }
                }
            },
            onKeyUp: { [weak self] in
                guard let self else { return }
                if self.dictationMode == .pushToTalk && self.isRecording {
                    self.stopRecording()
                }
            }
        )
    }

    func refreshInputDevices() {
        availableInputDevices = AudioCapture.listInputDevices()
    }

    func testAICleanupConnection() {
        isTestingAI = true
        aiTestStatus = "Testing…"
        let cfg = aiCleanupConfig
        Task {
            let result = await TextPostProcessor.runAICleanup("um hello herder this is a test", config: cfg)
            await MainActor.run {
                self.isTestingAI = false
                if result.usedAI {
                    self.aiTestStatus = "OK → \"\(result.text)\""
                } else {
                    self.aiTestStatus = "Failed: \(result.error ?? "AI provider is off")"
                }
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast("Could not update Launch at Login")
        }
    }

    // MARK: - Helpers & Permissions

    func showToast(_ message: String) {
        toastWorkItem?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            toastMessage = message
        }
        let item = DispatchWorkItem { [weak self] in
            withAnimation(.easeInOut(duration: 0.22)) {
                self?.toastMessage = nil
            }
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: item)
    }

    func refreshPermissions(promptAccessibility: Bool = false) {
        micPermission = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibilityTrusted = AutoPasteHelper.isAccessibilityTrusted(prompt: promptAccessibility)
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openHistoryFolder() {
        let dir = history.storageURL.deletingLastPathComponent()
        NSWorkspace.shared.open(dir)
    }

    func refreshMemoryUsage() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            memoryMB = Double(info.resident_size) / (1024.0 * 1024.0)
        }
    }

    private func recordMetric(_ entry: PerfMetricEntry) {
        recentMetrics.insert(entry, at: 0)
        if recentMetrics.count > 12 {
            recentMetrics = Array(recentMetrics.prefix(12))
        }
        refreshMemoryUsage()
    }

    func requestMicrophonePermission() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
            DispatchQueue.main.async {
                self?.micPermission = AVCaptureDevice.authorizationStatus(for: .audio)
            }
        }
    }

    private func setError(title: String, message: String, recovery: AppErrorInfo.RecoveryAction, label: String) {
        errorInfo = AppErrorInfo(title: title, message: message, recovery: recovery, recoveryLabel: label)
        phase = .error
        statusText = title
    }

    func performErrorRecovery() {
        guard let err = errorInfo else { return }
        switch err.recovery {
        case .dismiss:
            errorInfo = nil
            phase = editableTranscript.isEmpty ? .ready : .completed
            statusText = isModelReady ? "Ready" : "Unavailable"
        case .openMicSettings:
            openMicrophoneSettings()
        case .retryLastFile:
            errorInfo = nil
            retryLastFile()
        case .reloadModel:
            errorInfo = nil
            loadPack(selectedPack)
        }
    }

    private static func resolveProjectRoot() -> URL {
        if let root = Bundle.main.object(forInfoDictionaryKey: "TinyASRRoot") as? String,
           FileManager.default.fileExists(atPath: root) {
            return URL(fileURLWithPath: root)
        }
        let repoFallback = URL(fileURLWithPath: "/Users/gauravsingh/projects/tinyasr")
        if FileManager.default.fileExists(atPath: repoFallback.appendingPathComponent("models").path) {
            return repoFallback
        }
        return Bundle.main.bundleURL.deletingLastPathComponent()
    }

    private func ensureUnpacked(fileName: String) throws -> URL {
        let dest = unpackedDir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: dest.path) {
            return dest
        }
        let gz = modelsDir.appendingPathComponent(fileName + ".gz")
        guard FileManager.default.fileExists(atPath: gz.path) else {
            throw TinyASRError.modelNotFound("The model file \(gz.lastPathComponent) is missing from the models directory.")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        proc.arguments = ["-kc", gz.path]
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let handle = try FileHandle(forWritingTo: dest)
        proc.standardOutput = handle
        try proc.run()
        proc.waitUntilExit()
        try? handle.close()
        if proc.terminationStatus != 0 {
            try? FileManager.default.removeItem(at: dest)
            throw TinyASRError.loadFailed("Could not unpack \(gz.lastPathComponent).")
        }
        return dest
    }

    // MARK: - Model Loading

    func loadPack(_ pack: ModelPack) {
        if isRecording { stopRecording() }
        if isTranscribingFile { cancelTranscription() }
        selectedPack = pack
        UserDefaults.standard.set(pack.id, forKey: DefaultsKey.selectedPackID)
        isLoadingModel = true
        isModelReady = false
        errorInfo = nil
        phase = .loading
        statusText = "Loading \(pack.shortName)…"

        engine.queue.async { [weak self] in
            guard let self else { return }
            do {
                let loadStart = CFAbsoluteTimeGetCurrent()
                let asrURL = try self.ensureUnpacked(fileName: pack.fileName)
                let vadURL = try self.ensureUnpacked(fileName: "silero_vad.onnx")
                let paraURL = try? self.ensureUnpacked(fileName: "tinypar.tpar")
                try self.engine.loadModel(
                    asrPath: asrURL.path,
                    vadPath: vadURL.path,
                    paraPath: paraURL?.path
                )
                if !self.engine.isLIDReady,
                   let lidURL = try? self.ensureUnpacked(fileName: "tinylid.bin") {
                    self.engine.loadLID(lidPath: lidURL.path, vadPath: vadURL.path)
                }
                let loadMs = (CFAbsoluteTimeGetCurrent() - loadStart) * 1000.0
                let langs = self.engine.supportedLanguages
                let lidReady = self.engine.isLIDReady
                DispatchQueue.main.async {
                    self.languages = langs
                    self.isLIDReady = lidReady
                    self.modelLoadMs = loadMs
                    if !langs.contains(self.selectedLanguage), let first = langs.first {
                        self.selectedLanguage = first
                    }
                    self.isLoadingModel = false
                    self.isModelReady = true
                    self.phase = self.editableTranscript.isEmpty ? .ready : .completed
                    self.statusText = "Ready"
                    self.refreshMemoryUsage()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoadingModel = false
                    self.isModelReady = false
                    self.setError(
                        title: "Failed to load speech model",
                        message: error.localizedDescription,
                        recovery: .reloadModel,
                        label: "Retry Load"
                    )
                }
            }
        }
    }

    // MARK: - Live Dictation

    func toggleRecording(fromHotkey: Bool = false) {
        if isRecording {
            stopRecording()
        } else {
            startRecording(fromHotkey: fromHotkey)
        }
    }

    private func startRecordingTimer() {
        recordingTimer?.invalidate()
        recordingElapsed = 0
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.recordingElapsed += 0.2
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    func startRecording(fromHotkey: Bool = false) {
        guard isModelReady, !isRecording, !isTranscribingFile else { return }
        stopPlayback()
        errorInfo = nil
        recordingFromHotkey = fromHotkey
        committedWords = []
        partialText = ""
        activeFile = nil
        stagedFile = nil
        activeRecordID = nil
        lastInferenceSpeedX = nil
        lastInferenceMs = nil
        liveAvgChunkMs = nil
        livePeakChunkMs = nil
        liveTTFWMs = nil
        livePushCount = 0
        liveTotalPushMs = 0
        livePeakPushMs = 0
        liveRecordedTTFW = false
        liveSessionStartWall = CFAbsoluteTimeGetCurrent()
        audioHistoryLevels = Array(repeating: 0.04, count: 36)
        recordingStartCommittedCount = 0
        let useAutoLID = autoDetectLanguage && isLIDReady

        let begin = { [weak self] in
            guard let self else { return }
            let lang = self.selectedLanguage
            self.engine.queue.async {
                do {
                    self.pendingAutoDetectPCM.removeAll(keepingCapacity: false)
                    if useAutoLID {
                        self.liveSessionStarted = false
                    } else {
                        try self.engine.startSession(
                            language: lang,
                            beam: 0,
                            context: self.customVocabulary,
                            contextScore: Float(self.contextBiasScore)
                        )
                        self.liveSessionStarted = true
                    }
                    DispatchQueue.main.async {
                        do {
                            try self.audio.start()
                            self.isRecording = true
                            self.hudStatusMessage = nil
                            self.phase = .recording
                            self.startRecordingTimer()
                            if self.showHUD && (fromHotkey || !NSApp.isActive) {
                                self.hudController.show()
                            }
                            self.statusText = useAutoLID ? "Listening (auto-detecting)…" : "Listening (\(Self.displayName(for: lang)))…"
                        } catch {
                            self.engine.queue.async {
                                self.engine.freeSession()
                                self.liveSessionStarted = false
                            }
                            self.setError(
                                title: "Could not access microphone",
                                message: "Check that an input device is connected and not blocked by another app.",
                                recovery: .openMicSettings,
                                label: "Open Sound / Mic Settings"
                            )
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.setError(
                            title: "Could not start dictation",
                            message: error.localizedDescription,
                            recovery: .dismiss,
                            label: "Dismiss"
                        )
                    }
                }
            }
        }

        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        micPermission = status
        switch status {
        case .authorized:
            begin()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.micPermission = AVCaptureDevice.authorizationStatus(for: .audio)
                    if granted {
                        begin()
                    } else {
                        self?.setError(
                            title: "Microphone access is required",
                            message: "Allow Sotto to access your microphone in System Settings to start live dictation.",
                            recovery: .openMicSettings,
                            label: "Open System Settings"
                        )
                    }
                }
            }
        default:
            setError(
                title: "Microphone access is denied",
                message: "Enable Microphone permission for Sotto in System Settings → Privacy & Security → Microphone.",
                recovery: .openMicSettings,
                label: "Open System Settings"
            )
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        audio.stop()
        stopRecordingTimer()
        let capturedDuration = recordingElapsed
        isRecording = false
        statusText = "Finalizing…"
        let shouldPaste = recordingFromHotkey && autoPaste
        recordingFromHotkey = false

        engine.queue.async { [weak self] in
            guard let self else { return }
            var events: [ASREvent] = []
            if !self.liveSessionStarted && !self.pendingAutoDetectPCM.isEmpty {
                let detected = self.engine.detectLanguage(
                    pcm: self.pendingAutoDetectPCM,
                    candidates: self.engine.supportedLanguages
                )
                let chosen = detected?.code ?? self.selectedLanguage
                if (try? self.engine.startSession(
                    language: chosen,
                    beam: 0,
                    context: self.customVocabulary,
                    contextScore: Float(self.contextBiasScore)
                )) != nil {
                    events.append(contentsOf: self.engine.pushSession(pcm: self.pendingAutoDetectPCM))
                    events.append(contentsOf: self.engine.finishSession())
                    DispatchQueue.main.async {
                        self.selectedLanguage = chosen
                    }
                }
                self.pendingAutoDetectPCM.removeAll(keepingCapacity: false)
            } else {
                events = self.engine.finishSession()
            }
            self.liveSessionStarted = false

            DispatchQueue.main.async {
                self.apply(events: events)
                self.partialText = ""
                let rawText = self.committedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let rules = self.replaceRules
                let stripFillers = self.stripFillerWords
                let aiConfig = self.aiCleanupConfig
                let deterministicText = TextPostProcessor.applyDeterministic(
                    rawText,
                    rules: rules,
                    stripFillers: stripFillers
                )
                let finalize: (String, String?) -> Void = { finalText, aiNote in
                    self.editableTranscript = finalText
                    self.lastSource = .dictation
                    self.lastDurationSeconds = capturedDuration

                    if !finalText.isEmpty {
                        let wordsCount = finalText.split { $0.isWhitespace || $0.isNewline }.count
                        let avgChunk = self.liveAvgChunkMs
                        let peakChunk = self.livePeakChunkMs
                        let ttfw = self.liveTTFWMs
                        let totalInfMs = self.liveTotalPushMs
                        let speedX = totalInfMs > 0 ? (capturedDuration / (totalInfMs / 1000.0)) : 0
                        if totalInfMs > 0 {
                            self.lastInferenceMs = totalInfMs
                            self.lastInferenceSpeedX = speedX
                        }
                        self.recordMetric(PerfMetricEntry(
                            timestamp: Date(),
                            label: Self.makeDictationTitle(from: finalText),
                            source: .dictation,
                            audioSeconds: capturedDuration,
                            inferenceMs: totalInfMs,
                            wordCount: wordsCount,
                            speedX: speedX,
                            avgChunkMs: avgChunk,
                            peakChunkMs: peakChunk,
                            ttfwMs: ttfw
                        ))

                        let record = TranscriptRecord(
                            id: UUID(),
                            title: Self.makeDictationTitle(from: finalText),
                            source: .dictation,
                            language: self.selectedLanguage,
                            modelPackID: self.selectedPack.id,
                            createdAt: Date(),
                            durationSeconds: capturedDuration,
                            text: finalText,
                            filePath: nil,
                            words: self.committedWords
                        )
                        self.history.add(record)
                        self.activeRecordID = record.id
                        self.phase = .completed
                        self.statusText = "Completed"

                        if shouldPaste {
                            let trusted = AutoPasteHelper.isAccessibilityTrusted(prompt: false)
                            self.accessibilityTrusted = trusted
                            AutoPasteHelper.pasteText(finalText, restoreClipboard: true)
                            let msg = trusted ? "Pasted" : "Copied"
                            self.showToast(aiNote ?? (trusted ? "Pasted into active app" : "Copied — grant System Override to auto-paste"))
                            if self.showHUD {
                                self.hudStatusMessage = msg
                                self.hudController.showBrieflyThenHide(delay: 1.2)
                            }
                        } else {
                            if let aiNote { self.showToast(aiNote) }
                            if self.showHUD { self.hudController.hide() }
                        }
                    } else {
                        self.phase = .ready
                        self.statusText = "No speech detected"
                        self.showToast("No speech detected")
                        if self.showHUD {
                            self.hudStatusMessage = "No speech detected"
                            self.hudController.showBrieflyThenHide(delay: 1.1)
                        }
                    }
                }

                if aiConfig.provider == .openAICompatible && !deterministicText.isEmpty {
                    self.statusText = "Cleaning up with local LLM…"
                    if self.showHUD {
                        self.hudStatusMessage = "Cleaning up…"
                        self.hudController.show()
                    }
                    Task {
                        let res = await TextPostProcessor.runAICleanup(deterministicText, config: aiConfig)
                        await MainActor.run {
                            let note = res.usedAI ? nil : "AI cleanup skipped (\(res.error ?? "unavailable"))"
                            finalize(res.text, note)
                        }
                    }
                } else {
                    finalize(deterministicText, nil)
                }
            }
        }
    }

    private static func makeDictationTitle(from text: String) -> String {
        let words = text.split { $0.isWhitespace || $0.isNewline }.prefix(6)
        let title = words.joined(separator: " ")
        return title.count > 44 ? String(title.prefix(44)) + "…" : title
    }

    // MARK: - Audio File Import, Preview, Transcription & Cancellation

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
            guard let self, let url else { return }
            DispatchQueue.main.async {
                self.stageAudioFile(url: url)
            }
        }
        return true
    }

    func pickAudioFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Select an audio note or recording to transcribe locally"
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav, .aiff]
        if panel.runModal() == .OK, let url = panel.url {
            stageAudioFile(url: url)
        }
    }

    func stageAudioFile(url: URL) {
        guard !isRecording, !isTranscribingFile else { return }
        stopPlayback()
        errorInfo = nil

        let size: Int64 = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        var duration: Double = 0
        if let f = try? AVAudioFile(forReading: url) {
            duration = Double(f.length) / max(1, f.processingFormat.sampleRate)
        }

        stagedFile = SelectedFileInfo(
            url: url,
            name: url.lastPathComponent,
            durationSeconds: duration,
            fileSizeBytes: size,
            fileExtension: url.pathExtension.uppercased()
        )
        phase = .ready
        statusText = "Ready to transcribe \(url.lastPathComponent)"
    }

    func clearStagedFile() {
        stagedFile = nil
        statusText = "Ready"
    }

    func transcribeStagedFile() {
        guard let file = stagedFile else { return }
        transcribeFile(info: file)
    }

    func retryLastFile() {
        guard let info = activeFile ?? stagedFile else { return }
        transcribeFile(info: info)
    }

    func cancelTranscription() {
        guard isTranscribingFile else { return }
        isCancelRequested = true
        statusText = "Cancelling…"
    }

    private func startProcessingTimer() {
        processingTimer?.invalidate()
        processingElapsed = 0
        processingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.processingElapsed += 0.1
        }
    }

    private func stopProcessingTimer() {
        processingTimer?.invalidate()
        processingTimer = nil
    }

    func transcribeFile(url: URL) {
        stageAudioFile(url: url)
        if let info = stagedFile {
            transcribeFile(info: info)
        }
    }

    private func transcribeFile(info: SelectedFileInfo) {
        guard isModelReady, !isRecording, !isTranscribingFile else { return }
        stopPlayback()
        errorInfo = nil
        isCancelRequested = false
        isTranscribingFile = true
        phase = .processing
        fileProgress = 0
        partialText = ""
        committedWords = []
        editableTranscript = ""
        activeFile = info
        stagedFile = nil
        activeRecordID = nil
        lastInferenceSpeedX = nil
        startProcessingTimer()
        statusText = "Transcribing \(info.name)…"

        let defaultLang = selectedLanguage
        let useAutoLID = autoDetectLanguage && isLIDReady

        engine.queue.async { [weak self] in
            guard let self else { return }
            let startTime = CFAbsoluteTimeGetCurrent()
            do {
                let pcm = try AudioCapture.loadPCM16k(from: info.url)
                if self.isCancelRequested {
                    throw TinyASRError.cancelled
                }
                let durationSec = Double(pcm.count) / 16000.0
                var lang = defaultLang
                var lidNote = ""
                if useAutoLID,
                   let detected = self.engine.detectLanguage(pcm: pcm, candidates: self.engine.supportedLanguages) {
                    lang = detected.code
                    lidNote = String(format: " • auto %.0f%%", detected.probability * 100)
                }

                let words = try self.engine.transcribeFile(
                    pcm: pcm,
                    language: lang,
                    beam: 0,
                    context: self.customVocabulary,
                    contextScore: Float(self.contextBiasScore),
                    shouldCancel: { [weak self] in self?.isCancelRequested ?? false },
                    onProgress: { [weak self] progress, _ in
                        DispatchQueue.main.async {
                            self?.fileProgress = progress
                        }
                    }
                )
                let elapsed = max(0.001, CFAbsoluteTimeGetCurrent() - startTime)
                let elapsedMs = elapsed * 1000.0
                let rtfx = durationSec / elapsed
                let rawFinalText = TinyASREngine.formatWords(words).trimmingCharacters(in: .whitespacesAndNewlines)

                DispatchQueue.main.async {
                    let rules = self.replaceRules
                    let stripFillers = self.stripFillerWords
                    let aiConfig = self.aiCleanupConfig
                    let deterministicText = TextPostProcessor.applyDeterministic(
                        rawFinalText,
                        rules: rules,
                        stripFillers: stripFillers
                    )

                    let finishFile: (String, String?) -> Void = { finalText, aiNote in
                        let wordsCount = finalText.split { $0.isWhitespace || $0.isNewline }.count
                        self.stopProcessingTimer()
                        self.isTranscribingFile = false
                        self.selectedLanguage = lang
                        self.committedWords = words
                        self.editableTranscript = finalText
                        self.fileProgress = 1.0
                        self.lastSource = .file
                        self.lastDurationSeconds = durationSec
                        self.lastInferenceSpeedX = rtfx
                        self.lastInferenceMs = elapsedMs
                        self.liveAvgChunkMs = nil
                        self.livePeakChunkMs = nil
                        self.liveTTFWMs = nil
                        self.prepareAudioPlayer(url: info.url)

                        self.recordMetric(PerfMetricEntry(
                            timestamp: Date(),
                            label: info.name,
                            source: .file,
                            audioSeconds: durationSec,
                            inferenceMs: elapsedMs,
                            wordCount: wordsCount,
                            speedX: rtfx,
                            avgChunkMs: nil,
                            peakChunkMs: nil,
                            ttfwMs: nil
                        ))

                        let record = TranscriptRecord(
                            id: UUID(),
                            title: info.name,
                            source: .file,
                            language: lang,
                            modelPackID: self.selectedPack.id,
                            createdAt: Date(),
                            durationSeconds: durationSec,
                            text: finalText,
                            filePath: info.url.path,
                            words: words
                        )
                        self.history.add(record)
                        self.activeRecordID = record.id
                        self.phase = .completed
                        self.statusText = String(format: "Done [%@%@] • %.0f× realtime", lang.uppercased(), lidNote, rtfx)
                        self.showToast(aiNote ?? String(format: "Transcribed in %.2fs (%.0f× realtime)", elapsed, rtfx))
                    }

                    if aiConfig.provider == .openAICompatible && !deterministicText.isEmpty {
                        self.statusText = "Cleaning up with local LLM…"
                        Task {
                            let res = await TextPostProcessor.runAICleanup(deterministicText, config: aiConfig)
                            await MainActor.run {
                                let note = res.usedAI ? nil : "AI cleanup skipped (\(res.error ?? "unavailable"))"
                                finishFile(res.text, note)
                            }
                        }
                    } else {
                        finishFile(deterministicText, nil)
                    }
                }
            } catch TinyASRError.cancelled {
                DispatchQueue.main.async {
                    self.stopProcessingTimer()
                    self.isTranscribingFile = false
                    self.stagedFile = info
                    self.activeFile = nil
                    self.phase = .ready
                    self.statusText = "Cancelled"
                    self.showToast("Transcription cancelled")
                }
            } catch {
                DispatchQueue.main.async {
                    self.stopProcessingTimer()
                    self.isTranscribingFile = false
                    self.setError(
                        title: "Could not transcribe audio file",
                        message: "Make sure \(info.name) is a valid M4A, MP3, WAV, or AIFF file and try again.",
                        recovery: .retryLastFile,
                        label: "Retry"
                    )
                }
            }
        }
    }

    // MARK: - Audio Playback & Timestamp Navigation

    private func prepareAudioPlayer(url: URL) {
        stopPlayback()
        guard FileManager.default.fileExists(atPath: url.path),
              let player = try? AVAudioPlayer(contentsOf: url) else {
            audioPlayer = nil
            playbackDuration = 0
            return
        }
        player.delegate = self
        player.prepareToPlay()
        audioPlayer = player
        playbackDuration = player.duration
        playbackTime = 0
    }

    func togglePlayback() {
        guard let player = audioPlayer else { return }
        if player.isPlaying {
            player.pause()
            playbackTimer?.invalidate()
            playbackTimer = nil
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let p = self.audioPlayer else { return }
                self.playbackTime = p.currentTime
            }
        }
    }

    func seek(to time: TimeInterval) {
        guard let player = audioPlayer else { return }
        let clamped = max(0, min(player.duration, time))
        player.currentTime = clamped
        playbackTime = clamped
        if !player.isPlaying {
            togglePlayback()
        }
    }

    func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        playbackTime = 0
        playbackDuration = 0
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.playbackTimer?.invalidate()
            self.playbackTimer = nil
            self.isPlaying = false
            self.playbackTime = 0
        }
    }

    // MARK: - History & Transcript Actions

    func openHistoryRecord(_ record: TranscriptRecord) {
        if isRecording { stopRecording() }
        if isTranscribingFile { return }
        stopPlayback()
        errorInfo = nil
        activeRecordID = record.id
        committedWords = record.words
        partialText = ""
        editableTranscript = record.text
        lastSource = record.source
        lastDurationSeconds = record.durationSeconds
        lastInferenceSpeedX = nil

        if let path = record.filePath {
            let url = URL(fileURLWithPath: path)
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
            activeFile = SelectedFileInfo(
                url: url,
                name: record.title,
                durationSeconds: record.durationSeconds,
                fileSizeBytes: size,
                fileExtension: url.pathExtension.uppercased()
            )
            prepareAudioPlayer(url: url)
        } else {
            activeFile = nil
        }

        stagedFile = nil
        phase = .completed
        statusText = "Loaded from history"
    }

    func syncEditedTranscriptToHistory() {
        if let id = activeRecordID {
            history.updateText(id: id, text: editableTranscript)
        }
    }

    func deleteHistoryRecord(_ record: TranscriptRecord) {
        history.delete(id: record.id)
        if activeRecordID == record.id {
            activeRecordID = nil
        }
    }

    func clearHistory() {
        history.clearAll()
        activeRecordID = nil
        showToast("History cleared")
    }

    func startNewTranscription() {
        if isRecording { stopRecording() }
        stopPlayback()
        errorInfo = nil
        committedWords = []
        partialText = ""
        editableTranscript = ""
        activeFile = nil
        stagedFile = nil
        activeRecordID = nil
        lastInferenceSpeedX = nil
        phase = isModelReady ? .ready : .loading
        statusText = isModelReady ? "Ready" : "Loading…"
    }

    func copyTranscript() {
        let text = phase == .completed ? editableTranscript : liveTranscriptPreview
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied to clipboard")
    }

    func pasteIntoActiveApp() {
        let text = phase == .completed ? editableTranscript : liveTranscriptPreview
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let trusted = AutoPasteHelper.isAccessibilityTrusted(prompt: false)
        accessibilityTrusted = trusted
        AutoPasteHelper.pasteText(text, restoreClipboard: true)
        showToast(trusted ? "Pasted into active app" : "Copied — grant Accessibility to auto-paste")
    }

    func exportTranscript() {
        let text = phase == .completed ? editableTranscript : liveTranscriptPreview
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let baseName: String
        if let name = activeFile?.name {
            baseName = (name as NSString).deletingPathExtension
        } else {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd-HHmm"
            baseName = "transcript-\(fmt.string(from: Date()))"
        }
        panel.nameFieldStringValue = "\(baseName).txt"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                showToast("Saved \(url.lastPathComponent)")
            } catch {
                setError(
                    title: "Could not save transcript",
                    message: error.localizedDescription,
                    recovery: .dismiss,
                    label: "Dismiss"
                )
            }
        }
    }

    private func handle(events: [ASREvent]) {
        DispatchQueue.main.async { [weak self] in
            self?.apply(events: events)
        }
    }

    private func apply(events: [ASREvent]) {
        for ev in events {
            switch ev.kind {
            case .commit(let words):
                self.committedWords.append(contentsOf: words)
            case .replace(let words):
                self.committedWords = words
                self.partialText = ""
            case .partial(let open, let tail):
                let combined = open + tail
                self.partialText = TinyASREngine.formatWords(combined)
            case .eou:
                break
            }
        }
    }
}
