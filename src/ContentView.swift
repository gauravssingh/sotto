import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTargeted = false
    @State private var showMetricsPopover = false

    var body: some View {
        HStack(spacing: 0) {
            if state.showHistorySidebar {
                HistorySidebarView(state: state)
                Divider()
                    .opacity(0.65)
            }

            VStack(spacing: 0) {
                mainStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                    .opacity(0.65)
                bottomBar
            }
        }
        .frame(minWidth: DS.Size.minWindowWidth, minHeight: DS.Size.minWindowHeight)
        .background(DS.Colors.windowBg)
        .navigationTitle("Sotto")
        .navigationSubtitle(headerSubtitle)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            state.handleDrop(providers: providers)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        state.showHistorySidebar.toggle()
                    }
                } label: {
                    Label("History", systemImage: "sidebar.leading")
                }
                .help("Toggle transcription history")
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .accessibilityLabel("Toggle transcription history sidebar")
            }

            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if state.isLIDReady {
                        Button {
                            state.autoDetectLanguage = true
                        } label: {
                            HStack {
                                Text("Auto-detect")
                                if state.autoDetectLanguage {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        Divider()
                    }

                    Section(state.selectedPack.shortName) {
                        ForEach(state.languages, id: \.self) { lang in
                            Button {
                                state.autoDetectLanguage = false
                                state.selectedLanguage = lang
                            } label: {
                                HStack {
                                    Text(AppState.displayName(for: lang))
                                    if !state.autoDetectLanguage && state.selectedLanguage == lang {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Menu("Switch Model Pack") {
                        ForEach(AppState.availablePacks) { pack in
                            Button {
                                if pack != state.selectedPack {
                                    state.loadPack(pack)
                                }
                            } label: {
                                HStack {
                                    Text("\(pack.displayName) (\(pack.sizeHint))")
                                    if pack == state.selectedPack {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        state.autoDetectLanguage ? "Auto" : AppState.displayName(for: state.selectedLanguage),
                        systemImage: "globe"
                    )
                    .labelStyle(.titleAndIcon)
                }
                .menuIndicator(.visible)
                .help("Language & model pack")
                .disabled(state.languages.isEmpty || state.isRecording || state.isTranscribingFile || state.isLoadingModel)
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    state.pickAudioFile()
                } label: {
                    Label("Import Audio", systemImage: "doc.badge.plus")
                }
                .help("Import audio file (⌘O)")
                .keyboardShortcut("o", modifiers: [.command])
                .disabled(!state.isModelReady || state.isRecording || state.isTranscribingFile)
            }

            ToolbarItem(placement: .primaryAction) {
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings (⌘,)")
            }
        }
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .overlay(alignment: .bottom) {
            toastLayer
                .padding(.bottom, 62)
        }
        .onAppear {
            state.refreshPermissions(promptAccessibility: false)
        }
    }

    private var headerSubtitle: String {
        switch state.phase {
        case .loading: return "Loading \(state.selectedPack.shortName)…"
        case .ready:
            return state.autoDetectLanguage
                ? "v\(state.appVersion) • Auto language"
                : "v\(state.appVersion) • \(AppState.displayName(for: state.selectedLanguage))"
        case .recording: return "Listening…"
        case .processing: return "Transcribing locally…"
        case .completed:
            return state.lastSource == .file ? (state.activeFile?.name ?? "Audio Transcript") : "Dictation Transcript"
        case .error: return "Action needed"
        }
    }

    // MARK: - Main Stage Router

    @ViewBuilder
    private var mainStage: some View {
        switch state.phase {
        case .loading:
            loadingView
        case .ready:
            if let staged = state.stagedFile {
                stagedFileView(staged)
            } else {
                homeView
            }
        case .recording:
            recordingView
        case .processing:
            processingView
        case .completed:
            completedWorkspace
        case .error:
            errorView
        }
    }

    // MARK: - Loading State

    private var loadingView: some View {
        VStack(spacing: DS.Spacing.md) {
            ProgressView()
                .controlSize(.regular)
            Text("Loading \(state.selectedPack.displayName)…")
                .font(DS.Fonts.body)
                .foregroundStyle(DS.Colors.textSecondary)
            Text("INT4 Zipformer • On-device")
                .font(DS.Fonts.caption)
                .foregroundStyle(DS.Colors.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Ready / Home Screen (2 Primary Workflows)

    private var homeView: some View {
        VStack(spacing: DS.Spacing.xl) {
            VStack(spacing: DS.Spacing.sm) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(DS.Colors.accent)
                    Text("Sotto")
                        .font(.system(size: 24, weight: .semibold))
                    Text("tinyasr INT4")
                        .font(DS.Fonts.monoBadge)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                }
                Text("Fast, private speech-to-text running entirely on your Mac.")
                    .font(DS.Fonts.body)
                    .foregroundStyle(DS.Colors.textSecondary)
            }

            HStack(spacing: DS.Spacing.lg) {
                workflowCard(
                    icon: "mic.fill",
                    title: "Global Dictation",
                    description: "Dictate directly into any app with live streaming text and optional auto-paste.",
                    meta: {
                        HStack(spacing: 6) {
                            KeyCapBadge(text: state.hotkeyPreset.label)
                            Text(micStatusLabel)
                                .font(DS.Fonts.caption)
                                .foregroundStyle(micStatusColor)
                        }
                    },
                    actionLabel: "Start Dictation",
                    isPrimary: true,
                    action: { state.startRecording(fromHotkey: false) }
                )

                workflowCard(
                    icon: "waveform.path.badge.plus",
                    title: "Audio Transcription",
                    description: "Drop an iPhone Voice Memo or import a recording to transcribe locally with timestamps.",
                    meta: {
                        HStack(spacing: 6) {
                            KeyCapBadge(text: "⌘O")
                            Text("M4A · MP3 · WAV · AIFF")
                                .font(DS.Fonts.caption)
                                .foregroundStyle(DS.Colors.textMuted)
                        }
                    },
                    actionLabel: "Import Audio File…",
                    isPrimary: false,
                    action: { state.pickAudioFile() }
                )
            }
            .frame(maxWidth: 680)

            HStack(spacing: DS.Spacing.lg) {
                Label("100% offline", systemImage: "lock.shield")
                Label("\(state.perfCores) performance cores", systemImage: "cpu")
                if state.isLIDReady {
                    Label("Auto language ID", systemImage: "globe")
                }
            }
            .font(DS.Fonts.caption)
            .foregroundStyle(DS.Colors.textMuted)
        }
        .padding(DS.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func workflowCard<Meta: View>(
        icon: String,
        title: String,
        description: String,
        @ViewBuilder meta: () -> Meta,
        actionLabel: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isPrimary ? DS.Colors.accent : DS.Colors.textSecondary)
                .frame(width: 34, height: 34)
                .background(
                    (isPrimary ? DS.Colors.accent : Color.primary).opacity(0.11),
                    in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(description)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DS.Spacing.sm)

            meta()

            if isPrimary {
                Button(action: action) {
                    Text(actionLabel)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!state.isModelReady)
            } else {
                Button(action: action) {
                    Text(actionLabel)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(!state.isModelReady)
            }
        }
        .padding(DS.Spacing.xl)
        .frame(maxWidth: .infinity, minHeight: 224, alignment: .topLeading)
        .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .strokeBorder(DS.Colors.border, lineWidth: 1)
        }
    }

    // MARK: - Staged File Preview (Before Processing)

    private func stagedFileView(_ file: SelectedFileInfo) -> some View {
        VStack(spacing: DS.Spacing.xl) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(spacing: DS.Spacing.md) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(DS.Colors.accent)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.name)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            Text(file.fileExtension)
                                .font(DS.Fonts.monoBadge)
                            Text("•")
                            Text(file.formattedDuration)
                                .monospacedDigit()
                            Text("•")
                            Text(file.formattedSize)
                        }
                        .font(DS.Fonts.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer()
                }

                Divider()
                    .opacity(0.6)

                HStack(spacing: DS.Spacing.lg) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LANGUAGE")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.Colors.textMuted)
                        Text(state.autoDetectLanguage ? "Auto-detect (tinylid)" : AppState.displayName(for: state.selectedLanguage))
                            .font(.callout)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MODEL")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.Colors.textMuted)
                        Text("\(state.selectedPack.shortName) • INT4")
                            .font(.callout)
                    }
                    Spacer()
                }

                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        state.transcribeStagedFile()
                    } label: {
                        Label("Transcribe Audio", systemImage: "text.bubble")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.return, modifiers: [])
                    .disabled(!state.isModelReady)

                    Button("Choose Another…") {
                        state.pickAudioFile()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Spacer()

                    Button("Cancel") {
                        state.clearStagedFile()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
                .padding(.top, DS.Spacing.xs)
            }
            .padding(DS.Spacing.xl)
            .frame(maxWidth: 560)
            .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(DS.Colors.border, lineWidth: 1)
            }
        }
        .padding(DS.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Recording State

    private var recordingView: some View {
        VStack(spacing: DS.Spacing.lg) {
            VStack(spacing: DS.Spacing.md) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(DS.Colors.danger)
                        .frame(width: 9, height: 9)
                        .opacity(reduceMotion ? 1 : (Int(state.recordingElapsed * 2) % 2 == 0 ? 1 : 0.4))
                    Text("Recording")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Colors.danger)
                    Text("•")
                        .foregroundStyle(DS.Colors.textMuted)
                    Text(formatTime(state.recordingElapsed))
                        .font(DS.Fonts.timer)
                        .foregroundStyle(DS.Colors.textPrimary)
                        .monospacedDigit()
                }

                // Real 36-bar RMS audio level history waveform
                HStack(alignment: .center, spacing: 3) {
                    ForEach(Array(state.audioHistoryLevels.enumerated()), id: \.offset) { _, lvl in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(lvl > 0.78 ? DS.Colors.danger : DS.Colors.accent.opacity(0.85))
                            .frame(width: 4, height: max(5, CGFloat(lvl) * 52))
                            .animation(reduceMotion ? nil : .linear(duration: 0.08), value: lvl)
                    }
                }
                .frame(height: 56)
                .accessibilityLabel("Live microphone audio level")

                HStack(spacing: 10) {
                    Label("Microphone active", systemImage: "mic.fill")
                    Text("•")
                    Text(state.autoDetectLanguage ? "Detecting language" : AppState.displayName(for: state.selectedLanguage))
                    Text("•")
                    HStack(spacing: 4) {
                        Text("Press")
                        KeyCapBadge(text: state.hotkeyPreset.label)
                        Text(state.dictationMode == .pushToTalk ? "release to stop" : "to stop")
                    }
                }
                .font(DS.Fonts.caption)
                .foregroundStyle(DS.Colors.textSecondary)
            }
            .padding(.top, DS.Spacing.xl)

            Divider()
                .opacity(0.5)
                .padding(.horizontal, DS.Spacing.xxl)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if state.committedText.isEmpty && state.partialText.isEmpty {
                            Text("Start speaking — live transcription will appear here…")
                                .font(DS.Fonts.transcript)
                                .foregroundStyle(DS.Colors.textMuted)
                                .italic()
                        } else {
                            let sep = (state.committedText.isEmpty || state.partialText.isEmpty || state.committedText.hasSuffix("\n")) ? "" : " "
                            Text("\(Text(state.committedText).foregroundColor(.primary))\(Text(sep))\(Text(state.partialText).foregroundColor(.secondary).italic())")
                                .font(DS.Fonts.transcript)
                                .lineSpacing(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear.frame(height: 1).id("recBottom")
                    }
                    .padding(.horizontal, DS.Spacing.xxl)
                    .padding(.vertical, DS.Spacing.md)
                }
                .onChange(of: state.liveTranscriptPreview) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                        proxy.scrollTo("recBottom", anchor: .bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Processing State

    private var processingView: some View {
        VStack(spacing: DS.Spacing.lg) {
            VStack(spacing: DS.Spacing.md) {
                Image(systemName: "waveform")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(DS.Colors.accent)

                VStack(spacing: 4) {
                    Text(state.activeFile?.name ?? "Transcribing audio")
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text("Processing locally on \(state.perfCores) performance cores")
                        .font(DS.Fonts.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                }

                VStack(spacing: 6) {
                    ProgressView(value: max(0.02, Double(state.fileProgress)))
                        .frame(width: 320)
                    HStack {
                        Text("\(Int(state.fileProgress * 100))%")
                            .monospacedDigit()
                        Spacer()
                        Text(String(format: "%.1fs elapsed", state.processingElapsed))
                            .monospacedDigit()
                    }
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 320)
                }

                Button("Cancel") {
                    state.cancelTranscription()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(DS.Spacing.xxl)
            .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(DS.Colors.border, lineWidth: 1)
            }
        }
        .padding(DS.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Completed Workspace

    private var completedWorkspace: some View {
        VStack(spacing: 0) {
            // Workspace header with metadata & actions
            HStack(spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: state.lastSource == .file ? "waveform" : "mic.fill")
                            .font(.caption)
                            .foregroundStyle(DS.Colors.accent)
                        Text(state.activeFile?.name ?? "Dictation")
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Text(AppState.displayName(for: state.selectedLanguage))
                        Text("•")
                        Text(formatTime(state.lastDurationSeconds))
                            .monospacedDigit()
                        Text("•")
                        Text("\(state.wordCount)w")
                            .monospacedDigit()
                        if let rtfx = state.lastInferenceSpeedX {
                            Text("•")
                            Text(String(format: "%.0f× RT", rtfx))
                                .monospacedDigit()
                        }
                    }
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }

                Spacer()

                if !state.timestampSegments.isEmpty {
                    Toggle(isOn: $state.showTimestamps) {
                        Label("Timestamps", systemImage: "clock")
                            .font(.caption)
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("Show or hide clickable segment timestamps")
                }

                Button {
                    state.copyTranscript()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Copy transcript to clipboard")

                Button {
                    state.pasteIntoActiveApp()
                } label: {
                    Label("Paste", systemImage: "arrow.up.doc.on.clipboard")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Paste into the active application")

                Button {
                    state.exportTranscript()
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Save transcript as .txt")

                if state.activeFile != nil {
                    Button {
                        state.retryLastFile()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .help("Transcribe again with current settings")
                    .accessibilityLabel("Retry transcription")
                }

                Button {
                    state.startNewTranscription()
                } label: {
                    Text("New")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Start a new dictation or audio transcription")
            }
            .padding(.horizontal, DS.Spacing.lg)
            .padding(.vertical, DS.Spacing.sm + 2)
            .background(DS.Colors.surface)

            Divider()
                .opacity(0.6)

            // Audio playback bar (when an audio file is available on disk)
            if state.playbackDuration > 0 {
                HStack(spacing: DS.Spacing.md) {
                    Button {
                        state.togglePlayback()
                    } label: {
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel(state.isPlaying ? "Pause audio" : "Play audio")

                    Text(formatTime(state.playbackTime))
                        .font(DS.Fonts.monoBadge)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)

                    Slider(
                        value: Binding(
                            get: { state.playbackTime },
                            set: { state.seek(to: $0) }
                        ),
                        in: 0...max(0.1, state.playbackDuration)
                    )
                    .controlSize(.small)

                    Text(formatTime(state.playbackDuration))
                        .font(DS.Fonts.monoBadge)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .leading)
                }
                .padding(.horizontal, DS.Spacing.lg)
                .padding(.vertical, DS.Spacing.sm)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.25))

                Divider()
                    .opacity(0.5)
            }

            // Editable transcript or timestamped navigation view
            if state.showTimestamps && !state.timestampSegments.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
                        ForEach(Array(state.timestampSegments.enumerated()), id: \.offset) { _, seg in
                            HStack(alignment: .top, spacing: DS.Spacing.md) {
                                Button {
                                    if state.playbackDuration > 0 {
                                        state.seek(to: seg.start)
                                    }
                                } label: {
                                    Text(formatTime(seg.start))
                                        .font(DS.Fonts.monoBadge)
                                        .foregroundStyle(state.playbackDuration > 0 ? DS.Colors.accent : DS.Colors.textMuted)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                                        .monospacedDigit()
                                }
                                .buttonStyle(.plain)
                                .help(state.playbackDuration > 0 ? "Jump to \(formatTime(seg.start))" : "Timestamp \(formatTime(seg.start))")

                                Text(seg.text)
                                    .font(DS.Fonts.transcript)
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(DS.Spacing.xl)
                }
            } else {
                TextEditor(text: Binding(
                    get: { state.editableTranscript },
                    set: { newValue in
                        state.editableTranscript = newValue
                        state.syncEditedTranscriptToHistory()
                    }
                ))
                .font(DS.Fonts.transcript)
                .lineSpacing(5)
                .scrollContentBackground(.hidden)
                .padding(DS.Spacing.lg)
                .background(DS.Colors.windowBg)
            }
        }
    }

    // MARK: - Error State

    private var errorView: some View {
        VStack(spacing: DS.Spacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28))
                .foregroundStyle(DS.Colors.warning)

            Text(state.errorInfo?.title ?? "Something went wrong")
                .font(.system(size: 16, weight: .semibold))

            Text(state.errorInfo?.message ?? "Please try again.")
                .font(.body)
                .foregroundStyle(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: DS.Spacing.sm) {
                if let info = state.errorInfo {
                    Button(info.recoveryLabel) {
                        state.performErrorRecovery()
                    }
                    .buttonStyle(.borderedProminent)

                    if info.recovery != .dismiss {
                        Button("Dismiss") {
                            state.errorInfo = nil
                            state.phase = state.editableTranscript.isEmpty ? .ready : .completed
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.top, DS.Spacing.xs)
        }
        .padding(DS.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Bottom Bar (Status | Actions)

    private var bottomBar: some View {
        HStack(spacing: DS.Spacing.md) {
            // Left: Engine & Permission Status
            HStack(spacing: DS.Spacing.sm) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)

                Text(bottomStatusLabel)
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1)

                Text("•")
                    .foregroundStyle(DS.Colors.textMuted)
                    .font(DS.Fonts.caption)

                Text("\(state.perfCores) P-cores")
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textMuted)

                Button {
                    state.refreshMemoryUsage()
                    showMetricsPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .font(.system(size: 11))
                        if let speed = state.lastInferenceSpeedX, speed > 0 {
                            Text(String(format: "%.0f×", speed))
                                .monospacedDigit()
                        } else if state.liveAvgChunkMs != nil, let avg = state.liveAvgChunkMs {
                            Text(String(format: "%.0fms", avg))
                                .monospacedDigit()
                        } else if state.memoryMB > 0 {
                            Text(String(format: "%.0f MB", state.memoryMB))
                                .monospacedDigit()
                        }
                    }
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
                }
                .buttonStyle(.borderless)
                .help("View live STT performance metrics")
                .popover(isPresented: $showMetricsPopover, arrowEdge: .top) {
                    metricsPopover
                }

                if state.micPermission == .denied || state.micPermission == .restricted {
                    Button {
                        state.openMicrophoneSettings()
                    } label: {
                        Label("Mic blocked", systemImage: "mic.slash.fill")
                            .font(DS.Fonts.caption)
                            .foregroundStyle(DS.Colors.warning)
                    }
                    .buttonStyle(.borderless)
                    .help("Open System Settings → Privacy & Security → Microphone")
                }
            }

            Spacer()

            // Right: Auto-Paste Control + Primary Dictate Action
            autoPasteControl

            if state.phase != .ready || state.stagedFile != nil {
                Button {
                    state.toggleRecording(fromHotkey: false)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: state.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(state.isRecording ? "Stop" : "Dictate")
                            .fontWeight(.medium)
                    }
                    .frame(minWidth: 78)
                }
                .buttonStyle(.borderedProminent)
                .tint(state.isRecording ? DS.Colors.danger : DS.Colors.accent)
                .controlSize(.regular)
                .disabled(!state.isModelReady || state.isTranscribingFile)
                .keyboardShortcut(.space, modifiers: [.command])
                .help(state.isRecording ? "Stop recording (\(state.hotkeyPreset.label))" : "Start dictation (\(state.hotkeyPreset.label))")
            }
        }
        .padding(.horizontal, DS.Spacing.lg)
        .padding(.vertical, 9)
        .background(.bar)
    }

    @ViewBuilder
    private var autoPasteControl: some View {
        if !state.autoPaste {
            Button {
                state.autoPaste = true
                state.refreshPermissions(promptAccessibility: false)
            } label: {
                Label("Auto-Paste off", systemImage: "doc.on.clipboard")
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textMuted)
            }
            .buttonStyle(.borderless)
            .help("Turn on Auto-Paste to paste ⌥Space dictation directly into the active app")
        } else if !state.accessibilityTrusted {
            Button {
                state.openAccessibilitySettings()
            } label: {
                Label("Auto-Paste needs Access", systemImage: "lock.open")
                    .font(DS.Fonts.caption)
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            .help("Accessibility permission is required to paste into other apps. Click to open System Settings.")
        } else {
            Button {
                state.autoPaste = false
            } label: {
                Label("Auto-Paste on", systemImage: "checkmark.circle.fill")
                    .font(DS.Fonts.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            .buttonStyle(.borderless)
            .help("Auto-Paste is enabled and authorized. Click to disable.")
        }
    }

    // MARK: - Overlays

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            .strokeBorder(DS.Colors.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(DS.Colors.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .overlay {
                VStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "waveform.badge.plus")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(DS.Colors.accent)
                    Text("Drop audio file to import")
                        .font(.headline)
                    Text("M4A, MP3, WAV, AIFF, CAF")
                        .font(DS.Fonts.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .padding(DS.Spacing.lg)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var toastLayer: some View {
        if let toast = state.toastMessage {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DS.Colors.success)
                Text(toast)
                    .font(.callout)
                    .fontWeight(.medium)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var metricsPopover: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                Label("Performance Metrics", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    state.refreshMemoryUsage()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Refresh memory usage")
            }

            Divider()
                .opacity(0.6)

            // Engine snapshot
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    metricCell(title: "MODEL LOAD", value: state.modelLoadMs.map { String(format: "%.0f ms", $0) } ?? "—")
                    metricCell(title: "MEMORY (RSS)", value: state.memoryMB > 0 ? String(format: "%.0f MB", state.memoryMB) : "—")
                    metricCell(title: "THREADS", value: "\(state.perfCores) P-cores")
                }
                if state.lastInferenceMs != nil || state.liveAvgChunkMs != nil {
                    GridRow {
                        metricCell(title: "SPEED", value: state.lastInferenceSpeedX.map { String(format: "%.1f× RT", $0) } ?? "—")
                        metricCell(title: "INFERENCE", value: state.lastInferenceMs.map { String(format: "%.0f ms", $0) } ?? "—")
                        metricCell(title: "AUDIO", value: state.lastDurationSeconds > 0 ? formatTime(state.lastDurationSeconds) : "—")
                    }
                }
                if state.liveAvgChunkMs != nil || state.liveTTFWMs != nil {
                    GridRow {
                        metricCell(title: "AVG CHUNK", value: state.liveAvgChunkMs.map { String(format: "%.1f ms", $0) } ?? "—")
                        metricCell(title: "PEAK CHUNK", value: state.livePeakChunkMs.map { String(format: "%.1f ms", $0) } ?? "—")
                        metricCell(title: "TTFW", value: state.liveTTFWMs.map { String(format: "%.0f ms", $0) } ?? "—")
                    }
                }
            }

            if !state.recentMetrics.isEmpty {
                Divider()
                    .opacity(0.6)

                Text("Recent Runs")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)

                VStack(spacing: 5) {
                    ForEach(state.recentMetrics.prefix(5)) { entry in
                        HStack(spacing: 8) {
                            Image(systemName: entry.source == .dictation ? "mic.fill" : "waveform")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 12)
                            Text(entry.label)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: "%.1fs", entry.audioSeconds))
                                .font(DS.Fonts.monoBadge)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text(String(format: "%.0f×", entry.speedX))
                                .font(DS.Fonts.monoBadge)
                                .foregroundStyle(DS.Colors.accent)
                                .frame(width: 38, alignment: .trailing)
                                .monospacedDigit()
                        }
                    }
                }
            } else {
                Text("Run a dictation or transcribe an audio file to see throughput and latency metrics.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 340)
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(DS.Colors.textMuted)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.Colors.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Derived Status Strings

    private var statusDotColor: Color {
        if state.isRecording { return DS.Colors.danger }
        if state.isLoadingModel || state.isTranscribingFile { return DS.Colors.warning }
        if state.phase == .error { return DS.Colors.danger }
        if state.isModelReady { return DS.Colors.success }
        return DS.Colors.textMuted
    }

    private var bottomStatusLabel: String {
        if state.isRecording { return "Recording" }
        if state.isTranscribingFile { return "Transcribing" }
        if state.isLoadingModel { return "Loading model" }
        if state.isModelReady { return "Ready • INT4 Local" }
        return "Model unavailable"
    }

    private var micStatusLabel: String {
        switch state.micPermission {
        case .authorized: return "Mic ready"
        case .notDetermined: return "Mic prompt on start"
        default: return "Mic access needed"
        }
    }

    private var micStatusColor: Color {
        switch state.micPermission {
        case .authorized: return DS.Colors.success
        case .notDetermined: return DS.Colors.textMuted
        default: return DS.Colors.warning
        }
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec.rounded()))
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
