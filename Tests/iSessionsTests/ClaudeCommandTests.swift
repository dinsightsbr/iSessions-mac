import XCTest
@testable import iSessions

/// The commands the person pastes in the Terminal.
final class ClaudeCommandTests: XCTestCase {
    private func login(_ dir: String?) -> String { ClaudeCommand.login(configDir: dir) ?? "" }

    func testTheDefaultFolderNeedsNoVariable() {
        for dir in [nil, "", "~/.claude", "~/.claude/", NSHomeDirectory() + "/.claude"] {
            XCTAssertEqual(ClaudeCommand.launch(configDir: dir), "claude")
            XCTAssertEqual(login(dir), "claude auth login")
        }
    }

    func testPlainFoldersAreNotQuoted() {
        XCTAssertEqual(ClaudeCommand.launch(configDir: "~/.claude-2"), "CLAUDE_CONFIG_DIR=~/.claude-2 claude")
        XCTAssertEqual(login("~/.claude-2/"), "CLAUDE_CONFIG_DIR=~/.claude-2 claude auth login")
        XCTAssertEqual(login("/Users/exemplo/.claude-2"), "CLAUDE_CONFIG_DIR=/Users/exemplo/.claude-2 claude auth login")
    }

    func testFoldersTheShellWouldInterpretAreQuoted() {
        XCTAssertEqual(login("~/minha pasta"), "CLAUDE_CONFIG_DIR=~/'minha pasta' claude auth login")
        XCTAssertEqual(login("~exemplo/minha pasta"), "CLAUDE_CONFIG_DIR=~exemplo/'minha pasta' claude auth login")
        XCTAssertEqual(login("/tmp/x; rm -rf y"), "CLAUDE_CONFIG_DIR='/tmp/x; rm -rf y' claude auth login")
        XCTAssertEqual(login("~/$(id)"), "CLAUDE_CONFIG_DIR=~/'$(id)' claude auth login")
        XCTAssertEqual(login("~/a'b"), #"CLAUDE_CONFIG_DIR=~/'a'\''b' claude auth login"#)
    }

    /// Quotes don't stop these: Ctrl-U erases the line being pasted, Ctrl-C drops it, and a line
    /// break runs it.
    private static let controls = ["\u{15}", "\u{3}", "\u{1b}", "\n", "\r"]

    func testAFolderWithAControlCharacterGetsNoCommand() {
        for control in Self.controls {
            let source = CredentialSource.local(configDir: "~/x\(control)echo INVADIDO")
            XCTAssertNil(ClaudeCommand.launch(configDir: "~/x\(control)y"))
            XCTAssertNil(ClaudeCommand.login(configDir: "~/x\(control)y"))
            XCTAssertNil(source.launchCommand)
            XCTAssertNil(source.loginCommand)
            for ended in [false, true] {
                XCTAssertNil(source.reconnectCommand(loginEnded: ended))
                XCTAssertEqual(
                    source.reconnectHint(loginEnded: ended),
                    "A pasta não pode ter caractere de controle, como quebra de linha. Digite de novo."
                )
            }
        }
    }

    func testAPathWithAControlCharacterGetsNoCommandEither() {
        for control in Self.controls {
            let path = "~/x\(control)echo INVADIDO/.credentials.json"
            XCTAssertEqual(
                CredentialSource.ssh(host: "vps", user: nil, port: nil, path: path).reconnectHint(loginEnded: true),
                "O caminho remoto não pode ter caractere de controle, como quebra de linha. Digite de novo."
            )
            XCTAssertEqual(
                CredentialSource.file(path: path).reconnectHint(loginEnded: true),
                "O caminho do arquivo não pode ter caractere de controle, como quebra de linha. Digite de novo."
            )
        }
    }

    func testTheSourceIsCheckedBeforeAnythingIsRead() async {
        for control in Self.controls {
            for source in [
                CredentialSource.local(configDir: "~/x\(control)y"), .file(path: "/x\(control)y"),
                .ssh(host: "vps", user: nil, port: nil, path: "~/x\(control)y"),
                .ssh(host: "vps\(control)", user: nil, port: nil, path: "~/x"),
                .ssh(host: "vps", user: "a\(control)b", port: nil, path: "~/x"),
            ] {
                XCTAssertThrowsError(try source.check(), "\(source)")
            }
            do {
                _ = try await CredentialLoader.load(source: .file(path: "/x\(control)y"))
                XCTFail("leu um caminho recusado")
            } catch {
                XCTAssertEqual(
                    error.localizedDescription,
                    "O caminho do arquivo não pode ter caractere de controle, como quebra de linha. Digite de novo."
                )
            }
        }
        for source in [CredentialSource.local(), .local(configDir: "~/minha pasta/👩‍💻"), .file(path: "/tmp/ação.json")] {
            XCTAssertNoThrow(try source.check(), "\(source)")
        }
    }

    /// Runs each command in the real shells, with `claude` replaced by a function that prints the
    /// folder it received: it must be the one typed, and nothing else may run.
    func testTheShellHandsOverExactlyTheFolderTyped() async throws {
        let folders = [
            "~", "~/.claude-2", "~/minha pasta", "/tmp/minha pasta", "/tmp/x; echo INVADIDO",
            "~/$(echo INVADIDO)", "~/`echo INVADIDO`", "~/$HOME/x", "~/a'b", "~/'; echo INVADIDO; '", "~/a\"b", "~/a\\b",
            "~/a*b?[c]", "~/{a,b}", "~/a&b|c>d<e", "/tmp/a:~/b", "~/ação", "~/#x", "~/!x", "~/~x", "/tmp/~", "=ls", "~;id", "~$(id)/x",
        ]
        for shell in [["/bin/zsh", "-f"], ["/bin/bash", "--norc", "--noprofile"], ["/bin/sh"]] {
            for folder in folders {
                let script = """
                HOME=/Users/exemplo
                claude() { printf '%s|%s' "$CLAUDE_CONFIG_DIR" "$*"; }
                \(login(folder))
                """
                let result = try await Shell.run(shell[0], Array(shell.dropFirst()) + ["-c", script], timeout: 10)
                let expected = folder == "~" || folder.hasPrefix("~/") ? "/Users/exemplo" + folder.dropFirst() : folder
                XCTAssertEqual(result.stdoutText, "\(expected)|auth login", "\(shell[0]) com \(folder.debugDescription)")
                XCTAssertEqual(result.stderrText, "", "\(shell[0]) com \(folder.debugDescription)")
            }
        }
    }

    // MARK: Reconnecting

    func testTheFirstCommandToTryDependsOnWhatEndedTheLogin() {
        let source = CredentialSource.local(configDir: "~/.claude-2")
        XCTAssertEqual(source.reconnectCommand(loginEnded: false), "CLAUDE_CONFIG_DIR=~/.claude-2 claude")
        XCTAssertEqual(source.reconnectCommand(loginEnded: true), "CLAUDE_CONFIG_DIR=~/.claude-2 claude auth login")
        for remote in [CredentialSource.file(path: "/tmp/c.json"), .ssh(host: "vps", user: nil, port: nil, path: "~/x")] {
            XCTAssertNil(remote.launchCommand)
            XCTAssertNil(remote.loginCommand)
            XCTAssertNil(remote.reconnectCommand(loginEnded: false))
        }
    }

    func testTheHintStartsWithTheCommonCase() {
        XCTAssertEqual(
            CredentialSource.local(configDir: "~/minha pasta").reconnectHint(loginEnded: false),
            "O token dura cerca de 8 h e o próprio Claude Code o renova quando roda. Abrir o claude nesta conta costuma bastar. "
                + "Se não bastar, rode no Terminal: CLAUDE_CONFIG_DIR=~/'minha pasta' claude auth login"
        )
        XCTAssertEqual(
            CredentialSource.local().reconnectHint(loginEnded: true),
            "Faça login de novo no Terminal: claude auth login"
        )
    }

    func testTheHintSaysWhereToRunForAFileAndAServer() {
        XCTAssertEqual(
            CredentialSource.file(path: "/tmp/c.json").reconnectHint(loginEnded: true),
            "Na máquina de origem, rode claude auth login nesta conta e copie o credentials.json novo para /tmp/c.json."
        )
        XCTAssertEqual(
            CredentialSource.ssh(host: "vps", user: "root", port: 2222, path: "~/.claude/.credentials.json").reconnectHint(loginEnded: false),
            "O token dura cerca de 8 h e o próprio Claude Code o renova quando roda. Entre em root@vps por SSH e rode: claude\n"
                + "Se não bastar: claude auth login\nO app lê o login novo na próxima atualização."
        )
        XCTAssertEqual(
            CredentialSource.ssh(host: "vps", user: nil, port: nil, path: "~/minha pasta/.credentials.json").reconnectHint(loginEnded: true),
            "Entre em vps por SSH e rode: CLAUDE_CONFIG_DIR=~/'minha pasta' claude auth login\nO app lê o login novo na próxima atualização."
        )
    }
}
