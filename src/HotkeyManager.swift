import Foundation
import Carbon
import AppKit
import ApplicationServices

enum HotkeyPreset: String, CaseIterable, Identifiable {
    case optionSpace = "option_space"
    case controlSpace = "control_space"
    case cmdShiftSpace = "cmd_shift_space"
    case optionD = "option_d"
    case f5 = "f5"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .cmdShiftSpace: return "⌘ ⇧ Space"
        case .optionD: return "⌥ D"
        case .f5: return "F5"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optionSpace, .controlSpace, .cmdShiftSpace: return UInt32(kVK_Space)
        case .optionD: return UInt32(kVK_ANSI_D)
        case .f5: return UInt32(kVK_F5)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlSpace: return UInt32(controlKey)
        case .cmdShiftSpace: return UInt32(cmdKey | shiftKey)
        case .optionD: return UInt32(optionKey)
        case .f5: return 0
        }
    }
}

enum DictationMode: String, CaseIterable, Identifiable {
    case toggle = "toggle"
    case pushToTalk = "push_to_talk"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toggle: return "Toggle (press to start / stop)"
        case .pushToTalk: return "Push-to-Talk (hold to record)"
        }
    }
}

final class HotkeyManager {
    static let shared = HotkeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onKeyDown: (() -> Void)?
    private var onKeyUp: (() -> Void)?

    func register(
        preset: HotkeyPreset,
        onKeyDown: @escaping () -> Void,
        onKeyUp: @escaping () -> Void
    ) {
        unregister()
        self.onKeyDown = onKeyDown
        self.onKeyUp = onKeyUp

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return noErr }
                let mgr = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                let kind = GetEventKind(eventRef)
                DispatchQueue.main.async {
                    if kind == UInt32(kEventHotKeyPressed) {
                        mgr.onKeyDown?()
                    } else if kind == UInt32(kEventHotKeyReleased) {
                        mgr.onKeyUp?()
                    }
                }
                return noErr
            },
            eventTypes.count,
            &eventTypes,
            selfPtr,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: OSType(0x54415352), id: 1) // 'TASR'
        RegisterEventHotKey(preset.keyCode, preset.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        onKeyDown = nil
        onKeyUp = nil
    }

    deinit {
        unregister()
    }
}

enum AutoPasteHelper {
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func pasteText(_ text: String, restoreClipboard: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let pb = NSPasteboard.general
        let previousString = restoreClipboard ? pb.string(forType: .string) : nil

        pb.clearContents()
        pb.setString(trimmed, forType: .string)

        guard isAccessibilityTrusted(prompt: false) else {
            return
        }

        let src = CGEventSource(stateID: .hidSystemState)
        let vKey: CGKeyCode = 9 // 'v'
        let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
        up?.flags = .maskCommand

        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        if restoreClipboard, let prev = previousString {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if pb.string(forType: .string) == trimmed {
                    pb.clearContents()
                    pb.setString(prev, forType: .string)
                }
            }
        }
    }
}
