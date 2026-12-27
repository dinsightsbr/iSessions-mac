import Foundation

/// How much room an account has right now.
struct Headroom: Equatable {
    let accountId: UUID
    /// 100 when no 5-hour session is running (the next message starts a fresh one).
    let sessionFree: Double
    let sessionActive: Bool
    /// The weekly limit that binds (all models or one model); nil for organizations without one.
    let weeklyFree: Double?
    let weeklyResetsAt: Date?
    /// The weekly limit resets before a session started now would end, so it is not the constraint.
    let weeklyRefillsSoon: Bool

    var isBlocked: Bool { sessionFree <= 0 || (weeklyFree ?? 100) <= 0 }

    /// What limits the next session: the smaller of what is left in the session and in the week.
    var score: Double {
        let weekly = weeklyRefillsSoon ? 100 : (weeklyFree ?? 100)
        return min(sessionFree, weekly)
    }
}

enum Advice: Equatable {
    /// The account with the most room now.
    case use(Headroom)
    /// Every usable account is at a limit; `freesAt` is the first one coming back.
    case allBlocked(accountId: UUID, freesAt: Date)
}

enum AccountAdvisor {
    static let sessionLength: TimeInterval = 5 * 3600

    static func headroom(accountId: UUID, snapshot: UsageSnapshot, now: Date) -> Headroom {
        let session = snapshot.session
        let sessionActive = (session?.resetsAt).map { $0 > now } ?? false
        let sessionFree = sessionActive ? max(0, 100 - (session?.utilization ?? 0)) : 100

        let weekly = snapshot.bindingWeekly
        let weeklyCurrent = (weekly?.resetsAt).map { $0 > now } ?? (weekly != nil)
        let weeklyFree = weekly.map { weeklyCurrent ? max(0, 100 - $0.utilization) : 100 }
        let refillsSoon = weekly?.resetsAt.map { $0 > now && $0.timeIntervalSince(now) <= sessionLength } ?? false

        return Headroom(
            accountId: accountId,
            sessionFree: sessionFree,
            sessionActive: sessionActive,
            weeklyFree: weeklyFree,
            weeklyResetsAt: weeklyCurrent ? weekly?.resetsAt : nil,
            weeklyRefillsSoon: refillsSoon
        )
    }

    /// Nil with fewer than two active accounts (nothing to choose) or when none can be read.
    static func advice(
        accounts: [Account],
        snapshots: [UUID: UsageSnapshot],
        states: [UUID: ConnectionState],
        now: Date
    ) -> Advice? {
        let enabled = accounts.filter(\.isEnabled)
        guard enabled.count >= 2 else { return nil }

        let rooms = enabled.compactMap { account -> Headroom? in
            if states[account.id]?.needsAttention == true { return nil }
            guard let snapshot = snapshots[account.id] else { return nil }
            return headroom(accountId: account.id, snapshot: snapshot, now: now)
        }
        guard !rooms.isEmpty else { return nil }

        let usable = rooms.filter { !$0.isBlocked }
        if let best = usable.max(by: isWorse) {
            return .use(best)
        }

        let comeback = rooms.compactMap { room -> (UUID, Date)? in
            guard let date = freesAt(room, snapshot: snapshots[room.accountId], now: now) else { return nil }
            return (room.accountId, date)
        }
        guard let first = comeback.min(by: { $0.1 < $1.1 }) else { return nil }
        return .allBlocked(accountId: first.0, freesAt: first.1)
    }

    /// `true` when `a` is a worse pick than `b`. Near-equal scores go to the weekly limit that
    /// resets first (its room is lost at the reset), then to the emptier session.
    private static func isWorse(_ a: Headroom, _ b: Headroom) -> Bool {
        if abs(a.score - b.score) >= 1 { return a.score < b.score }
        let aReset = a.weeklyResetsAt ?? .distantFuture
        let bReset = b.weeklyResetsAt ?? .distantFuture
        if aReset != bReset { return aReset > bReset }
        return a.sessionFree < b.sessionFree
    }

    /// When a blocked account can be used again: the latest reset among the limits it hit.
    private static func freesAt(_ room: Headroom, snapshot: UsageSnapshot?, now: Date) -> Date? {
        var dates: [Date] = []
        if room.sessionFree <= 0, let reset = snapshot?.session?.resetsAt { dates.append(reset) }
        if (room.weeklyFree ?? 100) <= 0, let reset = room.weeklyResetsAt { dates.append(reset) }
        return dates.max()
    }
}

extension Headroom {
    /// "88% livre na sessão · 85% na semana", "sessão nova · a semana renova hoje 17:00"
    func summary(now: Date) -> String {
        var parts: [String] = []
        parts.append(sessionActive ? "\(sessionFree.rounded().percentText) livre na sessão" : "sessão nova")
        if let weeklyFree {
            if weeklyRefillsSoon, let reset = weeklyResetsAt {
                parts.append("a semana renova \(LocalTime.dayTime(reset, now: now))")
            } else {
                parts.append("\(weeklyFree.rounded().percentText) na semana")
            }
        }
        return parts.joined(separator: " · ")
    }
}
