import Foundation

/// Identifier and version of the app. The version lives only in `Info.plist`.
enum AppInfo {
    static let identifier = "br.dinsights.isessions"

    static let version = version(in: Bundle.main.infoDictionary)

    static let userAgent = "iSessions/\(version) (+https://github.com/dinsightsbr/iSessions-mac)"

    /// "dev" when there is no `.app` around the executable (`swift run`), and so no Info.plist.
    static func version(in info: [String: Any]?) -> String {
        (info?["CFBundleShortVersionString"] as? String)?.nilIfEmpty ?? "dev"
    }
}
