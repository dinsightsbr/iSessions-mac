import XCTest
@testable import iSessions

/// The Keychain is never touched: the runner answers in place of `security`.
final class KeychainReadTests: XCTestCase {
    private final class Launches {
        var arguments: [[String]] = []
    }

    private func reader(_ launches: Launches = Launches(), answers: [ShellResult]) -> KeychainCredentialReader {
        var pending = answers
        return KeychainCredentialReader(configDir: "/Users/exemplo/.claude-trabalho", run: { executable, arguments, _ in
            XCTAssertEqual(executable, "/usr/bin/security")
            launches.arguments.append(arguments)
            return pending.removeFirst()
        })
    }

    private func answer(_ status: Int32, stdout: String = "", stderr: String = "") -> ShellResult {
        ShellResult(status: status, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
    }

    func testItOnlyLooksTheItemUp() async throws {
        let launches = Launches()
        let data = try await reader(launches, answers: [answer(44), answer(0, stdout: "{\"a\":1}\n")]).read()
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "{\"a\":1}")
        XCTAssertEqual(launches.arguments, [
            ["find-generic-password", "-s", "Claude Code-credentials-1c369ada", "-a", NSUserName(), "-w"],
            ["find-generic-password", "-s", "Claude Code-credentials-1c369ada", "-w"],
        ])
    }

    func testAHexValueIsDecoded() async throws {
        let data = try await reader(answers: [answer(0, stdout: "7b2261223a317d\n")]).read()
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "{\"a\":1}")
    }

    /// A locked Keychain is not the same as no login.
    func testOnlyAMissingItemIsNotFound() async {
        do {
            _ = try await reader(answers: [answer(44), answer(44)]).read()
            XCTFail("não há item")
        } catch {
            XCTAssertEqual((error as? CredentialError)?.isNotFound, true)
        }
        do {
            _ = try await reader(answers: [answer(36), answer(36, stderr: "User interaction is not allowed.")]).read()
            XCTFail("o Keychain está trancado")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Falha ao ler credenciais: User interaction is not allowed.")
        }
    }
}
