import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: AppStore?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar only: no Dock icon, no main window.
        NSApp.setActivationPolicy(.accessory)
        // Never drawn in a menu-bar app; it is what gives the panel its keyboard shortcuts.
        NSApp.mainMenu = MainMenu.build()

        let arguments = ProcessInfo.processInfo.arguments
        let store = AppStore(demo: arguments.contains("--demo"))
        self.store = store
        let controller = StatusItemController(store: store)
        statusController = controller

        store.start()
        if let index = Self.value(after: "--expired-login", in: arguments).flatMap(Int.init) {
            store.showExpiredLoginInDemo(accountIndex: index)
        }
        Log.app.info("iSessions iniciado")

        // Development aids: `--demo --open --tab history --frame-file /tmp/x` opens the panel on
        // a given tab and writes its on-screen rectangle, so the layout can be screenshotted.
        // `--then-tab accounts` switches tab a second later, with the panel open, to exercise the
        // resize that follows a tab change. `--expired-login 1` shows demo account 1 as needing a
        // new login; `--edit 1` opens its edit form.
        if arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                MainActor.assumeIsolated {
                    controller.showPanel()
                    if let tab = Self.value(after: "--tab", in: arguments).flatMap(AppStore.Tab.init(rawValue:)) {
                        store.tab = tab
                    }
                    if let metric = Self.value(after: "--history-metric", in: arguments).flatMap(HistoryMetric.init(rawValue:)) {
                        store.historyMetric = metric
                    }
                    if let range = Self.value(after: "--history-range", in: arguments).flatMap(HistoryRange.init(rawValue:)) {
                        store.historyRange = range
                    }
                    if let index = Self.value(after: "--history-account", in: arguments).flatMap(Int.init),
                       store.accounts.indices.contains(index) {
                        store.historyAccountId = store.accounts[index].id
                    }
                    if let index = Self.value(after: "--edit", in: arguments).flatMap(Int.init),
                       store.accounts.indices.contains(index) {
                        store.editRequest = store.accounts[index].id
                        store.tab = .accounts
                    }
                }
            }
            if let tab = Self.value(after: "--then-tab", in: arguments).flatMap(AppStore.Tab.init(rawValue:)) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    MainActor.assumeIsolated { store.tab = tab }
                }
            }
            if let path = Self.value(after: "--frame-file", in: arguments) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    MainActor.assumeIsolated {
                        try? controller.panelFrameForCapture().write(toFile: path, atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
