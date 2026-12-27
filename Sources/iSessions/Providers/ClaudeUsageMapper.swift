import Foundation

/// Turns the raw `/api/oauth/usage` JSON into `UsageWindow`s.
///
/// Two shapes coexist:
/// - legacy flat keys: `five_hour`, `seven_day`, `seven_day_opus`, `seven_day_sonnet` (each `{utilization, resets_at}`)
/// - the newer `limits[]` array: `{kind, group, percent, severity, is_active, resets_at?, scope.model.display_name?}`
///   where the Fable weekly limit is `kind: "weekly_scoped"` with `scope.model.display_name: "Fable"`.
///
/// `limits[]` wins on conflicts; flat keys fill the gaps. `utilization`/`percent` are already 0–100.
/// Reset times are rounded to the minute: the same reset comes back as `13:59:59.99` on one call
/// and `14:00:00.24` on the next, which would flip the displayed time between 10:59 and 11:00.
enum ClaudeUsageMapper {
    static func map(_ object: [String: Any], accountId: UUID, fetchedAt: Date = Date()) -> UsageSnapshot {
        var windows: [UsageWindow] = []
        var seen = Set<String>()

        func add(_ window: UsageWindow) {
            guard !seen.contains(window.id) else { return }
            seen.insert(window.id)
            windows.append(window)
        }

        let flatSession = object["five_hour"] as? [String: Any]
        let flatWeekly = object["seven_day"] as? [String: Any]
        let flatSessionReset = resetDate(flatSession?["resets_at"])
        let flatWeeklyReset = resetDate(flatWeekly?["resets_at"])

        if let limits = object["limits"] as? [Any] {
            for entry in limits {
                guard let limit = entry as? [String: Any],
                      let percent = number(limit["percent"]) else { continue }

                let kind = (limit["kind"] as? String ?? "").lowercased().trimmed
                let group = (limit["group"] as? String ?? "").lowercased().trimmed
                let scopeModel = (limit["scope"] as? [String: Any])?["model"] as? [String: Any]
                let modelName = (scopeModel?["display_name"] as? String)?.nilIfEmpty
                    ?? (scopeModel?["id"] as? String)?.nilIfEmpty
                let severity = (limit["severity"] as? String)?.lowercased().nilIfEmpty
                let isActive = (limit["is_active"] as? Bool) ?? false
                let ownReset = resetDate(limit["resets_at"])

                let id: String
                let label: String
                let windowKind: UsageWindow.Kind
                let resetsAt: Date?

                if kind == "session" || group == "session" {
                    id = "5h"
                    label = "Sessão (5h)"
                    windowKind = .session
                    resetsAt = ownReset ?? flatSessionReset
                } else if kind == "weekly_all" || (group == "weekly" && modelName == nil && kind != "weekly_scoped") {
                    id = "7d"
                    label = "Semanal · todos os modelos"
                    windowKind = .weekly
                    resetsAt = ownReset ?? flatWeeklyReset
                } else if let modelName {
                    id = "7d_" + modelName.slug
                    label = (group == "weekly" || kind.hasPrefix("weekly") ? "Semanal · " : "Limite · ") + modelName
                    windowKind = .weeklyModel
                    resetsAt = ownReset ?? flatWeeklyReset
                } else {
                    let raw = kind.isEmpty ? (group.isEmpty ? "limit" : group) : kind
                    id = "limit_" + raw.slug
                    label = raw.humanized
                    windowKind = .other
                    resetsAt = ownReset
                }

                add(UsageWindow(
                    id: id,
                    label: label,
                    kind: windowKind,
                    utilization: percent,
                    resetsAt: resetsAt,
                    severity: severity,
                    isActive: isActive,
                    modelName: modelName
                ))
            }
        }

        // Legacy flat keys fill whatever limits[] did not provide.
        addFlat(object["five_hour"], id: "5h", label: "Sessão (5h)", kind: .session, add: add)
        addFlat(object["seven_day"], id: "7d", label: "Semanal · todos os modelos", kind: .weekly, add: add)
        addFlat(object["seven_day_opus"], id: "7d_opus", label: "Semanal · Opus", kind: .weeklyModel, model: "Opus", add: add)
        addFlat(object["seven_day_sonnet"], id: "7d_sonnet", label: "Semanal · Sonnet", kind: .weeklyModel, model: "Sonnet", add: add)
        addFlat(object["seven_day_oauth_apps"], id: "7d_oauth_apps", label: "Semanal · apps OAuth", kind: .other, add: add)

        windows.sort { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.label < rhs.label
        }

        return UsageSnapshot(
            accountId: accountId,
            fetchedAt: fetchedAt,
            windows: windows,
            extraUsage: mapExtra(object["extra_usage"])
        )
    }

    private static func addFlat(
        _ raw: Any?,
        id: String,
        label: String,
        kind: UsageWindow.Kind,
        model: String? = nil,
        add: (UsageWindow) -> Void
    ) {
        guard let dictionary = raw as? [String: Any],
              let utilization = number(dictionary["utilization"]) else { return }
        add(UsageWindow(
            id: id,
            label: label,
            kind: kind,
            utilization: utilization,
            resetsAt: resetDate(dictionary["resets_at"]),
            severity: nil,
            isActive: false,
            modelName: model
        ))
    }

    /// A reset time rounded to the nearest minute.
    static func resetDate(_ raw: Any?) -> Date? {
        ISO8601.parse(raw).map { Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 60).rounded() * 60) }
    }

    private static func mapExtra(_ raw: Any?) -> ExtraUsage? {
        guard let dictionary = raw as? [String: Any] else { return nil }
        let enabled = (dictionary["is_enabled"] as? Bool) ?? false
        let used = number(dictionary["used_credits"]) ?? number(dictionary["amount_used"]) ?? number(dictionary["used"])
        let limit = number(dictionary["monthly_limit"]) ?? number(dictionary["limit"])
        let currency = (dictionary["currency"] as? String)?.nilIfEmpty
        return ExtraUsage(isEnabled: enabled, used: used, limit: limit, currency: currency)
    }

    private static func number(_ raw: Any?) -> Double? {
        if let number = raw as? NSNumber {
            // Booleans bridge to NSNumber too; a bool is never a percentage.
            if CFGetTypeID(number as CFTypeRef) == CFBooleanGetTypeID() { return nil }
            let value = number.doubleValue
            return value.isFinite ? value : nil
        }
        if let string = raw as? String, let value = Double(string.trimmed), value.isFinite {
            return value
        }
        return nil
    }
}
