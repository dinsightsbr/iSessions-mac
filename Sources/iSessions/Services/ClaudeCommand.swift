import Foundation

/// The Terminal commands the screens show and copy. The app never runs them. There is none (nil) for
/// a folder that `CredentialSource.check` refuses.
enum ClaudeCommand {
    /// Opens Claude Code on the login of `configDir` (nil is the default `~/.claude`).
    static func launch(configDir: String?) -> String? {
        environment(configDir).map { $0 + "claude" }
    }

    static func login(configDir: String?) -> String? {
        environment(configDir).map { $0 + "claude auth login" }
    }

    /// The default folder gets no CLAUDE_CONFIG_DIR at all: with the variable set, even to
    /// `~/.claude`, Claude Code adds a hash to the Keychain item's name, and the login would land
    /// beside the one the app reads.
    private static func environment(_ configDir: String?) -> String? {
        guard (try? CredentialSource.local(configDir: configDir).check()) != nil else { return nil }
        guard let dir = CredentialSource.normalizedConfigDir(configDir) else { return "" }
        return "CLAUDE_CONFIG_DIR=\(ShellText.path(dir)) "
    }
}

extension CredentialSource {
    static let renewalNote = "O token dura cerca de 8 h e o próprio Claude Code o renova quando roda."

    /// Opens Claude Code with this login, when it lives on this Mac.
    var launchCommand: String? {
        guard case .local(let dir) = self else { return nil }
        return ClaudeCommand.launch(configDir: dir)
    }

    var loginCommand: String? {
        guard case .local(let dir) = self else { return nil }
        return ClaudeCommand.login(configDir: dir)
    }

    /// The first command to try when the token is no longer valid: running Claude Code renews it,
    /// unless Claude Code itself ended the login.
    func reconnectCommand(loginEnded: Bool) -> String? {
        loginEnded ? loginCommand : launchCommand
    }

    /// How to bring the account back, and on which machine. For a source that `check` refuses, why.
    func reconnectHint(loginEnded: Bool) -> String {
        do { try check() } catch { return error.localizedDescription }
        switch self {
        case .local(let dir):
            let login = ClaudeCommand.login(configDir: dir) ?? ""
            if loginEnded { return "Faça login de novo no Terminal: \(login)" }
            return "\(Self.renewalNote) Abrir o claude nesta conta costuma bastar. Se não bastar, rode no Terminal: \(login)"
        case .file(let path):
            if loginEnded {
                return "Na máquina de origem, rode claude auth login nesta conta e copie o credentials.json novo para \(path)."
            }
            return "\(Self.renewalNote) Na máquina de origem, abra o claude nesta conta (se não bastar, rode claude auth login) e copie o credentials.json novo para \(path)."
        case .ssh(let host, let user, _, let path):
            let target = user?.nilIfEmpty.map { "\($0)@\(host)" } ?? host
            let dir = Self.configDir(ofRemoteFile: path)
            let launch = ClaudeCommand.launch(configDir: dir) ?? ""
            let login = ClaudeCommand.login(configDir: dir) ?? ""
            let reread = "O app lê o login novo na próxima atualização."
            if loginEnded { return "Entre em \(target) por SSH e rode: \(login)\n\(reread)" }
            return "\(Self.renewalNote) Entre em \(target) por SSH e rode: \(launch)\nSe não bastar: \(login)\n\(reread)"
        }
    }

    /// The Claude Code folder of a remote `<folder>/.credentials.json`; nil for the default one or
    /// when the file has another name.
    private static func configDir(ofRemoteFile path: String) -> String? {
        let suffix = "/.credentials.json"
        guard path.hasSuffix(suffix) else { return nil }
        return normalizedConfigDir(String(path.dropLast(suffix.count)))
    }
}
