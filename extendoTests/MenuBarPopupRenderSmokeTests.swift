#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

/// Renders the menu-bar-anchored popup — header bar (settings / clear /
/// count / quit), arrow notch, date sections, and metadata rows — through a
/// real offscreen NSWindow (ImageRenderer can't composite the ScrollView or
/// blur materials). Catches layout breakage in the menu bar chrome.
@MainActor
final class MenuBarPopupRenderSmokeTests: XCTestCase {

    func testRenderMenuBarPopup() throws {
        let now = Date()
        let yesterday = now.addingTimeInterval(-26 * 60 * 60)
        let items: [ClipboardItem] = [
            item("shipping address: 415 Mission St, Suite 4200", createdAt: now, pinned: true),
            item("#06c", createdAt: now, source: "com.apple.finder"),
            item("https://github.com/openai/whisper", createdAt: now.addingTimeInterval(-300), source: "com.apple.Safari"),
            item("func calculateTotal(_ items: [Item]) -> Decimal {\n    items.reduce(0) { $0 + $1.price }\n}", createdAt: now.addingTimeInterval(-3600), source: "com.apple.dt.Xcode"),
            item("Meeting notes: Q4 planning", createdAt: yesterday, source: "com.apple.finder"),
        ]

        let view = ClipboardPopupView(
            items: items,
            selectedIndex: 2,
            searchQuery: "",
            blobDirectory: nil,
            onSearchChange: { _ in },
            onSelect: { _ in },
            onTogglePin: { _ in },
            historyCount: 86,
            onOpenSettings: {},
            onClearUnpinned: {},
            onClearAll: {},
            onQuit: {},
            arrowMidX: 220
        )
        .padding(16)

        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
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
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
            XCTFail("Couldn't create bitmap rep")
            return
        }
        hosting.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Couldn't encode PNG")
            return
        }
        let url = Self.outputDir.appendingPathComponent("menubar-popup.png")
        try png.write(to: url)
        print("MENUBAR_POPUP_SMOKE=\(url.path)")
    }

    /// The hotkey popup at its widest: no header (so the item count sits in
    /// the footer), more than one page (so the "←→ page" hint *and* the pager
    /// controls are both present). This is the combination that used to make
    /// the footer outgrow the fixed 440pt frame, which SwiftUI resolves by
    /// centering the oversized content — clipping the row icons off the left
    /// edge and the pager off the right.
    func testRenderHotkeyPopupWithPaging() throws {
        let now = Date()
        let items: [ClipboardItem] = [
            item("notarized", createdAt: now, source: "com.googlecode.iterm2"),
            item("StorageClass, ingress, TLS, and backups before it can host anything", createdAt: now.addingTimeInterval(-5 * 3600), source: "com.googlecode.iterm2"),
            item("Dictionary.app", createdAt: now.addingTimeInterval(-16 * 3600), source: "com.apple.finder"),
            item("viable.", createdAt: now.addingTimeInterval(-16 * 3600), source: "com.googlecode.iterm2"),
            item("brew install --cask claude-code", createdAt: now.addingTimeInterval(-18 * 3600), source: "com.googlecode.iterm2"),
        ]

        let view = ClipboardPopupView(
            items: items,
            selectedIndex: 0,
            searchQuery: "",
            blobDirectory: nil,
            onSearchChange: { _ in },
            onSelect: { _ in },
            onTogglePin: { _ in },
            currentPage: 0,
            pageCount: 2,
            totalItemCount: 11,
            onPageChange: { _ in }
        )
        .padding(16)

        try renderPNG(view, named: "hotkey-popup-paged.png", key: "HOTKEY_POPUP_SMOKE")
    }

    /// Appearance > "Show app icons" turned off: rows drop the leading icon
    /// slot entirely and the text shifts left to close the gap.
    func testRenderPopupWithSourceIconsHidden() throws {
        let original = SettingsManager.shared.popupShowsSourceIcons
        defer { SettingsManager.shared.popupShowsSourceIcons = original }
        SettingsManager.shared.popupShowsSourceIcons = false

        let now = Date()
        let items: [ClipboardItem] = [
            item("notarized", createdAt: now, source: "com.googlecode.iterm2"),
            item("Dictionary.app", createdAt: now.addingTimeInterval(-16 * 3600), source: "com.apple.finder"),
            item("brew install --cask claude-code", createdAt: now.addingTimeInterval(-18 * 3600), source: "com.googlecode.iterm2"),
        ]

        let view = ClipboardPopupView(
            items: items,
            selectedIndex: 0,
            searchQuery: "",
            blobDirectory: nil,
            onSearchChange: { _ in },
            onSelect: { _ in },
            onTogglePin: { _ in }
        )
        .padding(16)

        try renderPNG(view, named: "popup-no-icons.png", key: "NO_ICONS_POPUP_SMOKE")
    }

    // MARK: - Render helper

    @discardableResult
    private func renderPNG<V: View>(_ view: V, named filename: String, key: String) throws -> URL {
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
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
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
            XCTFail("Couldn't create bitmap rep")
            throw CocoaError(.fileWriteUnknown)
        }
        hosting.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Couldn't encode PNG")
            throw CocoaError(.fileWriteUnknown)
        }
        let url = Self.outputDir.appendingPathComponent(filename)
        try png.write(to: url)
        print("\(key)=\(url.path)")
        return url
    }

    private func item(
        _ text: String,
        createdAt: Date,
        pinned: Bool = false,
        source: String? = nil
    ) -> ClipboardItem {
        ClipboardItem(
            createdAt: createdAt,
            isPinned: pinned,
            sourceBundleIdentifier: source,
            representations: [
                .init(type: "public.utf8-plain-text", payload: .inline(Data(text.utf8)))
            ]
        )
    }

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-menubar-popup-smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
#endif // os(macOS)
