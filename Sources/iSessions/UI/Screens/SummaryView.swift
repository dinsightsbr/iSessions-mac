import SwiftUI

/// "Resumo": every limit of one account (the one shown in the menu bar).
struct SummaryView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 8) {
            if let account = store.selectedAccount {
                let state = store.state(for: account)
                AccountPicker(account: account, state: state)
                if !account.isEnabled {
                    EmptyState(
                        icon: "pause.circle",
                        title: "Conta pausada",
                        message: "O app não consulta esta conta enquanto ela está pausada.",
                        actionTitle: "Reativar"
                    ) {
                        var active = account
                        active.isEnabled = true
                        store.updateAccount(active)
                    }
                } else if let detail = bannerDetail(for: state) {
                    StateBanner(state: state, detail: detail, account: account)
                }
                if let snapshot = store.snapshot(for: account) {
                    if snapshot.windows.isEmpty {
                        EmptyState(
                            icon: "questionmark.circle",
                            title: "Sem janelas de limite",
                            message: "A API respondeu, mas não informou nenhuma janela de uso para esta conta."
                        )
                    }
                    ForEach(snapshot.windows) { window in
                        LimitCard(window: window, pace: store.pace(for: account, window: window), now: store.now)
                    }
                    if let extra = snapshot.extraUsage, extra.isEnabled {
                        ExtraUsageCard(extra: extra)
                    }
                } else if account.isEnabled, case .refreshing = state {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Consultando limites…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else if account.isEnabled, !state.needsAttention {
                    EmptyState(
                        icon: "hourglass",
                        title: "Sem dados ainda",
                        message: "A primeira consulta acontece em instantes.",
                        actionTitle: "Atualizar agora"
                    ) {
                        Task { await store.refresh(accountId: account.id, force: true) }
                    }
                }
            } else {
                EmptyState(
                    icon: "person.crop.circle.badge.plus",
                    title: "Nenhuma conta",
                    message: "Adicione uma conta do Claude Code deste Mac, de um arquivo ou de uma VPS via SSH.",
                    actionTitle: "Adicionar conta"
                ) {
                    store.tab = .accounts
                }
            }
        }
    }

    private func bannerDetail(for state: ConnectionState) -> String? {
        switch state {
        case .needsReconnect, .error, .rateLimited:
            return state.detail
        default:
            return nil
        }
    }
}

/// "Trabalho trabalho@example.com ⌃⌄   5x ●": which account the details belong to, and a menu to switch.
@MainActor
struct AccountPicker: View {
    @EnvironmentObject var store: AppStore
    let account: Account
    let state: ConnectionState

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                Picker("Conta", selection: $store.selectedAccountId) {
                    ForEach(store.accounts) { item in
                        Text(item.name).tag(Optional(item.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text(account.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if let email = account.profile?.email?.nilIfEmpty {
                        Text(email)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Trocar a conta exibida")

            Spacer(minLength: 6)

            if let plan = account.profile?.planShort {
                Text(plan)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            StatusDot(state: state)
        }
        .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }
}

struct StateBanner: View {
    @EnvironmentObject var store: AppStore
    let state: ConnectionState
    let detail: String
    let account: Account

    var body: some View {
        let color = Theme.color(for: state)
        CardView(padding: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: state.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if state.needsLogin {
                        ReconnectPrompt(
                            source: account.source,
                            loginEnded: state.loginEnded,
                            onRefresh: store.refreshAction(for: account)
                        )
                        .padding(.top, 2)
                    } else {
                        Button("Tentar de novo") {
                            Task { await store.refresh(accountId: account.id, force: true) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 2)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(color.opacity(0.10))
        )
    }
}

struct LimitCard: View {
    let window: UsageWindow
    let pace: Pace?
    let now: Date

    var body: some View {
        let color = Theme.color(for: window)
        CardView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: window.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(color)
                    Text(window.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if window.isActive {
                        Text("limite ativo")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .help("É este limite que está segurando o uso agora")
                    }
                    Spacer(minLength: 4)
                    Text(window.utilization.percentText)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.valueColor(for: window))
                }

                UsageBar(
                    fraction: window.clampedFraction,
                    color: color,
                    height: 6,
                    projected: pace?.projectedAtReset.map { $0 / 100 }
                )

                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    if let reset = window.resetsAt {
                        Text("Reseta \(LocalTime.dayTime(reset, now: now))")
                        Spacer(minLength: 4)
                        Text(LocalTime.countdown(to: reset, from: now))
                            .monospacedDigit()
                            .fontWeight(.medium)
                    } else {
                        Text("Sem janela ativa no momento")
                        Spacer(minLength: 4)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let pace {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: pace.reachesLimit ? "exclamationmark.triangle.fill" : "speedometer")
                        Text(pace.sentence(kind: window.kind, now: now))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                    .foregroundStyle(pace.reachesLimit ? Theme.warning : Color.secondary)
                    .help("A parte clara da barra mostra onde o limite chega no reset, nesse ritmo.")
                }
            }
        }
    }
}

struct ExtraUsageCard: View {
    let extra: ExtraUsage

    var body: some View {
        CardView(padding: 12) {
            HStack(spacing: 10) {
                Image(systemName: "creditcard")
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Uso extra (crédito)")
                        .font(.subheadline.weight(.semibold))
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private var summary: String {
        let currency = extra.currency ?? "USD"
        switch (extra.used, extra.limit) {
        case let (used?, limit?):
            return String(format: "%.2f de %.2f %@ usados este mês", used, limit, currency)
        case let (used?, nil):
            return String(format: "%.2f %@ usados este mês", used, currency)
        default:
            return "Habilitado"
        }
    }
}
