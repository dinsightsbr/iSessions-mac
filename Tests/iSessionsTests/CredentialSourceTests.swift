import XCTest
@testable import iSessions

final class CredentialSourceTests: XCTestCase {
    func testDefaultConfigDirUsesPlainKeychainService() {
        XCTAssertEqual(KeychainCredentialReader.service(forConfigDir: nil), "Claude Code-credentials")
        XCTAssertEqual(KeychainCredentialReader.service(forConfigDir: "~/.claude"), "Claude Code-credentials")
    }

    /// Claude Code suffixes the Keychain service with the first 8 hex chars of SHA-256(config dir).
    /// Expected value: `printf %s /Users/exemplo/.claude-trabalho | shasum -a 256`.
    func testCustomConfigDirUsesHashedKeychainService() {
        XCTAssertEqual(
            KeychainCredentialReader.service(forConfigDir: "/Users/exemplo/.claude-trabalho"),
            "Claude Code-credentials-1c369ada"
        )
        XCTAssertEqual(
            KeychainCredentialReader.service(forConfigDir: "/Users/exemplo/.claude-trabalho/"),
            "Claude Code-credentials-1c369ada"
        )
    }

    func testNormalizedConfigDir() {
        XCTAssertNil(CredentialSource.normalizedConfigDir(nil))
        XCTAssertNil(CredentialSource.normalizedConfigDir("  "))
        XCTAssertNil(CredentialSource.normalizedConfigDir("~/.claude"))
        XCTAssertNil(CredentialSource.normalizedConfigDir(NSHomeDirectory() + "/.claude/"))
        XCTAssertEqual(CredentialSource.normalizedConfigDir("~/.claude-acme/"), "~/.claude-acme")
    }

    func testDecodesALocalSourceWithoutAFolder() throws {
        let json = Data(#"{"local":{}}"#.utf8)
        let source = try JSONDecoder().decode(CredentialSource.self, from: json)
        XCTAssertEqual(source, .local())
    }

    func testRoundTripsConfigDir() throws {
        let source = CredentialSource.local(configDir: "~/.claude-acme")
        let data = try JSONEncoder().encode(source)
        XCTAssertEqual(try JSONDecoder().decode(CredentialSource.self, from: data), source)
    }

    func testLocalReadersFollowConfigDir() {
        let readers = CredentialLoader.readers(for: .local(configDir: "~/.claude-acme"))
        XCTAssertEqual(readers.map(\.locationDescription), [
            "Keychain \"\(KeychainCredentialReader.service(forConfigDir: "~/.claude-acme"))\"",
            NSHomeDirectory() + "/.claude-acme/.credentials.json",
        ])
    }
}
