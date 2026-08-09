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

    /// End-to-end check that `ScrollViewReader` actually drives a grouped
    /// `Form`: host a pane in a window too short to show everything, flash the
    /// *last* row, and confirm the pane consumed `scrollTarget` (its
    /// `onChange`/`onAppear` handler ran and called `proxy.scrollTo`). The
    /// PNG is the visual proof that the row was scrolled into view.
    func testScrollTargetIsConsumedByPane() throws {
        let highlight = SettingsHighlightState()
        let hosting = NSHostingView(
            rootView: AppearancePane().environmentObject(highlight)
        )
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

        highlight.flash("appearance.iconSize")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))

        XCTAssertNil(highlight.scrollTarget, "pane never handled the scroll target")
        XCTAssertEqual(highlight.highlightedID, "appearance.iconSize")

        let bounds = hosting.bounds
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: bounds))
        hosting.cacheDisplay(in: bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = Self.outputDir.appendingPathComponent("settings-search-scrolled.png")
        try data.write(to: url)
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

        let bounds = hosting.bounds
        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: bounds))
        hosting.cacheDisplay(in: bounds, to: rep)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(data.count, 10_000, "\(filename) looks empty")

        let url = Self.outputDir.appendingPathComponent(filename)
        try data.write(to: url)
        return url
    }

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-settings-search-smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
#endif // os(macOS)
