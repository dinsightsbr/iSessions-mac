import Foundation

/// Text that goes into a shell command line.
enum ShellText {
    private static let plain = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-./@%+,"
    )

    static func singleQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// `text` as it is when no shell gives any of its characters a meaning, single-quoted otherwise.
    static func word(_ text: String) -> String {
        !text.isEmpty && text.unicodeScalars.allSatisfy(plain.contains) ? text : singleQuoted(text)
    }

    /// A path whose leading `~/` or `~name/` stays outside the quotes, so that the shell still
    /// expands it: `~/'minha pasta'`.
    static func path(_ path: String) -> String {
        guard let home = path.range(of: "^~([A-Za-z_][A-Za-z0-9_.-]*)?(/|$)", options: .regularExpression) else {
            return word(path)
        }
        let rest = String(path[home.upperBound...])
        return String(path[home]) + (rest.isEmpty ? "" : word(rest))
    }
}
