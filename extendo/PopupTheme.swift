import Foundation

/// Visual style options for the quick-access popup. Raw values are persisted
/// in UserDefaults — don't rename cases without a migration.
public enum PopupThemePreset: String, Codable, CaseIterable {
    case system
    case liquidGlass
    case highContrastDark
    case highContrastLight
    case custom

    public var localizedTitle: String {
        switch self {
        case .system: return L(.presetSystem)
        case .liquidGlass: return L(.presetLiquidGlass)
        case .highContrastDark: return L(.presetHighContrastDark)
        case .highContrastLight: return L(.presetHighContrastLight)
        case .custom: return L(.presetCustom)
        }
    }
}

/// Minimal sRGB color value used for the contrast math below. Kept
/// UI-framework-free so the WCAG helpers stay trivially unit-testable.
struct RGBA: Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init?(hex: String) {
        guard let c = PopupColorHex.components(from: hex) else { return nil }
        self.init(r: c.r, g: c.g, b: c.b, a: c.a)
    }

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)
}

/// Pure hex-string <-> sRGB component helpers, kept UI-framework-free so
/// they're trivially unit-testable.
enum PopupColorHex {
    /// Parses "#RRGGBB", "RRGGBB", "#RRGGBBAA" or "RRGGBBAA" into 0–1 sRGB
    /// components. Returns nil for anything else.
    static func components(from hex: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6 || cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16) else { return nil }
        if cleaned.count == 6 {
            return (
                r: Double((value >> 16) & 0xFF) / 255.0,
                g: Double((value >> 8) & 0xFF) / 255.0,
                b: Double(value & 0xFF) / 255.0,
                a: 1.0
            )
        }
        return (
            r: Double((value >> 24) & 0xFF) / 255.0,
            g: Double((value >> 16) & 0xFF) / 255.0,
            b: Double((value >> 8) & 0xFF) / 255.0,
            a: Double(value & 0xFF) / 255.0
        )
    }

    static func hexString(r: Double, g: Double, b: Double) -> String {
        func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// Simple perceived luminance (0 = black, 1 = white). Superseded by
    /// `relativeLuminance` for text-color decisions; kept for callers that
    /// only need a cheap rough brightness estimate.
    static func luminance(r: Double, g: Double, b: Double) -> Double {
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG 2.x relative luminance — gamma-corrected sRGB, unlike
    /// `luminance(r:g:b:)`.
    static func relativeLuminance(_ c: RGBA) -> Double {
        func linear(_ v: Double) -> Double {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// WCAG contrast ratio between two opaque colors: 1 (identical) to 21
    /// (black on white).
    static func contrastRatio(_ a: RGBA, _ b: RGBA) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Standard source-over alpha compositing; the result is opaque
    /// (assumes `bg` is opaque, which popup backdrops are).
    static func composite(_ fg: RGBA, over bg: RGBA) -> RGBA {
        return RGBA(
            r: fg.r * fg.a + bg.r * (1 - fg.a),
            g: fg.g * fg.a + bg.g * (1 - fg.a),
            b: fg.b * fg.a + bg.b * (1 - fg.a),
            a: 1
        )
    }

    /// True when white text is at least as readable as black on `bg`,
    /// per WCAG contrast.
    static func prefersWhiteText(on bg: RGBA) -> Bool {
        return contrastRatio(.white, bg) >= contrastRatio(.black, bg)
    }
}

#if os(macOS)
import SwiftUI
import AppKit

/// Resolved popup appearance: turns the persisted preset + colors + shape
/// options into the concrete colors/materials the popup renders with.
struct PopupTheme: Equatable {
    /// Radius used when rounded corners are on; 0 when off.
    static let roundedCornerRadius: CGFloat = 10

    /// WCAG AA contrast threshold for normal-size text.
    static let minReadableContrast: Double = 4.5

    let preset: PopupThemePreset
    let customColor: Color
    /// True when white text reads better than black on the custom background,
    /// per WCAG contrast (drives the forced color scheme for `.custom`).
    let customColorIsDark: Bool
    let cornerRadius: CGFloat
    /// User override for the selected-row background; nil = accent-based default.
    let highlightColor: Color?
    /// User override for item text; nil = semantic .primary.
    let textColor: Color?
    /// When false, rich-text items render as plain text in the popup.
    let showsRichText: Bool
    /// When false, rows drop their leading source-app icon for a denser list.
    let showsSourceIcons: Bool
    /// When false, rows drop the "2m ago" component of their meta line (and
    /// the whole line when nothing else is left in it).
    let showsTimestamps: Bool
    /// When false, the footer hides its keyboard-hint chips. The item count
    /// and page controls are unaffected.
    let showsHintChips: Bool
    /// Lines of preview text a row's title may occupy, clamped to
    /// `SettingsManager.min/maxPopupTitleLineLimit` — 0 would hide the title
    /// entirely and an unbounded value would let one row swallow the popup.
    let titleLineLimit: Int
    /// Point size for item titles (and the search field).
    let itemFontSize: CGFloat
    /// Square edge of a row's leading source-app icon.
    let iconSize: CGFloat

    /// Point size for meta lines, section headers, and other secondary text.
    var metaFontSize: CGFloat { max(9, itemFontSize - 2) }

    /// Component values mirroring the above, kept for contrast math.
    private let solidBackgroundRGBA: RGBA?
    private let textOverrideRGBA: RGBA?
    private let highlightRGBA: RGBA

    init(
        preset: PopupThemePreset,
        customColorHex: String,
        rounded: Bool = true,
        highlightColorHex: String? = nil,
        textColorHex: String? = nil,
        showsRichText: Bool = true,
        showsSourceIcons: Bool = true,
        showsTimestamps: Bool = true,
        showsHintChips: Bool = true,
        titleLineLimit: Int = SettingsManager.defaultPopupTitleLineLimit,
        itemFontSize: CGFloat = CGFloat(SettingsManager.defaultPopupFontSize),
        iconSize: CGFloat = CGFloat(SettingsManager.defaultPopupIconSize)
    ) {
        self.preset = preset
        self.itemFontSize = itemFontSize
        self.iconSize = iconSize
        self.showsTimestamps = showsTimestamps
        self.showsHintChips = showsHintChips
        self.titleLineLimit = max(
            SettingsManager.minPopupTitleLineLimit,
            min(SettingsManager.maxPopupTitleLineLimit, titleLineLimit)
        )
        let customRGBA = RGBA(hex: customColorHex)
            ?? RGBA(hex: SettingsManager.defaultPopupCustomColorHex)!
        self.customColor = Color(.sRGB, red: customRGBA.r, green: customRGBA.g, blue: customRGBA.b, opacity: 1)
        self.customColorIsDark = PopupColorHex.prefersWhiteText(on: customRGBA)
        self.cornerRadius = rounded ? Self.roundedCornerRadius : 0
        self.showsRichText = showsRichText
        self.showsSourceIcons = showsSourceIcons

        switch preset {
        case .highContrastDark: solidBackgroundRGBA = .black
        case .highContrastLight: solidBackgroundRGBA = .white
        case .custom: solidBackgroundRGBA = customRGBA
        case .system, .liquidGlass: solidBackgroundRGBA = nil
        }

        textOverrideRGBA = textColorHex.flatMap(RGBA.init(hex:))
        self.textColor = Self.color(fromHex: textColorHex)

        let isHighContrast = preset == .highContrastDark || preset == .highContrastLight
        if let hex = highlightColorHex, let rgba = RGBA(hex: hex) {
            highlightRGBA = rgba
            highlightColor = Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
        } else {
            highlightColor = nil
            // Mirror the accent-based default so selected-row contrast math
            // matches what actually renders.
            let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            highlightRGBA = RGBA(
                r: Double(accent?.redComponent ?? 0),
                g: Double(accent?.greenComponent ?? 0.5),
                b: Double(accent?.blueComponent ?? 1),
                a: isHighContrast ? 0.45 : 0.2
            )
        }
    }

    static func current() -> PopupTheme {
        let settings = SettingsManager.shared
        return PopupTheme(
            preset: settings.popupThemePreset,
            customColorHex: settings.popupCustomColorHex,
            rounded: settings.popupRoundedCorners,
            highlightColorHex: settings.popupHighlightColorHex,
            textColorHex: settings.popupTextColorHex,
            showsRichText: settings.popupShowsRichText,
            showsSourceIcons: settings.popupShowsSourceIcons,
            showsTimestamps: settings.popupShowsTimestamps,
            showsHintChips: settings.popupShowsHintChips,
            titleLineLimit: settings.popupTitleLineLimit,
            itemFontSize: CGFloat(settings.popupFontSize),
            iconSize: CGFloat(settings.popupIconSize)
        )
    }

    private static func color(fromHex hex: String?) -> Color? {
        guard let hex, let rgba = PopupColorHex.components(from: hex) else { return nil }
        return Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }

    /// Solid fill for presets that don't use a blur material.
    var solidBackground: Color? {
        switch preset {
        case .highContrastDark: return .black
        case .highContrastLight: return .white
        case .custom: return customColor
        case .system, .liquidGlass: return nil
        }
    }

    /// Presets with a fixed background also fix the text palette so
    /// .primary/.secondary stay legible regardless of the system appearance.
    var forcedColorScheme: ColorScheme? {
        switch preset {
        case .highContrastDark: return .dark
        case .highContrastLight: return .light
        case .custom: return customColorIsDark ? .dark : .light
        case .system, .liquidGlass: return nil
        }
    }

    private var isHighContrast: Bool {
        preset == .highContrastDark || preset == .highContrastLight
    }

    var borderColor: Color {
        switch preset {
        case .highContrastDark: return Color.white.opacity(0.9)
        case .highContrastLight: return Color.black.opacity(0.9)
        case .liquidGlass: return Color.primary.opacity(0.06)
        case .system, .custom: return Color.primary.opacity(0.1)
        }
    }

    var borderWidth: CGFloat {
        isHighContrast ? 1 : 0.5
    }

    var selectionColor: Color {
        highlightColor ?? Color.accentColor.opacity(isHighContrast ? 0.45 : 0.2)
    }

    var hoverColor: Color {
        Color.primary.opacity(isHighContrast ? 0.12 : 0.05)
    }

    // MARK: - Contrast-aware text resolution

    // Approximate backdrops for the blur-material presets, used only for
    // contrast math (the true backdrop depends on what's behind the window).
    private static let darkMaterialBackdrop = RGBA(r: 0.13, g: 0.13, b: 0.14)
    private static let lightMaterialBackdrop = RGBA(r: 0.96, g: 0.96, b: 0.96)

    private func isDarkBackdrop(systemIsDark: Bool) -> Bool {
        switch forcedColorScheme {
        case .dark: return true
        case .light: return false
        default: return systemIsDark
        }
    }

    /// The opaque color a row's text actually sits on: the solid background
    /// (or a material approximation), with the highlight composited on top
    /// for selected rows.
    private func backdrop(isSelected: Bool, systemIsDark: Bool) -> RGBA {
        let base = solidBackgroundRGBA
            ?? (isDarkBackdrop(systemIsDark: systemIsDark) ? Self.darkMaterialBackdrop : Self.lightMaterialBackdrop)
        return isSelected ? PopupColorHex.composite(highlightRGBA, over: base) : base
    }

    /// Concrete text color for a row. An explicit user override always wins —
    /// the Appearance pane warns about low contrast instead of second-guessing
    /// the choice here. In automatic mode the color is contrast-checked
    /// (WCAG AA) against the row's actual backdrop, so a highlight color that
    /// swallows the semantic label color flips the selected row's text.
    func resolvedTextColor(isSelected: Bool, isDarkAppearance: Bool) -> Color {
        if let textColor {
            return textColor
        }

        let bg = backdrop(isSelected: isSelected, systemIsDark: isDarkAppearance)
        let semantic: RGBA = isDarkBackdrop(systemIsDark: isDarkAppearance) ? .white : .black
        if PopupColorHex.contrastRatio(semantic, bg) >= Self.minReadableContrast {
            return .primary
        }
        return Self.legibleTextColor(on: bg)
    }

    /// Contrast of the user's text override against the popup backdrop —
    /// the worse of the unselected and selected (highlight-composited) rows.
    /// nil when no override is set. The Appearance pane uses this to warn
    /// about visibility; the color itself is still honored.
    func textOverrideContrast(isDarkAppearance: Bool) -> Double? {
        guard let override = textOverrideRGBA else { return nil }
        return min(
            PopupColorHex.contrastRatio(override, backdrop(isSelected: false, systemIsDark: isDarkAppearance)),
            PopupColorHex.contrastRatio(override, backdrop(isSelected: true, systemIsDark: isDarkAppearance))
        )
    }

    private static func legibleTextColor(on bg: RGBA) -> Color {
        PopupColorHex.prefersWhiteText(on: bg) ? .white : .black
    }
}

/// Outline of the popup: a rounded rect, optionally with a small arrow notch
/// on the top edge pointing at the menu bar icon that summoned it. With
/// `arrowMidX == nil` this is exactly a rounded rectangle, so the hotkey
/// popup and settings preview render unchanged.
struct PopupBubbleShape: Shape {
    static let arrowHeight: CGFloat = 8
    static let arrowWidth: CGFloat = 24

    var cornerRadius: CGFloat
    /// X position (in the shape's own coordinates) the arrow points at.
    var arrowMidX: CGFloat?

    func path(in rect: CGRect) -> Path {
        guard let arrowMidX else {
            return Path(roundedRect: rect, cornerRadius: cornerRadius)
        }

        let r = min(cornerRadius, rect.width / 2)
        let top = rect.minY + Self.arrowHeight
        let halfArrow = Self.arrowWidth / 2
        // Keep the whole arrow clear of the rounded corners.
        let mid = min(max(arrowMidX, rect.minX + r + halfArrow), rect.maxX - r - halfArrow)

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: top))
        // Arrow: up to a slightly rounded apex, back down.
        p.addLine(to: CGPoint(x: mid - halfArrow, y: top))
        p.addLine(to: CGPoint(x: mid - 3, y: rect.minY + 1.5))
        p.addQuadCurve(
            to: CGPoint(x: mid + 3, y: rect.minY + 1.5),
            control: CGPoint(x: mid, y: rect.minY - 0.5)
        )
        p.addLine(to: CGPoint(x: mid + halfArrow, y: top))
        // Body: top edge → clockwise around the rounded rect.
        p.addLine(to: CGPoint(x: rect.maxX - r, y: top))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: top + r),
            radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX, y: top + r))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: top + r),
            radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
        )
        p.closeSubpath()
        return p
    }
}

/// Background layer for the popup (and the Appearance settings preview).
/// Liquid Glass uses the real glass material when built with the macOS 26
/// SDK and running on macOS 26+; otherwise it degrades to a translucent
/// HUD material.
struct PopupThemeBackground: View {
    let theme: PopupTheme
    /// Shape the glass material is rendered into. Defaults to the plain
    /// rounded rect; the menu bar popup passes its arrow-notched bubble.
    var shape: PopupBubbleShape? = nil

    private var glassShape: PopupBubbleShape {
        shape ?? PopupBubbleShape(cornerRadius: theme.cornerRadius, arrowMidX: nil)
    }

    var body: some View {
        if let solid = theme.solidBackground {
            solid
        } else if theme.preset == .liquidGlass {
            liquidGlass
        } else {
            VisualEffectView(material: .popover, blendingMode: .behindWindow)
        }
    }

    @ViewBuilder
    private var liquidGlass: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(.regular, in: glassShape)
        } else {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
        }
#else
        VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
#endif
    }
}

extension PopupTheme {
    /// SwiftUI Color -> "#RRGGBB" (or "#RRGGBBAA" when `includeAlpha`), via
    /// sRGB. Returns nil for colors that can't be converted (e.g. catalog
    /// colors with no sRGB representation).
    static func hexString(from color: Color, includeAlpha: Bool = false) -> String? {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let base = PopupColorHex.hexString(
            r: Double(srgb.redComponent),
            g: Double(srgb.greenComponent),
            b: Double(srgb.blueComponent)
        )
        guard includeAlpha else { return base }
        let alphaByte = Int((max(0, min(1, Double(srgb.alphaComponent))) * 255).rounded())
        return base + String(format: "%02X", alphaByte)
    }
}
#endif // os(macOS)
