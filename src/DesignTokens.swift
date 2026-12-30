import SwiftUI
import AppKit

/// Centralized design tokens for TinyASR (macOS dark-first, WCAG AA friendly).
enum DS {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 6
        static let md: CGFloat = 10
        static let lg: CGFloat = 12
        static let pill: CGFloat = 999
    }

    enum Size {
        static let iconSM: CGFloat = 13
        static let iconMD: CGFloat = 16
        static let iconLG: CGFloat = 22
        static let controlHeight: CGFloat = 28
        static let minWindowWidth: CGFloat = 860
        static let minWindowHeight: CGFloat = 540
    }

    enum Colors {
        static let windowBg = Color(nsColor: .textBackgroundColor)
        static let surface = Color(nsColor: .controlBackgroundColor).opacity(0.45)
        static let surfaceHover = Color(nsColor: .controlBackgroundColor).opacity(0.75)
        static let border = Color.primary.opacity(0.11)
        static let borderSubtle = Color.primary.opacity(0.07)
        static let textPrimary = Color.primary
        static let textSecondary = Color.secondary
        static let textMuted = Color.primary.opacity(0.55)
        static let accent = Color.accentColor
        static let success = Color.green
        static let warning = Color.orange
        static let danger = Color.red
    }

    enum Fonts {
        static let title = Font.system(size: 20, weight: .semibold)
        static let sectionTitle = Font.system(size: 13, weight: .semibold)
        static let body = Font.system(size: 13.5, weight: .regular)
        static let transcript = Font.system(size: 15.5, weight: .regular)
        static let caption = Font.system(size: 11.5, weight: .regular)
        static let monoBadge = Font.system(size: 10.5, weight: .semibold, design: .monospaced)
        static let timer = Font.system(size: 13, weight: .medium, design: .monospaced)
    }
}

struct KeyCapBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(DS.Fonts.monoBadge)
            .foregroundStyle(DS.Colors.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(DS.Colors.borderSubtle, lineWidth: 0.75)
            }
    }
}
