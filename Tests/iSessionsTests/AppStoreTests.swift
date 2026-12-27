import XCTest
@testable import iSessions

/// Preferences that never reach the disk.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

/// The store over a stubbed network and a temporary folder.
@MainActor
final class AppStoreTests: XCTestCase {
    private var folder: URL!
    private var stores: [AppStore] = []

    override func setUp() async throws {
        StubURLProtocol.reset()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("isessions-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        stores.forEach { $0.stop() }
        stores = []
        try FileManager.default.removeItem(at: folder)
    }

    private var accountsFile: URL { folder.appendingPathComponent("accounts.json") }
    private var historyFile: URL { folder.appendingPathComponent("history.jsonl") }

    private func startStore() -> AppStore {
        let fetcher = AccountFetcher(provider: ClaudeProvider(session: StubURLProtocol.session()))
        let store = AppStore(fetcher: fetcher, dataFolder: folder, defaults: MemoryDefaults())
        stores.append(store)
        store.start()
        return store
    }

    /// The source of a login whose access token is `token`.
    private func source(_ token: String) throws -> CredentialSource {
        let file = folder.appendingPathComponent("login-\(token).json")
        try Data(#"{"claudeAiOauth":{"accessToken":"\#(token)","subscriptionType":"max","rateLimitTier":"default_claude_max_5x"}}"#.utf8)
            .write(to: file)
        return .file(path: file.path)
    }

    /// Each token is one person: "ana" uses `usage["ana"]` percent and is ana@example.com.
    nonisolated private static func answer(_ usage: [String: Int], profileStatus: Int = 200) -> (URLRequest) -> (Int, Data) {
        { request in
            let token = String((request.value(forHTTPHeaderField: "Authorization") ?? "").dropFirst("Bearer ".count))
            if request.url == ClaudeProvider.usageURL {
                return (200, Data(#"{"five_hour":{"utilization":\#(usage[token] ?? 0)}}"#.utf8))
            }
            return (profileStatus, Data(#"{"account":{"email":"\#(token)@example.com","display_name":"Nome Inventado"},"organization":{"name":"Acme"}}"#.utf8))
        }
    }

    private func wait(_ what: String, line: UInt = #line, until condition: () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), what, line: line)
    }

    /// A store with one account, already read once.
    private func connectedStore(_ token: String) async throws -> (AppStore, Account) {
        let account = Account(name: "Trabalho", source: try source(token))
        AccountStore.save([account], to: accountsFile)
        let store = startStore()
        await wait("primeira leitura") { store.state(for: account) == .connected && !store.isRefreshing }
        return (store, account)
    }

    // MARK: Profile

    func testAFailedProfileKeepsTheSavedOneAndIsAskedAgain() async throws {
        StubURLProtocol.respond = Self.answer(["ana": 10])
        let (store, account) = try await connectedStore("ana")
        XCTAssertEqual(store.accounts[0].profile?.email, "ana@example.com")

        StubURLProtocol.respond = Self.answer(["ana": 20], profileStatus: 500)
        await store.refresh(accountId: account.id, force: true)
        XCTAssertEqual(store.snapshot(for: account)?.session?.utilization, 20)
        XCTAssertEqual(store.accounts[0].identityLine, "ana@example.com · Acme")
        XCTAssertEqual(store.accounts[0].profile?.planLabel, "Max 5x")
        XCTAssertEqual(AccountStore.load(from: accountsFile).accounts.first?.identityLine, "ana@example.com · Acme")

        StubURLProtocol.reset(respond: Self.answer(["ana": 30]))
        await store.refresh(accountId: account.id)
        XCTAssertEqual(StubURLProtocol.requests.map(\.url), [ClaudeProvider.usageURL, ClaudeProvider.profileURL])
        await store.refresh(accountId: account.id)
        XCTAssertEqual(StubURLProtocol.requests.count, 3, "o perfil já veio: só o uso é pedido de novo")
    }

    /// Without a saved profile, the login itself still says the plan.
    func testAFailedFirstProfileStillShowsThePlan() async throws {
        StubURLProtocol.respond = Self.answer(["ana": 10], profileStatus: 500)
        let (store, _) = try await connectedStore("ana")
        XCTAssertNil(store.accounts[0].profile?.email)
        XCTAssertEqual(store.accounts[0].profile?.planLabel, "Max 5x")
    }

    func testTheNameOfThePersonIsNotSaved() async throws {
        StubURLProtocol.respond = Self.answer(["ana": 10])
        _ = try await connectedStore("ana")
        let saved = try String(contentsOf: accountsFile, encoding: .utf8)
        XCTAssertTrue(saved.contains("ana@example.com"))
        XCTAssertFalse(saved.contains("Nome Inventado"))
    }

    // MARK: Another login in the same account

    func testChangingTheSourceDropsWhatBelongedToTheOldLogin() async throws {
        StubURLProtocol.respond = Self.answer(["ana": 10])
        let (store, account) = try await connectedStore("ana")
        StubURLProtocol.respond = { _ in (500, Data()) }
        // As the form does it: the draft still carries the old profile.
        var edited = store.accounts[0]
        edited.source = try source("bia")
        store.updateAccount(edited)
        XCTAssertNil(store.snapshot(for: account))
        XCTAssertNil(store.accounts[0].profile)
        XCTAssertNil(AccountStore.load(from: accountsFile).accounts.first?.profile)
        await wait("fim da leitura") { store.state(for: account).needsAttention && !store.isRefreshing }
    }

    /// Holds the usage of "ana" until the semaphore is signalled.
    private func holdAna() -> DispatchSemaphore {
        let release = DispatchSemaphore(value: 0)
        let answer = Self.answer(["ana": 10, "bia": 20])
        StubURLProtocol.respond = { request in
            if request.url == ClaudeProvider.usageURL, request.value(forHTTPHeaderField: "Authorization") == "Bearer ana" {
                _ = release.wait(timeout: .now() + 5)
            }
            return answer(request)
        }
        return release
    }

    func testASourceChangedDuringAReadIsReadNext() async throws {
        let release = holdAna()
        let account = Account(name: "Trabalho", source: try source("ana"))
        AccountStore.save([account], to: accountsFile)
        let store = startStore()
        await wait("leitura em curso") { !StubURLProtocol.requests.isEmpty }

        var edited = account
        edited.source = try source("bia")
        store.updateAccount(edited)
        release.signal()
        await wait("leitura do login novo") { store.snapshot(for: account)?.session?.utilization == 20 && !store.isRefreshing }
        XCTAssertEqual(store.accounts[0].profile?.email, "bia@example.com")
        XCTAssertEqual(store.history.snapshots.compactMap(\.session?.utilization), [20], "a leitura do login antigo não conta")
    }

    func testAnAccountRemovedDuringAReadLeavesNothingBehind() async throws {
        let release = holdAna()
        let account = Account(name: "Trabalho", source: try source("ana"))
        AccountStore.save([account], to: accountsFile)
        let store = startStore()
        await wait("leitura em curso") { !StubURLProtocol.requests.isEmpty }
        store.removeAccount(id: account.id)
        release.signal()
        await wait("fim da leitura") { !store.isRefreshing }
        XCTAssertNil(store.snapshot(for: account))
        XCTAssertEqual(store.history.snapshots, [])
        XCTAssertEqual(try Data(contentsOf: historyFile), Data())
    }

    // MARK: accounts.json with something unreadable

    func testAddingAnAccountKeepsTheOnesThatCouldBeRead() async throws {
        StubURLProtocol.respond = Self.answer([:])
        AccountStore.save([Account(name: "Pessoal", source: try source("ana"))], to: accountsFile)
        let readable = try String(contentsOf: accountsFile, encoding: .utf8)
        let original = readable.replacingOccurrences(of: "[\n", with: "[\n{ \"provider\" : \"novo\" },\n")
        XCTAssertNotEqual(original, readable)
        try Data(original.utf8).write(to: accountsFile)

        let store = startStore()
        XCTAssertTrue(store.someAccountsUnreadable)
        XCTAssertEqual(store.accounts.map(\.name), ["Pessoal"])
        store.addAccount(Account(name: "Trabalho", source: try source("bia")))
        XCTAssertEqual(AccountStore.load(from: accountsFile).accounts.map(\.name), ["Pessoal", "Trabalho"])
        XCTAssertEqual(try? String(contentsOf: accountsFile.appendingPathExtension("invalid"), encoding: .utf8), original)
        await wait("fim das leituras") { !store.isRefreshing && store.accounts.allSatisfy { store.state(for: $0) == .connected } }
    }

    func testAGoodFileShowsNoWarning() async throws {
        StubURLProtocol.respond = Self.answer([:])
        let (store, _) = try await connectedStore("ana")
        XCTAssertFalse(store.someAccountsUnreadable)
    }

    // MARK: What the form refuses

    func testAnAccountWithARefusedSourceIsNotSaved() throws {
        let store = AppStore(demo: true, defaults: MemoryDefaults())
        store.start()
        defer { store.stop() }
        let before = store.accounts
        XCTAssertThrowsError(try store.save(Account(name: "Nova", source: .local(configDir: "~/x\u{15}y"))))
        var edited = before[0]
        edited.source = .ssh(host: "vps", user: nil, port: 0, path: "~/x")
        XCTAssertThrowsError(try store.save(edited))
        XCTAssertEqual(store.accounts, before)

        edited.source = .ssh(host: "vps", user: nil, port: 22, path: "~/x")
        XCTAssertNoThrow(try store.save(edited))
        XCTAssertNoThrow(try store.save(Account(name: "Nova", source: .local(configDir: "~/x y"))))
        XCTAssertEqual(store.accounts.map(\.name), before.map(\.name) + ["Nova"])
        XCTAssertEqual(store.accounts[0].source, edited.source)
    }

    // MARK: Demo and menu bar

    func testRemovingADemoAccountWritesNothing() throws {
        let temporary = FileManager.default.temporaryDirectory
        func files() throws -> [URL: Date?] {
            let found = try FileManager.default
                .contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.contains("isessions-demo") }
            return try Dictionary(uniqueKeysWithValues: found.map {
                ($0, try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date)
            })
        }
        let before = try files()
        let store = AppStore(demo: true, defaults: MemoryDefaults())
        store.start()
        defer { store.stop() }
        store.removeAccount(id: store.accounts[0].id)
        XCTAssertEqual(store.accounts.count, 4)
        XCTAssertFalse(store.history.snapshots.isEmpty)
        XCTAssertEqual(try files(), before)
    }

    func testIconOnlyShowsNoText() {
        let store = AppStore(demo: true, defaults: MemoryDefaults())
        store.start()
        defer { store.stop() }
        XCTAssertFalse(store.statusItemTitle.isEmpty)
        store.statusStyle = .iconOnly
        store.showAccountNameInStatus = true
        XCTAssertEqual(store.statusItemTitle, "")
        store.showExpiredLoginInDemo(accountIndex: 1)
        XCTAssertTrue(store.selectedState.needsLogin)
        XCTAssertEqual(store.statusItemTitle, "")
    }
}
