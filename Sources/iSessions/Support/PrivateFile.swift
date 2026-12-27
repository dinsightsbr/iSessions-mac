import Foundation

/// Files only the user can read (0600): the accounts and the history name e-mails, hosts, users
/// and paths.
enum PrivateFile {
    static let mode: mode_t = 0o600

    /// Atomic, like `Data.write(options: .atomic)`, but the new file is born with 0600 instead of
    /// getting it after it is already in place.
    static func replace(_ url: URL, with data: Data) throws {
        // Renaming over a link would replace the link, not the file it points to.
        let target = url.resolvingSymlinksInPath()
        let temporary = target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard descriptor >= 0 else { throw posixError() }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(temporary.path, target.path) == 0 else { throw posixError() }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }

    /// Closes a file that others can read, such as one copied from a backup with 0644.
    static func restrict(_ handle: FileHandle) {
        if fchmod(handle.fileDescriptor, mode) != 0 {
            Log.app.error("Falha ao restringir um arquivo de dados: \(posixError().localizedDescription, privacy: .public)")
        }
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
