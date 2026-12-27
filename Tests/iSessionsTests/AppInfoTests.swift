import XCTest
@testable import iSessions

final class AppInfoTests: XCTestCase {
    private func infoPlist() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    func testTheVersionComesFromTheInfoPlist() throws {
        let info = try infoPlist()
        XCTAssertEqual(AppInfo.version(in: info), info["CFBundleShortVersionString"] as? String)
        XCTAssertEqual(AppInfo.version(in: nil), "dev")
        XCTAssertEqual(AppInfo.version(in: [:]), "dev")
    }

    func testTheIdentifierIsTheOneOfTheBundle() throws {
        XCTAssertEqual(try infoPlist()["CFBundleIdentifier"] as? String, AppInfo.identifier)
    }

    func testTheUserAgentSaysWhereTheAppComesFrom() {
        XCTAssertEqual(AppInfo.userAgent, "iSessions/\(AppInfo.version) (+https://github.com/dinsightsbr/iSessions-mac)")
    }

    func testTheAppAsksForNoPermission() throws {
        let keys = try infoPlist().keys
        XCTAssertEqual(keys.filter { $0.hasSuffix("UsageDescription") || $0 == "NSAppTransportSecurity" }, [])
    }
}
