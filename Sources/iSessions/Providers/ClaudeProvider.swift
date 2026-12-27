import Foundation

enum ClaudeAPIError: LocalizedError {
    case unauthorized
    case forbidden(String)
    case rateLimited(retryAfter: TimeInterval?)
    case server(Int)
    case unexpected(Int, String)
    case network(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Token rejeitado pela Anthropic (401)."
        case .forbidden(let detail): return "Acesso negado (403). \(detail)"
        case .rateLimited(let retryAfter):
            if let retryAfter { return "A API pediu para aguardar \(Int(retryAfter)) s (429)." }
            return "A API pediu para aguardar (429)."
        case .server(let code): return "Erro no servidor da Anthropic (HTTP \(code))."
        case .unexpected(let code, let body): return "Resposta inesperada (HTTP \(code)). \(body)"
        case .network(let detail): return "Sem conexão: \(detail)"
        case .decoding(let detail): return "Não consegui interpretar a resposta: \(detail)"
        }
    }
}

/// Keeps the token at the address it was meant for: a redirect is not followed, and its 3xx becomes
/// the answer.
private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Talks to the (undocumented) OAuth endpoints Claude Code itself uses.
/// Only read-only calls (usage, profile), never model inference.
struct ClaudeProvider {
    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let profileURL = URL(string: "https://api.anthropic.com/api/oauth/profile")!
    static let betaHeader = "oauth-2025-04-20"

    /// Not `.shared`: the system's cache writes requests and answers, `Authorization` included, to
    /// `~/Library/Caches/<bundle>/Cache.db`. This one keeps nothing on disk.
    private static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    var session: URLSession = Self.privateSession

    // MARK: Usage

    func fetchUsageRaw(token: String) async throws -> [String: Any] {
        try await getJSON(Self.usageURL, token: token)
    }

    // MARK: Profile

    func fetchProfile(token: String) async throws -> AccountProfile {
        let object = try await getJSON(Self.profileURL, token: token)
        let account = object["account"] as? [String: Any] ?? [:]
        let organization = object["organization"] as? [String: Any] ?? [:]
        return AccountProfile(
            email: (account["email"] as? String)?.nilIfEmpty ?? (account["email_address"] as? String)?.nilIfEmpty,
            organizationName: (organization["name"] as? String)?.nilIfEmpty,
            organizationType: (organization["organization_type"] as? String)?.nilIfEmpty,
            rateLimitTier: (organization["rate_limit_tier"] as? String)?.nilIfEmpty,
            subscriptionType: nil,
            fetchedAt: Date()
        )
    }

    // MARK: Internals

    private func getJSON(_ url: URL, token: String) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.betaHeader, forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, http) = try await perform(request)
        try Self.check(http, data: data)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeAPIError.decoding(Self.snippet(data))
        }
        return object
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request, delegate: RedirectRefusal())
        } catch {
            throw ClaudeAPIError.network(error.localizedDescription)
        }
        guard let http = result.1 as? HTTPURLResponse else {
            throw ClaudeAPIError.network("resposta sem status HTTP")
        }
        return (result.0, http)
    }

    private static func check(_ http: HTTPURLResponse, data: Data) throws {
        switch http.statusCode {
        case 200...299:
            return
        case 401:
            throw ClaudeAPIError.unauthorized
        case 403:
            throw ClaudeAPIError.forbidden(snippet(data))
        case 429:
            let header = http.value(forHTTPHeaderField: "Retry-After")
            let retryAfter = header.flatMap { Double($0.trimmed) }.map { max($0, 30) }
            throw ClaudeAPIError.rateLimited(retryAfter: retryAfter)
        case 500...599:
            throw ClaudeAPIError.server(http.statusCode)
        default:
            throw ClaudeAPIError.unexpected(http.statusCode, snippet(data))
        }
    }

    private static func snippet(_ data: Data) -> String {
        let text = String(decoding: data.prefix(200), as: UTF8.self)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmed
        return text.isEmpty ? "(sem corpo)" : text
    }
}
