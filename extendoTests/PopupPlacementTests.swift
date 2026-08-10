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

    // MARK: - Active-app screen pick
    //
    // `screenIndex(forWindowBounds:…)` is the pure half of the
    // `.activeAppDisplay` target policy: CGWindowList hands back a window
    // rect in *flipped* coordinates (origin top-left, y growing downward),
    // and it has to be mirrored about the primary screen's top edge before
    // it can be compared against an `NSScreen.frame`. Getting that flip
    // wrong picks the wrong monitor only on multi-display setups with
    // differing heights, which is exactly the case nobody notices by hand.

    // Primary 1440×900 at the AppKit origin, secondary 1920×1080 to its
    // right (an external display sharing the bottom edge).
    private let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let secondaryFrame = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    private var screenFrames: [CGRect] { [primaryFrame, secondaryFrame] }

    private func screenIndex(window: CGRect) -> Int? {
        PopupScreenPlacement.screenIndex(
            forWindowBounds: window,
            screenFrames: screenFrames,
            primaryScreenMaxY: primaryFrame.maxY
        )
    }

    func testWindowOnPrimaryScreenPicksPrimary() {
        // CG midpoint (300, 300) → AppKit (300, 600): inside the primary.
        XCTAssertEqual(screenIndex(window: CGRect(x: 200, y: 200, width: 200, height: 200)), 0)
    }

    func testWindowOnSecondaryScreenPicksSecondary() {
        // CG midpoint (2400, 500) → AppKit (2400, 400): inside the secondary.
        XCTAssertEqual(screenIndex(window: CGRect(x: 2300, y: 400, width: 200, height: 200)), 1)
    }

    /// The flip is mirrored about the *primary* screen's top edge, so a
    /// window near the top of a taller secondary display lands above the
    /// primary's coordinate space (AppKit y > 900) and must still resolve to
    /// the secondary — an unflipped comparison would put it nowhere.
    func testWindowAboveThePrimaryTopEdgeStillResolves() {
        // CG midpoint (2400, -100) → AppKit (2400, 1000): only the secondary
        // (which is 1080 tall) contains it.
        XCTAssertEqual(screenIndex(window: CGRect(x: 2300, y: -200, width: 200, height: 200)), 1)
    }

    /// Picks by the window's *center*, not its origin: a window straddling
    /// the seam belongs to whichever screen holds most of it.
    func testStraddlingWindowFollowsItsMidpointNotItsOrigin() {
        // Origin sits on the primary, midpoint (1500, 300 → AppKit 600) on
        // the secondary.
        XCTAssertEqual(screenIndex(window: CGRect(x: 1300, y: 200, width: 400, height: 200)), 1)
    }

    /// No match means "fall back to the mouse screen" at the call site, so
    /// the helper must say so rather than guessing an index.
    func testWindowOnNoScreenReturnsNil() {
        XCTAssertNil(screenIndex(window: CGRect(x: -5000, y: -5000, width: 10, height: 10)))
    }

    func testEmptyScreenListReturnsNil() {
        XCTAssertNil(
            PopupScreenPlacement.screenIndex(
                forWindowBounds: CGRect(x: 0, y: 0, width: 100, height: 100),
                screenFrames: [],
                primaryScreenMaxY: 900
            )
        )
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
