import AppKit
import SwiftUI
import Combine

/// Owns the NSStatusItem and the glass panel under it that hosts the SwiftUI UI.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let store: AppStore
    private let statusItem: NSStatusItem
    private let hostingView: NSHostingView<AnyView>
    private let panel: StatusPanel
    private let heightRelay: HeightRelay
    private var cancellables = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private var menuTracking = false
    /// Clicking the icon while the panel is open closes it on mouse-down and would reopen it on
    /// mouse-up; remembering when it closed avoids the flicker.
    private var lastClosedAt: Date = .distantPast
    /// Last height the SwiftUI content asked for; the panel hugs it, anchored to its top edge.
    private var contentHeight: CGFloat = 320

    private static let gapBelowMenuBar: CGFloat = 6
    private static let screenMargin: CGFloat = 8

    init(store: AppStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let relay = HeightRelay()
        self.heightRelay = relay
        let root = PopoverRootView(
            maxContentHeight: Self.maxContentHeight(),
            onHeightChange: { relay.handler?($0) }
        )
        .environmentObject(store)
        let hosting = NSHostingView(rootView: AnyView(root))
        hosting.sizingOptions = []
        self.hostingView = hosting
        self.panel = StatusPanel(content: hosting, radius: Theme.panelRadius)
        super.init()

        relay.handler = { [weak self] height in self?.contentHeightChanged(height) }
        panel.delegate = self
        panel.onDismiss = { [weak self] in self?.closePanel() }

        if let button = statusItem.button {
            button.image = BrandMark.menuBarImage()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        applyAppearance()

        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.updateStatusItem()
                    self?.applyAppearance()
                }
            }
            .store(in: &cancellables)

        // Menus opened from inside the panel ("…", account pickers) must not count as clicking away.
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuDidBeginTracking(_:)),
            name: NSMenu.didBeginTrackingNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuDidEndTracking(_:)),
            name: NSMenu.didEndTrackingNotification, object: nil
        )

        updateStatusItem()
    }

    // MARK: Status item

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let title = store.statusItemTitle
        let state = store.selectedState

        // The iSessions mark most of the time; the alert symbols say when something needs attention.
        var image: NSImage? = BrandMark.menuBarImage()
        var color = NSColor.labelColor
        if case .needsReconnect = state {
            image = Self.symbol("exclamationmark.triangle")
            color = .systemOrange
        } else if case .error = state {
            image = Self.symbol("exclamationmark.circle")
            color = .systemRed
        } else if let window = store.statusItemSeverity {
            if window.isCritical {
                color = .systemRed
            } else if window.isWarning {
                color = .systemOrange
            }
        }
        button.image = image

        if title.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
        } else {
            button.imagePosition = .imageLeading
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: color,
            ]
            button.attributedTitle = NSAttributedString(string: " " + title, attributes: attributes)
        }
        button.toolTip = store.statusItemTooltip
    }

    private func applyAppearance() {
        let appearance: NSAppearance? = store.appearance == .dark ? NSAppearance(named: .darkAqua) : nil
        if panel.appearance?.name != appearance?.name {
            panel.appearance = appearance
        }
    }

    private static func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "iSessions")
        image?.isTemplate = true
        return image
    }

    // MARK: Clicks

    @objc private func handleClick(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePanel()
    }

    func togglePanel() {
        if panel.isVisible {
            closePanel()
        } else if Date().timeIntervalSince(lastClosedAt) > 0.25 {
            showPanel()
        }
    }

    func showPanel() {
        // Opening always starts on the comparison of all accounts, unless the account form is open
        // (going to the Terminal to run the command it shows closes the panel half-way).
        if !(store.tab == .accounts && store.accountFormOpen) {
            store.tab = .all
        }
        hostingView.layoutSubtreeIfNeeded()
        positionPanel()

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        installClickMonitor()

        let stale = store.lastRefreshAt.map { Date().timeIntervalSince($0) > 60 } ?? true
        if stale, !store.isRefreshing {
            Task { await store.refreshAll() }
        }
    }

    func closePanel() {
        guard panel.isVisible else { return }
        removeClickMonitor()
        lastClosedAt = Date()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panel.alphaValue == 0 else { return }
                self.panel.orderOut(nil)
            }
        }
    }

    /// Clicks that land in other apps, the desktop or the menu bar close the panel.
    private func installClickMonitor() {
        removeClickMonitor()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    private func removeClickMonitor() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    // MARK: Geometry

    private static func maxContentHeight() -> CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        // Header, tabs, separators and footer take about 140 pt.
        return max(240, min(560, screenHeight - 180))
    }

    private func contentHeightChanged(_ height: CGFloat) {
        guard height > 0, abs(height - contentHeight) > 0.5 else { return }
        contentHeight = height
        guard panel.isVisible else { return }
        var glass = StatusPanel.glassFrame(in: panel.frame)
        let top = glass.maxY
        glass.size.height = ceil(height)
        glass.origin.y = top - glass.size.height
        panel.setFrame(StatusPanel.frame(forGlass: glass), display: true)
    }

    /// Under the icon, left-aligned with it like Control Center, kept inside the screen.
    private func positionPanel() {
        let width = PopoverRootView.width
        let height = ceil(contentHeight)
        guard let button = statusItem.button, let buttonWindow = button.window else {
            panel.setFrame(StatusPanel.frame(forGlass: NSRect(x: 0, y: 0, width: width, height: height)), display: false)
            return
        }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? anchor
        var x = anchor.minX
        x = min(x, visible.maxX - width - Self.screenMargin)
        x = max(x, visible.minX + Self.screenMargin)
        let top = min(anchor.minY, visible.maxY) - Self.gapBelowMenuBar
        let glass = NSRect(x: x, y: top - height, width: width, height: height)
        panel.setFrame(StatusPanel.frame(forGlass: glass), display: false)
    }

    /// For screenshots (`--frame-file`): the glass rectangle in the top-left based coordinates
    /// `screencapture -R` uses.
    func panelFrameForCapture() -> String {
        let frame = StatusPanel.glassFrame(in: panel.frame)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.maxY
        return String(format: "%.0f,%.0f,%.0f,%.0f", frame.minX, primaryHeight - frame.maxY, frame.width, frame.height)
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Another app took focus (Cmd-Tab, for instance). Menus opened from the
        // panel do not take key status, but wait a beat in case one is about to track.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.menuTracking, !self.panel.isKeyWindow else { return }
                self.closePanel()
            }
        }
    }

    @objc private func menuDidBeginTracking(_ notification: Notification) {
        menuTracking = true
    }

    @objc private func menuDidEndTracking(_ notification: Notification) {
        menuTracking = false
    }

    // MARK: Context menu

    private func showContextMenu() {
        closePanel()
        let menu = NSMenu()
        let refresh = NSMenuItem(title: "Atualizar agora", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        let all = NSMenuItem(title: "Mostrar todas as contas", action: #selector(showAll), keyEquivalent: "")
        all.target = self
        menu.addItem(all)
        if let account = store.selectedAccount, store.selectedState.needsLogin,
           let command = account.source.reconnectCommand(loginEnded: store.selectedState.loginEnded) {
            let reconnect = NSMenuItem(
                title: "Copiar comando para reconectar \(account.name)",
                action: #selector(copyReconnectCommand(_:)),
                keyEquivalent: ""
            )
            reconnect.target = self
            reconnect.representedObject = command
            menu.addItem(reconnect)
        }
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Sair do iSessions", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func refreshNow() {
        Task { await store.refreshAll(force: true) }
    }

    @objc private func showAll() {
        if !panel.isVisible { showPanel() }
        store.tab = .all
    }

    @objc private func copyReconnectCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String else { return }
        Clipboard.copy(command)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// Lets the SwiftUI root report its height to the controller that is still being initialised.
@MainActor
private final class HeightRelay {
    var handler: ((CGFloat) -> Void)?
}
