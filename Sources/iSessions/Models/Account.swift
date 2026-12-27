import Foundation

enum ProviderKind: String, Codable, CaseIterable, Identifiable {
    case claude

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        }
    }
}

/// Where the app reads the OAuth credentials that Claude Code created.
/// The app never performs its own login: sign-in always happens inside Claude Code.
enum CredentialSource: Codable, Equatable {
    /// This Mac: the Keychain item Claude Code created for `configDir`, then
    /// `<configDir>/.credentials.json`. `nil` is the default `~/.claude`; another folder matches
    /// a login made with `CLAUDE_CONFIG_DIR=<folder> claude`, so one Mac can hold several accounts.
    case local(configDir: String? = nil)
    /// A credentials JSON file anywhere on disk (a synced folder, a copy from another machine).
    case file(path: String)
    /// A remote machine reachable over SSH (VPS). Requires key-based auth / ssh-agent.
    case ssh(host: String, user: String?, port: Int?, path: String)

    static let defaultRemotePath = "~/.claude/.credentials.json"
    static let defaultConfigDir = "~/.claude"

    /// Trims the folder and drops a trailing slash; returns nil for empty input or the default `~/.claude`.
    static func normalizedConfigDir(_ dir: String?) -> String? {
        guard var value = dir?.nilIfEmpty else { return nil }
        while value.count > 1, value.hasSuffix("/") { value.removeLast() }
        let expanded = (value as NSString).expandingTildeInPath
        let defaultExpanded = (defaultConfigDir as NSString).expandingTildeInPath
        return expanded == defaultExpanded ? nil : value
    }

    var kindLabel: String {
        switch self {
        case .local: return "Este Mac"
        case .file: return "Arquivo"
        case .ssh: return "SSH"
        }
    }

    var symbolName: String {
        switch self {
        case .local: return "laptopcomputer"
        case .file: return "doc.text"
        case .ssh: return "server.rack"
        }
    }

    /// Refuses, before anything is read, run or offered to copy, a value that could do more than name
    /// a place. It may come from the form or from an edited accounts.json.
    func check() throws {
        switch self {
        case .local(let configDir):
            try Self.checkPath(configDir ?? "", name: "A pasta")
        case .file(let path):
            try Self.checkPath(path, name: "O caminho do arquivo")
        case .ssh(let host, let user, let port, let path):
            try SSHCredentialReader(host: host, user: user, port: port, path: path).check()
        }
    }

    /// Quotes don't contain a control character: pasted in a terminal, Ctrl-U erases the line and
    /// its quotes, and a line break runs what came before it.
    static func checkPath(_ path: String, name: String) throws {
        if path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            throw CredentialError.controlCharacter(in: name)
        }
    }

    var summary: String {
        switch self {
        case .local(let configDir):
            let dir = configDir ?? Self.defaultConfigDir
            return "Keychain / \(dir)/.credentials.json"
        case .file(let path):
            return path
        case .ssh(let host, let user, let port, let path):
            var target = host
            if let user, !user.isEmpty { target = "\(user)@\(host)" }
            if let port, port > 0, port != 22 { target += ":\(port)" }
            return "\(target) · \(path)"
        }
    }
}

struct AccountProfile: Codable, Equatable {
    var email: String?
    var organizationName: String?
    var organizationType: String?
    var rateLimitTier: String?
    var subscriptionType: String?
    var fetchedAt: Date

    /// "Max 5x", "Max 20x", "Pro", "Team", "Enterprise"
    var planLabel: String? {
        if let tier = rateLimitTier?.lowercased(), !tier.isEmpty {
            if let range = tier.range(of: "max_") {
                let multiplier = tier[range.upperBound...]
                return multiplier.isEmpty ? "Max" : "Max \(multiplier)"
            }
            if tier.contains("max") { return "Max" }
            if tier.contains("enterprise") { return "Enterprise" }
            if tier.contains("team") { return "Team" }
            if tier.contains("pro") { return "Pro" }
        }
        if let subscription = subscriptionType?.lowercased(), !subscription.isEmpty {
            return subscription.prefix(1).uppercased() + subscription.dropFirst()
        }
        if let orgType = organizationType?.lowercased(), !orgType.isEmpty {
            if orgType.contains("max") { return "Max" }
            if orgType.contains("enterprise") { return "Enterprise" }
            if orgType.contains("team") { return "Team" }
            if orgType.contains("pro") { return "Pro" }
            return orgType.humanized
        }
        return nil
    }

    /// "5x", "20x" for Max-tier seats (personal or Team); otherwise the plan name ("Pro", "Max").
    var planShort: String? {
        if let tier = rateLimitTier?.lowercased(), let range = tier.range(of: "max_") {
            let multiplier = tier[range.upperBound...]
            if !multiplier.isEmpty { return String(multiplier) }
        }
        return planLabel
    }
}

struct Account: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var provider: ProviderKind
    var source: CredentialSource
    var isEnabled: Bool
    var createdAt: Date
    var profile: AccountProfile?

    init(
        id: UUID = UUID(),
        name: String,
        provider: ProviderKind = .claude,
        source: CredentialSource,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        profile: AccountProfile? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.source = source
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.profile = profile
    }

    /// "Claude · Max 5x"
    var planLine: String {
        var parts = [provider.displayName]
        if let plan = profile?.planLabel { parts.append(plan) }
        return parts.joined(separator: " · ")
    }

    /// "ana@example.com · Acme". The organization is left out when it is the personal default
    /// ("<email>'s Organization"), so the same e-mail in two organizations can be told apart.
    var identityLine: String? {
        var parts: [String] = []
        let email = profile?.email?.nilIfEmpty
        if let email { parts.append(email) }
        if let org = profile?.organizationName?.nilIfEmpty, org != "\(email ?? "")'s Organization" {
            parts.append(org)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Claude · Max 5x · ana@example.com · Acme"
    var subtitle: String {
        [planLine, identityLine].compactMap { $0 }.joined(separator: " · ")
    }
}
