import AppKit

/// The app's main menu. A menu-bar app has no menu bar of its own, so this menu is never drawn,
/// but its key equivalents work while the panel has the focus: without it ⌘C, ⌘V and ⌘A do
/// nothing in the text fields, because those shortcuts only exist as menu items.
@MainActor
enum MainMenu {
    /// No item has a target: the actions follow the responder chain of the focused window, which
    /// ends at `NSApp` for "Sair do iSessions" (`terminate:`).
    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu("iSessions", [
            item("Sair do iSessions", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("Editar", [
            item("Desfazer", Selector(("undo:")), "z"),
            item("Refazer", Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            item("Recortar", #selector(NSText.cut(_:)), "x"),
            item("Copiar", #selector(NSText.copy(_:)), "c"),
            item("Colar", #selector(NSText.paste(_:)), "v"),
            item("Selecionar Tudo", #selector(NSText.selectAll(_:)), "a"),
        ]))
        main.addItem(submenu("Janela", [
            item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Fechar", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        return main
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        for item in items { menu.addItem(item) }
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    private static func item(
        _ title: String,
        _ action: Selector,
        _ key: String,
        modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
