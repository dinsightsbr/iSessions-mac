import SwiftUI

/// Shown while accounts.json had something the app could not read when it opened
/// (`AccountStore.save` makes the copy).
struct UnreadableAccountsNotice: View {
    var body: some View {
        Label(
            "Parte das contas salvas não pôde ser lida e não aparece aqui. Antes de gravar por cima, o app guarda uma cópia na pasta de dados: accounts.json.invalid.",
            systemImage: "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(Theme.warning)
        .fixedSize(horizontal: false, vertical: true)
    }
}
