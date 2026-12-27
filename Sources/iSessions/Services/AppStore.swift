import Foundation
import Combine
import ServiceManagement

/// Single source of truth for the UI and the status item. Main-actor only.
@MainActor
final class AppStore: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case all, summary, history, accounts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .summary: return "Resumo"
            case .all: return "Todas"
            case .history: return "Histórico"
            case .accounts: return "Contas"
            }
        }

        var symbolName: String {
            switch self {
            case .summary: return "gauge.with.dots.needle.33percent"
            case .all: return "square.grid.2x2"
            case .history: return "chart.xyaxis.line"
            case .accounts: return "person.2"
            }
        }
    }

    enum StatusStyle: String, CaseIterable, Identifiable {
        case sessionAndWeekly, sessionOnly, iconOnly

        var id: String { rawValue }

        var title: String {
            switch self {
            case .sessionAndWeekly: return "5h e semanal"
            case .sessionOnly: return "Só sessão (5h)"
            case .iconOnly: return "Só ícone"
            }
        }
    }

    enum Appearance: String, CaseIterable, Identifiable {
        case dark, system

        var id: String { rawValue }

        var title: String {
            switch self {
            case .dark: return "Escuro"
            case .system: return "Sistema"
            }
        }
    }

    private enum Keys {
        static let pollInterval = "pollIntervalMinutes"
        static let selectedAccount = "selectedAccountId"
        static let statusStyle = "statusStyle"
        static let appearance = "appearance"
        static let notifications = "notificationsEnabled"
        static let showName = "showAccountNameInStatus"
    }

    // MARK: Published state

    @Published private(set) var accounts: [Account] = []
    @Published private(set) var states: [UUID: ConnectionState] = [:]
    @Published private(set) var snapshots: [UUID: UsageSnapshot] = [:]
    /// accounts.json had something the app could not read, so an account may be missing.
    @Published private(set) var someAccountsUnreadable = false
    @Published private(set) var lastRefreshAt: Date?
    @Published private(set) var refreshingCount = 0
    @Published var tab: Tab = .all
    /// True while the Contas tab shows the account form; the panel then reopens on that tab
    /// instead of jumping back to "Todas".
    @Published var accountFormOpen = false
    /// Account whose edit form the Contas tab opens next (the `--edit` development aid).
    @Published var editRequest: UUID?
    /// History tab selection, kept while the app runs.
    @Published var historyRange: HistoryRange = .day
    @Published var historyMetric: HistoryMetric = .session
    @Published var historyAccountId: UUID?
    /// Ticks every 30 s so countdowns and "há X min" stay fresh.
    @Published private(set) var now = Date()

    @Published var selectedAccountId: UUID? {
        didSet { defaults.set(selectedAccountId?.uuidString, forKey: Keys.selectedAccount) }
    }

    @Published var pollIntervalMinutes: Int {
        didSet {
            defaults.set(pollIntervalMinutes, forKey: Keys.pollInterval)
            schedulePolling()
        }
    }

    @Published var statusStyle: StatusStyle {
        didSet { defaults.set(statusStyle.rawValue, forKey: Keys.statusStyle) }
    }

    @Published var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: Keys.notifications)
            if notificationsEnabled { notifier.requestAuthorization() }
        }
    }

    @Published var showAccountNameInStatus: Bool {
        didSet { defaults.set(showAccountNameInStatus, forKey: Keys.showName) }
    }

    // MARK: Dependencies

    let history: HistoryStore
    /// Demo mode (`--demo`): five sample accounts, no network, nothing written to disk or to the
    /// real preferences. Used to check the layout and for screenshots.
    let isDemo: Bool
    private let fetcher: AccountFetcher
    /// Where accounts.json and history.jsonl live; nil in the demo, which has no files.
    private let dataFolder: URL?
    private let notifier = NotificationService()
    private let defaults: UserDefaults

    private var pollTimer: Timer?
    private var clockTimer: Timer?
    private var inFlight = Set<UUID>()
    private var retryNotBefore: [UUID: Date] = [:]
    private var profileFetchedAt: [UUID: Date] = [:]

    // MARK: Init / lifecycle

    /// The tests replace the network, the data folder and the preferences.
    init(
        demo: Bool = false,
        fetcher: AccountFetcher = AccountFetcher(),
        dataFolder: URL? = nil,
        defaults: UserDefaults? = nil
    ) {
        isDemo = demo
        self.fetcher = fetcher
        let folder = demo ? nil : (dataFolder ?? AppPaths.supportDirectory)
        self.dataFolder = folder
        let defaults = defaults ?? (demo ? UserDefaults(suiteName: AppInfo.identifier + ".demo") : nil) ?? .standard
        self.defaults = defaults
        history = HistoryStore(url: folder.map(AppPaths.historyFile(in:)))
        let interval = defaults.integer(forKey: Keys.pollInterval)
        pollIntervalMinutes = interval == 0 ? 5 : max(2, min(60, interval))
        statusStyle = StatusStyle(rawValue: defaults.string(forKey: Keys.statusStyle) ?? "") ?? .sessionAndWeekly
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        notificationsEnabled = defaults.object(forKey: Keys.notifications) as? Bool ?? true
        showAccountNameInStatus = defaults.bool(forKey: Keys.showName)
        selectedAccountId = defaults.string(forKey: Keys.selectedAccount).flatMap(UUID.init(uuidString:))
    }

    func start() {
        guard let dataFolder else {
            startDemo()
            return
        }
        let saved = AccountStore.load(from: AppPaths.accountsFile(in: dataFolder))
        accounts = saved.accounts
        someAccountsUnreadable = !saved.isComplete
        history.load()
        if selectedAccountId == nil || !accounts.contains(where: { $0.id == selectedAccountId }) {
            selectedAccountId = accounts.first?.id
        }
        for account in accounts {
            states[account.id] = .idle
        }
        if notificationsEnabled { notifier.requestAuthorization() }
        schedulePolling()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
        if let clockTimer { RunLoop.main.add(clockTimer, forMode: .common) }
        Task { await refreshAll() }
    }

    func stop() {
        pollTimer?.invalidate()
        clockTimer?.invalidate()
        pollTimer = nil
        clockTimer = nil
    }

    private func schedulePolling() {
        pollTimer?.invalidate()
        let interval = TimeInterval(pollIntervalMinutes * 60)
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshAll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    // MARK: Derived state

    var selectedAccount: Account? {
        guard let id = selectedAccountId else { return nil }
        return accounts.first { $0.id == id }
    }

    var selectedSnapshot: UsageSnapshot? {
        selectedAccountId.flatMap { snapshots[$0] }
    }

    var selectedState: ConnectionState {
        selectedAccountId.flatMap { states[$0] } ?? .idle
    }

    var isRefreshing: Bool { refreshingCount > 0 }

    /// Which account to use now (nil with a single account).
    var advice: Advice? {
        AccountAdvisor.advice(accounts: accounts, snapshots: snapshots, states: states, now: now)
    }

    /// Pace of one window of an account, measured when its snapshot was taken.
    func pace(for account: Account, window: UsageWindow) -> Pace? {
        guard let snapshot = snapshots[account.id], let reset = window.resetsAt, reset > now else { return nil }
        let measuredAt = snapshot.fetchedAt
        let since = measuredAt.addingTimeInterval(-PaceEstimator.recentSpan(for: window.kind) - 60)
        let samples = history.snapshots(for: account.id, since: since).compactMap { earlier in
            earlier.window(id: window.id).map { (earlier.fetchedAt, $0.utilization) }
        }
        return PaceEstimator.pace(for: window, samples: samples, now: measuredAt)
    }

    /// End of the history charts: now, or the newest snapshot if the clock has not ticked since.
    var historyEnd: Date {
        max(now, snapshots.values.map(\.fetchedAt).max() ?? now)
    }

    var nextRefreshAt: Date? {
        pollTimer?.fireDate
    }

    func state(for account: Account) -> ConnectionState {
        states[account.id] ?? .idle
    }

    func snapshot(for account: Account) -> UsageSnapshot? {
        snapshots[account.id]
    }

    /// Text shown next to the menu-bar icon. "Só ícone" has none: the symbol already says when
    /// something needs attention.
    var statusItemTitle: String {
        guard let account = selectedAccount, statusStyle != .iconOnly else { return "" }
        let prefix = showAccountNameInStatus ? String(account.name.prefix(12)) + " " : ""
        let state = states[account.id] ?? .idle
        if case .needsReconnect = state { return prefix + "reconectar" }
        guard let snapshot = snapshots[account.id] else {
            if case .error = state { return prefix + "!" }
            return prefix + "…"
        }
        switch statusStyle {
        case .iconOnly:
            return ""
        case .sessionOnly:
            guard let session = snapshot.session else { return prefix + "–" }
            return prefix + session.sessionStatusText(now: now)
        case .sessionAndWeekly:
            var parts: [String] = []
            if let session = snapshot.session { parts.append(session.sessionStatusText(now: now)) }
            if let weekly = snapshot.weekly { parts.append("7d " + weekly.utilization.percentText) }
            if parts.isEmpty, let any = snapshot.mostUsed {
                parts.append(any.shortLabel + " " + any.utilization.percentText)
            }
            return prefix + parts.joined(separator: " · ")
        }
    }

    /// Hover text for the menu-bar item.
    var statusItemTooltip: String {
        guard let account = selectedAccount else { return "iSessions — nenhuma conta" }
        var lines = ["\(account.name) · \(account.subtitle)"]
        if let snapshot = snapshots[account.id] {
            for window in snapshot.windows {
                var line = "\(window.label): \(window.utilization.percentText)"
                if let reset = window.resetsAt {
                    line += " · reseta \(LocalTime.dayTime(reset, now: now))"
                }
                lines.append(line)
                if let pace = pace(for: account, window: window) {
                    lines.append("   " + pace.sentence(kind: window.kind, now: now))
                }
            }
            lines.append("Atualizado \(LocalTime.ago(snapshot.fetchedAt, now: now))")
        } else {
            lines.append((states[account.id] ?? .idle).label)
        }
        return lines.joined(separator: "\n")
    }

    /// The window that should drive the menu-bar colour.
    var statusItemSeverity: UsageWindow? {
        selectedSnapshot?.mostUsed
    }

    // MARK: Refresh

    func refreshAll(force: Bool = false) async {
        let ids = accounts.filter { $0.isEnabled }.map { $0.id }
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask { [weak self] in
                    await self?.refresh(accountId: id, force: force)
                }
            }
        }
    }

    func refresh(accountId: UUID, force: Bool = false) async {
        guard !isDemo else { return }
        guard let account = accounts.first(where: { $0.id == accountId }), account.isEnabled else { return }
        guard !inFlight.contains(accountId) else { return }
        if !force, let notBefore = retryNotBefore[accountId], notBefore > Date() { return }

        let profileAge = profileFetchedAt[accountId].map { Date().timeIntervalSince($0) } ?? .infinity
        let wantProfile = force || account.profile == nil || profileAge > 6 * 3600

        inFlight.insert(accountId)
        refreshingCount += 1
        // An account waiting for Claude Code keeps that state while it is read again, so the
        // command to run does not blink away every poll and every time the panel opens.
        if states[accountId]?.needsLogin != true { states[accountId] = .refreshing }
        let outcome: Result<FetchResult, Error>
        do {
            outcome = .success(try await fetcher.fetch(account: account, wantProfile: wantProfile))
        } catch {
            outcome = .failure(error)
        }
        inFlight.remove(accountId)
        refreshingCount -= 1

        // The account may have been removed, or pointed at another login, while it was being read.
        guard let current = accounts.first(where: { $0.id == accountId }) else { return }
        guard current.source == account.source else {
            await refresh(accountId: accountId, force: true)
            return
        }

        do {
            let result = try outcome.get()
            snapshots[accountId] = result.snapshot
            states[accountId] = .connected
            retryNotBefore[accountId] = nil
            lastRefreshAt = Date()
            history.append(result.snapshot)
            if let profile = result.profile {
                // Without a fresh one, the next refresh asks again.
                profileFetchedAt[accountId] = result.profileIsFresh ? Date() : nil
                if let index = accounts.firstIndex(where: { $0.id == accountId }) {
                    accounts[index].profile = profile
                    persistAccounts()
                }
            }
            if notificationsEnabled {
                notifier.evaluate(account: account, snapshot: result.snapshot)
            }
        } catch let error as FetchError {
            states[accountId] = error.connectionState
            if case .api(.rateLimited(let retryAfter)) = error {
                retryNotBefore[accountId] = Date().addingTimeInterval(retryAfter ?? 300)
            }
            Log.app.error("\(account.name, privacy: .private): \(error.localizedDescription, privacy: .private)")
        } catch {
            states[accountId] = .error(error.localizedDescription)
            Log.app.error("\(account.name, privacy: .private): \(error.localizedDescription, privacy: .private)")
        }
    }

    /// "Atualizar agora" next to the command that reconnects an account; nil for a paused one,
    /// which is never read.
    func refreshAction(for account: Account) -> (() -> Void)? {
        guard account.isEnabled else { return nil }
        return { Task { await self.refresh(accountId: account.id, force: true) } }
    }

    /// Used by the add/edit form. Does not touch stored state.
    func testConnection(_ draft: Account) async -> Result<FetchResult, Error> {
        // The demo never reads a real login: its screenshots must not show anyone's e-mail.
        if isDemo { return .failure(DemoError.noConnection) }
        do {
            return .success(try await fetcher.fetch(account: draft, wantProfile: true))
        } catch {
            return .failure(error)
        }
    }

    // MARK: Account CRUD

    /// "Adicionar" and "Salvar" in the form. Throws, and saves nothing, when the source has a value
    /// the app refuses to use.
    func save(_ account: Account) throws {
        try account.source.check()
        if accounts.contains(where: { $0.id == account.id }) {
            updateAccount(account)
        } else {
            addAccount(account)
        }
    }

    func addAccount(_ account: Account) {
        accounts.append(account)
        states[account.id] = .idle
        persistAccounts()
        if selectedAccountId == nil { selectedAccountId = account.id }
        Task { await refresh(accountId: account.id, force: true) }
    }

    func updateAccount(_ account: Account) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let sourceChanged = accounts[index].source != account.source
        accounts[index] = account
        if sourceChanged {
            // The e-mail, the plan and the limits on screen belong to the login it had before.
            accounts[index].profile = nil
            states[account.id] = .idle
            snapshots[account.id] = nil
            retryNotBefore[account.id] = nil
            profileFetchedAt[account.id] = nil
        }
        persistAccounts()
        if sourceChanged || account.isEnabled {
            Task { await refresh(accountId: account.id, force: true) }
        }
    }

    func removeAccount(id: UUID) {
        accounts.removeAll { $0.id == id }
        states[id] = nil
        snapshots[id] = nil
        retryNotBefore[id] = nil
        profileFetchedAt[id] = nil
        history.removeAll(for: id)
        persistAccounts()
        if selectedAccountId == id { selectedAccountId = accounts.first?.id }
    }

    func select(_ accountId: UUID) {
        selectedAccountId = accountId
    }

    /// Folder the form suggests for the login of one more account.
    func nextConfigDir() -> String {
        AccountSetup.nextConfigDir(usedDirs: accounts.compactMap { account in
            if case .local(let dir) = account.source { return dir }
            return nil
        })
    }

    private func persistAccounts() {
        guard let dataFolder else { return }
        AccountStore.save(accounts, to: AppPaths.accountsFile(in: dataFolder))
    }

    // MARK: Demo

    private func startDemo() {
        let demo = DemoData.make(now: Date())
        accounts = demo.accounts
        snapshots = demo.snapshots
        for account in accounts {
            states[account.id] = account.isEnabled ? .connected : .idle
        }
        history.seed(demo.history)
        selectedAccountId = demo.accounts.dropFirst().first?.id
        lastRefreshAt = Date().addingTimeInterval(-40)
        schedulePolling()
    }

    /// `--demo --expired-login N`: account N shows the expired-login state, to check that layout.
    func showExpiredLoginInDemo(accountIndex: Int) {
        guard isDemo, accounts.indices.contains(accountIndex) else { return }
        states[accounts[accountIndex].id] = FetchError.tokenExpired.connectionState
    }

    // MARK: Header

    /// "5 contas · todas conectadas", "3 contas · 1 para reconectar". A refresh in progress keeps
    /// the last known state, so the subtitle does not flicker every polling cycle.
    var headerSummary: (text: String, needsAttention: Bool) {
        let total = accounts.count
        guard total > 0 else { return ("Nenhuma conta", false) }
        let base = total == 1 ? "1 conta" : "\(total) contas"
        let reconnect = accounts.filter { account in
            if case .needsReconnect = states[account.id] { return true }
            return false
        }.count
        if reconnect > 0 { return ("\(base) · \(reconnect) para reconectar", true) }
        let failing = accounts.filter { account in
            if case .error = states[account.id] { return true }
            return false
        }.count
        if failing > 0 { return ("\(base) · \(failing) com erro", true) }
        let paused = accounts.filter { !$0.isEnabled }.count
        if paused > 0 { return ("\(base) · \(paused) pausada\(paused == 1 ? "" : "s")", false) }
        let allReporting = accounts.allSatisfy { states[$0.id]?.isHealthy == true || snapshots[$0.id] != nil }
        guard allReporting else { return (base, false) }
        return ("\(base) · " + (total == 1 ? "conectada" : "todas conectadas"), false)
    }

    // MARK: Launch at login

    var launchAtLoginAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var launchAtLogin: Bool {
        guard launchAtLoginAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard launchAtLoginAvailable else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Log.app.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
        objectWillChange.send()
    }
}
