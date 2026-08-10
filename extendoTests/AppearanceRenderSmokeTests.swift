#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

/// Renders the Appearance-pane preview for every popup theme preset to PNG.
/// Blur/glass materials can't composite offscreen (they render clear), but
/// this still catches broken solid backgrounds, forced color schemes,
/// borders, selection colors, and corner radii.
@MainActor
final class AppearanceRenderSmokeTests: XCTestCase {

    func testRenderAllPresets() throws {
        let cases: [(String, PopupTheme)] = [
            ("preset-system", theme(.system)),
            ("preset-liquid-glass", theme(.liquidGlass)),
            ("preset-hc-dark", theme(.highContrastDark)),
            ("preset-hc-light", theme(.highContrastLight)),
            ("preset-custom-default", theme(.custom)),
            ("preset-custom-red", theme(.custom, hex: "#8B1E1E")),
            ("preset-custom-cream", theme(.custom, hex: "#F4EBD0")),
            ("corners-square", theme(.highContrastDark, rounded: false)),
            ("override-highlight", theme(.highContrastDark, highlightHex: "#E4572E99")),
            ("override-text", theme(.highContrastDark, textHex: "#7FD1B9")),
            // Contrast handling: a low-contrast text override is honored
            // (the settings pane warns instead)…
            ("contrast-honored", theme(.custom, hex: "#202020", textHex: "#303030")),
            // …while in automatic mode an opaque highlight matching the
            // semantic text color flips the selected row's text.
            ("contrast-selected-flip", theme(.highContrastDark, highlightHex: "#FFFFFFFF")),
            // Content knobs, at both extremes — the preview has to mirror
            // them or the settings pane lies about what the popup will do.
            // On a solid preset: the material presets render as SwiftUI's
            // unsupported-view placeholder offscreen, which would sit right
            // on top of the thing these cases exist to show.
            ("content-lines-3", theme(.highContrastDark, titleLineLimit: 3)),
            ("content-no-timestamps", theme(.highContrastDark, showsTimestamps: false)),
            ("content-no-hint-chips", theme(.highContrastDark, showsHintChips: false)),
            ("content-minimal", theme(
                .highContrastDark, showsTimestamps: false, showsHintChips: false, titleLineLimit: 1
            )),
            ("content-maximal", theme(
                .highContrastDark, showsTimestamps: true, showsHintChips: true, titleLineLimit: 3
            )),
        ]
        for (name, t) in cases {
            try render(theme: t, filename: "\(name).png")
        }
        print("APPEARANCE_SMOKE_DIR=\(Self.outputDir.path)")
    }

    /// Renders the custom color-picker popover body (with and without the
    /// opacity slider) — pure SwiftUI, so ImageRenderer handles it fine.
    func testRenderColorPickerPopover() throws {
        let orange = Color(.sRGB, red: 0.9, green: 0.45, blue: 0.15, opacity: 0.75)
        let opaque = ColorPickerPopover(color: .constant(orange), supportsOpacity: false)
        let translucent = ColorPickerPopover(color: .constant(orange), supportsOpacity: true)

        for (view, name) in [(AnyView(opaque), "picker-plain"), (AnyView(translucent), "picker-opacity")] {
            let renderer = ImageRenderer(
                content: view
                    .background(Color(nsColor: .windowBackgroundColor))
                    .fixedSize()
            )
            renderer.scale = 2.0
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                XCTFail("Failed to render \(name)")
                continue
            }
            try png.write(to: Self.outputDir.appendingPathComponent("\(name).png"))
        }
        print("APPEARANCE_SMOKE_DIR=\(Self.outputDir.path)")
    }

    /// Renders the whole Appearance pane (with whatever SettingsManager
    /// currently holds) — catches layout regressions like clipped color
    /// columns or a missing preview. `Form(.grouped)` is NSTableView-backed,
    /// which ImageRenderer can't composite, so this goes through a real
    /// (offscreen) NSWindow and caches its display instead.
    func testRenderAppearancePane() throws {
        // Force the low-contrast warning state so the render proves the
        // icon + caption appear; restore the user's settings afterwards.
        let settings = SettingsManager.shared
        let saved = (settings.popupThemePreset, settings.popupCustomColorHex, settings.popupTextColorHex)
        settings.popupThemePreset = .custom
        settings.popupCustomColorHex = "#202020"
        settings.popupTextColorHex = "#303030"
        defer {
            settings.popupThemePreset = saved.0
            settings.popupCustomColorHex = saved.1
            settings.popupTextColorHex = saved.2
        }

        // The pane's rows carry `.settingsSearchAnchor(…)`, which reads the
        // highlight state from the environment — supply one when hosting the
        // pane outside SettingsView.
        let hosting = NSHostingView(
            rootView: AppearancePane().environmentObject(SettingsHighlightState())
        )
        // Tall enough to hold the whole pane in one frame — the render is only
        // useful as a layout check for rows that are actually in it, and the
        // pane has outgrown the window size this test started with.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 1150),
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
        try png.write(to: Self.outputDir.appendingPathComponent("appearance-pane.png"))
        print("APPEARANCE_SMOKE_DIR=\(Self.outputDir.path)")
    }

    /// Renders the full settings window on the General pane — catches sidebar
    /// regressions and layout breakage in the merged shortcuts section.
    func testRenderSettingsGeneralPane() throws {
        let hosting = NSHostingView(rootView: SettingsView())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 500),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.orderBack(nil)
        defer { window.orderOut(nil) }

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
        try png.write(to: Self.outputDir.appendingPathComponent("settings-general.png"))
        print("APPEARANCE_SMOKE_DIR=\(Self.outputDir.path)")
    }

    private func theme(
        _ preset: PopupThemePreset,
        hex: String = SettingsManager.defaultPopupCustomColorHex,
        rounded: Bool = true,
        highlightHex: String? = nil,
        textHex: String? = nil,
        showsTimestamps: Bool = true,
        showsHintChips: Bool = true,
        titleLineLimit: Int = SettingsManager.defaultPopupTitleLineLimit
    ) -> PopupTheme {
        PopupTheme(
            preset: preset,
            customColorHex: hex,
            rounded: rounded,
            highlightColorHex: highlightHex,
            textColorHex: textHex,
            showsTimestamps: showsTimestamps,
            showsHintChips: showsHintChips,
            titleLineLimit: titleLineLimit
        )
    }

    private func render(theme: PopupTheme, filename: String) throws {
        let view = AppearancePreview(theme: theme)
            .padding(24)
            .background(Color(nsColor: .windowBackgroundColor))
            .fixedSize()

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        renderer.isOpaque = false

        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to render \(filename)")
            return
        }
        try png.write(to: Self.outputDir.appendingPathComponent(filename))
    }

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-appearance-smoke", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}
#endif // os(macOS)
