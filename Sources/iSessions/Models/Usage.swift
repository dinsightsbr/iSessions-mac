import Foundation

/// One rate-limit window as reported by the provider (5-hour session, weekly, weekly per model...).
struct UsageWindow: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case session
        case weekly
        case weeklyModel
        case other
    }

    /// Stable identifier: "5h", "7d", "7d_fable", "7d_opus", "7d_sonnet", "limit_<kind>"
    var id: String
    var label: String
    var kind: Kind
    /// Percent used, 0...100 (can exceed 100 when the quota is blown).
    var utilization: Double
    var resetsAt: Date?
    /// Provider severity when present: "normal" | "warning" | "critical"
    var severity: String?
    /// Provider flag: this window is currently the binding limit.
    var isActive: Bool
    var modelName: String?

    var clampedFraction: Double { max(0, min(1, utilization / 100)) }

    var isCritical: Bool { severity == "critical" || utilization >= 90 }

    var isWarning: Bool { !isCritical && (severity == "warning" || utilization >= 70) }

    var shortLabel: String {
        switch kind {
        case .session: return "5h"
        case .weekly: return "7d"
        case .weeklyModel: return "7d " + (modelName ?? "modelo")
        case .other: return label
        }
    }

    var symbolName: String {
        switch kind {
        case .session: return "bolt.fill"
        case .weekly: return "calendar"
        case .weeklyModel: return "cpu"
        case .other: return "gauge.with.dots.needle.33percent"
        }
    }

    /// Menu-bar text for the 5-hour session: "2h13 4%" while it runs (time until it resets),
    /// "5h 0%" before one starts. Past its reset, the snapshot's percentage belonged to the
    /// session that ended, so it counts as not started until the next refresh.
    func sessionStatusText(now: Date) -> String {
        guard let reset = resetsAt else { return "5h " + utilization.percentText }
        guard reset > now else { return "5h " + 0.0.percentText }
        return LocalTime.shortCountdown(to: reset, from: now) + " " + utilization.percentText
    }

    var sortOrder: Int {
        switch kind {
        case .session: return 0
        case .weekly: return 1
        case .weeklyModel: return 2
        case .other: return 3
        }
    }
}

struct ExtraUsage: Codable, Equatable {
    var isEnabled: Bool
    var used: Double?
    var limit: Double?
    var currency: String?
}

struct UsageSnapshot: Codable, Equatable {
    var accountId: UUID
    var fetchedAt: Date
    var windows: [UsageWindow]
    var extraUsage: ExtraUsage?

    func window(id: String) -> UsageWindow? {
        windows.first { $0.id == id }
    }

    var session: UsageWindow? { window(id: "5h") }
    var weekly: UsageWindow? { window(id: "7d") }

    /// The window closest to its limit, used for the menu-bar colour and notifications.
    var mostUsed: UsageWindow? {
        windows.filter { $0.kind != .other }.max { $0.utilization < $1.utilization }
    }

    /// Windows that matter in the compact views (session, weekly and per-model weekly).
    var primaryWindows: [UsageWindow] {
        windows.filter { $0.kind != .other }
    }

    /// The weekly window closest to its limit: all models or a single model, whichever binds.
    /// Ties go to the window the provider flags as active.
    var bindingWeekly: UsageWindow? {
        windows
            .filter { $0.kind == .weekly || $0.kind == .weeklyModel }
            .max { ($0.utilization, $0.isActive ? 1 : 0) < ($1.utilization, $1.isActive ? 1 : 0) }
    }

    /// What the "Todas" list compares across accounts: the 5-hour session and every weekly limit
    /// (all models, then each model), since any of them can block the account.
    var comparisonWindows: [UsageWindow] {
        let result = windows.filter { $0.kind == .session || $0.kind == .weekly || $0.kind == .weeklyModel }
        if result.isEmpty, let any = mostUsed { return [any] }
        return result
    }
}
