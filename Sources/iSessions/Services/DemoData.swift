import Foundation

/// Why "Testar conexão" does nothing in `--demo`.
enum DemoError: LocalizedError {
    case noConnection

    var errorDescription: String? { "A demonstração não consulta contas de verdade." }
}

/// Sample accounts for `--demo`: plausible usage, fake e-mails, nothing read or written on disk.
enum DemoData {
    struct Bundle {
        var accounts: [Account]
        var snapshots: [UUID: UsageSnapshot]
        var history: [UsageSnapshot]
    }

    private struct Spec {
        let name: String
        let source: CredentialSource
        let email: String
        let organization: String
        let tier: String
        let subscription: String
        /// Current values and how far into each window we are.
        let session: Double
        let sessionElapsed: TimeInterval
        let weekly: Double?
        let weeklyModel: Double?
        let weekElapsed: TimeInterval
    }

    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 86_400

    private static let specs: [Spec] = [
        Spec(name: "Pessoal", source: .local(configDir: "/Users/exemplo/.claude-pessoal"),
             email: "pessoal@example.com", organization: "pessoal@example.com's Organization",
             tier: "default_claude_max_20x", subscription: "max", session: 74, sessionElapsed: 2.6 * hour,
             weekly: 41, weeklyModel: 82, weekElapsed: 4.4 * day),
        Spec(name: "Trabalho", source: .local(configDir: "/Users/exemplo/.claude-trabalho"),
             email: "trabalho@example.com", organization: "Acme", tier: "default_claude_max_5x",
             subscription: "team", session: 50, sessionElapsed: 3.9 * hour, weekly: 31, weeklyModel: 63,
             weekElapsed: 3.0 * day),
        Spec(name: "Estúdio", source: .local(configDir: "/Users/exemplo/.claude-estudio"),
             email: "estudio@example.com", organization: "Acme", tier: "default_claude_max_5x",
             subscription: "team", session: 12, sessionElapsed: 0.6 * hour, weekly: 6, weeklyModel: 15,
             weekElapsed: 1.2 * day),
        Spec(name: "Cliente", source: .file(path: "/Users/exemplo/cliente/credentials.json"),
             email: "cliente@example.com", organization: "Acme", tier: "default_claude_max_5x",
             subscription: "team", session: 17, sessionElapsed: 1.8 * hour, weekly: 24, weeklyModel: 57,
             weekElapsed: 5.1 * day),
        Spec(name: "Servidor", source: .ssh(host: "servidor.example.com", user: "exemplo", port: nil,
                                            path: CredentialSource.defaultRemotePath),
             email: "servidor@example.com", organization: "Acme", tier: "default_claude_ai",
             subscription: "pro", session: 93, sessionElapsed: 4.2 * hour, weekly: 35, weeklyModel: nil,
             weekElapsed: 2.3 * day),
    ]

    static func make(now: Date) -> Bundle {
        var accounts: [Account] = []
        var current: [UUID: UsageSnapshot] = [:]
        var history: [UsageSnapshot] = []

        for (index, spec) in specs.enumerated() {
            let id = UUID()
            accounts.append(Account(
                id: id,
                name: spec.name,
                source: spec.source,
                createdAt: now.addingTimeInterval(-40 * day),
                profile: AccountProfile(
                    email: spec.email,
                    organizationName: spec.organization,
                    organizationType: nil,
                    rateLimitTier: spec.tier,
                    subscriptionType: spec.subscription,
                    fetchedAt: now
                )
            ))

            let sessionStart = now.addingTimeInterval(-spec.sessionElapsed)
            let weekStart = now.addingTimeInterval(-spec.weekElapsed)
            let sessions = sessionWindows(endingWith: sessionStart, now: now, seed: index)

            var time = now.addingTimeInterval(-30 * day)
            while time <= now {
                history.append(snapshot(
                    id: id, spec: spec, at: time, now: now, sessionStart: sessionStart,
                    weekStart: weekStart, sessions: sessions, seed: index
                ))
                time = time.addingTimeInterval(30 * 60)
            }
            let latest = snapshot(
                id: id, spec: spec, at: now, now: now, sessionStart: sessionStart,
                weekStart: weekStart, sessions: sessions, seed: index
            )
            history.append(latest)
            current[id] = latest
        }
        return Bundle(accounts: accounts, snapshots: current, history: history)
    }

    // MARK: - Synthetic curves

    /// Past 5-hour sessions (start, peak), newest first, skipping the small hours of the night.
    private static func sessionWindows(endingWith currentStart: Date, now: Date, seed: Int) -> [(start: Date, peak: Double)] {
        var windows: [(Date, Double)] = []
        var start = currentStart
        var step = 0
        let calendar = LocalTime.calendar
        while start > now.addingTimeInterval(-31 * day) {
            let gap = noise(seed, step) * 7 * hour
            start = start.addingTimeInterval(-5 * hour - gap)
            let hourOfDay = calendar.component(.hour, from: start)
            if hourOfDay < 8 { start = start.addingTimeInterval(-Double(hourOfDay + 1) * hour) }
            windows.append((start, 18 + noise(seed + 7, step) * 80))
            step += 1
        }
        return windows
    }

    private static func snapshot(
        id: UUID, spec: Spec, at time: Date, now: Date, sessionStart: Date, weekStart: Date,
        sessions: [(start: Date, peak: Double)], seed: Int
    ) -> UsageSnapshot {
        var windows: [UsageWindow] = []

        let session: Double
        let sessionReset: Date
        if time >= sessionStart {
            session = ramp(time, from: sessionStart, to: now, reaching: spec.session)
            sessionReset = sessionStart.addingTimeInterval(5 * hour)
        } else if let window = sessions.first(where: { time >= $0.start && time < $0.start.addingTimeInterval(5 * hour) }) {
            session = ramp(time, from: window.start, to: window.start.addingTimeInterval(5 * hour), reaching: window.peak)
            sessionReset = window.start.addingTimeInterval(5 * hour)
        } else {
            session = 0
            sessionReset = time.addingTimeInterval(5 * hour)
        }
        windows.append(UsageWindow(
            id: "5h", label: "Sessão (5h)", kind: .session, utilization: session.rounded(),
            resetsAt: sessionReset, severity: nil, isActive: false, modelName: nil
        ))

        let (weekFraction, weekIndex, weekEnd) = weekPosition(time, weekStart: weekStart, now: now)
        if let weekly = spec.weekly {
            let target = weekIndex == 0 ? weekly : 35 + noise(seed + 3, weekIndex) * 55
            windows.append(UsageWindow(
                id: "7d", label: "Semanal · todos os modelos", kind: .weekly,
                utilization: (target * weekFraction).rounded(), resetsAt: weekEnd, severity: nil,
                isActive: spec.weeklyModel == nil, modelName: nil
            ))
        }
        if let model = spec.weeklyModel {
            let target = weekIndex == 0 ? model : 40 + noise(seed + 5, weekIndex) * 58
            windows.append(UsageWindow(
                id: "7d_fable", label: "Semanal · Fable", kind: .weeklyModel,
                utilization: (target * weekFraction).rounded(), resetsAt: weekEnd, severity: nil,
                isActive: true, modelName: "Fable"
            ))
        }
        return UsageSnapshot(accountId: id, fetchedAt: time, windows: windows, extraUsage: ExtraUsage(isEnabled: false))
    }

    /// 0...1 progress through the weekly window that contains `time`, which week back (0 = current)
    /// and when that window resets.
    private static func weekPosition(_ time: Date, weekStart: Date, now: Date) -> (Double, Int, Date) {
        if time >= weekStart {
            let fraction = time.timeIntervalSince(weekStart) / max(now.timeIntervalSince(weekStart), 1)
            return (pow(min(fraction, 1), 0.85), 0, weekStart.addingTimeInterval(7 * day))
        }
        let weeksBack = Int((weekStart.timeIntervalSince(time) / (7 * day)).rounded(.up))
        let start = weekStart.addingTimeInterval(-Double(weeksBack) * 7 * day)
        let fraction = time.timeIntervalSince(start) / (7 * day)
        return (pow(fraction, 0.85), weeksBack, start.addingTimeInterval(7 * day))
    }

    private static func ramp(_ time: Date, from start: Date, to end: Date, reaching peak: Double) -> Double {
        let fraction = time.timeIntervalSince(start) / max(end.timeIntervalSince(start), 1)
        return peak * pow(max(0, min(1, fraction)), 0.8)
    }

    /// Deterministic 0...1 noise, so every demo run looks the same.
    private static func noise(_ seed: Int, _ step: Int) -> Double {
        let value = sin(Double(seed * 9_301 + step * 49_297 + 233)) * 43_758.5453
        return value - value.rounded(.down)
    }
}
