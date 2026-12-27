import XCTest
import AppKit
@testable import iSessions

/// The menu-bar icon is the iSessions mark as a template: macOS paints it in the color of the bar,
/// so what counts is the transparency of each part of the drawing.
final class BrandMarkTests: XCTestCase {
    /// The alpha (0 to 1) at a point given in the coordinates of the mark, drawing the image with
    /// 8 px per point.
    private func alpha(of image: NSImage, at point: CGPoint, pixelsPerPoint: CGFloat = 8) throws -> CGFloat {
        let width = Int(image.size.width * pixelsPerPoint)
        let height = Int(image.size.height * pixelsPerPoint)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        let box = BrandMark.drawnBox
        let scale = CGFloat(height) / box.height
        // colorAt counts the rows from the top, like the coordinates of the mark.
        let x = Int((point.x - box.minX) * scale)
        let y = Int((point.y - box.minY) * scale)
        return try XCTUnwrap(rep.colorAt(x: x, y: y)).alphaComponent
    }

    private func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }

    func testItIsATemplateOfMenuBarSize() {
        let image = BrandMark.menuBarImage()
        XCTAssertTrue(image.isTemplate, "na barra de menus o ícone tem de ser modelo, para seguir a cor da barra")
        XCTAssertEqual(image.size.height, 14)
        // The mark is wider than tall (684 × 552): 17.3 pt, rounded up.
        XCTAssertEqual(image.size.width, 18)
        XCTAssertEqual(image.accessibilityDescription, "iSessions")
    }

    func testTheCardsKeepTheMarksTransparency() throws {
        let image = BrandMark.menuBarImage()
        // The top right card is solid; the left and the bottom ones have 62 %, as in the app icon.
        XCTAssertGreaterThan(try alpha(of: image, at: center(BrandMark.topCard)), 0.95)
        XCTAssertEqual(try alpha(of: image, at: center(BrandMark.leftCard)), 0.62, accuracy: 0.03)
        XCTAssertEqual(try alpha(of: image, at: center(BrandMark.bottomCard)), 0.62, accuracy: 0.03)
    }

    func testTheGapsStayEmpty() throws {
        let image = BrandMark.menuBarImage()
        // Nothing between the two cards on the right, nor above the left card.
        XCTAssertEqual(try alpha(of: image, at: CGPoint(x: 725, y: 512)), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(of: image, at: CGPoint(x: 314, y: 300)), 0, accuracy: 0.01)
    }
}
