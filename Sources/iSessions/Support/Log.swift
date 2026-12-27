import Foundation
import os

/// Account names, hosts, paths and API answers go to the log with `privacy: .private`.
enum Log {
    static let app = Logger(subsystem: AppInfo.identifier, category: "app")
    static let credentials = Logger(subsystem: AppInfo.identifier, category: "credentials")
}
