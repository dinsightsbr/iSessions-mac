import SwiftUI

/// The one place that says when the data was refreshed (the rows do not repeat it).
struct FooterView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 5) {
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.mini)
                Text("Atualizando…")
            } else if let last = store.lastRefreshAt {
                Text("Atualizado \(LocalTime.ago(last, now: store.now))")
            } else {
                Text("Ainda não atualizado")
            }
            Spacer()
            if let next = store.nextRefreshAt {
                Text("Próxima \(LocalTime.countdown(to: next, from: store.now))")
                    .monospacedDigit()
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}
