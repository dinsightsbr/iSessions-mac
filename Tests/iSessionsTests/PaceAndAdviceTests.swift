import XCTest
@testable import iSessions

final class PaceAndAdviceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_791_000_000)
    private let hour: TimeInterval = 3600
    private let day: TimeInterval = 86_400

    /// The sentences say "hoje", which depends on where midnight falls.
    override func setUp() {
        super.setUp()
        useTimeZone("America/Sao_Paulo")
    }

    private func session(_ used: Double, resetIn: TimeInterval?) -> UsageWindow {
        UsageWindow(id: "5h", label: "Sessão (5h)", kind: .session, utilization: used,
                    resetsAt: resetIn.map { now.addingTimeInterval($0) }, severity: nil, isActive: false, modelName: nil)
    }

    private func weekly(_ used: Double, resetIn: TimeInterval, model: String? = nil) -> UsageWindow {
        UsageWindow(id: model == nil ? "7d" : "7d_\(model!.lowercased())", label: "Semanal", kind: model == nil ? .weekly : .weeklyModel,
                    utilization: used, resetsAt: now.addingTimeInterval(resetIn), severity: nil, isActive: true, modelName: model)
    }

    // MARK: Pace

    func testSessionFollowsTheLastHour() {
        // 2 h into the session (reset in 3 h), 30 % → 50 % in the last 40 min: 30 %/h.
        let pace = PaceEstimator.pace(
            for: session(50, resetIn: 3 * hour),
            samples: [(now.addingTimeInterval(-40 * 60), 30), (now.addingTimeInterval(-90 * 60), 10)],
            now: now
        )
        XCTAssertEqual(pace?.basis, .lastHour)
        XCTAssertEqual(pace?.ratePerHour ?? 0, 30, accuracy: 0.01)
        // 50 % left at 30 %/h = 1 h 40 min, before the reset in 3 h.
        XCTAssertEqual(pace?.outcome, .hitsLimit(at: now.addingTimeInterval(100 * 60)))
    }

    func testSessionWithoutRecentHistoryUsesTheWindowAverage() {
        // 4 h into the session (reset in 1 h) at 40 %: 10 %/h → 50 % at reset.
        let pace = PaceEstimator.pace(for: session(40, resetIn: hour), samples: [], now: now)
        XCTAssertEqual(pace?.basis, .window)
        XCTAssertEqual(pace?.outcome, .endsAt(50))
        XCTAssertEqual(pace?.projectedAtReset, 50)
    }

    func testSessionIdleInTheLastHour() {
        let pace = PaceEstimator.pace(
            for: session(35, resetIn: 2 * hour),
            samples: [(now.addingTimeInterval(-50 * 60), 35)],
            now: now
        )
        XCTAssertEqual(pace?.outcome, .idle)
        XCTAssertNil(pace?.projectedAtReset)
    }

    func testWeeklyUsesTheAverageOfTheWeek() {
        // 3 days in (reset in 4 days) at 60 %: 20 %/day → 100 % in 2 days.
        let pace = PaceEstimator.pace(for: weekly(60, resetIn: 4 * day, model: "Fable"), samples: [], now: now)
        XCTAssertEqual(pace?.basis, .window)
        XCTAssertEqual(pace?.outcome, .hitsLimit(at: now.addingTimeInterval(2 * day)))
        XCTAssertTrue(pace?.reachesLimit ?? false)
    }

    func testWeeklyFollowsTheLastDay() {
        // 81 % with the reset in 2.5 days, but only 1 % in the last 24 h. The average of the week
        // (most of it spent in its first two days) said 100 % tomorrow; the last day says ~84 %.
        let pace = PaceEstimator.pace(
            for: weekly(81, resetIn: 60 * hour, model: "Fable"),
            samples: [(now.addingTimeInterval(-24 * hour), 80), (now.addingTimeInterval(-6 * hour), 81)],
            now: now
        )
        XCTAssertEqual(pace?.basis, .lastDay)
        XCTAssertEqual(pace?.ratePerHour ?? 0, 1.0 / 24, accuracy: 0.001)
        XCTAssertFalse(pace?.reachesLimit ?? true)
        XCTAssertEqual(pace?.projectedAtReset ?? 0, 83.5, accuracy: 0.01)
        XCTAssertNil(pace?.limitColumnText(now: now), "a coluna mostra o reset, não um 100% que não vai acontecer")
    }

    func testWeeklyLimitThatAppearedMidWeekFollowsTheLastDay() {
        // The all-models limit started counting yesterday: 0 → 29 % in a day, reset in 2.6 days.
        let pace = PaceEstimator.pace(
            for: weekly(29, resetIn: 62 * hour),
            samples: [(now.addingTimeInterval(-23 * hour), 0)],
            now: now
        )
        XCTAssertEqual(pace?.basis, .lastDay)
        XCTAssertTrue(pace?.reachesLimit ?? false)
    }

    func testWeeklyWithAShortHistoryUsesTheAverageOfTheWeek() {
        // 3 h of history is not a day: back to 60 % over 3 days.
        let pace = PaceEstimator.pace(
            for: weekly(60, resetIn: 4 * day, model: "Fable"),
            samples: [(now.addingTimeInterval(-3 * hour), 59)],
            now: now
        )
        XCTAssertEqual(pace?.basis, .window)
        XCTAssertEqual(pace?.outcome, .hitsLimit(at: now.addingTimeInterval(2 * day)))
    }

    func testWeeklyIgnoresReadingsFromThePreviousWeek() {
        // The week reset 13 h ago; the 95 % reading from before it must not count.
        let pace = PaceEstimator.pace(
            for: weekly(10, resetIn: 7 * day - 13 * hour),
            samples: [(now.addingTimeInterval(-20 * hour), 95), (now.addingTimeInterval(-12 * hour), 2)],
            now: now
        )
        XCTAssertEqual(pace?.basis, .lastDay)
        XCTAssertEqual(pace?.ratePerHour ?? 0, 8.0 / 12, accuracy: 0.001)
    }

    func testTooEarlyInTheWeekToProject() {
        XCTAssertNil(PaceEstimator.pace(for: weekly(5, resetIn: 7 * day - 2 * hour), samples: [], now: now))
    }

    func testNoForecastWithoutAnActiveWindowOrAtTheLimit() {
        XCTAssertNil(PaceEstimator.pace(for: session(0, resetIn: nil), samples: [], now: now))
        XCTAssertEqual(PaceEstimator.pace(for: session(100, resetIn: hour), samples: [], now: now)?.outcome, .atLimit)
    }

    /// Todas: the right column always shows the real reset; orange when the forecast reaches the
    /// limit first, and the forecast ("100% …") only while the pointer is on the line.
    func testResetColumnShowsTheRealResetAndTheForecastOnHover() {
        let reset = now.addingTimeInterval(2 * hour)
        let window = session(50, resetIn: 2 * hour)
        let hits = Pace(ratePerHour: 30, basis: .lastHour, outcome: .hitsLimit(at: now.addingTimeInterval(hour)), resetsAt: reset)

        let resting = ResetColumn(window: window, pace: hits, now: now, hovering: false)
        XCTAssertEqual(resting.text, LocalTime.dayTime(reset, now: now))
        XCTAssertTrue(resting.warns)

        let hovered = ResetColumn(window: window, pace: hits, now: now, hovering: true)
        XCTAssertEqual(hovered.text, hits.limitColumnText(now: now))
        XCTAssertTrue(hovered.warns)

        let ends = Pace(ratePerHour: 1, basis: .window, outcome: .endsAt(70), resetsAt: reset)
        for hovering in [false, true] {
            let column = ResetColumn(window: window, pace: ends, now: now, hovering: hovering)
            XCTAssertEqual(column.text, LocalTime.dayTime(reset, now: now))
            XCTAssertFalse(column.warns)
        }

        let atLimit = ResetColumn(window: session(100, resetIn: hour), pace: Pace(ratePerHour: 0, basis: .window, outcome: .atLimit,
                                  resetsAt: now.addingTimeInterval(hour)), now: now, hovering: false)
        XCTAssertEqual(atLimit.text, LocalTime.dayTime(now.addingTimeInterval(hour), now: now))
        XCTAssertTrue(atLimit.warns)

        XCTAssertEqual(ResetColumn(window: session(0, resetIn: nil), pace: nil, now: now, hovering: true).text, "—")
    }

    func testSentences() {
        let hits = Pace(ratePerHour: 30, basis: .lastHour, outcome: .hitsLimit(at: now.addingTimeInterval(hour)),
                        resetsAt: now.addingTimeInterval(2 * hour))
        XCTAssertTrue(hits.sentence(kind: .session, now: now).hasPrefix("No ritmo da última hora, chega a 100% hoje "))
        XCTAssertTrue(hits.sentence(kind: .session, now: now).hasSuffix(", 1h 0min antes do reset."))
        let ends = Pace(ratePerHour: 1, basis: .window, outcome: .endsAt(77.6), resetsAt: now.addingTimeInterval(day))
        XCTAssertEqual(ends.sentence(kind: .weeklyModel, now: now), "No ritmo desta semana, termina em ~78% no reset.")
        XCTAssertNil(ends.limitColumnText(now: now))
        XCTAssertTrue(hits.limitColumnText(now: now)?.hasPrefix("100% ") ?? false)
        let day = Pace(ratePerHour: 1, basis: .lastDay, outcome: .endsAt(84), resetsAt: now.addingTimeInterval(self.day))
        XCTAssertEqual(day.sentence(kind: .weeklyModel, now: now), "No ritmo das últimas 24h, termina em ~84% no reset.")
        let quiet = Pace(ratePerHour: 0, basis: .lastDay, outcome: .idle, resetsAt: now.addingTimeInterval(self.day))
        XCTAssertEqual(quiet.sentence(kind: .weekly, now: now), "Sem uso nas últimas 24h.")
    }

    // MARK: Advice

    private func account(_ name: String) -> Account {
        Account(name: name, source: .local(configDir: "~/.claude-\(name.lowercased())"))
    }

    private func snapshot(_ account: Account, _ windows: [UsageWindow]) -> UsageSnapshot {
        UsageSnapshot(accountId: account.id, fetchedAt: now, windows: windows, extraUsage: nil)
    }

    func testPicksTheAccountWithTheMostRoomInItsTightestLimit() {
        let personal = account("Pessoal"), work = account("Trabalho"), studio = account("Estúdio")
        let snapshots = [
            personal.id: snapshot(personal, [session(21, resetIn: 2 * hour), weekly(57, resetIn: 2 * day, model: "Fable")]),
            work.id: snapshot(work, [session(0, resetIn: nil), weekly(63, resetIn: 4 * day, model: "Fable")]),
            studio.id: snapshot(studio, [session(13, resetIn: 3 * hour), weekly(15, resetIn: 4 * day, model: "Fable")]),
        ]
        let advice = AccountAdvisor.advice(accounts: [personal, work, studio], snapshots: snapshots, states: [:], now: now)
        guard case .use(let room) = advice else { return XCTFail("expected a pick, got \(String(describing: advice))") }
        XCTAssertEqual(room.accountId, studio.id)
        XCTAssertEqual(room.summary(now: now), "87% livre na sessão · 85% na semana")
    }

    func testAWeekThatRefillsDuringTheSessionIsNotTheConstraint() {
        let a = account("A"), b = account("B")
        let snapshots = [
            // 90 % of the week used, but it resets in 2 h: the session (80 % free) is what counts.
            a.id: snapshot(a, [session(20, resetIn: 4 * hour), weekly(90, resetIn: 2 * hour)]),
            b.id: snapshot(b, [session(40, resetIn: 4 * hour), weekly(50, resetIn: 5 * day)]),
        ]
        let advice = AccountAdvisor.advice(accounts: [a, b], snapshots: snapshots, states: [:], now: now)
        guard case .use(let room) = advice else { return XCTFail("expected a pick") }
        XCTAssertEqual(room.accountId, a.id)
        XCTAssertTrue(room.summary(now: now).hasPrefix("80% livre na sessão · a semana renova hoje "))
    }

    func testBlockedAndBrokenAccountsAreSkipped() {
        let a = account("A"), b = account("B"), c = account("C")
        let snapshots = [
            a.id: snapshot(a, [session(100, resetIn: hour), weekly(10, resetIn: 5 * day)]),
            b.id: snapshot(b, [session(10, resetIn: hour), weekly(10, resetIn: 5 * day)]),
            c.id: snapshot(c, [session(30, resetIn: hour), weekly(40, resetIn: 5 * day)]),
        ]
        let states: [UUID: ConnectionState] = [b.id: .needsReconnect("login expirado")]
        let advice = AccountAdvisor.advice(accounts: [a, b, c], snapshots: snapshots, states: states, now: now)
        guard case .use(let room) = advice else { return XCTFail("expected a pick") }
        XCTAssertEqual(room.accountId, c.id)
    }

    func testWhenEveryAccountIsAtALimitTellsWhichComesBackFirst() {
        let a = account("A"), b = account("B")
        let snapshots = [
            a.id: snapshot(a, [session(100, resetIn: 3 * hour), weekly(40, resetIn: 5 * day)]),
            b.id: snapshot(b, [session(30, resetIn: 2 * hour), weekly(100, resetIn: day)]),
        ]
        let advice = AccountAdvisor.advice(accounts: [a, b], snapshots: snapshots, states: [:], now: now)
        XCTAssertEqual(advice, .allBlocked(accountId: a.id, freesAt: now.addingTimeInterval(3 * hour)))
    }

    func testNoAdviceWithASingleAccount() {
        let a = account("A")
        let snapshots = [a.id: snapshot(a, [session(10, resetIn: hour)])]
        XCTAssertNil(AccountAdvisor.advice(accounts: [a], snapshots: snapshots, states: [:], now: now))
    }
}
