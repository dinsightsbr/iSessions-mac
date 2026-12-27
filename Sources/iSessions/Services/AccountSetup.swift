import Foundation

/// What the account form suggests and checks.
enum AccountSetup {
    /// First free `~/.claude-N` (N ≥ 2) that no account uses and that does not exist on disk.
    static func nextConfigDir(
        usedDirs: [String],
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: ($0 as NSString).expandingTildeInPath) }
    ) -> String {
        let used = Set(usedDirs.map { ($0 as NSString).expandingTildeInPath })
        var number = 2
        while true {
            let candidate = "~/.claude-\(number)"
            if !used.contains((candidate as NSString).expandingTildeInPath), !exists(candidate) { return candidate }
            number += 1
        }
    }

    /// The port typed in the form; nil when the field is blank. What is not a number becomes 0, which
    /// `CredentialSource.check` refuses, instead of being dropped without a word.
    static func port(_ text: String) -> Int? {
        text.nilIfEmpty.map { Int($0) ?? 0 }
    }

    /// "ana · Acme" for an organization account, "ana" for the personal one.
    static func suggestedName(for profile: AccountProfile?) -> String? {
        let local = profile?.email?.split(separator: "@").first.map(String.init)
        let personal = profile?.email.map { "\($0)'s Organization" }
        let organization = profile?.organizationName?.nilIfEmpty.flatMap { $0 == personal ? nil : $0 }
        let parts = [local, organization].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// An account already showing the same e-mail in the same organization.
    static func duplicate(of profile: AccountProfile?, in accounts: [Account]) -> Account? {
        guard let email = profile?.email?.lowercased(), !email.isEmpty else { return nil }
        return accounts.first {
            $0.profile?.email?.lowercased() == email
                && $0.profile?.organizationName == profile?.organizationName
        }
    }
}
