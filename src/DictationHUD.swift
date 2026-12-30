import SwiftUI
import AppKit

final class DictationHUDController {
    private var panel: NSPanel?
    private weak var state: AppState?
    private var hideWorkItem: DispatchWorkItem?

    init(state: AppState) {
        self.state = state
    }

    func show() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        guard let state else { return }

        if panel == nil {
            let content = DictationHUDView(state: state)
            let hosting = NSHostingView(rootView: content)
            hosting.frame = NSRect(x: 0, y: 0, width: 260, height: 42)

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 260, height: 42),
                styleMask: [.nonactivatingPanel, .borderless, .hudWindow],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.contentView = hosting
            panel = p
        }

        positionOnActiveScreen()
        panel?.alphaValue = 1.0
        panel?.orderFrontRegardless()
    }

    func showBrieflyThenHide(delay: TimeInterval = 1.4) {
        show()
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak panel] in
            panel?.orderOut(nil)
        })
    }

    private func positionOnActiveScreen() {
        guard let panel else { return }
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let x = frame.midX - panel.frame.width / 2
        let y = frame.maxY - panel.frame.height - 12
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct DictationHUDView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            if state.isRecording {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .opacity(reduceMotion ? 1 : (Int(state.recordingElapsed * 2) % 2 == 0 ? 1 : 0.45))

                HStack(alignment: .center, spacing: 2.5) {
                    ForEach(Array(state.audioHistoryLevels.suffix(16).enumerated()), id: \.offset) { _, lvl in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(lvl > 0.78 ? Color.red : Color.white.opacity(0.9))
                            .frame(width: 2.5, height: max(4, CGFloat(lvl) * 20))
                            .animation(reduceMotion ? nil : .linear(duration: 0.06), value: lvl)
                    }
                }
                .frame(height: 22)

                Text(formatElapsed(state.recordingElapsed))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
                    .monospacedDigit()
            } else if let toast = state.hudStatusMessage {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.green)
                Text(toast)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Finalizing…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.55), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        }
        .frame(width: 260, height: 42)
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
