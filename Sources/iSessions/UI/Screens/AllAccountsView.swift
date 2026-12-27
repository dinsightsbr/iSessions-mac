import SwiftUI

/// "Todas": every account side by side. One line for who it is (name · e-mail · plan) and one
/// aligned bar per window, so five accounts fit and compare at a glance. On top, which account
/// has the most room right now. Tapping a row makes it the account shown in the menu bar and
/// opens its details.
struct AllAccountsView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 2) {
            if store.someAccountsUnreadable {
                UnreadableAccountsNotice()
                    .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
                    .padding(.bottom, 6)
            }

            if let advice = store.advice {
                AdviceRow(advice: advice)
                    .padding(.bottom, 4)
            }

            if store.accounts.isEmpty {
                EmptyState(
                    icon: "person.2",
                    title: "Nenhuma conta",
                    message: "Adicione uma conta do Claude na aba Contas.",
                    actionTitle: "Adicionar conta"
                ) {
                    store.tab = .accounts
                }
            }

            ForEach(store.accounts) { account in
                let snapshot = store.snapshot(for: account)
                let state = store.state(for: account)
                CompareRow(
                    account: account,
                    isSelected: account.id == store.selectedAccountId,
                    state: state,
                    snapshot: snapshot,
                    paces: paces(for: account, snapshot: snapshot),
                    now: store.now
                )
                .onTapGesture {
                    store.select(account.id)
                    withAnimation(.easeOut(duration: 0.15)) {
                        store.tab = .summary
                    }
                }
            }
        }
    }

    private func paces(for account: Account, snapshot: UsageSnapshot?) -> [String: Pace] {
        var result: [String: Pace] = [:]
        for window in snapshot?.comparisonWindows ?? [] {
            result[window.id] = store.pace(for: account, window: window)
        }
        return result
    }
}

struct CompareRow: View {
    let account: Account
    let isSelected: Bool
    let state: ConnectionState
    let snapshot: UsageSnapshot?
    let paces: [String: Pace]
    let now: Date

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            identity

            if !account.isEnabled {
                note("Pausada", color: .secondary)
            } else if let snapshot, !snapshot.comparisonWindows.isEmpty {
                if state.needsAttention, let detail = state.detail {
                    stateNote(detail)
                }
                ForEach(snapshot.comparisonWindows) { window in
                    WindowLine(window: window, pace: paces[window.id], now: now)
                }
                .opacity(state.needsAttention ? 0.5 : 1)
            } else if let detail = state.detail {
                stateNote(detail)
            } else {
                note(state == .refreshing ? "Consultando limites…" : "Sem dados ainda", color: .secondary)
            }
        }
        .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isSelected ? Theme.selectedFill : (hovering ? Theme.hoverFill : Color.clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(isSelected ? "Conta exibida na barra de menus" : "Mostrar esta conta na barra de menus")
    }

    private var identity: some View {
        HStack(spacing: 6) {
            Text(account.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .layoutPriority(2)
            if let email = account.profile?.email?.nilIfEmpty {
                Text(email)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            if let plan = account.profile?.planShort {
                Text(plan)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
            StatusDot(state: state)
        }
        .help(account.subtitle)
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// With the command that reconnects an account of this Mac. Accounts on a file or a VPS show
    /// what to do in their Resumo.
    private func stateNote(_ detail: String) -> some View {
        HStack(spacing: 8) {
            note(detail, color: Theme.color(for: state))
                .help(detail)
            if state.needsLogin, let command = account.source.reconnectCommand(loginEnded: state.loginEnded) {
                Spacer(minLength: 0)
                CopyButton(text: command, title: "Copiar comando")
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .controlSize(.mini)
                    .help("Copia: \(command)\n\n\(account.source.reconnectHint(loginEnded: state.loginEnded))")
            }
        }
    }
}

/// Right column of a `WindowLine`: always the real reset. Orange when the current pace reaches
/// the limit before it; while the pointer is on the line, that forecast ("100% seg 21:55")
/// takes its place.
struct ResetColumn: Equatable {
    let text: String
    let warns: Bool

    init(window: UsageWindow, pace: Pace?, now: Date, hovering: Bool) {
        let forecast = pace?.limitColumnText(now: now)
        let reset = window.resetsAt.map { LocalTime.dayTime($0, now: now) } ?? "—"
        warns = forecast != nil
        text = hovering ? (forecast ?? reset) : reset
    }
}

/// "5h ▬▬▬▭▭ 50% hoje 15:20", with fixed columns so bars line up across accounts. The light part
/// of the bar is where the window lands at reset at the current pace; when that is the limit,
/// the reset turns orange and hovering the line shows when the limit comes (`ResetColumn`).
struct WindowLine: View {
    let window: UsageWindow
    let pace: Pace?
    let now: Date

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Text(window.shortLabel)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 52, alignment: .leading)
            UsageBar(
                fraction: window.clampedFraction,
                color: Theme.color(for: window),
                height: 5,
                projected: pace?.projectedAtReset.map { $0 / 100 }
            )
            Text(window.utilization.percentText)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.valueColor(for: window))
                .frame(width: 36, alignment: .trailing)
            rightColumn
                .lineLimit(1)
                .frame(width: 98, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(helpText)
    }

    private var rightColumn: some View {
        let column = ResetColumn(window: window, pace: pace, now: now, hovering: hovering)
        return Text(column.text)
            .font(.system(size: 11, weight: column.warns ? .medium : .regular).monospacedDigit())
            .foregroundStyle(column.warns ? Theme.warning : Color.secondary)
    }

    private var helpText: String {
        guard let reset = window.resetsAt else { return window.label }
        var lines = ["\(window.label): \(window.utilization.percentText) · reseta \(LocalTime.dayTime(reset, now: now)) (\(LocalTime.countdown(to: reset, from: now)))"]
        if let pace {
            lines.append(pace.sentence(kind: window.kind, now: now))
            if pace.projectedAtReset != nil {
                lines.append("A parte clara da barra mostra onde o limite chega no reset, nesse ritmo.")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// "Usar agora: Estúdio · 87% livre na sessão · 85% na semana", with the two actions that make the
/// advice useful: show that account in the menu bar, copy the command that opens Claude Code on it.
struct AdviceRow: View {
    @EnvironmentObject var store: AppStore
    let advice: Advice

    @State private var copied = false

    var body: some View {
        switch advice {
        case .use(let room):
            useRow(room)
        case .allBlocked(let accountId, let freesAt):
            blockedRow(accountId: accountId, freesAt: freesAt)
        }
    }

    private func useRow(_ room: Headroom) -> some View {
        let account = store.accounts.first { $0.id == room.accountId }
        let isShown = store.selectedAccountId == room.accountId
        return HStack(spacing: 8) {
            Image(systemName: "arrow.right.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("Usar agora:")
                        .foregroundStyle(.secondary)
                    Text(account?.name ?? "—")
                        .fontWeight(.semibold)
                }
                .font(.system(size: 12))
                Text(room.summary(now: store.now))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let command = account?.source.launchCommand {
                roundButton(copied ? "checkmark" : "terminal",
                            help: "Copiar o comando que abre o Claude Code nesta conta:\n\(command)") {
                    Clipboard.copy(command)
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                }
            }
            roundButton(isShown ? "menubar.rectangle" : "menubar.arrow.up.rectangle",
                        help: isShown ? "Já é a conta da barra de menus" : "Mostrar esta conta na barra de menus") {
                store.select(room.accountId)
            }
            .disabled(isShown)
            .opacity(isShown ? 0.45 : 1)
        }
        .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(Theme.accent.opacity(0.10))
        )
        .help("A conta com mais folga agora: o menor entre o que sobra na sessão de 5h e na semana. Se a semana reseta antes de uma sessão nova acabar, ela não conta.")
    }

    private func blockedRow(accountId: UUID, freesAt: Date) -> some View {
        let name = store.accounts.first { $0.id == accountId }?.name ?? "—"
        return HStack(spacing: 8) {
            Image(systemName: "hourglass")
                .font(.system(size: 14))
                .foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 1) {
                Text("Todas as contas no limite")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(name) libera \(LocalTime.dayTime(freesAt, now: store.now)) (\(LocalTime.countdown(to: freesAt, from: store.now)))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(Theme.warning.opacity(0.12))
        )
    }

    private func roundButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
