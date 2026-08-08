#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

/// Renders the Mac App Store marketing screenshots straight to PNG via
/// `ImageRenderer`. No app launch, no permissions, no screen-capture flake.
/// Each frame is 1440×900 logical points, rendered at 2x (2880×1800 pixels)
/// which is the recommended Mac App Store screenshot size.
///
/// Output: ~/Library/Containers/com.tjq.extendo/Data/tmp/extendo-appstore-screenshots/
/// The submission tooling, which lives outside this repository, collects them
/// from there.
@MainActor
final class AppStoreScreenshotTests: XCTestCase {

    private static let frameSize = CGSize(width: 1440, height: 900)
    private static let renderScale: CGFloat = 2.0

    // MARK: - Screenshots

    func test01PopupHero() throws {
        try render(
            filename: "01-popup-hero.png",
            scheme: .dark,
            content: HeroFrame(
                eyebrow: "⌘⌥V",
                headline: "your last copies,\none keystroke away",
                subhead: "a clipboard popup that opens where your cursor is."
            ) {
                MarketingPopup(items: self.heroItems, selectedIndex: 2)
            }
        )
    }

    func test02MenuBarDropdown() throws {
        try render(
            filename: "02-menu-bar.png",
            scheme: .light,
            content: HeroFrame(
                eyebrow: "menu bar native",
                headline: "lives in your menu bar.\nnot in your dock.",
                subhead: "click the e — paste any of your last ten copies."
            ) {
                MarketingMenuBar(items: self.menuItems)
            }
        )
    }

    func test03Customize() throws {
        try render(
            filename: "03-customize.png",
            scheme: .dark,
            content: HeroFrame(
                eyebrow: "Settings → Appearance",
                headline: "your clipboard,\nyour look.",
                subhead: "themes, custom colors, corner position, text and icon size — tuned in Settings, previewed live."
            ) {
                MarketingThemeFan(items: self.themeFanItems)
            }
        )
    }

    func test04Shortcuts() throws {
        try render(
            filename: "04-shortcuts.png",
            scheme: .dark,
            content: HeroFrame(
                eyebrow: "⌘⌥1 — ⌘⌥0",
                headline: "ten global hotkeys.\npaste anything in two keys.",
                subhead: "your top ten copies, always one chord away."
            ) {
                MarketingShortcuts()
            }
        )
    }

    func test05SyncPrivacy() throws {
        try render(
            filename: "05-sync.png",
            scheme: .light,
            content: HeroFrame(
                eyebrow: "end-to-end encrypted iCloud sync",
                headline: "your clipboard,\non your iphone.",
                subhead: "pair the two devices with a one-time 6-digit code. off by default."
            ) {
                MarketingSyncPane()
            }
        )
    }

    func test06Pinning() throws {
        try render(
            filename: "06-pinning.png",
            scheme: .dark,
            content: HeroFrame(
                eyebrow: "⌥P to pin",
                headline: "pin the snippets\nyou actually re-use.",
                subhead: "templates, signatures, common addresses — always at the top."
            ) {
                MarketingPopup(items: self.pinnedItems, selectedIndex: 0, showPinSeparator: true)
            }
        )
    }

    // MARK: - Render

    private func render<Content: View>(
        filename: String,
        scheme: ColorScheme,
        content: Content
    ) throws {
        let view = content
            .environment(\.colorScheme, scheme)
            .frame(width: Self.frameSize.width, height: Self.frameSize.height)
            .fixedSize()

        let renderer = ImageRenderer(content: view)
        renderer.scale = Self.renderScale
        renderer.isOpaque = true

        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to render \(filename)")
            return
        }

        let url = Self.outputDir.appendingPathComponent(filename)
        try png.write(to: url)
        print("[appstore-screenshot-output] \(url.path)")
    }

    private static var outputDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-appstore-screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: - Sample data

    private var heroItems: [ClipboardItem] {
        [
            .previewText("Newsletter template — Q2 launch announcement", pinned: true),
            .previewText("git rebase -i origin/main"),
            .previewText("https://github.com/openai/whisper/pull/1842"),
            .previewText("func calculateTotal(_ items: [Item]) -> Decimal"),
            .previewText("Meeting notes: roadmap priorities, Q2 hiring plan"),
            .previewText("415 Mission St, Suite 4200, San Francisco, CA 94105"),
            .previewText("npm run build && npm run test:e2e -- --headed"),
        ]
    }

    private var pinnedItems: [ClipboardItem] {
        [
            .previewText("Email signature — best, t", pinned: true),
            .previewText("Stripe test card: 4242 4242 4242 4242", pinned: true),
            .previewText("https://app.notion.so/team/standup-template", pinned: true),
            .previewText("Meeting notes from this morning's design review"),
            .previewText("docker compose up --build api worker"),
            .previewText("kubectl get pods -n production --watch"),
            .previewText("https://linear.app/extendo/issue/EXT-241"),
        ]
    }

    /// Short strings so three narrow cards truncate gracefully.
    private var themeFanItems: [ClipboardItem] {
        [
            .previewText("standup notes — tue"),
            .previewText("git push origin main"),
            .previewText("hello@poob.me"),
            .previewText("415-555-0102"),
        ]
    }

    private var menuItems: [String] {
        [
            "https://github.com/openai/whisper",
            "func calculateTotal(_ items: [Item]) -> Decimal",
            "Meeting notes: Q2 roadmap priorities",
            "ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB…",
            "SELECT * FROM users WHERE created_at > …",
        ]
    }
}

// MARK: - Hero framing

/// Wraps a marketing-style App Store frame: gradient backdrop, headline on
/// the left, app artwork on the right. Keeps the entire frame inside a
/// `ZStack` so `ImageRenderer` can capture it in one shot.
private struct HeroFrame<Artwork: View>: View {
    let eyebrow: String
    let headline: String
    let subhead: String
    @ViewBuilder let artwork: () -> Artwork

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            backdrop

            HStack(spacing: 80) {
                VStack(alignment: .leading, spacing: 24) {
                    Text(eyebrow)
                        .font(.system(size: 18, weight: .medium, design: .monospaced))
                        .foregroundColor(eyebrowColor)
                        .tracking(2)

                    Text(headline)
                        .font(.system(size: 56, weight: .light))
                        .foregroundColor(headlineColor)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 520, alignment: .leading)

                    Text(subhead)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundColor(subheadColor)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 480, alignment: .leading)
                }
                .frame(width: 520, alignment: .leading)

                artwork()
                    .frame(maxWidth: 600)
            }
            .padding(.horizontal, 80)
        }
        .frame(width: 1440, height: 900)
        .clipped()
    }

    private var backdrop: some View {
        Group {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.08, green: 0.08, blue: 0.12),
                        Color(red: 0.14, green: 0.12, blue: 0.20),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.97, green: 0.97, blue: 0.99),
                        Color(red: 0.92, green: 0.93, blue: 0.97),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var eyebrowColor: Color {
        colorScheme == .dark ? Color(white: 0.55) : Color(white: 0.40)
    }

    private var headlineColor: Color {
        colorScheme == .dark ? Color(white: 0.96) : Color(white: 0.10)
    }

    private var subheadColor: Color {
        colorScheme == .dark ? Color(white: 0.70) : Color(white: 0.35)
    }
}

// MARK: - Render-friendly popup

private struct MarketingPopup: View {
    let items: [ClipboardItem]
    let selectedIndex: Int
    var showPinSeparator: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search field
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Text("Search clipboard…")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Hint chips
            HStack(spacing: 12) {
                HintChip(symbol: "↑↓", text: "to navigate")
                HintChip(symbol: "↵", text: "to select")
                HintChip(symbol: "⌥P", text: "to pin")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()

            // Items
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if showPinSeparator, shouldShowSectionDivider(at: index) {
                        Divider().padding(.vertical, 2)
                    }
                    ClipboardItemRow(
                        index: index,
                        item: item,
                        isSelected: index == selectedIndex,
                        blobDirectory: nil,
                        theme: PopupTheme(
                            preset: .system,
                            customColorHex: SettingsManager.defaultPopupCustomColorHex
                        ),
                        onSelect: {},
                        onTogglePin: {}
                    )
                }
            }
            .padding(.vertical, 4)
        }
        .frame(width: 460)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: shadowColor, radius: 40, x: 0, y: 20)
    }

    private func shouldShowSectionDivider(at index: Int) -> Bool {
        guard index > 0 else { return false }
        return items[index - 1].isPinned && !items[index].isPinned
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black.opacity(0.55) : Color.black.opacity(0.20)
    }
}

// MARK: - Render-friendly theme fan

/// Three compact popups side by side, each dressed in a different
/// `PopupTheme` (and its own text/icon size) to sell the Appearance settings.
private struct MarketingThemeFan: View {
    let items: [ClipboardItem]

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            MarketingThemeCard(
                caption: "liquid glass",
                theme: PopupTheme(
                    preset: .liquidGlass,
                    customColorHex: SettingsManager.defaultPopupCustomColorHex
                ),
                items: items,
                selectedIndex: 1
            )
            MarketingThemeCard(
                caption: "high contrast",
                theme: PopupTheme(
                    preset: .highContrastDark,
                    customColorHex: SettingsManager.defaultPopupCustomColorHex,
                    itemFontSize: 13,
                    iconSize: 24
                ),
                items: items,
                selectedIndex: 1
            )
            .offset(y: -24)
            MarketingThemeCard(
                caption: "custom color",
                theme: PopupTheme(
                    preset: .custom,
                    customColorHex: "#0E5A4A",
                    itemFontSize: 14,
                    iconSize: 28
                ),
                items: items,
                selectedIndex: 1
            )
        }
    }
}

private struct MarketingThemeCard: View {
    let caption: String
    let theme: PopupTheme
    let items: [ClipboardItem]
    let selectedIndex: Int

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    ClipboardItemRow(
                        index: index,
                        item: item,
                        isSelected: index == selectedIndex,
                        blobDirectory: nil,
                        theme: theme,
                        onSelect: {},
                        onTogglePin: {}
                    )
                }
            }
            .padding(.vertical, 6)
            .frame(width: 214)
            .background(
                RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous)
                    .stroke(theme.borderColor, lineWidth: theme.borderWidth)
            )
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius, style: .continuous))
            .environment(\.colorScheme, theme.forcedColorScheme ?? .dark)
            .shadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 14)

            Text(caption)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(Color(white: 0.60))
                .tracking(1)
        }
    }

    /// `ImageRenderer` can't rasterize the popup's real blur material (it
    /// needs a backing window), so material presets get a translucent
    /// stand-in over the frame's gradient.
    private var cardBackground: Color {
        theme.solidBackground ?? Color(white: 0.13).opacity(0.88)
    }
}

// MARK: - Render-friendly menu bar dropdown

private struct MarketingMenuBar: View {
    let items: [String]

    var body: some View {
        VStack(spacing: 0) {
            // Status bar strip
            HStack(spacing: 12) {
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor.opacity(0.18))
                        .frame(width: 26, height: 20)
                    Text("e")
                        .font(.system(size: 13, weight: .bold))
                        .scaleEffect(x: 1.4, y: 1.0)
                        .foregroundColor(.primary)
                }
                Image(systemName: "wifi").font(.system(size: 13))
                Image(systemName: "battery.75").font(.system(size: 14))
                Text("9:41 AM").font(.system(size: 12))
            }
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Color.primary.opacity(0.06))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 0.5)
            }

            // Dropdown
            HStack {
                Spacer()
                VStack(alignment: .leading, spacing: 0) {
                    Text("Clipboard History")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack(spacing: 8) {
                            Text("⌘⌥\(index + 1)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 36, alignment: .leading)
                            Text(item)
                                .font(.system(size: 13))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(index == 1 ? Color.accentColor : Color.clear)
                        .foregroundColor(index == 1 ? .white : .primary)
                    }

                    Divider().padding(.vertical, 4)

                    DropdownRow(title: "Clear History", shortcut: nil)
                    DropdownRow(title: "Settings…", shortcut: "⌘,")
                    Divider().padding(.vertical, 4)
                    DropdownRow(title: "Quit extendo", shortcut: "⌘Q")
                }
                .padding(.vertical, 4)
                .frame(width: 340)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 28, x: 0, y: 12)
                .padding(.trailing, 28)
                .padding(.top, -2)
            }
        }
        .frame(width: 560)
        .padding(.bottom, 200)
    }
}

private struct DropdownRow: View {
    let title: String
    let shortcut: String?

    var body: some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            if let s = shortcut {
                Text(s).font(.system(size: 13)).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

// MARK: - Render-friendly shortcuts grid

private struct MarketingShortcuts: View {
    @Environment(\.colorScheme) private var colorScheme

    private let snippets: [String] = [
        "https://extendo.app",
        "you@example.com",
        "tjq",
        "https://github.com/tjq/extendo",
        "Best,\nt",
        "415-555-0102",
        "function debounce(fn, ms)",
        "Q2 roadmap notes",
        "TODO: review PR #482",
        "extendo - clipboard manager",
    ]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<5, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(0..<2, id: \.self) { col in
                        let i = row + col * 5
                        ShortcutCard(
                            hotkey: "⌘⌥\(i + 1 == 10 ? "0" : "\(i + 1)")",
                            text: snippets[i]
                        )
                    }
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackdrop)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.18), radius: 40, x: 0, y: 20)
    }

    private var cardBackdrop: Color {
        colorScheme == .dark
            ? Color(white: 0.10)
            : Color(white: 0.99)
    }
}

private struct ShortcutCard: View {
    let hotkey: String
    let text: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            Text(hotkey)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundColor(.accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.accentColor.opacity(0.14))
                )
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 240, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowBackdrop)
        )
    }

    private var rowBackdrop: Color {
        colorScheme == .dark ? Color(white: 0.14) : Color(white: 0.96)
    }
}

// MARK: - Render-friendly sync pane (settings-style card)

private struct MarketingSyncPane: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.accentColor)
                Text("iCloud sync")
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text("on")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(Color.green.opacity(0.12))
                )
            }

            Divider()

            Group {
                SyncBullet(
                    icon: "lock.shield.fill",
                    title: "end-to-end encrypted",
                    detail: "items sealed with an AES-256-GCM key that lives only on your paired devices. iCloud only ever sees ciphertext."
                )
                SyncBullet(
                    icon: "qrcode.viewfinder",
                    title: "explicit pairing",
                    detail: "share the key with your iPhone via a one-time 6-digit code shown in Settings → Sync."
                )
                SyncBullet(
                    icon: "key.slash",
                    title: "sensitive items stay local",
                    detail: "API keys, JWTs, OTPs and credit cards are detected on-device and held back from sync."
                )
            }
        }
        .padding(28)
        .frame(width: 520, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.15), radius: 40, x: 0, y: 20)
    }
}

private struct SyncBullet: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(.accentColor)
                .frame(width: 24, alignment: .center)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
#endif // os(macOS)
