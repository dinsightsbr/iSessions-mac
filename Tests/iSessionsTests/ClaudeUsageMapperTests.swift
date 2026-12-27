import XCTest
@testable import iSessions

final class ClaudeUsageMapperTests: XCTestCase {
    private func fixture(_ name: String) throws -> [String: Any] {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
            "fixture \(name).json não encontrada"
        )
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testLimitsArrayWithFableWeeklyLimit() throws {
        let snapshot = ClaudeUsageMapper.map(try fixture("usage_limits_fable"), accountId: UUID())

        XCTAssertEqual(snapshot.windows.map(\.id), ["5h", "7d", "7d_fable"])

        XCTAssertEqual(snapshot.session?.utilization, 9)
        XCTAssertEqual(snapshot.session?.kind, .session)
        XCTAssertEqual(snapshot.session?.resetsAt, ISO8601.parse("2026-01-01T05:00:00Z"), "reset da sessão vem da chave flat")

        XCTAssertEqual(snapshot.weekly?.utilization, 68)
        XCTAssertEqual(snapshot.weekly?.resetsAt, ISO8601.parse("2026-01-08T00:00:00Z"))

        let fable = try XCTUnwrap(snapshot.window(id: "7d_fable"))
        XCTAssertEqual(fable.kind, .weeklyModel)
        XCTAssertEqual(fable.label, "Semanal · Fable")
        XCTAssertEqual(fable.modelName, "Fable")
        XCTAssertEqual(fable.utilization, 100)
        XCTAssertEqual(fable.severity, "critical")
        XCTAssertTrue(fable.isActive)
        XCTAssertTrue(fable.isCritical)
        XCTAssertEqual(fable.resetsAt, ISO8601.parse("2026-01-08T00:00:00Z"))

        XCTAssertEqual(snapshot.extraUsage?.isEnabled, false)
        XCTAssertEqual(snapshot.mostUsed?.id, "7d_fable")
    }

    func testLegacyFlatKeysOnly() throws {
        let snapshot = ClaudeUsageMapper.map(try fixture("usage_legacy"), accountId: UUID())

        XCTAssertEqual(snapshot.windows.map(\.id), ["5h", "7d", "7d_sonnet"])
        XCTAssertEqual(snapshot.session?.utilization, 8)
        XCTAssertEqual(snapshot.weekly?.utilization, 77)
        XCTAssertEqual(snapshot.window(id: "7d_sonnet")?.modelName, "Sonnet")
        XCTAssertEqual(snapshot.window(id: "7d_sonnet")?.utilization, 0)

        let extra = try XCTUnwrap(snapshot.extraUsage)
        XCTAssertTrue(extra.isEnabled)
        XCTAssertEqual(extra.used, 5.5)
        XCTAssertEqual(extra.limit, 100)
    }

    func testOrganizationWithoutWeeklyLimit() throws {
        let snapshot = ClaudeUsageMapper.map(try fixture("usage_org_no_weekly"), accountId: UUID())

        XCTAssertEqual(snapshot.windows.map(\.id), ["5h"])
        XCTAssertNil(snapshot.weekly)
        XCTAssertEqual(snapshot.session?.utilization, 1, "utilization já é porcentagem: 1.0 significa 1%, nunca 100%")
        XCTAssertFalse(snapshot.session?.isCritical ?? true)
        let reset = try XCTUnwrap(snapshot.session?.resetsAt)
        XCTAssertEqual(reset, ISO8601.parse("2026-01-01T05:00:00Z"), "04:59:59.9 é o reset das 05:00")
    }

    func testResetTimesAreRoundedToTheMinute() {
        // The same Fable reset, as two consecutive calls can return it (11:00 in São Paulo).
        func fableReset(_ raw: String) -> Date? {
            let object: [String: Any] = [
                "limits": [
                    ["kind": "weekly_scoped", "group": "weekly", "percent": 81, "resets_at": raw,
                     "scope": ["model": ["display_name": "Fable"]]],
                ],
            ]
            return ClaudeUsageMapper.map(object, accountId: UUID()).window(id: "7d_fable")?.resetsAt
        }
        let expected = ISO8601.parse("2026-01-08T14:00:00Z")
        XCTAssertEqual(fableReset("2026-01-08T13:59:59.900000+00:00"), expected)
        XCTAssertEqual(fableReset("2026-01-08T14:00:00.200000+00:00"), expected)
        useTimeZone("America/Sao_Paulo")
        XCTAssertEqual(LocalTime.time(expected!), "11:00")
    }

    func testLimitsArrayWinsOverConflictingFlatKeys() {
        let object: [String: Any] = [
            "five_hour": ["utilization": 50.0, "resets_at": "2026-01-01T05:00:00Z"],
            "limits": [
                ["kind": "session", "group": "session", "percent": 12, "severity": "warning", "is_active": false],
            ],
        ]
        let snapshot = ClaudeUsageMapper.map(object, accountId: UUID())
        XCTAssertEqual(snapshot.windows.count, 1)
        XCTAssertEqual(snapshot.session?.utilization, 12)
        XCTAssertEqual(snapshot.session?.severity, "warning")
        XCTAssertTrue(snapshot.session?.isWarning ?? false)
    }

    func testUnknownLimitKindsAreKeptAsOther() {
        let object: [String: Any] = [
            "limits": [
                ["kind": "monthly_scoped", "group": "monthly", "percent": 3],
                ["kind": "weekly_scoped", "group": "weekly", "percent": "oops"],
                ["kind": "weekly_scoped", "group": "weekly", "percent": true],
            ],
        ]
        let snapshot = ClaudeUsageMapper.map(object, accountId: UUID())
        XCTAssertEqual(snapshot.windows.map(\.id), ["limit_monthly_scoped"])
        XCTAssertEqual(snapshot.windows.first?.kind, .other)
        XCTAssertEqual(snapshot.windows.first?.label, "Monthly scoped")
        XCTAssertTrue(snapshot.primaryWindows.isEmpty)
    }

    func testEmptyPayloadYieldsNoWindows() {
        let snapshot = ClaudeUsageMapper.map([:], accountId: UUID())
        XCTAssertTrue(snapshot.windows.isEmpty)
        XCTAssertNil(snapshot.extraUsage)
    }
}
