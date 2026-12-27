import SwiftUI
import AppKit

/// Panel title and overall state ("iSessions / 5 contas · todas conectadas"), like "Foco / Ativado"
/// in Control Center, plus the refresh button and the actions menu.
@MainActor
struct HeaderView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let summary = store.headerSummary
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("iSessions")
                    .font(.system(size: 13, weight: .semibold))
                Text(summary.text)
                    .font(.system(size: 11))
                    .foregroundStyle(summary.needsAttention ? Theme.warning : Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                Task { await store.refreshAll(force: true) }
            } label: {
                ZStack {
                    if store.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshing)
            .help("Atualizar todas as contas")

            Menu {
                Button("Atualizar todas as contas") {
                    Task { await store.refreshAll(force: true) }
                }
                Button("Gerenciar contas…") { store.tab = .accounts }
                Divider()
                Button("Abrir pasta de dados") {
                    NSWorkspace.shared.open(AppPaths.supportDirectory)
                }
                Divider()
                Button("Sair do iSessions") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Mais ações")
        }
    }
}
