import Foundation

/// Where a limit is heading at the current pace: does it reach 100 % before it resets, and when?
struct Pace: Equatable {
    enum Basis: Equatable {
        /// Change over the last hour (5-hour session with recent history).
        case lastHour
        /// Change over the last 24 hours (weekly limit with recent history).
        case lastDay
        /// Average since the window started (start = reset − window length).
        case window
    }

    enum Outcome: Equatable {
        /// Reaches 100 % before the window resets.
        case hitsLimit(at: Date)
        /// Stays under the limit; projected percentage when the window resets.
        case endsAt(Double)
        /// No use measured at this pace.
        case idle
        /// Already at the limit.
        case atLimit
    }

    let ratePerHour: Double
    let basis: Basis
    let outcome: Outcome
    let resetsAt: Date

    /// 0...100: where the window lands at reset, for the light segment of the bar.
    var projectedAtReset: Double? {
        switch outcome {
        case .hitsLimit, .atLimit: return 100
        case .endsAt(let value): return value
        case .idle: return nil
        }
    }

    var reachesLimit: Bool {
        switch outcome {
        case .hitsLimit, .atLimit: return true
        case .endsAt, .idle: return false
        }
    }
}

enum PaceEstimator {
    /// How far back the "current pace" looks: the last hour of a session, the last day of a week.
    static func recentSpan(for kind: UsageWindow.Kind) -> TimeInterval {
        kind == .session ? 3600 : 86_400
    }

    /// A shorter look-back is too noisy: usage moves in whole percents, and a few hours say
    /// little about a week that has nights and days off.
    static func minimumRecentSpan(for kind: UsageWindow.Kind) -> TimeInterval {
        kind == .session ? 15 * 60 : 12 * 3600
    }

    static func windowLength(for kind: UsageWindow.Kind) -> TimeInterval? {
        switch kind {
        case .session: return 5 * 3600
        case .weekly, .weeklyModel: return 7 * 86_400
        case .other: return nil
        }
    }

    /// Right after a reset the average swings wildly; wait this long before projecting.
    static func minimumElapsed(for kind: UsageWindow.Kind) -> TimeInterval {
        kind == .session ? 15 * 60 : 12 * 3600
    }

    /// - Parameters:
    ///   - samples: earlier readings (date, %) of the same window, covering `recentSpan(for:)`.
    ///   - now: when `window` was measured.
    static func pace(for window: UsageWindow, samples: [(Date, Double)], now: Date) -> Pace? {
        guard let length = windowLength(for: window.kind),
              let reset = window.resetsAt, reset > now else { return nil }
        let used = window.utilization
        if used >= 100 {
            return Pace(ratePerHour: 0, basis: .window, outcome: .atLimit, resetsAt: reset)
        }
        let start = reset.addingTimeInterval(-length)
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= minimumElapsed(for: window.kind) else { return nil }

        // The 5-hour session follows the last hour, which is what "agora" means there. A weekly
        // limit follows the last day: the average of the week is skewed by how it started (a week
        // spent mostly in its first two days would "run out" days after use stopped), and a limit
        // that appears mid-week has no usage before it. Without that history, the average of the
        // window is the fallback.
        var rate = used / (elapsed / 3600)
        var basis = Pace.Basis.window
        let since = max(start, now.addingTimeInterval(-recentSpan(for: window.kind)))
        let earliest = samples
            .filter { $0.0 >= since && $0.0 < now }
            .min { $0.0 < $1.0 }
        if let earliest, now.timeIntervalSince(earliest.0) >= minimumRecentSpan(for: window.kind) {
            rate = (used - earliest.1) / (now.timeIntervalSince(earliest.0) / 3600)
            basis = window.kind == .session ? .lastHour : .lastDay
        }
        rate = max(0, rate)

        guard rate > 0.01 else {
            return Pace(ratePerHour: 0, basis: basis, outcome: .idle, resetsAt: reset)
        }
        let fullAt = now.addingTimeInterval((100 - used) / rate * 3600)
        if fullAt < reset {
            return Pace(ratePerHour: rate, basis: basis, outcome: .hitsLimit(at: fullAt), resetsAt: reset)
        }
        let projected = min(100, used + rate * reset.timeIntervalSince(now) / 3600)
        return Pace(ratePerHour: rate, basis: basis, outcome: .endsAt(projected), resetsAt: reset)
    }
}

// MARK: - Text

extension Pace {
    /// "No ritmo da última hora, chega a 100% hoje 16:40, 50min antes do reset."
    func sentence(kind: UsageWindow.Kind, now: Date) -> String {
        let prefix: String
        switch (basis, kind) {
        case (.lastHour, _): prefix = "No ritmo da última hora"
        case (.lastDay, _): prefix = "No ritmo das últimas 24h"
        case (.window, .session): prefix = "No ritmo desta sessão"
        default: prefix = "No ritmo desta semana"
        }
        switch outcome {
        case .hitsLimit(let at):
            let early = LocalTime.duration(resetsAt.timeIntervalSince(at))
            return "\(prefix), chega a 100% \(LocalTime.dayTime(at, now: now)), \(early) antes do reset."
        case .endsAt(let value):
            return "\(prefix), termina em ~\(value.rounded().percentText) no reset."
        case .idle:
            switch basis {
            case .lastHour: return "Sem uso na última hora."
            case .lastDay: return "Sem uso nas últimas 24h."
            case .window: return "Sem uso medido nesta janela."
            }
        case .atLimit:
            return "No limite até o reset (\(LocalTime.dayTime(resetsAt, now: now)))."
        }
    }

    /// Right-hand column of the comparison list when the limit will be hit: "100% 16:40".
    func limitColumnText(now: Date) -> String? {
        switch outcome {
        case .hitsLimit(let at): return "100% " + LocalTime.compactDayTime(at, now: now)
        case .atLimit: return "no limite"
        case .endsAt, .idle: return nil
        }
    }
}
