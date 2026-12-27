import XCTest
@testable import iSessions

final class SessionStatusTextTests: XCTestCase {
    // 2026-10-14 13:00:00 UTC
    private let now = Date(timeIntervalSince1970: 1_791_982_800)

    private func session(_ utilization: Double, resetsAt: Date?) -> UsageWindow {
        UsageWindow(id: "5h", label: "Sessão (5h)", kind: .session, utilization: utilization,
                    resetsAt: resetsAt, severity: nil, isActive: false, modelName: nil)
    }

    func testRunningSessionShowsTimeLeft() {
        let running = session(4, resetsAt: now.addingTimeInterval(2 * 3600 + 13 * 60))
        XCTAssertEqual(running.sessionStatusText(now: now), "2h13 4%")
    }

    func testSessionNotStartedShowsFiveHours() {
        XCTAssertEqual(session(0, resetsAt: nil).sessionStatusText(now: now), "5h 0%")
    }

    func testSessionPastItsResetIsNotStartedAnymore() {
        // The snapshot is from before the reset: its percentage belonged to the session that ended.
        let ended = session(87, resetsAt: now.addingTimeInterval(-60))
        XCTAssertEqual(ended.sessionStatusText(now: now), "5h 0%")
    }
}
