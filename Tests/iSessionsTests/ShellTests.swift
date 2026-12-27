import XCTest
@testable import iSessions

/// Processes that don't end the way they should. Each script writes down the child it leaves
/// running, and the test ends that child.
final class ShellTests: XCTestCase {
    private var folder: URL!
    private var pidFile: URL { folder.appendingPathComponent("pids") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("isessions-shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        for pid in pids() where isAlive(pid) { kill(pid, SIGKILL) }
        try FileManager.default.removeItem(at: folder)
    }

    private func pids() -> [pid_t] {
        let text = (try? String(contentsOf: pidFile, encoding: .utf8)) ?? ""
        return text.split(whereSeparator: \.isWhitespace).compactMap { pid_t($0) }.filter { $0 > 1 }
    }

    private func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    private func run(_ script: String, timeout: TimeInterval) async throws -> ShellResult {
        try await Shell.run("/bin/sh", ["-c", script, "sh", pidFile.path], timeout: timeout)
    }

    func testOutputAndStatusArriveWhole() async throws {
        let result = try await run("head -c 300000 /dev/zero | tr '\\0' a; echo erro >&2; exit 3", timeout: 10)
        XCTAssertEqual(result.stdout.count, 300_000)
        XCTAssertEqual(result.stderrText, "erro")
        XCTAssertEqual(result.status, 3)
    }

    /// The child inherits both outputs and keeps them open long after the process is gone.
    func testAChildThatHoldsTheOutputDoesNotHoldTheAnswer() async throws {
        let start = Date()
        let result = try await run("sleep 15 & echo $! > \"$1\"; echo pronto", timeout: 10)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(result.stdoutText, "pronto\n")
        XCTAssertEqual(result.status, 0)
        let child = try XCTUnwrap(pids().first)
        XCTAssertTrue(isAlive(child), "o teste só vale com o filho vivo")
    }

    func testTheTimeLimitEndsAProcessThatIgnoresTerminate() async throws {
        let start = Date()
        do {
            _ = try await run("trap '' TERM; sleep 15 & echo $! $$ > \"$1\"; wait", timeout: 0.5)
            XCTFail("devia ter estourado o tempo")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Tempo esgotado ao executar /bin/sh")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let found = pids()
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(isAlive(try XCTUnwrap(found.first)), "o teste só vale com o filho vivo")
        XCTAssertFalse(isAlive(try XCTUnwrap(found.last)), "o processo recebeu SIGKILL")
    }
}
