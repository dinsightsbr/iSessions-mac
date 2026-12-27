import SwiftUI

/// Visual language of the panel: system colors and the flat, grouped look of Control Center.
enum Theme {
    /// Corner radius of the panel itself (Control Center modules on macOS 26).
    static let panelRadius: CGFloat = 18
    /// Inset of text from the panel edge; rows add their own padding to reach it.
    static let contentInset: CGFloat = 18
    /// Rows sit `rowOutset` inside the panel, so `panelRadius = rowRadius + rowOutset`.
    static let rowOutset: CGFloat = 8
    static let rowRadius: CGFloat = 10
    static let cardRadius: CGFloat = 12

    static let accent = Color.accentColor
    static let warning = Color.orange
    static let critical = Color.red
    static let ok = Color.green

    /// Grouped section behind forms and detail rows (no border, like Control Center bands).
    static let cardFill = Color.primary.opacity(0.05)
    static let hoverFill = Color.primary.opacity(0.05)
    static let selectedFill = Color.primary.opacity(0.08)
    static let track = Color.primary.opacity(0.10)

    static func color(for window: UsageWindow) -> Color {
        if window.isCritical { return critical }
        if window.isWarning { return warning }
        return accent
    }

    /// Text next to a bar stays neutral unless the window needs attention.
    static func valueColor(for window: UsageWindow) -> Color {
        if window.isCritical { return critical }
        if window.isWarning { return warning }
        return .primary
    }

    static func color(for state: ConnectionState) -> Color {
        switch state {
        case .connected: return ok
        case .refreshing, .idle: return Color.secondary
        case .needsReconnect: return warning
        case .error: return critical
        case .rateLimited: return warning
        }
    }
}
