import AppKit

/// Borderless glass panel shown under the menu-bar icon, like the Control Center modules:
/// no arrow, rounded corners, Liquid Glass on macOS 26 (vibrancy before that).
///
/// The glass draws its own soft shadow, which spills past its rounded shape. The window is
/// therefore larger than the glass by `margins`, so that shadow fades out inside it instead of
/// being cut by the window's square edge. (The window shadow stays off: it would follow the
/// square window, not the glass.)
final class StatusPanel: NSPanel {
    static let margins = NSEdgeInsets(top: 0, left: 22, bottom: 30, right: 22)

    /// Esc, or a click on the transparent margin around the glass.
    var onDismiss: (() -> Void)?

    init(content: NSView, radius: CGFloat) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none

        let container = MarginView(content: content, radius: radius, margins: Self.margins)
        container.onOutsideClick = { [weak self] in self?.onDismiss?() }
        contentView = container
        // The glass and SwiftUI give this window an Auto Layout engine. Left to the autoresizing
        // translation, the constraints AppKit derives between its frame view and the content view
        // capture a stale offset on every resize and the engine then stretches the content view by
        // that delta again; pinning the content view explicitly keeps it the window's size.
        if let frameView = container.superview {
            container.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                container.leadingAnchor.constraint(equalTo: frameView.leadingAnchor),
                container.trailingAnchor.constraint(equalTo: frameView.trailingAnchor),
                container.topAnchor.constraint(equalTo: frameView.topAnchor),
                container.bottomAnchor.constraint(equalTo: frameView.bottomAnchor),
            ])
        }
    }

    /// Window frame for a glass rectangle (both in screen coordinates).
    static func frame(forGlass glass: NSRect) -> NSRect {
        NSRect(
            x: glass.minX - margins.left,
            y: glass.minY - margins.bottom,
            width: glass.width + margins.left + margins.right,
            height: glass.height + margins.top + margins.bottom
        )
    }

    /// Glass rectangle inside a window frame.
    static func glassFrame(in window: NSRect) -> NSRect {
        NSRect(
            x: window.minX + margins.left,
            y: window.minY + margins.bottom,
            width: window.width - margins.left - margins.right,
            height: window.height - margins.top - margins.bottom
        )
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        // Lay the content out now rather than in the deferred pass, so SwiftUI sees its final
        // size immediately and the height it reports back matches the window.
        contentView?.superview?.layoutSubtreeIfNeeded()
    }

    // Borderless panels refuse key status by default; the text fields of the form need it.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?()
    }
}

/// Holds the glass inset by fixed margins; a click on the margin counts as clicking away.
///
/// The content is a sibling drawn over the glass rather than the glass's `contentView`, and
/// everything is pinned with explicit constraints: `NSGlassEffectView` lays its content view out
/// with Auto Layout, and on macOS 26 mixing that with autoresizing applied each window resize
/// twice to the content (content = glass + delta, accumulating with every tab switch), which
/// clipped the panel's top and left blank space at the bottom.
private final class MarginView: NSView {
    private let glass: NSView
    private let clip: NSView
    var onOutsideClick: (() -> Void)?

    init(content: NSView, radius: CGFloat, margins: NSEdgeInsets) {
        self.glass = Self.glass(radius: radius)
        self.clip = NSView(frame: .zero)
        super.init(frame: NSRect(x: 0, y: 0, width: 380 + margins.left + margins.right, height: 320 + margins.top + margins.bottom))
        clip.wantsLayer = true
        clip.layer?.cornerRadius = radius
        clip.layer?.cornerCurve = .continuous
        clip.layer?.masksToBounds = true
        clip.addSubview(content)
        addSubview(glass)
        addSubview(clip)

        for view in [glass, clip, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        var constraints: [NSLayoutConstraint] = []
        for view in [glass, clip] {
            constraints += [
                view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margins.left),
                view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margins.right),
                view.topAnchor.constraint(equalTo: topAnchor, constant: margins.top),
                view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -margins.bottom),
            ]
        }
        constraints += [
            content.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            content.topAnchor.constraint(equalTo: clip.topAnchor),
            content.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if glass.frame.contains(point) {
            super.mouseDown(with: event)
        } else {
            onOutsideClick?()
        }
    }

    private static func glass(radius: CGFloat) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.cornerRadius = radius
            glass.style = .regular
            return glass
        }

        let effect = NSVisualEffectView(frame: .zero)
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        return effect
    }
}
