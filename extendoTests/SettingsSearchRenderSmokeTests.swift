#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

/// Render smoke tests for settings search. Scroll position can't be asserted
/// from a render, but these prove the search field, the sidebar, and the
/// `.settingsSearchAnchor` flash all compose without layout breakage.
/// `Form(.grouped)` is NSTableView-backed, so — as in
/// `AppearanceRenderSmokeTests` — rendering goes through a real (offscreen)
/// NSWindow and caches its display rather than `ImageRenderer`.
@MainActor
final class SettingsSearchRenderSmokeTests: XCTestCase {

    /// Full settings window: search field above the 190pt sidebar, General
    /// pane alongside. Open the printed PNG and confirm nothing is clipped.
    func testSearchFieldAndSidebarRender() throws {
        let url = try render(
            view: SettingsView(initialPane: .general),
            size: NSSize(width: 680, height: 500),
            filename: "settings-search-window.png"
        )
        print("SMOKE PNG: \(url.path)")
    }

    /// A pane with one anchor flashed, proving the highlight background draws
    /// behind the row rather than displacing or clipping it.
    func testHighlightedAnchorRenders() throws {
        let highlight = SettingsHighlightState()
        highlight.highlightedID = "appearance.theme"

        let url = try render(
            view: AppearancePane().environmentObject(highlight),
            size: NSSize(width: 490, height: 620),
            filename: "settings-search-highlight.png"
        )
        print("SMOKE PNG: \(url.path)")
    }

    /// Guards the one piece of settings search that could silently stop
    /// working: whether `ScrollViewReader.scrollTo` actually moves a grouped
    /// `Form`. (The brief flagged it as the least-certain step, with a
    /// flash-only fallback if it no-ops — so a regression must fail here
    /// rather than quietly degrade.)
    ///
    /// The pane is hosted in a window far shorter than its content and the
    /// *last* row is flashed. That row starts below the fold, so its highlight
    /// cannot reach the viewport unless the form scrolls: if `scrollTo` were
    /// removed from the pane, the visible pixels would be unchanged by the
    /// flash and the comparison below fails. A baseline is captured twice
    /// first, so a difference can't be blamed on render nondeterminism.
    func testScrollToBringsAnOffscreenRowIntoView() throws {
        let highlight = SettingsHighlightState()
        let hosting = NSHostingView(
            rootView: AppearancePane().environmentObject(highlight)
        )
        // Deliberately ~half the pane's content height, so the last row
        // ("Icon size") is offscreen until something scrolls to it.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))

        let unscrolled = try snapshot(of: hosting)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(
            try snapshot(of: hosting), unscrolled,
            "pane renders differ with no input, so the scroll comparison below would be meaningless"
        )

        highlight.flash("appearance.iconSize")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
        let scrolled = try snapshot(of: hosting)

        XCTAssertNotEqual(
            scrolled, unscrolled,
            """
            Flashing the form's last row changed nothing on screen: the row is \
            below the fold, so scrollTo appears to be a no-op on this grouped \
            Form. See the brief's flash-only fallback.
            """
        )
        XCTAssertNil(highlight.scrollTarget, "pane never handled the scroll target")

        let url = Self.outputDir.appendingPathComponent("settings-search-scrolled.png")
        try scrolled.write(to: url)
        print("SMOKE PNG: \(url.path)")
    }

    private func render<V: View>(view: V, size: NSSize, filename: String) throws -> URL {
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        // Let SwiftUI run a layout pass before caching.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))

        let data = try snapshot(of: hosting)
        XCTAssertGreaterThan(data.count, 10_000, "\(filename) looks empty")

        let url = Self.outputDir.appendingPathComponent(filename)
        try data.write(to: url)
        return url
    }

    /// PNG bytes of the hosting view's current on-screen content.
    private func snapshot(of hosting: NSHostingView<some View>) throws -> Data {
        let bounds = hosting.bounds
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: bounds))
        hosting.cacheDisplay(in: bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-settings-search-smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
#endif // os(macOS)
