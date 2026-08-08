#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

/// Renders the **real** `ClipboardPopupView` to PNG for the marketing site —
/// no app launch, no permissions, no screen capture. Output lands in a temp
/// dir; each path is printed as a `[popup-canvas-output]` line. The screenshot
/// tooling, which lives outside this repository, parses those lines and
/// collects the PNGs.
///
/// Two variants are emitted: light and dark. Selection sits on the URL row
/// (the second unpinned item, right below the freshest copy) so the
/// screenshot reads as "open + browsing", not "just opened".
@MainActor
final class PopupCanvasTests: XCTestCase {

    /// Retina. The popup is `ClipboardPopupView.width` (440pt) wide, so the
    /// PNGs come out ~880px across.
    private static let renderScale: CGFloat = 2

    func testRenderPopupLight() throws {
        try render(scheme: .light, filename: "popup-light.png")
    }

    func testRenderPopupDark() throws {
        try render(scheme: .dark, filename: "popup-dark.png")
    }

    // MARK: - Render

    /// Hosts the popup in an offscreen `NSWindow` and caches its display.
    /// `ImageRenderer` is not an option here: it composites neither the item
    /// list's `ScrollView` nor the `NSVisualEffectView` backdrop, which is why
    /// this file used to carry a hand-maintained copy of the popup's layout.
    /// The window path renders the shipping view, so the screenshot can't
    /// drift from the app any more.
    private func render(scheme: ColorScheme, filename: String) throws {
        try withMarketingTheme(scheme: scheme) {
            let view = ClipboardPopupView(
                items: sampleItems,
                selectedIndex: 2,
                searchQuery: "",
                blobDirectory: nil,
                onSearchChange: { _ in },
                onSelect: { _ in },
                onTogglePin: { _ in }
            )

            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(
                origin: .zero,
                size: NSSize(width: ClipboardPopupView.width, height: hosting.fittingSize.height)
            )

            let window = NSWindow(
                contentRect: hosting.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            // AppKit-backed bits (the search field's placeholder, control
            // tints) resolve against the *window's* appearance, not SwiftUI's
            // colorScheme environment, so both have to be set.
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            window.contentView = hosting
            window.orderBack(nil)
            defer { window.orderOut(nil) }

            // Let SwiftUI run a layout pass before caching.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))

            let bounds = NSRect(origin: .zero, size: hosting.fittingSize)
            hosting.frame = bounds
            window.setContentSize(bounds.size)

            let png = try pngData(of: hosting, in: bounds)
            let url = Self.outputDir.appendingPathComponent(filename)
            try png.write(to: url)
            print("[popup-canvas-output] \(url.path)")
        }
    }

    /// Caches the view at `Self.renderScale`. The rep is built by hand rather
    /// than via `bitmapImageRepForCachingDisplay(in:)` because that one
    /// inherits the *screen's* backing scale — fine on a Retina desk, 1x on a
    /// headless CI runner, which would silently ship a half-resolution PNG.
    private func pngData(of view: NSView, in bounds: NSRect) throws -> Data {
        let scale = Self.renderScale
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((bounds.width * scale).rounded()),
            pixelsHigh: Int((bounds.height * scale).rounded()),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            XCTFail("Couldn't create bitmap rep")
            throw CocoaError(.fileWriteUnknown)
        }
        // Point size < pixel size is what makes cacheDisplay draw at 2x.
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Couldn't encode PNG")
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }

    // MARK: - Theme

    /// Pins the popup's appearance for the duration of `body`, then restores
    /// whatever the developer running the test actually has configured.
    ///
    /// The shipping `.system` preset paints its backdrop with an
    /// `NSVisualEffectView` in `.behindWindow` mode, which offscreen has
    /// nothing to blur and caches out transparent — text on a void. So the
    /// screenshot uses `.custom` with the very colors `PopupTheme` itself uses
    /// to approximate those materials for its contrast math, giving an opaque
    /// backdrop that matches what a user sees over a neutral desktop.
    private func withMarketingTheme(scheme: ColorScheme, _ body: () throws -> Void) rethrows {
        let settings = SettingsManager.shared
        let saved = (
            preset: settings.popupThemePreset,
            custom: settings.popupCustomColorHex,
            rounded: settings.popupRoundedCorners,
            highlight: settings.popupHighlightColorHex,
            text: settings.popupTextColorHex,
            richText: settings.popupShowsRichText,
            icons: settings.popupShowsSourceIcons,
            fontSize: settings.popupFontSize,
            iconSize: settings.popupIconSize
        )
        defer {
            settings.popupThemePreset = saved.preset
            settings.popupCustomColorHex = saved.custom
            settings.popupRoundedCorners = saved.rounded
            settings.popupHighlightColorHex = saved.highlight
            settings.popupTextColorHex = saved.text
            settings.popupShowsRichText = saved.richText
            settings.popupShowsSourceIcons = saved.icons
            settings.popupFontSize = saved.fontSize
            settings.popupIconSize = saved.iconSize
        }

        settings.popupThemePreset = .custom
        settings.popupCustomColorHex = scheme == .dark ? "#212124" : "#F5F5F5"
        settings.popupRoundedCorners = true
        // Clear the user's overrides so the marketing shot is the stock look
        // regardless of who runs the test.
        settings.popupHighlightColorHex = nil
        settings.popupTextColorHex = nil
        settings.popupShowsRichText = true
        settings.popupShowsSourceIcons = true
        settings.popupFontSize = SettingsManager.defaultPopupFontSize
        settings.popupIconSize = SettingsManager.defaultPopupIconSize

        try body()
    }

    // MARK: - Output directory
    //
    // Tests run inside the host app's sandbox container, so we can't write
    // straight to the source tree. NSTemporaryDirectory inside the container
    // is writable; the wrapper script reads the emitted path and copies the
    // PNG back into the repo.

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-popup-screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: - Sample data
    //
    // Mirrors the iOS companion's screenshot seed data so the macOS popup and
    // the iOS list show the same clipboard history side-by-side on the
    // marketing page. Keep this list in sync with that script.

    private var sampleItems: [ClipboardItem] {
        [
            // Pinned: the kind of identifier you paste all day and never want
            // to lose — lowercase, as it arrived in a JSON payload.
            .previewText("9c84b1f2-7e3d-4a58-b0c6-1d5f8e2a4703", pinned: true),
            // Freshest copy — lands at the top of recents, right below the
            // pinned row. Matches the click-to-copy brew snippet on the
            // website, so the popup and the install instructions agree.
            .previewText("brew install tjq/tap/ext"),
            // Selected row. A URL gets the link glyph + accent-colored title,
            // so this is what shows off the row treatment in the screenshot.
            .previewText("https://en.wikipedia.org/wiki/Myrmecomorphy"),
            // A bare color hex renders a swatch in the trailing badge slot.
            .previewText("#4C57EA"),
            .previewText("func makeClipboardObserver() -> AsyncStream<ClipboardItem> {\n    AsyncStream { continuation in\n        // …\n    }\n}"),
            // Uppercase — this one came out of `UUID().uuidString`.
            .previewText("A3F91C7E-52B0-4D8A-9E14-6C0FD273B85A"),
            .previewText("SELECT id, created_at\nFROM clipboard_items\nWHERE device_id = $1\nORDER BY created_at DESC\nLIMIT 50;"),
            .previewText("git rebase --onto main feature/sync-retry~3 feature/sync-retry"),
            .previewText("Myrmecomorphy has evolved independently in more than 2,000 arthropod species."),
        ]
    }
}
#endif // os(macOS)
