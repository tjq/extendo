#if os(macOS)
import XCTest
@testable import extendo

/// Pure-geometry tests for `PopupScreenPlacement` (where the hotkey popup
/// lands) plus clamping for the popup font/icon size settings.
final class PopupPlacementTests: XCTestCase {

    // A 1440×900 display with a 25pt menu bar and no Dock, AppKit coords.
    private let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 875)
    private let panelSize = CGSize(width: 400, height: 500)
    private let margin = PopupScreenPlacement.cornerMargin

    private func origin(_ position: PopupScreenPosition, mouse: CGPoint = .zero) -> CGPoint {
        PopupScreenPlacement.origin(
            position: position,
            panelSize: panelSize,
            visibleFrame: visibleFrame,
            mouseLocation: mouse
        )
    }

    func testCornerOrigins() {
        XCTAssertEqual(
            origin(.topLeft),
            CGPoint(x: margin, y: visibleFrame.maxY - panelSize.height - margin)
        )
        XCTAssertEqual(
            origin(.topRight),
            CGPoint(x: visibleFrame.maxX - panelSize.width - margin, y: visibleFrame.maxY - panelSize.height - margin)
        )
        XCTAssertEqual(
            origin(.bottomLeft),
            CGPoint(x: margin, y: margin)
        )
        XCTAssertEqual(
            origin(.bottomRight),
            CGPoint(x: visibleFrame.maxX - panelSize.width - margin, y: margin)
        )
    }

    func testCornerPanelsStayInsideVisibleFrame() {
        for position in PopupScreenPosition.allCases where position != .mouse {
            let o = origin(position)
            XCTAssertGreaterThanOrEqual(o.x, visibleFrame.minX)
            XCTAssertGreaterThanOrEqual(o.y, visibleFrame.minY)
            XCTAssertLessThanOrEqual(o.x + panelSize.width, visibleFrame.maxX)
            XCTAssertLessThanOrEqual(o.y + panelSize.height, visibleFrame.maxY)
        }
    }

    func testMousePlacementHangsBelowRightOfPointer() {
        let mouse = CGPoint(x: 600, y: 700)
        let o = origin(.mouse, mouse: mouse)
        XCTAssertEqual(o.x, mouse.x + PopupScreenPlacement.mouseGap)
        XCTAssertEqual(o.y, mouse.y - panelSize.height - PopupScreenPlacement.mouseGap)
    }

    func testMousePlacementClampsAtScreenEdges() {
        // Bottom-right corner: flips above the pointer and pulls left.
        let mouse = CGPoint(x: visibleFrame.maxX - 20, y: 100)
        let o = origin(.mouse, mouse: mouse)
        XCTAssertEqual(o.x, visibleFrame.maxX - panelSize.width - PopupScreenPlacement.mouseGap)
        XCTAssertEqual(o.y, mouse.y + PopupScreenPlacement.mouseGap)
        XCTAssertGreaterThanOrEqual(o.y, visibleFrame.minY)
    }

    func testPopupFontAndIconSizeClampToAllowedRange() {
        let settings = SettingsManager.shared
        let originalFont = settings.popupFontSize
        let originalIcon = settings.popupIconSize
        defer {
            settings.popupFontSize = originalFont
            settings.popupIconSize = originalIcon
        }

        settings.popupFontSize = 1
        XCTAssertEqual(settings.popupFontSize, SettingsManager.minPopupFontSize)
        settings.popupFontSize = 99
        XCTAssertEqual(settings.popupFontSize, SettingsManager.maxPopupFontSize)

        settings.popupIconSize = 1
        XCTAssertEqual(settings.popupIconSize, SettingsManager.minPopupIconSize)
        settings.popupIconSize = 99
        XCTAssertEqual(settings.popupIconSize, SettingsManager.maxPopupIconSize)
    }
}
#endif // os(macOS)
