import SwiftUI

/// What to do when the token of an account is no longer valid. On this Mac it shows the commands to
/// run, the usual fix first; for a file or a VPS it says where to run them.
@MainActor
struct ReconnectPrompt: View {
    let source: CredentialSource
    let loginEnded: Bool
    /// "Atualizar agora". nil hides it: the account form has "Testar conexão" for that.
    var onRefresh: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let launch = source.launchCommand, let login = source.loginCommand {
                if loginEnded {
                    note("Faça login de novo no Terminal:")
                } else {
                    note("\(CredentialSource.renewalNote) Abrir o claude nesta conta costuma bastar:")
                    CommandRow(command: launch)
                    note("Se não bastar, faça login de novo:")
                }
                CommandRow(command: login)
            } else {
                note(source.reconnectHint(loginEnded: loginEnded))
                    .textSelection(.enabled)
            }
            if let onRefresh {
                Button("Atualizar agora", action: onRefresh)
                    .controlSize(.small)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
