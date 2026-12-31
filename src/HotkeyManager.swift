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
        // Snapshot all pasteboard items and types (images, RTF, URLs, files, text, etc.)
        let savedItems: [[(NSPasteboard.PasteboardType, Data)]] = restoreClipboard
            ? (pb.pasteboardItems ?? []).map { item in
                item.types.compactMap { type in
                    guard let data = item.data(forType: type) else { return nil }
                    return (type, data)
                }
            }
            : []

        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        let pastedChangeCount = pb.changeCount

        guard isAccessibilityTrusted(prompt: false) else {
            return
        }

        // Wait briefly so the user's physical hotkey modifiers (e.g. Option in ⌥Space) are released
        // before synthesizing Cmd+V, otherwise macOS/terminals can interpret it as Opt+Cmd+V.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let src = CGEventSource(stateID: .hidSystemState)
            src?.localEventsSuppressionInterval = 0.0
            let vKey: CGKeyCode = 9 // 'v'
            let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
            down?.flags = .maskCommand
            let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
            up?.flags = .maskCommand

            down?.post(tap: .cghidEventTap)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                up?.post(tap: .cghidEventTap)
            }
        }

        if restoreClipboard {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                // Only restore if nothing else modified the clipboard in the meantime
                guard pb.changeCount == pastedChangeCount else { return }
                pb.clearContents()
                if !savedItems.isEmpty {
                    let restored: [NSPasteboardItem] = savedItems.compactMap { entries in
                        guard !entries.isEmpty else { return nil }
                        let item = NSPasteboardItem()
                        for (type, data) in entries {
                            item.setData(data, forType: type)
                        }
                        return item
                    }
                    if !restored.isEmpty {
                        pb.writeObjects(restored)
                    }
                }
            }
        }
    }
}
