import Foundation

/// Append-only JSON-lines log of usage snapshots, used by the history chart.
/// One snapshot per line; pruned to `retention` on launch and once a day after that.
@MainActor
final class HistoryStore {
    /// nil keeps the history in memory (demo mode).
    private let url: URL?
    private let retention: TimeInterval
    private var prunedAt = Date()
    private(set) var snapshots: [UsageSnapshot] = []

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(url: URL?, retention: TimeInterval = 30 * 86_400) {
        self.url = url
        self.retention = retention
    }

    func load() {
        prunedAt = Date()
        guard let url, let data = try? Data(contentsOf: url) else {
            snapshots = []
            return
        }
        let cutoff = Date().addingTimeInterval(-retention)
        var loaded: [UsageSnapshot] = []
        var dropped = 0
        for line in data.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
            guard let snapshot = try? decoder.decode(UsageSnapshot.self, from: Data(line)) else {
                dropped += 1
                continue
            }
            if snapshot.fetchedAt >= cutoff {
                loaded.append(snapshot)
            } else {
                dropped += 1
            }
        }
        snapshots = loaded
        if dropped > 0 {
            rewrite()
        }
    }

    /// Stores the snapshot unless nothing changed since the last stored point for that account
    /// (and that point is less than 30 minutes old). Keeps the file small.
    func append(_ snapshot: UsageSnapshot, now: Date = Date()) {
        if now.timeIntervalSince(prunedAt) >= 86_400 { prune(now: now) }
        if let last = snapshots.last(where: { $0.accountId == snapshot.accountId }) {
            let sameValues = last.windows.map { ($0.id, $0.utilization) }.elementsEqual(
                snapshot.windows.map { ($0.id, $0.utilization) },
                by: { $0.0 == $1.0 && $0.1 == $1.1 }
            )
            if sameValues, snapshot.fetchedAt.timeIntervalSince(last.fetchedAt) < 30 * 60 {
                return
            }
        }
        snapshots.append(snapshot)
        guard let url, let data = try? encoder.encode(snapshot) else { return }
        var line = data
        line.append(UInt8(ascii: "\n"))
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            PrivateFile.restrict(handle)
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? PrivateFile.replace(url, with: line)
        }
    }

    /// Replaces the in-memory history without touching the file (demo mode).
    func seed(_ snapshots: [UsageSnapshot]) {
        self.snapshots = snapshots.sorted { $0.fetchedAt < $1.fetchedAt }
    }

    func snapshots(for accountId: UUID, since: Date) -> [UsageSnapshot] {
        snapshots.filter { $0.accountId == accountId && $0.fetchedAt >= since }
    }

    func removeAll(for accountId: UUID) {
        snapshots.removeAll { $0.accountId == accountId }
        rewrite()
    }

    private func prune(now: Date) {
        prunedAt = now
        let cutoff = now.addingTimeInterval(-retention)
        let count = snapshots.count
        snapshots.removeAll { $0.fetchedAt < cutoff }
        if snapshots.count < count { rewrite() }
    }

    private func rewrite() {
        guard let url else { return }
        var data = Data()
        for snapshot in snapshots {
            guard let encoded = try? encoder.encode(snapshot) else { continue }
            data.append(encoded)
            data.append(UInt8(ascii: "\n"))
        }
        try? PrivateFile.replace(url, with: data)
    }
}
