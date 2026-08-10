import XCTest
import SwiftUI
@testable import extendo

final class PopupThemeTests: XCTestCase {

    // MARK: - Hex parsing

    func testParsesSixDigitHexWithHash() {
        let rgba = PopupColorHex.components(from: "#FF8000")
        XCTAssertNotNil(rgba)
        XCTAssertEqual(rgba!.r, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgba!.g, 128.0 / 255.0, accuracy: 0.001)
        XCTAssertEqual(rgba!.b, 0.0, accuracy: 0.001)
        XCTAssertEqual(rgba!.a, 1.0, accuracy: 0.001)
    }

    func testParsesSixDigitHexWithoutHash() {
        XCTAssertNotNil(PopupColorHex.components(from: "1E1E1E"))
    }

    func testParsesEightDigitHexWithAlpha() {
        let rgba = PopupColorHex.components(from: "#00000080")
        XCTAssertNotNil(rgba)
        XCTAssertEqual(rgba!.a, 128.0 / 255.0, accuracy: 0.001)
    }

    func testRejectsGarbage() {
        XCTAssertNil(PopupColorHex.components(from: ""))
        XCTAssertNil(PopupColorHex.components(from: "#12345"))
        XCTAssertNil(PopupColorHex.components(from: "not-a-color"))
        XCTAssertNil(PopupColorHex.components(from: "#GGGGGG"))
    }

    func testHexRoundTrip() {
        let original = "#28303E"
        let rgba = PopupColorHex.components(from: original)!
        XCTAssertEqual(PopupColorHex.hexString(r: rgba.r, g: rgba.g, b: rgba.b), original)
    }

    // MARK: - Luminance

    func testLuminanceExtremes() {
        XCTAssertEqual(PopupColorHex.luminance(r: 0, g: 0, b: 0), 0, accuracy: 0.001)
        XCTAssertEqual(PopupColorHex.luminance(r: 1, g: 1, b: 1), 1, accuracy: 0.001)
    }

    // MARK: - Theme resolution

    func testHighContrastPresetsForceScheme() {
        XCTAssertEqual(makeTheme(.highContrastDark).forcedColorScheme, .dark)
        XCTAssertEqual(makeTheme(.highContrastLight).forcedColorScheme, .light)
    }

    func testSystemAndGlassFollowSystemScheme() {
        XCTAssertNil(makeTheme(.system).forcedColorScheme)
        XCTAssertNil(makeTheme(.liquidGlass).forcedColorScheme)
    }

    func testCustomSchemeFollowsColorLuminance() {
        XCTAssertEqual(makeTheme(.custom, hex: "#101010").forcedColorScheme, .dark)
        XCTAssertEqual(makeTheme(.custom, hex: "#F5F5F5").forcedColorScheme, .light)
    }

    func testSolidBackgroundOnlyForSolidPresets() {
        XCTAssertNil(makeTheme(.system).solidBackground)
        XCTAssertNil(makeTheme(.liquidGlass).solidBackground)
        XCTAssertNotNil(makeTheme(.highContrastDark).solidBackground)
        XCTAssertNotNil(makeTheme(.highContrastLight).solidBackground)
        XCTAssertNotNil(makeTheme(.custom).solidBackground)
    }

    func testRoundedToggleControlsCornerRadius() {
        XCTAssertEqual(makeTheme(.system, rounded: true).cornerRadius, PopupTheme.roundedCornerRadius)
        XCTAssertEqual(makeTheme(.system, rounded: false).cornerRadius, 0)
    }

    func testInvalidHexFallsBackToDefaultColor() {
        // Shouldn't crash, and should resolve to the default custom color.
        let theme = makeTheme(.custom, hex: "banana")
        let fallback = makeTheme(.custom, hex: SettingsManager.defaultPopupCustomColorHex)
        XCTAssertEqual(theme.customColor, fallback.customColor)
    }

    // MARK: - Overrides

    func testHighlightOverrideWinsOverAccentDefault() {
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            highlightColorHex: "#FF000080"
        )
        XCTAssertEqual(theme.selectionColor, Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 128.0 / 255.0))
    }

    func testTextOverrideWinsWhenReadable() {
        // Bright green on the dark system backdrop clears WCAG AA easily.
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            textColorHex: "#00FF00"
        )
        XCTAssertEqual(
            theme.resolvedTextColor(isSelected: false, isDarkAppearance: true),
            Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 1)
        )
        XCTAssertEqual(
            makeTheme(.system).resolvedTextColor(isSelected: false, isDarkAppearance: true),
            .primary
        )
    }

    func testInvalidOverridesFallBackToDefaults() {
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            highlightColorHex: "nope",
            textColorHex: "also nope"
        )
        XCTAssertNil(theme.highlightColor)
        XCTAssertNil(theme.textColor)
    }

    // MARK: - WCAG contrast math

    func testRelativeLuminanceExtremes() {
        XCTAssertEqual(PopupColorHex.relativeLuminance(.black), 0, accuracy: 0.001)
        XCTAssertEqual(PopupColorHex.relativeLuminance(.white), 1, accuracy: 0.001)
        // Pure red's WCAG relative luminance is its red coefficient.
        XCTAssertEqual(PopupColorHex.relativeLuminance(RGBA(r: 1, g: 0, b: 0)), 0.2126, accuracy: 0.001)
    }

    func testContrastRatioExtremes() {
        XCTAssertEqual(PopupColorHex.contrastRatio(.white, .black), 21, accuracy: 0.01)
        XCTAssertEqual(PopupColorHex.contrastRatio(.white, .white), 1, accuracy: 0.01)
        // Symmetric.
        let a = RGBA(hex: "#28303E")!
        XCTAssertEqual(
            PopupColorHex.contrastRatio(a, .white),
            PopupColorHex.contrastRatio(.white, a),
            accuracy: 0.001
        )
    }

    func testCompositeHalfBlackOverWhiteIsMidGray() {
        let result = PopupColorHex.composite(RGBA(r: 0, g: 0, b: 0, a: 0.5), over: .white)
        XCTAssertEqual(result.r, 0.5, accuracy: 0.001)
        XCTAssertEqual(result.g, 0.5, accuracy: 0.001)
        XCTAssertEqual(result.b, 0.5, accuracy: 0.001)
        XCTAssertEqual(result.a, 1)
    }

    func testSchemeChoiceUsesWCAGNotNaiveLuminance() {
        // Pure red: naive luminance says "dark" (0.21 < 0.5) → white text,
        // but WCAG contrast favors black text (5.25:1 vs 4.0:1).
        XCTAssertFalse(makeTheme(.custom, hex: "#FF0000").customColorIsDark)
        XCTAssertEqual(makeTheme(.custom, hex: "#FF0000").forcedColorScheme, .light)
        // Dark red keeps white text under both measures.
        XCTAssertTrue(makeTheme(.custom, hex: "#8B1E1E").customColorIsDark)
    }

    func testLowContrastTextOverrideIsHonoredButFlagged() {
        // Near-black text on a near-black custom background: unreadable
        // (≈1.2:1). The user's choice is still rendered — the low contrast
        // only drives the settings warning.
        let theme = PopupTheme(
            preset: .custom,
            customColorHex: "#202020",
            textColorHex: "#303030"
        )
        XCTAssertEqual(
            theme.resolvedTextColor(isSelected: false, isDarkAppearance: true),
            theme.textColor
        )
        let contrast = theme.textOverrideContrast(isDarkAppearance: true)
        XCTAssertNotNil(contrast)
        XCTAssertLessThan(contrast!, PopupTheme.minReadableContrast)
    }

    func testOverrideContrastDependsOnAppearanceForMaterialPresets() {
        // Bright green override: fine on the dark material approximation,
        // flagged on the light one — but rendered either way.
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            textColorHex: "#00FF00"
        )
        XCTAssertEqual(
            theme.resolvedTextColor(isSelected: false, isDarkAppearance: false),
            theme.textColor
        )
        XCTAssertGreaterThanOrEqual(
            theme.textOverrideContrast(isDarkAppearance: true)!,
            PopupTheme.minReadableContrast
        )
        XCTAssertLessThan(
            theme.textOverrideContrast(isDarkAppearance: false)!,
            PopupTheme.minReadableContrast
        )
    }

    func testOverrideContrastIncludesSelectedRowBackdrop() {
        // White text on high-contrast dark reads perfectly on normal rows,
        // but an opaque white highlight makes the selected row unreadable —
        // the reported (worst-case) contrast reflects that.
        let theme = PopupTheme(
            preset: .highContrastDark,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            highlightColorHex: "#FFFFFFFF",
            textColorHex: "#FFFFFF"
        )
        XCTAssertLessThan(
            theme.textOverrideContrast(isDarkAppearance: true)!,
            PopupTheme.minReadableContrast
        )
        // And the choice is still honored on the selected row.
        XCTAssertEqual(
            theme.resolvedTextColor(isSelected: true, isDarkAppearance: true),
            theme.textColor
        )
    }

    func testOpaqueHighlightFlipsSelectedRowText() {
        // High-contrast dark (white-on-black) with a fully opaque white
        // highlight: the selected row's semantic white text would vanish,
        // so it flips to black. Unselected rows keep the semantic color.
        let theme = PopupTheme(
            preset: .highContrastDark,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            highlightColorHex: "#FFFFFFFF"
        )
        XCTAssertEqual(theme.resolvedTextColor(isSelected: true, isDarkAppearance: true), .black)
        XCTAssertEqual(theme.resolvedTextColor(isSelected: false, isDarkAppearance: true), .primary)
    }

    func testTextOverrideContrastNilWithoutOverride() {
        XCTAssertNil(makeTheme(.system).textOverrideContrast(isDarkAppearance: true))
    }

    // MARK: - HSBA (custom color picker)

    func testHSBAFromColorRoundTripsHex() {
        for hex in ["#FF0000", "#00FF00", "#0000FF", "#28303E", "#F4EBD0", "#000000", "#FFFFFF"] {
            let rgba = PopupColorHex.components(from: hex)!
            let color = Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: 1)
            XCTAssertEqual(HSBAColor(color: color).hexString, hex)
        }
    }

    func testHSBAPreservesAlpha() {
        let hsba = HSBAColor(color: Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 0.5))
        XCTAssertEqual(hsba.alpha, 0.5, accuracy: 0.01)
    }

    func testHSBAKnownValues() {
        // Pure red: hue 0 (or the equivalent 1.0 — same point on the wheel),
        // full saturation and brightness.
        let red = HSBAColor(color: Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1))
        XCTAssertEqual(min(red.hue, 1 - red.hue), 0, accuracy: 0.01)
        XCTAssertEqual(red.saturation, 1, accuracy: 0.01)
        XCTAssertEqual(red.brightness, 1, accuracy: 0.01)

        // Mid gray: no saturation, half brightness.
        let gray = HSBAColor(color: Color(.sRGB, red: 0.5, green: 0.5, blue: 0.5, opacity: 1))
        XCTAssertEqual(gray.saturation, 0, accuracy: 0.01)
        XCTAssertEqual(gray.brightness, 0.5, accuracy: 0.01)
    }

    // MARK: - Source icons

    func testSourceIconsShownByDefault() {
        XCTAssertTrue(makeTheme(.system).showsSourceIcons)
    }

    func testSourceIconsCanBeDisabled() {
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            showsSourceIcons: false
        )
        XCTAssertFalse(theme.showsSourceIcons)
    }

    func testCurrentThemeReflectsSourceIconsSetting() {
        let original = SettingsManager.shared.popupShowsSourceIcons
        defer { SettingsManager.shared.popupShowsSourceIcons = original }

        SettingsManager.shared.popupShowsSourceIcons = false
        XCTAssertFalse(PopupTheme.current().showsSourceIcons)

        SettingsManager.shared.popupShowsSourceIcons = true
        XCTAssertTrue(PopupTheme.current().showsSourceIcons)
    }

    // MARK: - Popup content knobs

    func testContentKnobDefaults() {
        let theme = makeTheme(.system)
        XCTAssertEqual(theme.titleLineLimit, SettingsManager.defaultPopupTitleLineLimit)
        XCTAssertTrue(theme.showsTimestamps)
        XCTAssertTrue(theme.showsHintChips)
    }

    func testContentKnobsCanBeDisabled() {
        let theme = PopupTheme(
            preset: .system,
            customColorHex: SettingsManager.defaultPopupCustomColorHex,
            showsTimestamps: false,
            showsHintChips: false,
            titleLineLimit: 3
        )
        XCTAssertFalse(theme.showsTimestamps)
        XCTAssertFalse(theme.showsHintChips)
        XCTAssertEqual(theme.titleLineLimit, 3)
    }

    /// `.lineLimit(0)` hides the title outright and a huge limit would let one
    /// row swallow the popup — the theme clamps whatever it's handed.
    func testTitleLineLimitIsClampedByTheTheme() {
        func limit(_ value: Int) -> Int {
            PopupTheme(
                preset: .system,
                customColorHex: SettingsManager.defaultPopupCustomColorHex,
                titleLineLimit: value
            ).titleLineLimit
        }
        XCTAssertEqual(limit(0), SettingsManager.minPopupTitleLineLimit)
        XCTAssertEqual(limit(-5), SettingsManager.minPopupTitleLineLimit)
        XCTAssertEqual(limit(99), SettingsManager.maxPopupTitleLineLimit)
    }

    func testCurrentThemeReflectsContentSettings() {
        let settings = SettingsManager.shared
        let original = (settings.popupShowsTimestamps, settings.popupShowsHintChips, settings.popupTitleLineLimit)
        defer {
            settings.popupShowsTimestamps = original.0
            settings.popupShowsHintChips = original.1
            settings.popupTitleLineLimit = original.2
        }

        settings.popupShowsTimestamps = false
        settings.popupShowsHintChips = false
        settings.popupTitleLineLimit = 3
        var theme = PopupTheme.current()
        XCTAssertFalse(theme.showsTimestamps)
        XCTAssertFalse(theme.showsHintChips)
        XCTAssertEqual(theme.titleLineLimit, 3)

        settings.popupShowsTimestamps = true
        settings.popupShowsHintChips = true
        settings.popupTitleLineLimit = 1
        theme = PopupTheme.current()
        XCTAssertTrue(theme.showsTimestamps)
        XCTAssertTrue(theme.showsHintChips)
        XCTAssertEqual(theme.titleLineLimit, 1)
    }

    private func makeTheme(
        _ preset: PopupThemePreset,
        hex: String = SettingsManager.defaultPopupCustomColorHex,
        rounded: Bool = true
    ) -> PopupTheme {
        PopupTheme(preset: preset, customColorHex: hex, rounded: rounded)
    }
}
