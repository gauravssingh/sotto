import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let startHidden = UserDefaults.standard.bool(forKey: "tinyasr.startInMenuBarOnly")
        if startHidden {
            NSApp.setActivationPolicy(.accessory)
            DispatchQueue.main.async {
                for window in NSApp.windows where window.identifier?.rawValue.contains("main") == true || window.title == "Sotto" {
                    window.orderOut(nil)
                }
            }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep TinyASR alive as a menu bar service after closing the window.
        NSApp.setActivationPolicy(.accessory)
        return false
    }
}

@main
struct SottoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var state = AppState()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Sotto", id: "main") {
            ContentView(state: state)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 940, height: 600)

        Settings {
            SettingsView(state: state)
        }

        MenuBarExtra {
            Button(state.isRecording ? "Stop Dictation (\(state.hotkeyPreset.label))" : "Start Dictation (\(state.hotkeyPreset.label))") {
                state.toggleRecording(fromHotkey: true)
            }
            .disabled(!state.isModelReady)

            Divider()

            Toggle("Auto-paste into active app", isOn: $state.autoPaste)
            Toggle("Floating dictation HUD", isOn: $state.showHUD)
            Toggle("Auto-detect language (tinylid)", isOn: $state.autoDetectLanguage)
                .disabled(!state.isLIDReady)

            if state.autoPaste && !state.accessibilityTrusted {
                Button("Open Accessibility Settings…") {
                    state.openAccessibilitySettings()
                }
            }

            Divider()

            Button("Open Sotto Window") {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }

            Button("Import Audio File…") {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                state.pickAudioFile()
            }
            .disabled(!state.isModelReady)

            Button("Copy Last Transcript") {
                state.copyTranscript()
            }
            .disabled(state.editableTranscript.isEmpty && state.liveTranscriptPreview.isEmpty)

            SettingsLink {
                Text("Settings…")
            }

            Divider()

            Button("Quit Sotto") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            Image(systemName: state.isRecording ? "record.circle.fill" : "waveform")
                .symbolRenderingMode(.palette)
                .foregroundStyle(state.isRecording ? Color.red : Color.primary)
        }
    }
}
