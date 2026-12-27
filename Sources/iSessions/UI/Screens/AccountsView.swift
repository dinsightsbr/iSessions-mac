import SwiftUI
import AppKit

/// "Contas": add / edit / remove accounts, plus app settings.
struct AccountsView: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: Account?
    @State private var showingForm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showingForm {
                AccountForm(existing: editing) {
                    showingForm = false
                    editing = nil
                }
            } else {
                Button {
                    editing = nil
                    showingForm = true
                } label: {
                    Label("Adicionar conta", systemImage: "person.crop.circle.badge.plus")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .help("Usa um login que o Claude Code já fez: neste Mac, em um arquivo ou por SSH")

                if store.someAccountsUnreadable {
                    UnreadableAccountsNotice()
                }

                if store.accounts.isEmpty {
                    Text("Nenhuma conta ainda. O app lê as credenciais que o Claude Code criou neste Mac, em um arquivo ou em uma VPS via SSH.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach(store.accounts) { account in
                    AccountRow(account: account, state: store.state(for: account)) {
                        editing = account
                        showingForm = true
                    }
                }

                SettingsSection()
            }
        }
        .onChange(of: showingForm) { _, open in store.accountFormOpen = open }
        .onDisappear { store.accountFormOpen = false }
        .onAppear(perform: openRequestedForm)
        .onChange(of: store.editRequest) { _, _ in openRequestedForm() }
    }

    private func openRequestedForm() {
        guard let id = store.editRequest else { return }
        store.editRequest = nil
        guard let account = store.accounts.first(where: { $0.id == id }) else { return }
        editing = account
        showingForm = true
    }
}

@MainActor
struct AccountRow: View {
    @EnvironmentObject var store: AppStore
    let account: Account
    let state: ConnectionState
    let onEdit: () -> Void
    @State private var confirmingRemoval = false

    var body: some View {
        CardView(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: account.source.symbolName)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(account.name)
                            .font(.subheadline.weight(.semibold))
                        Text("\(account.source.kindLabel) · \(account.source.summary)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    StatusDot(state: state)
                }

                if let detail = state.detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                if state.needsLogin {
                    ReconnectPrompt(
                        source: account.source,
                        loginEnded: state.loginEnded,
                        onRefresh: store.refreshAction(for: account)
                    )
                }

                HStack(spacing: 12) {
                    Toggle("Ativa", isOn: Binding(
                        get: { account.isEnabled },
                        set: { newValue in
                            var updated = account
                            updated.isEnabled = newValue
                            store.updateAccount(updated)
                        }
                    ))
                    Spacer()
                    Button("Editar", action: onEdit)
                    if confirmingRemoval {
                        Button("Confirmar") {
                            store.removeAccount(id: account.id)
                        }
                        .foregroundStyle(Theme.critical)
                        Button("Não") { confirmingRemoval = false }
                    } else {
                        Button("Remover") { confirmingRemoval = true }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.caption)
            }
        }
    }
}

@MainActor
struct AccountForm: View {
    enum SourceKind: String, CaseIterable, Identifiable {
        case local = "Este Mac"
        case file = "Arquivo"
        case ssh = "SSH (VPS)"

        var id: String { rawValue }
    }

    @EnvironmentObject var store: AppStore
    let existing: Account?
    let onDone: () -> Void

    @State private var name: String
    @State private var kind: SourceKind
    @State private var configDir: String
    @State private var filePath: String
    @State private var host: String
    @State private var user: String
    @State private var port: String
    @State private var remotePath: String
    /// Folder for one more login. Chosen once: after the person signs in there it exists, and the
    /// command on screen must not move on to the next one.
    @State private var suggestedDir: String?
    @State private var testing = false
    @State private var testMessage: String?
    /// How the last test left the connection.
    @State private var testState = ConnectionState.idle
    /// Name of the account that already shows the login just tested.
    @State private var duplicateName: String?

    init(existing: Account?, onDone: @escaping () -> Void) {
        self.existing = existing
        self.onDone = onDone
        _name = State(initialValue: existing?.name ?? "")

        var kind: SourceKind = .local
        var configDir = ""
        var filePath = ""
        var host = ""
        var user = ""
        var port = ""
        var remotePath = CredentialSource.defaultRemotePath
        if let source = existing?.source {
            switch source {
            case .local(let dir):
                kind = .local
                configDir = dir ?? ""
            case .file(let path):
                kind = .file
                filePath = path
            case .ssh(let sshHost, let sshUser, let sshPort, let path):
                kind = .ssh
                host = sshHost
                user = sshUser ?? ""
                port = sshPort.map(String.init) ?? ""
                remotePath = path
            }
        }
        _kind = State(initialValue: kind)
        _configDir = State(initialValue: configDir)
        _filePath = State(initialValue: filePath)
        _host = State(initialValue: host)
        _user = State(initialValue: user)
        _port = State(initialValue: port)
        _remotePath = State(initialValue: remotePath)
    }

    private var draftSource: CredentialSource? {
        switch kind {
        case .local:
            return .local(configDir: CredentialSource.normalizedConfigDir(configDir))
        case .file:
            guard let path = filePath.nilIfEmpty else { return nil }
            return .file(path: path)
        case .ssh:
            guard let hostValue = host.nilIfEmpty else { return nil }
            return .ssh(
                host: hostValue,
                user: user.nilIfEmpty,
                port: AccountSetup.port(port),
                path: remotePath.nilIfEmpty ?? CredentialSource.defaultRemotePath
            )
        }
    }

    private func account(named accountName: String) -> Account? {
        guard let source = draftSource else { return nil }
        return Account(
            id: existing?.id ?? UUID(),
            name: accountName,
            source: source,
            isEnabled: existing?.isEnabled ?? true,
            createdAt: existing?.createdAt ?? Date(),
            profile: source == existing?.source ? existing?.profile : nil
        )
    }

    private var draft: Account? {
        name.nilIfEmpty.flatMap(account(named:))
    }

    /// What the last test found or, before any test, the state of the saved account while the form
    /// still points at the same login.
    private var loginState: ConnectionState {
        if testMessage != nil { return testState }
        guard let existing, draftSource == existing.source else { return .idle }
        return store.state(for: existing)
    }

    /// The command that signs in to one more account, in the folder typed or in the next free one.
    /// Hidden when `ReconnectPrompt` already shows the same command for the folder typed.
    private var loginCommand: String? {
        let typed = CredentialSource.normalizedConfigDir(configDir)
        if loginState.needsLogin, typed != nil { return nil }
        return (typed ?? suggestedDir).flatMap { ClaudeCommand.login(configDir: $0) }
    }

    var body: some View {
        CardView {
            VStack(alignment: .leading, spacing: 10) {
                Text(existing == nil ? "Nova conta" : "Editar conta")
                    .font(.headline)

                TextField("Nome (ex.: Pessoal, Trabalho)", text: $name)
                    .textFieldStyle(.roundedBorder)

                Picker("Origem", selection: $kind) {
                    ForEach(SourceKind.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch kind {
                case .local:
                    TextField("Pasta do Claude Code (vazio = ~/.claude)", text: $configDir)
                        .textFieldStyle(.roundedBorder)
                    Text("Sem pasta, usa o login atual do Claude Code." + (loginCommand != nil ? " Para outra conta, rode este comando no Terminal e informe a pasta acima:" : ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let loginCommand {
                        CommandRow(command: loginCommand)
                    }
                case .file:
                    TextField("Caminho do credentials.json", text: $filePath)
                        .textFieldStyle(.roundedBorder)
                    Text("Qualquer arquivo com o objeto claudeAiOauth gerado por um login do Claude Code.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .ssh:
                    TextField("Host ou alias do ~/.ssh/config", text: $host)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField("Usuário (opcional)", text: $user)
                            .textFieldStyle(.roundedBorder)
                        TextField("Porta", text: $port)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                    }
                    TextField("Caminho remoto", text: $remotePath)
                        .textFieldStyle(.roundedBorder)
                    Text("Usa a chave SSH do ssh-agent (modo batch, sem senha). Se o host for novo, conecte uma vez pelo Terminal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let message = testMessage ?? (loginState.needsLogin ? loginState.detail : nil) {
                    Label(message, systemImage: loginState.symbolName)
                        .font(.caption)
                        .foregroundStyle(Theme.color(for: loginState))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let duplicateName {
                    Label(
                        "Essa conta já está cadastrada como “\(duplicateName)”."
                            + (kind == .local ? " Se queria outra, informe a pasta em que você fez login com ela." : ""),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if loginState.needsLogin, let draftSource {
                    ReconnectPrompt(source: draftSource, loginEnded: loginState.loginEnded)
                }

                HStack {
                    Button("Testar conexão") {
                        Task { await test() }
                    }
                    .disabled(draftSource == nil || testing)
                    if testing {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                    Button("Cancelar", action: onDone)
                    Button(existing == nil ? "Adicionar" : "Salvar") {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(draft == nil)
                }
            }
        }
        .onAppear {
            if suggestedDir == nil { suggestedDir = store.nextConfigDir() }
        }
        .onChange(of: draftSource) { _, _ in
            // The result on screen was about another login.
            testMessage = nil
            duplicateName = nil
        }
    }

    private func test() async {
        // Works without a name, which can then come from the login itself.
        guard let candidate = account(named: name) else { return }
        testing = true
        defer { testing = false }
        let outcome = await store.testConnection(candidate)
        // The form changed while the test ran.
        guard draftSource == candidate.source else { return }
        switch outcome {
        case .success(let result):
            testState = .connected
            if name.nilIfEmpty == nil { name = AccountSetup.suggestedName(for: result.profile) ?? name }
            let others = store.accounts.filter { $0.id != existing?.id }
            duplicateName = AccountSetup.duplicate(of: result.profile, in: others)?.name
            var parts: [String] = []
            if let plan = result.profile?.planLabel { parts.append(plan) }
            if let email = result.profile?.email { parts.append(email) }
            if let session = result.snapshot.session { parts.append("5h " + session.utilization.percentText) }
            if let weekly = result.snapshot.weekly { parts.append("7d " + weekly.utilization.percentText) }
            testMessage = "Conectado" + (parts.isEmpty ? "" : ": " + parts.joined(separator: " · "))
        case .failure(let error):
            show(error)
        }
    }

    private func save() {
        guard let draft else { return }
        do {
            try store.save(draft)
            onDone()
        } catch {
            show(error)
        }
    }

    private func show(_ error: Error) {
        testState = (error as? FetchError)?.connectionState ?? .error(error.localizedDescription)
        testMessage = error.localizedDescription
        duplicateName = nil
    }
}

@MainActor
struct SettingsSection: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        CardView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ajustes")
                    .font(.headline)

                Stepper(value: $store.pollIntervalMinutes, in: 2...60) {
                    HStack {
                        Text("Atualizar a cada")
                        Spacer()
                        Text("\(store.pollIntervalMinutes) min")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Picker("Barra de menus", selection: $store.statusStyle) {
                    ForEach(AppStore.StatusStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                Toggle("Mostrar nome da conta na barra", isOn: $store.showAccountNameInStatus)
                    .disabled(store.statusStyle == .iconOnly)

                Picker("Aparência", selection: $store.appearance) {
                    ForEach(AppStore.Appearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }

                Toggle("Notificar em 80% e 95%", isOn: $store.notificationsEnabled)

                if store.launchAtLoginAvailable {
                    Toggle("Abrir ao iniciar sessão", isOn: Binding(
                        get: { store.launchAtLogin },
                        set: { store.setLaunchAtLogin($0) }
                    ))
                }

                HStack {
                    Button("Abrir pasta de dados") {
                        NSWorkspace.shared.open(AppPaths.supportDirectory)
                    }
                    Spacer()
                    Text("iSessions \(AppInfo.version)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text("O app só consulta o uso com as credenciais que o Claude Code criou; nunca grava credencial, renova token, faz login nem inferência. A política da Anthropic reserva o OAuth ao uso ordinário do Claude Code, então use por sua conta.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.callout)
        }
    }
}

