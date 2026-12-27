import Foundation

enum CredentialError: LocalizedError {
    case notFound(String)
    /// Claude Code ended the login there: the item is kept with blank tokens and `loginEnded`
    /// set. `reason` is that value ("time_limit"), or "" when it is missing.
    case signedOut(reason: String)
    /// Claude Code is there, but not signed in with a subscription (an API key, for instance).
    case noSubscriptionLogin(String)
    case malformed(String)
    case readFailed(String)
    case hostUnreachable(String)
    /// The host is not in `known_hosts`. `command` connects to it from the Terminal, which shows
    /// its key and asks.
    case unknownHost(command: String)
    /// A host, user or port that must not reach the `ssh` command line.
    case invalidSSHTarget(String)
    /// A folder or path with a control character (`CredentialSource.checkPath`).
    case controlCharacter(in: String)

    var isNotFound: Bool {
        if case .notFound = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .notFound(let where_): return "Credenciais não encontradas em \(where_)"
        case .signedOut(let reason):
            switch reason {
            case "time_limit": return "O login venceu: o Claude Code encerrou o login desta conta quando o prazo dele acabou."
            case "": return "Não há login ativo: o Claude Code saiu desta conta."
            default: return "O Claude Code encerrou o login desta conta (\(reason))."
            }
        case .noSubscriptionLogin(let where_):
            return "Sem login de assinatura em \(where_). O iSessions só mostra limites de assinatura (Pro, Max, Team), não de chave de API."
        case .malformed(let detail): return "Credenciais inválidas: \(detail)"
        case .readFailed(let detail): return "Falha ao ler credenciais: \(detail)"
        case .hostUnreachable(let detail): return "Host inacessível: \(detail)"
        case .unknownHost(let command):
            return "O SSH deste Mac ainda não conhece esse host. Conecte uma vez pelo Terminal, para conferir e aceitar a chave dele: \(command)"
        case .invalidSSHTarget(let detail): return "Conexão SSH inválida: \(detail)"
        case .controlCharacter(let name):
            return "\(name) não pode ter caractere de controle, como quebra de linha. Digite de novo."
        }
    }
}

/// What the app uses of the `claudeAiOauth` object Claude Code stores in the Keychain / credentials
/// file. The token that renews the login is left out: only Claude Code renews it.
struct ClaudeCredentials: Equatable {
    var accessToken: String
    var expiresAt: Date?
    var subscriptionType: String?
    var rateLimitTier: String?

    func isExpired(now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return now >= expiresAt
    }
}

/// The credentials JSON, reduced to what the app needs from it.
struct ClaudeCredentialDocument {
    static let rootKey = "claudeAiOauth"

    /// nil when there is no usable access token.
    let credentials: ClaudeCredentials?
    /// Why Claude Code signed this login out, when the `claudeAiOauth` object is there but its
    /// access token is blank: the `loginEnded` value, or "" without one. nil while signed in.
    let signedOutReason: String?

    init(data: Data) throws {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw CredentialError.malformed("JSON inválido (\(error.localizedDescription))")
        }
        guard let root = object as? [String: Any] else {
            throw CredentialError.malformed("o conteúdo não é um objeto JSON")
        }
        let oauth = root[Self.rootKey] as? [String: Any]
        credentials = oauth.flatMap(Self.credentials(in:))
        signedOutReason = credentials == nil ? oauth.map { ($0["loginEnded"] as? String)?.nilIfEmpty ?? "" } : nil
    }

    private static func credentials(in oauth: [String: Any]) -> ClaudeCredentials? {
        guard let token = (oauth["accessToken"] as? String)?.nilIfEmpty else { return nil }
        var expiresAt: Date?
        if let number = oauth["expiresAt"] as? NSNumber {
            let value = number.doubleValue
            if value > 0 {
                expiresAt = Date(timeIntervalSince1970: value > 1_000_000_000_000 ? value / 1000 : value)
            }
        } else if let string = oauth["expiresAt"] as? String {
            expiresAt = ISO8601.parse(string)
        }
        return ClaudeCredentials(
            accessToken: token,
            expiresAt: expiresAt,
            subscriptionType: (oauth["subscriptionType"] as? String)?.nilIfEmpty,
            rateLimitTier: (oauth["rateLimitTier"] as? String)?.nilIfEmpty
        )
    }
}
