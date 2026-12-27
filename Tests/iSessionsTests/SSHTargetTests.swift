import XCTest
@testable import iSessions

/// No `ssh` is ever launched: the runner only records what would be.
final class SSHTargetTests: XCTestCase {
    private final class Launches {
        var arguments: [[String]] = []
    }

    private func reader(
        host: String, user: String?, port: Int? = nil, _ launches: Launches = Launches(),
        result: ShellResult = ShellResult(status: 0, stdout: Data("{}".utf8), stderr: Data())
    ) -> SSHCredentialReader {
        SSHCredentialReader(host: host, user: user, port: port, path: "~/.claude/.credentials.json", run: { _, arguments, _ in
            launches.arguments.append(arguments)
            return result
        })
    }

    private func assertRefused(host: String, user: String?, says expected: String, line: UInt = #line) async {
        let launches = Launches()
        do {
            _ = try await reader(host: host, user: user, launches).read()
            XCTFail("aceitou host \(host.debugDescription), usuário \(user.debugDescription)", line: line)
        } catch {
            XCTAssertEqual(error.localizedDescription, "Conexão SSH inválida: \(expected)", line: line)
        }
        XCTAssertEqual(launches.arguments, [], line: line)
    }

    func testAHostThatSSHCouldReadAsAnOptionIsRefused() async {
        await assertRefused(host: "-oProxyCommand=touch /tmp/x", user: nil, says: "o host não pode começar com “-”.")
        await assertRefused(host: "-oProxyCommand=x", user: "root", says: "o host não pode começar com “-”.")
        await assertRefused(host: "vps", user: "-oProxyCommand=x", says: "o usuário não pode começar com “-”.")
    }

    func testEmptyHostOrUserIsRefused() async {
        await assertRefused(host: "", user: nil, says: "o host está vazio.")
        await assertRefused(host: "vps", user: "", says: "o usuário está vazio.")
    }

    func testSpacesAndControlCharactersAreRefused() async {
        for bad in ["a b", " vps", "vps\n", "a\tb", "a\u{0}b", "a\u{1b}b", "a\u{a0}b"] {
            await assertRefused(host: bad, user: nil, says: "o host não pode ter espaço nem caractere de controle.")
            await assertRefused(host: "vps", user: bad, says: "o usuário não pode ter espaço nem caractere de controle.")
        }
    }

    /// A `ProxyCommand` or a `Match exec` in `~/.ssh/config` can hand host and user to a shell.
    func testCharactersAShellInterpretsAreRefused() async {
        for bad in ";&|$`()\"'<>\\*?!#{}" {
            await assertRefused(host: "a\(bad)b", user: nil, says: "o host não pode ter caractere que o shell interpreta, como “;” ou “$”.")
            await assertRefused(host: "vps", user: "a\(bad)b", says: "o usuário não pode ter caractere que o shell interpreta, como “;” ou “$”.")
        }
    }

    private func refusal(port: Int?, path: String) async -> String? {
        let launches = Launches()
        let reader = SSHCredentialReader(host: "vps", user: nil, port: port, path: path, run: { _, arguments, _ in
            launches.arguments.append(arguments)
            return ShellResult(status: 0, stdout: Data("{}".utf8), stderr: Data())
        })
        do {
            _ = try await reader.read()
            return nil
        } catch {
            XCTAssertEqual(launches.arguments, [])
            return error.localizedDescription
        }
    }

    func testControlCharactersInTheRemotePathAreRefused() async {
        for bad in ["\u{15}", "\u{3}", "\u{1b}", "\n", "\r"] {
            let message = await refusal(port: nil, path: "~/x\(bad)y")
            XCTAssertEqual(message, "O caminho remoto não pode ter caractere de controle, como quebra de linha. Digite de novo.")
        }
        let accepted = await refusal(port: nil, path: "~/minha pasta/ação")
        XCTAssertNil(accepted)
    }

    func testThePortGoesFrom1To65535() async {
        let expected = "Conexão SSH inválida: a porta precisa ser um número de 1 a 65535."
        for bad in ["abc", "-1", "0", "65536", "2 2", "99999999999999999999"] {
            let message = await refusal(port: AccountSetup.port(bad), path: "~/x")
            XCTAssertEqual(message, expected, bad)
        }
        for good in ["", "  ", "1", " 22 ", "65535"] {
            let message = await refusal(port: AccountSetup.port(good), path: "~/x")
            XCTAssertNil(message, good)
        }
        XCTAssertEqual(AccountSetup.port(" 22 "), 22)
    }

    func testAGoodTargetComesAfterTheEndOfTheOptions() async throws {
        let launches = Launches()
        _ = try await reader(host: "vps-1.example.com", user: "root", port: 2222, launches).read()
        _ = try await reader(host: "meu_alias", user: nil, launches).read()
        _ = try await reader(host: "2001:db8::1", user: "a-b", launches).read()
        _ = try await reader(host: "fe80::1%en0", user: "a_b.c", launches).read()
        XCTAssertEqual(launches.arguments[0].suffix(5), ["-p", "2222", "--", "root@vps-1.example.com", "cat ~/'.claude/.credentials.json'"])
        XCTAssertEqual(launches.arguments[1].suffix(3).prefix(2), ["--", "meu_alias"])
        XCTAssertEqual(launches.arguments[2].suffix(3).prefix(2), ["--", "a-b@2001:db8::1"])
        XCTAssertEqual(launches.arguments[3].suffix(3).prefix(2), ["--", "a_b.c@fe80::1%en0"])
        XCTAssertTrue(launches.arguments.allSatisfy { $0.contains("StrictHostKeyChecking=yes") })
        XCTAssertFalse(launches.arguments.joined().contains { $0.contains("accept-new") })
    }

    // MARK: Host key

    private func failure(host: String, user: String?, port: Int?, stderr: String) async -> String? {
        let result = ShellResult(status: 255, stdout: Data(), stderr: Data(stderr.utf8))
        do {
            _ = try await reader(host: host, user: user, port: port, result: result).read()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func testAnUnknownHostSaysToConnectOnceFromTheTerminal() async {
        let stderr = """
        No ED25519 host key is known for [vps.example.com]:2222 and you have requested strict checking.
        Host key verification failed.
        """
        let intro = "O SSH deste Mac ainda não conhece esse host. Conecte uma vez pelo Terminal, para conferir e aceitar a chave dele: "
        let withPort = await failure(host: "vps.example.com", user: "root", port: 2222, stderr: stderr)
        XCTAssertEqual(withPort, intro + "ssh -p 2222 root@vps.example.com")
        let alias = await failure(host: "meu_alias", user: nil, port: nil, stderr: stderr)
        XCTAssertEqual(alias, intro + "ssh meu_alias")
    }

    /// Someone may be in the middle: the answer must not be "connect and accept".
    func testAChangedHostKeyIsNotTreatedAsAnUnknownHost() async {
        let message = await failure(host: "vps", user: nil, port: nil, stderr: """
        WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!
        Host key for vps has changed and you have requested strict checking.
        Host key verification failed.
        """)
        XCTAssertEqual(message?.hasPrefix("Host inacessível: "), true)
        XCTAssertEqual(message?.contains("HAS CHANGED"), true)
    }
}
