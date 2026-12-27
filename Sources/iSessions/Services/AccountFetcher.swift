import Foundation

struct FetchResult {
    var snapshot: UsageSnapshot
    var profile: AccountProfile?
    /// False when Anthropic didn't answer with a profile: `profile` is then the saved one.
    var profileIsFresh = false
}

enum FetchError: LocalizedError {
    case credentials(CredentialError)
    case tokenExpired
    case api(ClaudeAPIError)

    var errorDescription: String? {
        switch self {
        case .credentials(let error): return error.localizedDescription
        case .tokenExpired: return "O token desta conta venceu."
        case .api(let error): return error.localizedDescription
        }
    }

    /// `.needsReconnect` carries what happened; the screens add what to do about it
    /// (`ReconnectPrompt`), which depends on where the account's login lives.
    var connectionState: ConnectionState {
        switch self {
        case .credentials(let error):
            // Claude Code ended that login: only a new one fixes it.
            if case .signedOut = error { return .needsReconnect(error.localizedDescription, loginEnded: true) }
            return .error(error.localizedDescription)
        case .tokenExpired:
            return .needsReconnect(localizedDescription)
        case .api(let error):
            switch error {
            case .unauthorized, .forbidden:
                return .needsReconnect(error.localizedDescription)
            case .rateLimited(let retryAfter):
                return .rateLimited(until: Date().addingTimeInterval(retryAfter ?? 300))
            default:
                return .error(error.localizedDescription)
            }
        }
    }
}

/// Reads the credentials from the account's source and fetches its usage. An expired token is only
/// reported: Claude Code is the one that renews it.
struct AccountFetcher {
    var provider = ClaudeProvider()

    func fetch(account: Account, wantProfile: Bool) async throws -> FetchResult {
        let credentials: ClaudeCredentials
        do {
            credentials = try await CredentialLoader.load(source: account.source)
        } catch let error as CredentialError {
            throw FetchError.credentials(error)
        }
        if credentials.isExpired() { throw FetchError.tokenExpired }

        let payload: [String: Any]
        do {
            payload = try await provider.fetchUsageRaw(token: credentials.accessToken)
        } catch let error as ClaudeAPIError {
            throw FetchError.api(error)
        }

        let snapshot = ClaudeUsageMapper.map(payload, accountId: account.id)

        guard wantProfile else { return FetchResult(snapshot: snapshot) }
        let fresh = try? await provider.fetchProfile(token: credentials.accessToken)
        var profile = fresh ?? account.profile ?? AccountProfile(fetchedAt: Date())
        if profile.subscriptionType == nil { profile.subscriptionType = credentials.subscriptionType }
        if profile.rateLimitTier == nil { profile.rateLimitTier = credentials.rateLimitTier }
        return FetchResult(snapshot: snapshot, profile: profile, profileIsFresh: fresh != nil)
    }
}

extension AccountProfile {
    init(fetchedAt: Date) {
        self.init(
            email: nil,
            organizationName: nil,
            organizationType: nil,
            rateLimitTier: nil,
            subscriptionType: nil,
            fetchedAt: fetchedAt
        )
    }
}
