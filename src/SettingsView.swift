import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var showClearHistoryConfirm = false
    @State private var newRuleFind = ""
    @State private var newRuleReplace = ""

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            audioTab
                .tabItem { Label("Audio", systemImage: "mic.badge.plus") }

            engineTab
                .tabItem { Label("Engine", systemImage: "cpu") }

            cleanupTab
                .tabItem { Label("Cleanup", systemImage: "wand.and.stars") }

            dictationTab
                .tabItem { Label("Dictation", systemImage: "mic") }

            permissionsTab
                .tabItem { Label("Permissions", systemImage: "lock.shield") }

            privacyTab
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 720, height: 430)
        .onAppear {
            state.refreshPermissions(promptAccessibility: false)
        }
    }

    private var generalTab: some View {
        Form {
            Section("Language") {
                Toggle("Auto-detect spoken language (tinylid)", isOn: $state.autoDetectLanguage)
                    .disabled(!state.isLIDReady)

                Picker("Default Language", selection: $state.selectedLanguage) {
                    ForEach(state.languages, id: \.self) { lang in
                        Text(AppState.displayName(for: lang)).tag(lang)
                    }
                }
                .disabled(state.languages.isEmpty || state.autoDetectLanguage)
            }

            Section("Workspace") {
                Toggle("Launch at login", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
                Toggle("Start in menu bar only", isOn: $state.startInMenuBarOnly)
                Toggle("Show timestamps by default when available", isOn: $state.showTimestamps)
                LabeledContent("Version") {
                    Text(state.appVersion)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var audioTab: some View {
        Form {
            Section("Input Device") {
                Picker("Microphone", selection: $state.selectedInputUID) {
                    Text("System Default").tag("")
                    ForEach(state.availableInputDevices) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                HStack {
                    Text("\(state.availableInputDevices.count) input device(s) detected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh Devices") {
                        state.refreshInputDevices()
                    }
                    .controlSize(.small)
                }
            }
            Section("Format") {
                LabeledContent("Capture Pipeline") {
                    Text("16 kHz mono Float32 (in-memory)")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            state.refreshInputDevices()
        }
    }

    private var engineTab: some View {
        Form {
            Section("Active Model") {
                Picker("Model Pack", selection: Binding(
                    get: { state.selectedPack },
                    set: { if $0 != state.selectedPack { state.loadPack($0) } }
                )) {
                    ForEach(AppState.availablePacks) { pack in
                        Text("\(pack.displayName) (\(pack.sizeHint))").tag(pack)
                    }
                }
                LabeledContent("Architecture") {
                    Text("Zipformer INT4 quantized")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Language ID") {
                    Text(state.isLIDReady ? "tinylid + Silero VAD ready" : "Not loaded")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Compute Threads") {
                    Text("\(state.perfCores) performance cores")
                        .foregroundStyle(.secondary)
                }
                if let loadMs = state.modelLoadMs {
                    LabeledContent("Model Load Time") {
                        Text(String(format: "%.0f ms", loadMs))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if state.memoryMB > 0 {
                    LabeledContent("Memory (RSS)") {
                        Text(String(format: "%.0f MB", state.memoryMB))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if let speed = state.lastInferenceSpeedX, speed > 0 {
                    LabeledContent("Last Throughput") {
                        Text(String(format: "%.1f× realtime", speed))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            Section("Custom Vocabulary (Context Biasing)") {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("e.g. Herdr, Sotto, paste, Kubernetes, API", text: $state.customVocabulary)
                        .textFieldStyle(.roundedBorder)
                    Text("Comma- or space-separated words/names boosted during decoding via tinyasr context biasing. Works offline with zero latency cost.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Bias Strength")
                    Slider(value: $state.contextBiasScore, in: 1.0...3.0, step: 0.1)
                    Text(String(format: "%.1f", state.contextBiasScore))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                }
            }

            Section("Status") {
                LabeledContent("Model State") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(state.isModelReady ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(state.isModelReady ? "Loaded in memory" : state.statusText)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Storage Folder") {
                    Button("Reveal Models") {
                        NSWorkspace.shared.open(state.unpackedDir)
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var cleanupTab: some View {
        Form {
            Section("Deterministic Cleanup (0 ms, Offline)") {
                Toggle("Strip filler words (um, uh, er, hmm)", isOn: $state.stripFillerWords)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach($state.replaceRules) { $rule in
                        HStack(spacing: 8) {
                            Toggle("", isOn: $rule.enabled)
                                .labelsHidden()
                            TextField("Find", text: $rule.find)
                                .textFieldStyle(.roundedBorder)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Replace", text: $rule.replace)
                                .textFieldStyle(.roundedBorder)
                            Toggle("Word", isOn: $rule.wholeWord)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                                .help("Match whole word only")
                            Button {
                                state.replaceRules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("Add word to replace (e.g. based)", text: $newRuleFind)
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: "arrow.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Replacement (e.g. paste)", text: $newRuleReplace)
                            .textFieldStyle(.roundedBorder)
                        Button("Add") {
                            let f = newRuleFind.trimmingCharacters(in: .whitespaces)
                            guard !f.isEmpty else { return }
                            state.replaceRules.append(ReplaceRule(find: f, replace: newRuleReplace))
                            newRuleFind = ""
                            newRuleReplace = ""
                        }
                        .controlSize(.small)
                        .disabled(newRuleFind.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }

            Section("Optional Local AI Post-Processing") {
                Picker("Provider", selection: $state.aiCleanupConfig.provider) {
                    ForEach(AICleanupProvider.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }

                if state.aiCleanupConfig.provider == .openAICompatible {
                    TextField("Endpoint URL", text: $state.aiCleanupConfig.endpointURL)
                        .textFieldStyle(.roundedBorder)
                    TextField("Model Name", text: $state.aiCleanupConfig.modelName)
                        .textFieldStyle(.roundedBorder)
                    SecureField("API Key (optional for localhost)", text: $state.aiCleanupConfig.apiKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button(state.isTestingAI ? "Testing…" : "Test Connection") {
                            state.testAICleanupConnection()
                        }
                        .controlSize(.small)
                        .disabled(state.isTestingAI)
                        if let status = state.aiTestStatus {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text("Falls back gracefully to your deterministic rules if the server is offline or times out.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var dictationTab: some View {
        Form {
            Section("Global Shortcut") {
                Picker("Shortcut", selection: $state.hotkeyPreset) {
                    ForEach(HotkeyPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                Picker("Mode", selection: $state.dictationMode) {
                    ForEach(DictationMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Text("Works across all macOS applications, even when the main window is closed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Experience") {
                Toggle("Show floating HUD pill while dictating", isOn: $state.showHUD)
                Toggle("Auto-paste finalized transcript into active app", isOn: $state.autoPaste)
                Text("When enabled and Accessibility permission is granted, Sotto simulates ⌘V after dictation stops and restores your previous clipboard text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var permissionsTab: some View {
        Form {
            Section("Microphone") {
                LabeledContent("Status") {
                    switch state.micPermission {
                    case .authorized:
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .notDetermined:
                        HStack(spacing: 8) {
                            Text("Not requested")
                                .foregroundStyle(.secondary)
                            Button("Request Access") {
                                state.requestMicrophonePermission()
                            }
                            .controlSize(.small)
                        }
                    default:
                        HStack(spacing: 8) {
                            Label("Denied", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Button("Open Settings") {
                                state.openMicrophoneSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                Text("Required for live dictation. Audio is processed in memory and never uploaded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Accessibility") {
                LabeledContent("Status") {
                    if state.accessibilityTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        HStack(spacing: 8) {
                            Label("Not granted", systemImage: "lock.open")
                                .foregroundStyle(.orange)
                            Button("Open Settings") {
                                state.openAccessibilitySettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                Text("Required only for Auto-Paste so Sotto can send ⌘V into the focused application.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var privacyTab: some View {
        Form {
            Section("Local-First Guarantee") {
                Text("All speech recognition, voice activity detection, language identification, and history storage run strictly on this Mac. No audio or text ever leaves your device.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Local Storage") {
                LabeledContent("History Records") {
                    Text("\(state.history.records.count) transcripts")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                LabeledContent("History Location") {
                    Button("Reveal in Finder") {
                        state.openHistoryFolder()
                    }
                    .controlSize(.small)
                }
                LabeledContent("Cleanup") {
                    Button("Clear All History…", role: .destructive) {
                        showClearHistoryConfirm = true
                    }
                    .controlSize(.small)
                    .disabled(state.history.records.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Clear all transcription history?",
            isPresented: $showClearHistoryConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                state.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all locally saved transcripts from this Mac. Original audio files are untouched.")
        }
    }
}
