import Foundation

enum ConnectionState: Equatable {
    case idle
    case refreshing
    case connected
    /// The token expired or was rejected. Running Claude Code usually renews it; when Claude Code
    /// itself ended the login (`loginEnded`), only a new login does.
    case needsReconnect(String, loginEnded: Bool = false)
    /// Transport / host / parsing problem. Retried automatically.
    case error(String)
    /// The usage endpoint answered 429. We wait until the given date.
    case rateLimited(until: Date)

    var label: String {
        switch self {
        case .idle: return "Aguardando"
        case .refreshing: return "Atualizando…"
        case .connected: return "Conectada"
        case .needsReconnect: return "Reconectar"
        case .error: return "Erro"
        case .rateLimited: return "Limite de consultas"
        }
    }

    var detail: String? {
        switch self {
        case .needsReconnect(let reason, _): return reason
        case .error(let message): return message
        case .rateLimited(let until): return "A API pediu para esperar. Nova tentativa \(LocalTime.countdown(to: until))."
        default: return nil
        }
    }

    var isHealthy: Bool {
        if case .connected = self { return true }
        return false
    }

    /// Only Claude Code can fix it, by renewing the token or with a new login (the screens then
    /// show the command to run).
    var needsLogin: Bool {
        if case .needsReconnect = self { return true }
        return false
    }

    var loginEnded: Bool {
        if case .needsReconnect(_, let loginEnded) = self { return loginEnded }
        return false
    }

    var needsAttention: Bool {
        switch self {
        case .needsReconnect, .error: return true
        default: return false
        }
    }

    var symbolName: String {
        switch self {
        case .idle: return "circle.dotted"
        case .refreshing: return "arrow.triangle.2.circlepath"
        case .connected: return "checkmark.circle.fill"
        case .needsReconnect: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .rateLimited: return "hourglass"
        }
    }
}
