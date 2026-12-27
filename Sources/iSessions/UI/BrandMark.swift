import AppKit

/// The iSessions mark as the menu-bar icon: the three cards and the two lines, without the square
/// behind them, as a template that macOS paints in the color of the bar. The back cards keep the
/// transparency of the full mark (62 %), which is the app icon (Resources/AppIcon.icns).
enum BrandMark {
    /// The drawn part, in the coordinates of the mark (the 824 grid of the icon).
    static let drawnBox = CGRect(x: 176, y: 236, width: 684, height: 552)

    /// The cards: the left one, where the lines start, and the two on the right.
    static let leftCard = CGRect(x: 176, y: 378, width: 276, height: 268)
    static let topCard = CGRect(x: 590, y: 236, width: 270, height: 200)
    static let bottomCard = CGRect(x: 590, y: 588, width: 270, height: 200)

    /// The mark at the height of a menu-bar icon (the system symbols take about 14 pt).
    static func menuBarImage(height: CGFloat = 14) -> NSImage {
        let scale = height / drawnBox.height
        let size = NSSize(width: (drawnBox.width * scale).rounded(.up), height: height)
        let image = NSImage(size: size, flipped: true) { _ in
            let transform = NSAffineTransform()
            transform.scale(by: scale)
            transform.translateX(by: -drawnBox.minX, yBy: -drawnBox.minY)
            transform.concat()
            card(leftCard, radius: 64, alpha: 0.62)
            card(topCard, radius: 56, alpha: 1)
            card(bottomCard, radius: 56, alpha: 0.62)
            // The lines, a little thicker than in the app icon (40) so they do not vanish at 14 pt.
            let lines = NSBezierPath()
            lines.move(to: CGPoint(x: 452, y: 512))
            lines.curve(to: CGPoint(x: 590, y: 336), controlPoint1: CGPoint(x: 530, y: 512), controlPoint2: CGPoint(x: 512, y: 336))
            lines.move(to: CGPoint(x: 452, y: 512))
            lines.curve(to: CGPoint(x: 590, y: 688), controlPoint1: CGPoint(x: 530, y: 512), controlPoint2: CGPoint(x: 512, y: 688))
            lines.lineWidth = 56
            lines.lineCapStyle = .round
            NSColor.black.setStroke()
            lines.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "iSessions"
        return image
    }

    private static func card(_ rect: CGRect, radius: CGFloat, alpha: CGFloat) {
        NSColor.black.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
}
