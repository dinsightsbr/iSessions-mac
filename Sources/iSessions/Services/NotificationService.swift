import Foundation
import UserNotifications

/// Local notifications when a window crosses 80% / 95%. Only works when running as a .app bundle
/// (UNUserNotificationCenter crashes for a bare executable started with `swift run`).
final class NotificationService {
    static let thresholds: [Double] = [80, 95]

    private var sent = Set<String>()

    var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    func requestAuthorization() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error {
                Log.app.error("Notificações: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func evaluate(account: Account, snapshot: UsageSnapshot) {
        guard isAvailable else { return }
        for window in snapshot.primaryWindows {
            let crossed = Self.thresholds.filter { window.utilization >= $0 }
            guard let highest = crossed.max() else { continue }
            let cycle = window.resetsAt.map { String(Int($0.timeIntervalSince1970)) } ?? "none"
            var shouldPost = false
            for threshold in crossed {
                let key = "\(account.id.uuidString)|\(window.id)|\(cycle)|\(Int(threshold))"
                if !sent.contains(key) {
                    sent.insert(key)
                    if threshold == highest { shouldPost = true }
                }
            }
            guard shouldPost else { continue }

            let content = UNMutableNotificationContent()
            content.title = "\(account.name): \(window.label) em \(window.utilization.percentText)"
            if let resetsAt = window.resetsAt {
                content.body = "Reseta \(LocalTime.dayTime(resetsAt)), \(LocalTime.countdown(to: resetsAt))."
            } else {
                content.body = "Limite quase esgotado."
            }
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "\(account.id.uuidString)-\(window.id)-\(Int(highest))-\(cycle)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request) { error in
                if let error {
                    Log.app.error("Notificação falhou: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }
}
