import XCTest
import AppKit
@testable import iSessions

/// The main menu is never drawn (the app lives in the menu bar), but it is what makes ⌘C, ⌘V and
/// the rest work in the text fields of the panel. A shortcut tied to the wrong action is a dead key.
final class MainMenuTests: XCTestCase {
    /// Every item with a shortcut, at any depth, keyed like "⇧⌘z".
    @MainActor
    private func shortcuts(of menu: NSMenu) -> [String: NSMenuItem] {
        var found: [String: NSMenuItem] = [:]
        for item in menu.items {
            if let submenu = item.submenu {
                found.merge(shortcuts(of: submenu)) { first, _ in first }
            }
            guard !item.keyEquivalent.isEmpty else { continue }
            let shift = item.keyEquivalentModifierMask.contains(.shift) ? "⇧" : ""
            let command = item.keyEquivalentModifierMask.contains(.command) ? "⌘" : ""
            found[shift + command + item.keyEquivalent] = item
        }
        return found
    }

    @MainActor
    func testEveryShortcutFollowsTheResponderChain() {
        let shortcuts = shortcuts(of: MainMenu.build())
        XCTAssertEqual(shortcuts.mapValues { $0.action.map(NSStringFromSelector) }, [
            "⌘z": "undo:", "⇧⌘z": "redo:", "⌘x": "cut:", "⌘c": "copy:", "⌘v": "paste:", "⌘a": "selectAll:",
            "⌘m": "performMiniaturize:", "⌘w": "performClose:", "⌘q": "terminate:",
        ])
        for (shortcut, item) in shortcuts {
            XCTAssertNil(item.target, "\(shortcut) deve ir para a janela que tem o foco")
        }
        XCTAssertEqual(shortcuts["⌘q"]?.title, "Sair do iSessions")
    }

    /// Without `applicationShouldTerminate`, `terminate:` ends the app at once.
    @MainActor
    func testQuittingAsksNothing() {
        XCTAssertFalse(AppDelegate().responds(to: #selector(NSApplicationDelegate.applicationShouldTerminate(_:))))
    }
}
