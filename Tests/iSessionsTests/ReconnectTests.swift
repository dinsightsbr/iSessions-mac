import XCTest
@testable import iSessions

/// Answers every request of a URLSession built with `StubURLProtocol.session()` and records them.
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var respond: (URLRequest) -> (Int, Data) = { _ in (500, Data()) }
    nonisolated(unsafe) static var requests: [URLRequest] = []
    /// Every request to another host is answered with a redirect to this address.
    nonisolated(unsafe) static var redirect: URL?

    static func reset(respond: @escaping (URLRequest) -> (Int, Data) = { _ in (500, Data()) }) {
        requests = []
        redirect = nil
        self.respond = respond
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        if let target = Self.redirect, target.host != request.url?.host {
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString]
            )!
            var next = request
            next.url = target
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            // Only heard when the redirect was refused: the redirect is then the whole answer.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let (status, body) = Self.respond(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class ReconnectTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        StubURLProtocol.reset()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("isessions-reconnect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func account(_ credentials: Data) throws -> Account {
        let file = folder.appendingPathComponent("credentials.json")
        try credentials.write(to: file)
        return Account(name: "Trabalho", source: .file(path: file.path))
    }

    /// A login whose access token expires `offset` seconds from now, with everything a renewal
    /// would need.
    private func login(expiresIn offset: TimeInterval) -> Data {
        let expiresAt = Int64((Date().timeIntervalSince1970 + offset) * 1000)
        return Data(#"{"claudeAiOauth":{"accessToken":"access","refreshToken":"renewal","expiresAt":\#(expiresAt)}}"#.utf8)
    }

    private func state(fetching account: Account) async -> ConnectionState? {
        let fetcher = AccountFetcher(provider: ClaudeProvider(session: StubURLProtocol.session()))
        do {
            _ = try await fetcher.fetch(account: account, wantProfile: true)
            return .connected
        } catch {
            return (error as? FetchError)?.connectionState
        }
    }

    // MARK: Read only

    func testAReadOnlyAsksForTheUsageAndTheProfile() async throws {
        StubURLProtocol.respond = { _ in (200, Data("{}".utf8)) }
        let account = try account(login(expiresIn: 3600))
        let before = try Data(contentsOf: folder.appendingPathComponent("credentials.json"))
        let state = await state(fetching: account)
        XCTAssertEqual(state, .connected)
        XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.path }, ["/api/oauth/usage", "/api/oauth/profile"])
        for request in StubURLProtocol.requests {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer access")
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), AppInfo.userAgent)
        }
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("credentials.json")), before)
    }

    func testAnExpiredTokenIsReportedAndNeverRenewed() async throws {
        let state = await state(fetching: try account(login(expiresIn: -3600)))
        XCTAssertEqual(state, .needsReconnect("O token desta conta venceu."))
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testARejectedTokenIsReportedAndNeverRenewed() async throws {
        StubURLProtocol.respond = { _ in (401, Data()) }
        let state = await state(fetching: try account(login(expiresIn: 3600)))
        XCTAssertEqual(state, .needsReconnect("Token rejeitado pela Anthropic (401)."))
        XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.path }, ["/api/oauth/usage"])
    }

    /// Following it would hand the token to whatever address the answer names.
    func testARedirectIsRefused() async throws {
        StubURLProtocol.reset(respond: { _ in (200, Data("{}".utf8)) })
        StubURLProtocol.redirect = URL(string: "https://other.example.com/usage")
        let state = await state(fetching: try account(login(expiresIn: 3600)))
        XCTAssertEqual(state, .error("Resposta inesperada (HTTP 302). (sem corpo)"))
        XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.host }, ["api.anthropic.com"])
    }

    func testOnlyClaudeCodeFixesAnExpiredLogin() {
        XCTAssertTrue(ConnectionState.needsReconnect("x").needsLogin)
        XCTAssertFalse(ConnectionState.needsReconnect("x").loginEnded)
        XCTAssertTrue(ConnectionState.needsReconnect("x", loginEnded: true).loginEnded)
        XCTAssertFalse(ConnectionState.error("x").needsLogin)
        XCTAssertFalse(ConnectionState.connected.needsLogin)
        XCTAssertFalse(ConnectionState.rateLimited(until: Date()).needsLogin)
    }

    // MARK: Login ended by Claude Code

    /// What Claude Code leaves when it ends a login: the item stays, the tokens are blanked and
    /// `loginEnded` says why ("time_limit" once the login reached its maximum age).
    private func signedOutData(loginEnded: String?) -> Data {
        let reason = loginEnded.map { #","loginEnded":"\#($0)""# } ?? ""
        return Data(#"{"claudeAiOauth":{"accessToken":"","refreshToken":"","expiresAt":0,"subscriptionType":"team"\#(reason)}}"#.utf8)
    }

    func testSignedOutDocumentSaysWhyTheLoginEnded() throws {
        XCTAssertEqual(try ClaudeCredentialDocument(data: signedOutData(loginEnded: "time_limit")).signedOutReason, "time_limit")
        XCTAssertEqual(try ClaudeCredentialDocument(data: signedOutData(loginEnded: nil)).signedOutReason, "")
        let signedIn = Data(#"{"claudeAiOauth":{"accessToken":"a","loginEnded":"time_limit"}}"#.utf8)
        XCTAssertNil(try ClaudeCredentialDocument(data: signedIn).signedOutReason)
        XCTAssertNil(try ClaudeCredentialDocument(data: Data(#"{"mcpOAuth":{}}"#.utf8)).signedOutReason)
    }

    /// Running Claude Code does not renew this one: only a new login fixes it.
    func testLoginEndedByClaudeCodeAsksForANewLogin() async throws {
        let state = await state(fetching: try account(signedOutData(loginEnded: "time_limit")))
        XCTAssertEqual(state, .needsReconnect(
            "O login venceu: o Claude Code encerrou o login desta conta quando o prazo dele acabou.", loginEnded: true
        ))
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testSignedOutSentenceForOtherReasons() {
        XCTAssertEqual(
            CredentialError.signedOut(reason: "revoked").localizedDescription,
            "O Claude Code encerrou o login desta conta (revoked)."
        )
        XCTAssertEqual(
            CredentialError.signedOut(reason: "").localizedDescription,
            "Não há login ativo: o Claude Code saiu desta conta."
        )
    }

    // MARK: Which failure is told

    private func failure(of readers: [any CredentialReader], claudeFolder: String? = nil) async -> String? {
        do {
            _ = try await CredentialLoader.load(from: readers, summary: "Este Mac", claudeFolder: claudeFolder)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var missing: FileCredentialReader {
        FileCredentialReader(path: folder.appendingPathComponent("nao-existe.json").path)
    }

    /// The Keychain item is read first and says the login ended; the `.credentials.json` fallback
    /// that does not exist must not replace that with "Credenciais não encontradas".
    func testMissingFallbackDoesNotHideWhyTheFirstReaderFailed() async {
        let readers: [any CredentialReader] = [StubCredentialReader(data: signedOutData(loginEnded: "time_limit")), missing]
        let message = await failure(of: readers, claudeFolder: folder.path)
        XCTAssertEqual(message, "O login venceu: o Claude Code encerrou o login desta conta quando o prazo dele acabou.")
    }

    func testValidFallbackStillWinsOverASignedOutFirstReader() async throws {
        let valid = Data(#"{"claudeAiOauth":{"accessToken":"fresh"}}"#.utf8)
        let credentials = try await CredentialLoader.load(
            from: [StubCredentialReader(data: signedOutData(loginEnded: "time_limit")), StubCredentialReader(data: valid)],
            summary: "Este Mac"
        )
        XCTAssertEqual(credentials.accessToken, "fresh")
    }

    /// Claude Code used with an API key: its item may hold other things (MCP logins), or not exist
    /// at all while its folder does.
    func testWithoutASubscriptionLoginTheMessageTalksAboutTheAPIKey() async {
        let explanation = "O iSessions só mostra limites de assinatura (Pro, Max, Team), não de chave de API."
        let otherContent = StubCredentialReader(data: Data(#"{"mcpOAuth":{}}"#.utf8))
        let withItem = await failure(of: [otherContent, missing])
        XCTAssertEqual(withItem, "Sem login de assinatura em stub. " + explanation)

        let withFolder = await failure(of: [missing], claudeFolder: folder.path)
        XCTAssertEqual(withFolder, "Sem login de assinatura em \(folder.path). " + explanation)

        let withNothing = await failure(of: [missing], claudeFolder: folder.path + "/nao-existe")
        XCTAssertEqual(withNothing, "Credenciais não encontradas em \(missing.path)")
    }
}

private struct StubCredentialReader: CredentialReader {
    let data: Data
    var locationDescription: String { "stub" }
    func read() async throws -> Data { data }
}
