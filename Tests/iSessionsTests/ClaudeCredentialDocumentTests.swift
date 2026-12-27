import XCTest
@testable import iSessions

final class ClaudeCredentialDocumentTests: XCTestCase {
    private func fixtureData() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "credentials", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testParsesClaudeCodeCredentials() throws {
        let document = try ClaudeCredentialDocument(data: try fixtureData())
        let credentials = try XCTUnwrap(document.credentials)

        XCTAssertEqual(credentials.accessToken, "sk-ant-oat01-test-access")
        XCTAssertEqual(credentials.subscriptionType, "max")
        XCTAssertEqual(credentials.rateLimitTier, "default_claude_max_5x")
        let expiresAt = try XCTUnwrap(credentials.expiresAt)
        XCTAssertEqual(expiresAt.timeIntervalSince1970, 1_800_000_000, accuracy: 0.001)
    }

    /// The fixture has a token that renews the login, as every real file does. Nothing keeps it.
    func testTheTokenThatRenewsTheLoginIsNotRead() throws {
        let data = try fixtureData()
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("sk-ant-ort01-test-refresh"))
        var dumped = ""
        dump(try ClaudeCredentialDocument(data: data), to: &dumped)
        XCTAssertTrue(dumped.contains("sk-ant-oat01-test-access"))
        XCTAssertFalse(dumped.contains("sk-ant-ort01"))
    }

    func testExpiryCheck() throws {
        let document = try ClaudeCredentialDocument(data: try fixtureData())
        let credentials = try XCTUnwrap(document.credentials)
        let expiresAt = try XCTUnwrap(credentials.expiresAt)

        XCTAssertFalse(credentials.isExpired(now: expiresAt.addingTimeInterval(-1)))
        XCTAssertTrue(credentials.isExpired(now: expiresAt.addingTimeInterval(1)))
        XCTAssertFalse(ClaudeCredentials(accessToken: "a").isExpired())
    }

    func testRejectsNonObjectJSON() {
        XCTAssertThrowsError(try ClaudeCredentialDocument(data: Data("[1,2,3]".utf8)))
        XCTAssertThrowsError(try ClaudeCredentialDocument(data: Data("not json".utf8)))
    }

    func testMissingTokenYieldsNilCredentials() throws {
        let document = try ClaudeCredentialDocument(data: Data("{\"claudeAiOauth\":{\"subscriptionType\":\"max\"}}".utf8))
        XCTAssertNil(document.credentials)
    }
}
