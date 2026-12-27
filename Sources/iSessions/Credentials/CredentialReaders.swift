import CryptoKit
import Foundation

/// Reads the raw credentials JSON from one location. The app never writes to any of them.
protocol CredentialReader {
    var locationDescription: String { get }
    func read() async throws -> Data
}

// MARK: - Local file

struct FileCredentialReader: CredentialReader {
    let path: String

    var expandedPath: String { (path as NSString).expandingTildeInPath }
    var locationDescription: String { expandedPath }

    func read() async throws -> Data {
        let expanded = expandedPath
        guard FileManager.default.fileExists(atPath: expanded) else {
            throw CredentialError.notFound(expanded)
        }
        do {
            return try Data(contentsOf: URL(fileURLWithPath: expanded))
        } catch {
            throw CredentialError.readFailed(error.localizedDescription)
        }
    }
}

// MARK: - macOS Keychain (the item Claude Code creates)

struct KeychainCredentialReader: CredentialReader {
    static let defaultService = "Claude Code-credentials"
    static let securityBinary = "/usr/bin/security"
    /// How `security` exits when there is no such item (errSecItemNotFound).
    private static let itemNotFoundStatus: Int32 = 44

    let service: String
    private let run: Shell.Runner

    init(configDir: String? = nil, run: @escaping Shell.Runner = Shell.live) {
        service = Self.service(forConfigDir: configDir)
        self.run = run
    }

    /// Claude Code names the item "Claude Code-credentials" for the default `~/.claude` and adds
    /// "-<first 8 hex chars of SHA-256(config dir)>" when `CLAUDE_CONFIG_DIR` points elsewhere.
    static func service(forConfigDir configDir: String?) -> String {
        guard let dir = CredentialSource.normalizedConfigDir(configDir) else { return defaultService }
        let expanded = (dir as NSString).expandingTildeInPath
        let digest = SHA256.hash(data: Data(expanded.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(defaultService)-\(hex.prefix(8))"
    }

    var account: String { NSUserName() }
    var locationDescription: String { "Keychain \"\(service)\"" }

    /// Uses `/usr/bin/security` instead of SecItemCopyMatching on purpose: Claude Code puts the
    /// `security` binary in the item's ACL, so this path avoids a Keychain prompt for an unsigned build.
    func read() async throws -> Data {
        let withAccount = try await run(
            Self.securityBinary,
            ["find-generic-password", "-s", service, "-a", account, "-w"],
            15
        )
        if withAccount.status == 0 {
            return Self.decode(withAccount.stdoutText)
        }
        let anyAccount = try await run(
            Self.securityBinary,
            ["find-generic-password", "-s", service, "-w"],
            15
        )
        guard anyAccount.status == 0 else {
            if anyAccount.status == Self.itemNotFoundStatus { throw CredentialError.notFound(locationDescription) }
            throw CredentialError.readFailed(anyAccount.stderrText.nilIfEmpty ?? "security status \(anyAccount.status)")
        }
        return Self.decode(anyAccount.stdoutText)
    }

    /// `security -w` prints hex when the stored value is not plain text.
    static func decode(_ text: String) -> Data {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.hasPrefix("{"), let bytes = Data(hexString: trimmed) {
            return bytes
        }
        return Data(trimmed.utf8)
    }
}

// MARK: - SSH (VPS)

struct SSHCredentialReader: CredentialReader {
    static let sshBinary = "/usr/bin/ssh"

    let host: String
    let user: String?
    let port: Int?
    let path: String
    var run: Shell.Runner = Shell.live

    var target: String {
        if let user = user?.nilIfEmpty { return "\(user)@\(host)" }
        return host
    }

    var locationDescription: String { "\(target):\(path)" }

    /// Refuses a host or user that `ssh` could take for something else: one that starts with "-"
    /// is an option to it, and `-oProxyCommand=…` runs a command on this Mac. No user (nil) is
    /// fine: `~/.ssh/config` decides.
    func check() throws {
        try Self.check(host, name: "host")
        if let user { try Self.check(user, name: "usuário") }
        if let port, !(1...65535).contains(port) {
            throw CredentialError.invalidSSHTarget("a porta precisa ser um número de 1 a 65535.")
        }
        try CredentialSource.checkPath(path, name: "O caminho remoto")
    }

    /// `~/.ssh/config` can hand the host and the user to a shell on this Mac, in a `ProxyCommand` or
    /// a `Match exec`, and not every `ssh` refuses these by itself.
    private static let shellCharacters = CharacterSet(charactersIn: ";&|$`()\"'<>\\*?!#{}")

    private static func check(_ value: String, name: String) throws {
        if value.isEmpty {
            throw CredentialError.invalidSSHTarget("o \(name) está vazio.")
        }
        if value.hasPrefix("-") {
            throw CredentialError.invalidSSHTarget("o \(name) não pode começar com “-”.")
        }
        let forbidden = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        if value.unicodeScalars.contains(where: forbidden.contains) {
            throw CredentialError.invalidSSHTarget("o \(name) não pode ter espaço nem caractere de controle.")
        }
        if value.unicodeScalars.contains(where: shellCharacters.contains) {
            throw CredentialError.invalidSSHTarget("o \(name) não pode ter caractere que o shell interpreta, como “;” ou “$”.")
        }
    }

    private var portArguments: [String] {
        guard let port else { return [] }
        return ["-p", String(port)]
    }

    private var baseArguments: [String] {
        let options = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            // Only hosts the person has already accepted: a new key is never trusted from here.
            "-o", "StrictHostKeyChecking=yes",
            "-o", "LogLevel=ERROR",
        ]
        // "--": nothing after it is an option, whatever the target looks like.
        return options + portArguments + ["--", target]
    }

    func read() async throws -> Data {
        try check()
        let result: ShellResult
        do {
            result = try await run(Self.sshBinary, baseArguments + ["cat \(quoted(path))"], 30)
        } catch {
            throw CredentialError.hostUnreachable(error.localizedDescription)
        }
        guard result.status == 0 else { throw mapFailure(result) }
        return result.stdout
    }

    /// Single-quotes a remote path while keeping a leading `~/` unquoted so the remote shell expands it.
    private func quoted(_ rawPath: String) -> String {
        if rawPath.hasPrefix("~/") {
            return "~/" + ShellText.singleQuoted(String(rawPath.dropFirst(2)))
        }
        return ShellText.singleQuoted(rawPath)
    }

    private func mapFailure(_ result: ShellResult) -> CredentialError {
        let message = result.stderrText
        if result.status == 255 {
            // "No ED25519 host key is known for vps and you have requested strict checking." A key
            // that changed says something else, and must not be answered with "just connect".
            if message.contains("host key is known for") {
                return .unknownHost(command: (["ssh"] + portArguments + [ShellText.word(target)]).joined(separator: " "))
            }
            return .hostUnreachable(message.nilIfEmpty ?? "ssh não conseguiu conectar em \(target)")
        }
        if message.lowercased().contains("no such file") {
            return .notFound(locationDescription)
        }
        return .readFailed(message.nilIfEmpty ?? "ssh status \(result.status)")
    }
}

// MARK: - Loader

enum CredentialLoader {
    static func readers(for source: CredentialSource) -> [any CredentialReader] {
        switch source {
        case .local(let configDir):
            return [
                KeychainCredentialReader(configDir: configDir),
                FileCredentialReader(path: folder(of: configDir) + "/.credentials.json"),
            ]
        case .file(let path):
            return [FileCredentialReader(path: path)]
        case .ssh(let host, let user, let port, let path):
            return [SSHCredentialReader(host: host, user: user, port: port, path: path)]
        }
    }

    private static func folder(of configDir: String?) -> String {
        CredentialSource.normalizedConfigDir(configDir) ?? CredentialSource.defaultConfigDir
    }

    static func load(source: CredentialSource) async throws -> ClaudeCredentials {
        try source.check()
        var claudeFolder: String?
        if case .local(let configDir) = source { claudeFolder = folder(of: configDir) }
        return try await load(from: readers(for: source), summary: source.summary, claudeFolder: claudeFolder)
    }

    /// Tries each reader in order and returns the first usable credentials.
    /// When there are none, throws the most telling failure: a later "not found" (the
    /// `.credentials.json` fallback, usually absent on a Mac) never hides why an earlier reader
    /// failed, such as a Keychain item whose login Claude Code ended.
    ///
    /// `claudeFolder` is the Claude Code folder on this Mac. When it exists and no reader found
    /// anything, Claude Code is in use there without a subscription login.
    static func load(
        from readers: [any CredentialReader],
        summary: String,
        claudeFolder: String? = nil
    ) async throws -> ClaudeCredentials {
        var failure: CredentialError = .notFound(summary)
        func record(_ error: CredentialError) {
            if error.isNotFound, !failure.isNotFound { return }
            failure = error
        }
        for reader in readers {
            do {
                let document = try ClaudeCredentialDocument(data: try await reader.read())
                if let credentials = document.credentials { return credentials }
                if let reason = document.signedOutReason {
                    record(.signedOut(reason: reason))
                } else {
                    record(.noSubscriptionLogin(reader.locationDescription))
                }
                Log.credentials.info("Leitor \(reader.locationDescription, privacy: .private) sem login: \(failure.localizedDescription, privacy: .private)")
            } catch let error as CredentialError {
                record(error)
                Log.credentials.info("Leitor \(reader.locationDescription, privacy: .private) falhou: \(error.localizedDescription, privacy: .private)")
            } catch {
                record(.readFailed(error.localizedDescription))
            }
        }
        if failure.isNotFound, let claudeFolder,
           FileManager.default.fileExists(atPath: (claudeFolder as NSString).expandingTildeInPath) {
            throw CredentialError.noSubscriptionLogin(claudeFolder)
        }
        throw failure
    }
}
