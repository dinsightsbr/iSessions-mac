import XCTest
@testable import iSessions

final class CompareAndHistoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_791_000_000)

    private func window(_ id: String, _ kind: UsageWindow.Kind, _ value: Double, active: Bool = false, model: String? = nil) -> UsageWindow {
        UsageWindow(id: id, label: id, kind: kind, utilization: value, resetsAt: nil, severity: nil, isActive: active, modelName: model)
    }

    private func snapshot(_ account: UUID, _ minutes: Double, session: Double?, weekly: Double? = nil) -> UsageSnapshot {
        var windows: [UsageWindow] = []
        if let session { windows.append(window("5h", .session, session)) }
        if let weekly { windows.append(window("7d", .weekly, weekly)) }
        return UsageSnapshot(accountId: account, fetchedAt: t0.addingTimeInterval(minutes * 60), windows: windows, extraUsage: nil)
    }

    // MARK: Plan

    func testPlanShortUsesMultiplierWhenThereIsOne() {
        func profile(tier: String?, subscription: String?) -> AccountProfile {
            AccountProfile(email: nil, organizationName: nil, organizationType: nil,
                           rateLimitTier: tier, subscriptionType: subscription, fetchedAt: Date())
        }
        XCTAssertEqual(profile(tier: "default_claude_max_5x", subscription: "team").planShort, "5x")
        XCTAssertEqual(profile(tier: "default_claude_max_20x", subscription: "max").planShort, "20x")
        XCTAssertEqual(profile(tier: "default_claude_ai", subscription: "pro").planShort, "Pro")
        XCTAssertEqual(profile(tier: nil, subscription: "max").planShort, "Max")
    }

    // MARK: Comparison windows

    func testComparisonShowsTheSessionAndEveryWeeklyLimit() {
        let snapshot = UsageSnapshot(accountId: UUID(), fetchedAt: t0, windows: [
            window("5h", .session, 40),
            window("7d", .weekly, 30),
            window("7d_fable", .weeklyModel, 45, model: "Fable"),
            window("7d_sonnet", .weeklyModel, 10, model: "Sonnet"),
            window("limit_monthly", .other, 5),
        ], extraUsage: nil)
        XCTAssertEqual(snapshot.comparisonWindows.map(\.id), ["5h", "7d", "7d_fable", "7d_sonnet"])
    }

    func testBindingWeeklyTieGoesToTheActiveLimit() {
        let snapshot = UsageSnapshot(accountId: UUID(), fetchedAt: t0, windows: [
            window("7d", .weekly, 50),
            window("7d_fable", .weeklyModel, 50, active: true, model: "Fable"),
        ], extraUsage: nil)
        XCTAssertEqual(snapshot.bindingWeekly?.id, "7d_fable")
    }

    func testComparisonForAnOrganizationWithoutWeekly() {
        let snapshot = UsageSnapshot(accountId: UUID(), fetchedAt: t0, windows: [window("5h", .session, 3)], extraUsage: nil)
        XCTAssertEqual(snapshot.comparisonWindows.map(\.id), ["5h"])
    }

    // MARK: History series

    func testGapsBreakTheLineIntoSegments() {
        let range = t0...t0.addingTimeInterval(86_400)
        let samples: [(Date, Double)] = [0, 5, 35, 200, 205].map { (t0.addingTimeInterval($0 * 60), $0) }
        let points = HistoryBuilder.segmented(samples, range: range)
        XCTAssertEqual(points.map(\.segment), [0, 0, 0, 1, 1])
    }

    func testDownsamplingKeepsThePeakOfEachBucket() {
        let range = t0...t0.addingTimeInterval(30 * 86_400)
        // One sample a minute for 30 days, with a single spike.
        var samples: [(Date, Double)] = (0..<(30 * 1440)).map { (t0.addingTimeInterval(Double($0) * 60), 10) }
        samples[20_000].1 = 97
        let reduced = HistoryBuilder.downsampled(samples, range: range)
        XCTAssertLessThanOrEqual(reduced.count, HistoryBuilder.maxPoints + 1)
        XCTAssertEqual(reduced.map(\.1).max(), 97)
    }

    func testValueAtFollowsTheLastPointAndIsUnknownInsideAGap() {
        let range = t0...t0.addingTimeInterval(86_400)
        let series = HistoryBuilder.makeSeries(
            id: "a", title: "A", caption: nil,
            samples: [(t0, 10), (t0.addingTimeInterval(600), 30), (t0.addingTimeInterval(5 * 3600), 5)],
            range: range
        )
        XCTAssertNil(series.value(at: t0.addingTimeInterval(-60)))
        XCTAssertEqual(series.value(at: t0.addingTimeInterval(300)), 10)
        XCTAssertEqual(series.value(at: t0.addingTimeInterval(900)), nil, "between 10 min and 5 h the app was not running")
        XCTAssertEqual(series.value(at: t0.addingTimeInterval(6 * 3600)), 5)
        XCTAssertEqual(series.peak, 30)
        XCTAssertEqual(series.latest, 5)
    }

    func testAccountSeriesAppendsTheNewerCurrentSnapshot() {
        let account = Account(name: "Trabalho", source: .local())
        let history = [snapshot(account.id, 0, session: 10), snapshot(account.id, 30, session: 20)]
        let current = [account.id: snapshot(account.id, 40, session: 25)]
        let series = HistoryBuilder.accountSeries(
            accounts: [account], history: history, current: current, metric: .session,
            range: t0...t0.addingTimeInterval(3600)
        )
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].title, "Trabalho")
        XCTAssertEqual(series[0].points.map(\.value), [10, 20, 25])
        XCTAssertEqual(series[0].latest, 25)
    }

    func testWindowSeriesAreOrderedSessionFirst() {
        let id = UUID()
        let history = [
            UsageSnapshot(accountId: id, fetchedAt: t0, windows: [
                window("7d_fable", .weeklyModel, 40, model: "Fable"),
                window("5h", .session, 12),
            ], extraUsage: nil),
        ]
        let series = HistoryBuilder.windowSeries(history: history, current: nil, range: t0...t0.addingTimeInterval(60))
        XCTAssertEqual(series.map(\.id), ["5h", "7d_fable"])
    }

    // MARK: Demo mode

    @MainActor
    func testDemoModeHasFiveConnectedAccountsAndHistory() {
        let store = AppStore(demo: true)
        store.start()
        XCTAssertEqual(store.accounts.count, 5)
        XCTAssertEqual(store.headerSummary.text, "5 contas · todas conectadas")
        XCTAssertFalse(store.headerSummary.needsAttention)
        XCTAssertGreaterThan(store.history.snapshots.count, 1_000)
        for account in store.accounts {
            XCTAssertNotNil(store.snapshot(for: account)?.session, account.name)
            XCTAssertTrue(account.profile?.email?.hasSuffix("@example.com") == true, account.name)
        }
        store.showExpiredLoginInDemo(accountIndex: 1)
        XCTAssertEqual(store.state(for: store.accounts[1]), .needsReconnect("O token desta conta venceu."))
        XCTAssertEqual(store.headerSummary.text, "5 contas · 1 para reconectar")
        store.stop()
    }

    /// The form in `--demo` points at real places on this Mac (`~/.claude` by default).
    @MainActor
    func testDemoModeNeverReadsARealLogin() async {
        let store = AppStore(demo: true)
        let result = await store.testConnection(Account(name: "Teste", source: .local(configDir: nil)))
        guard case .failure(let error) = result else { return XCTFail("a demonstração leu um login") }
        XCTAssertTrue(error is DemoError)
    }
}
