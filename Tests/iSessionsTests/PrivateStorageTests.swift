import XCTest
@testable import iSessions

/// accounts.json and history.jsonl are for the user's eyes only, and nothing of the OAuth requests
/// stays on disk.
final class PrivateStorageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("isessions-storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func makeOpen(_ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    }

    private func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func snapshot(_ account: UUID, daysAgo: Double = 0) -> UsageSnapshot {
        UsageSnapshot(accountId: account, fetchedAt: Date().addingTimeInterval(-daysAgo * 86_400), windows: [])
    }

    // MARK: accounts.json

    func testAccountsFileIsPrivateFromTheStart() throws {
        let url = folder.appendingPathComponent("accounts.json")
        let account = Account(name: "VPS", source: .ssh(host: "vps", user: "root", port: nil, path: "~/x"))
        AccountStore.save([account], to: url)
        XCTAssertEqual(try mode(url), 0o600)
        XCTAssertEqual(AccountStore.load(from: url).accounts.map(\.id), [account.id])
        XCTAssertEqual(try names(), ["accounts.json"])
    }

    func testAnOpenAccountsFileIsClosedByTheNextSave() throws {
        let url = folder.appendingPathComponent("accounts.json")
        try Data("[]".utf8).write(to: url)
        try makeOpen(url)
        AccountStore.save([Account(name: "A", source: .local())], to: url)
        XCTAssertEqual(try mode(url), 0o600)
        XCTAssertEqual(AccountStore.load(from: url).accounts.map(\.name), ["A"])
        XCTAssertEqual(try names(), ["accounts.json"])
    }

    /// Atomic: a save that cannot finish leaves the file as it was, and nothing next to it.
    func testAFailedWriteKeepsTheOldFile() throws {
        let url = folder.appendingPathComponent("accounts.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent("dentro"))
        XCTAssertThrowsError(try PrivateFile.replace(url, with: Data("novo".utf8)))
        XCTAssertEqual(try names(), ["accounts.json"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathComponent("dentro").path))
    }

    func testALinkedFileStaysALink() throws {
        let real = folder.appendingPathComponent("real.json")
        let link = folder.appendingPathComponent("accounts.json")
        try Data("[]".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        AccountStore.save([Account(name: "A", source: .local())], to: link)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), real.path)
        XCTAssertEqual(AccountStore.load(from: real).accounts.map(\.name), ["A"])
        XCTAssertEqual(try mode(real), 0o600)
    }

    private static func entry(_ name: String, provider: String = "claude", extra: String = "") -> String {
        """
        {
          "createdAt" : "2026-01-01T12:00:00Z",
          "id" : "\(UUID().uuidString)",
          "isEnabled" : true,\(extra)
          "name" : "\(name)",
          "provider" : "\(provider)",
          "source" : { "local" : { "configDir" : "~/.claude-trabalho" } }
        }
        """
    }

    func testUnknownKeysAreIgnored() throws {
        let url = folder.appendingPathComponent("accounts.json")
        try Data("[\(Self.entry("Trabalho", extra: #" "favoriteColor" : "blue","#))]".utf8).write(to: url)

        let contents = AccountStore.load(from: url)
        XCTAssertTrue(contents.isComplete)
        XCTAssertEqual(contents.accounts.map(\.name), ["Trabalho"])
        XCTAssertEqual(contents.accounts.first?.source, .local(configDir: "~/.claude-trabalho"))

        AccountStore.save(contents.accounts, to: url)
        XCTAssertEqual(AccountStore.load(from: url).accounts, contents.accounts)
        XCTAssertEqual(try names(), ["accounts.json"], "nada ilegível, nenhuma cópia")
    }

    func testAnUnreadableAccountDoesNotTakeTheOthersWithIt() throws {
        let url = folder.appendingPathComponent("accounts.json")
        let original = Data("[\(Self.entry("Pessoal")), \(Self.entry("Outra", provider: "novo")), 7, \(Self.entry("Trabalho"))]".utf8)
        try original.write(to: url)
        try makeOpen(url)

        let contents = AccountStore.load(from: url)
        XCTAssertEqual(contents.accounts.map(\.name), ["Pessoal", "Trabalho"])
        XCTAssertFalse(contents.isComplete)
        XCTAssertEqual(try names(), ["accounts.json"], "ler não grava nada")

        // The copy is of the file as it was, and the saves that follow leave it alone.
        AccountStore.save(contents.accounts, to: url)
        AccountStore.save([], to: url)
        let copy = folder.appendingPathComponent("accounts.json.invalid")
        XCTAssertEqual(try names(), ["accounts.json", "accounts.json.invalid"])
        XCTAssertEqual(try Data(contentsOf: copy), original)
        XCTAssertEqual(try mode(copy), 0o600)
        XCTAssertTrue(AccountStore.load(from: url).isComplete)
    }

    func testAFileThatIsNotAListOfAccountsIsCopiedToo() throws {
        let url = folder.appendingPathComponent("accounts.json")
        let original = Data("[ {".utf8)
        try original.write(to: url)
        XCTAssertFalse(AccountStore.load(from: url).isComplete)
        AccountStore.save([Account(name: "A", source: .local())], to: url)
        XCTAssertEqual(try? Data(contentsOf: folder.appendingPathComponent("accounts.json.invalid")), original)
        XCTAssertEqual(AccountStore.load(from: url).accounts.map(\.name), ["A"])
    }

    /// Without the copy, saving would lose for good what could not be read.
    func testNothingIsSavedWhenTheCopyFails() throws {
        let url = folder.appendingPathComponent("accounts.json")
        let original = Data("[ {".utf8)
        try original.write(to: url)
        let blocked = folder.appendingPathComponent("accounts.json.invalid/dentro")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        AccountStore.save([Account(name: "A", source: .local())], to: url)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testNoFileYetIsNotADamagedFile() {
        XCTAssertTrue(AccountStore.load(from: folder.appendingPathComponent("accounts.json")).isComplete)
    }

    func testTheDataFolderIsNamedAfterTheBundleIdentifier() {
        XCTAssertEqual(AppPaths.supportDirectory(in: folder).lastPathComponent, "br.dinsights.isessions")
    }

    // MARK: history.jsonl

    @MainActor
    func testHistoryIsPrivateAndKeepsAppending() throws {
        let url = folder.appendingPathComponent("history.jsonl")
        let store = HistoryStore(url: url)
        store.append(snapshot(UUID()))
        XCTAssertEqual(try mode(url), 0o600)

        try makeOpen(url)
        let first = try Data(contentsOf: url)
        store.append(snapshot(UUID()))
        XCTAssertEqual(try mode(url), 0o600)
        let both = try Data(contentsOf: url)
        XCTAssertEqual(both.prefix(first.count), first)
        XCTAssertEqual(both.split(separator: UInt8(ascii: "\n")).count, 2)
    }

    @MainActor
    func testAPrunedHistoryIsPrivateToo() throws {
        let url = folder.appendingPathComponent("history.jsonl")
        let store = HistoryStore(url: url)
        store.append(snapshot(UUID(), daysAgo: 40))
        store.append(snapshot(UUID()))
        try makeOpen(url)
        let again = HistoryStore(url: url)
        again.load()
        XCTAssertEqual(again.snapshots.count, 1)
        XCTAssertEqual(try mode(url), 0o600)
        XCTAssertEqual(try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).count, 1)
    }

    @MainActor
    func testTheHistoryIsPrunedOnceADayWhileTheAppRuns() throws {
        let url = folder.appendingPathComponent("history.jsonl")
        let store = HistoryStore(url: url)
        let old = snapshot(UUID(), daysAgo: 29.5)
        store.append(old)
        func lines() throws -> Int { try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).count }

        store.append(snapshot(UUID()), now: Date().addingTimeInterval(0.9 * 86_400))
        XCTAssertEqual(try lines(), 2, "ainda não passou um dia")
        store.append(snapshot(UUID()), now: Date().addingTimeInterval(1.1 * 86_400))
        XCTAssertFalse(store.snapshots.contains { $0.accountId == old.accountId })
        XCTAssertEqual(try lines(), 2)
        XCTAssertEqual(try mode(url), 0o600)
    }

    // MARK: The system's HTTP cache

    func testTheOAuthRequestsHaveNoCacheAndNoCookies() {
        let configuration = ClaudeProvider().session.configuration
        XCTAssertNil(configuration.urlCache)
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertNil(configuration.urlCredentialStorage)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertFalse(ClaudeProvider().session === URLSession.shared)
    }
}
