import Foundation

enum AppPaths {
    static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        let directory = supportDirectory(in: base)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    /// Named after the bundle identifier, so it is never shared with another app called iSessions.
    static func supportDirectory(in base: URL) -> URL {
        base.appendingPathComponent(AppInfo.identifier, isDirectory: true)
    }

    static func accountsFile(in folder: URL) -> URL { folder.appendingPathComponent("accounts.json") }
    static func historyFile(in folder: URL) -> URL { folder.appendingPathComponent("history.jsonl") }
}
