import Foundation

/// Result of running an external process.
struct ShellResult {
    let status: Int32
    let stdout: Data
    let stderr: Data

    var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
    var stderrText: String {
        String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ShellError: LocalizedError {
    case launchFailed(String)
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let detail): return "Não foi possível executar o processo: \(detail)"
        case .timedOut(let executable): return "Tempo esgotado ao executar \(executable)"
        }
    }
}

/// Small helper around `Process` that never blocks the main thread and never deadlocks on pipes.
enum Shell {
    /// `run` as a value (executable, arguments, timeout), so that a test can see what would be
    /// launched.
    typealias Runner = (String, [String], TimeInterval) async throws -> ShellResult

    static let live: Runner = { try await run($0, $1, timeout: $2) }

    /// How long to wait after `terminate` before SIGKILL, and for the output of a process that has
    /// already ended: a child it left running can keep the pipes open for as long as it lives.
    private static let grace: TimeInterval = 1

    static func run(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval = 20
    ) async throws -> ShellResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runAndWait(executable, arguments, timeout: timeout) })
            }
        }
    }

    private static func runAndWait(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval
    ) throws -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        if environment["HOME"] == nil { environment["HOME"] = NSHomeDirectory() }
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw ShellError.launchFailed(error.localizedDescription)
        }

        var output = [Data(), Data()]
        var pipes = [outPipe, errPipe].map {
            pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var terminatedAt: TimeInterval?
        var endedAt: TimeInterval?
        while true {
            readAvailable(&pipes, into: &output)
            let now = ProcessInfo.processInfo.systemUptime
            if process.isRunning {
                if let terminatedAt {
                    if now >= terminatedAt + 2 * grace { break }
                    if now >= terminatedAt + grace { kill(process.processIdentifier, SIGKILL) }
                } else if now >= deadline {
                    process.terminate()
                    terminatedAt = now
                }
            } else {
                let end = endedAt ?? now
                endedAt = end
                if terminatedAt != nil || pipes.allSatisfy({ $0.fd < 0 }) || now >= end + grace { break }
            }
        }

        if terminatedAt != nil { throw ShellError.timedOut(executable) }
        return ShellResult(status: process.terminationStatus, stdout: output[0], stderr: output[1])
    }

    /// Takes what the pipes have now, waiting a moment for it. One that reached its end gets the
    /// descriptor -1, which `poll` skips.
    private static func readAvailable(_ pipes: inout [pollfd], into output: inout [Data]) {
        let allClosed = pipes.allSatisfy { $0.fd < 0 }
        guard poll(&pipes, nfds_t(pipes.count), allClosed ? 5 : 100) > 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        for index in pipes.indices where pipes[index].fd >= 0 && pipes[index].revents != 0 {
            let count = read(pipes[index].fd, &buffer, buffer.count)
            if count > 0 {
                output[index].append(contentsOf: buffer[0..<count])
            } else if count == 0 || errno != EINTR {
                pipes[index].fd = -1
            }
        }
    }
}
