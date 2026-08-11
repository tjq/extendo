#if os(macOS)
import SwiftUI
import AppKit

struct ClipboardPopupView: View {
    /// The popup's fixed width. Everything inside must be able to lay out
    /// within it: SwiftUI does not shrink content to fit a fixed frame, it
    /// centers the oversized content and lets the clip shape eat both edges
    /// (which is how the row icons used to disappear off the left side).
    static let width: CGFloat = 400
    /// Horizontal inset shared by every row, so fit math can subtract it.
    static let horizontalPadding: CGFloat = 12
    /// Fallback cap on the item list's height, used by call sites that don't
    /// pass one (previews, screenshot renders). Tall enough that a
    /// default-sized page (10 items) never scrolls.
    static let defaultMaxListHeight: CGFloat = 600

    let items: [ClipboardItem]
    let selectedIndex: Int
    let searchQuery: String
    let blobDirectory: URL?
    let onSearchChange: (String) -> Void
    let onSelect: (Int) -> Void
    let onTogglePin: (Int) -> Void
    // Paging metadata. `items` is just the current page; the defaults describe
    // a single unpaged list so preview/screenshot call sites don't need them.
    var currentPage: Int = 0
    var pageCount: Int = 1
    var totalItemCount: Int? = nil
    var onPageChange: (Int) -> Void = { _ in }
    // Menu-bar chrome: header actions + the arrow notch pointing at the
    // status item. All default to nil so hotkey/preview/test call sites are
    // unchanged — the header row only renders when actions are provided.
    var historyCount: Int? = nil
    var onOpenSettings: (() -> Void)? = nil
    var onClearUnpinned: (() -> Void)? = nil
    var onClearAll: (() -> Void)? = nil
    var onQuit: (() -> Void)? = nil
    var arrowMidX: CGFloat? = nil
    /// Height cap for the item list. The shipping popup passes a value derived
    /// from the target screen so a whole page always fits without scrolling;
    /// the ScrollView behind it is a safety valve for small screens combined
    /// with a large "items per page" setting.
    var maxListHeight: CGFloat = ClipboardPopupView.defaultMaxListHeight

    @FocusState private var searchFocused: Bool
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: PopupTheme { .current() }

    private var showsHeader: Bool {
        onOpenSettings != nil || onQuit != nil || onClearUnpinned != nil || onClearAll != nil
    }

    private var bubbleShape: PopupBubbleShape {
        PopupBubbleShape(cornerRadius: theme.cornerRadius, arrowMidX: arrowMidX)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsHeader {
                headerBar
                Divider()
            }

            // Search field
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                TextField(L(.searchPlaceholder), text: Binding(
                    get: { searchQuery },
                    set: { onSearchChange($0) }
                ))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .font(.system(size: theme.itemFontSize))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            // Items list
            if items.isEmpty {
                Text(searchQuery.isEmpty ? L(.noItemsYet) : L(.noMatches))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 20)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(rowGroups) { group in
                                if let title = group.title {
                                    Text(title)
                                        .font(.system(size: theme.metaFontSize, weight: .semibold))
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.top, 8)
                                        .padding(.bottom, 2)
                                }
                                ForEach(group.rows, id: \.item.id) { row in
                                    ClipboardItemRow(
                                        index: row.index,
                                        item: row.item,
                                        isSelected: row.index == selectedIndex,
                                        blobDirectory: blobDirectory,
                                        theme: theme,
                                        onSelect: { onSelect(row.index) },
                                        onTogglePin: { onTogglePin(row.index) }
                                    )
                                    .id(row.item.id)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxHeight: maxListHeight)
                    .onChange(of: selectedIndex) { _, newValue in
                        guard newValue >= 0 && newValue < items.count else { return }
                        withAnimation(.linear(duration: 0.08)) {
                            proxy.scrollTo(items[newValue].id, anchor: .center)
                        }
                    }
                }
            }

            if footerHasContent {
                Divider()
                footerBar
            }
        }
        .padding(.top, arrowMidX != nil ? PopupBubbleShape.arrowHeight : 0)
        .frame(width: Self.width)
        .background(PopupThemeBackground(theme: theme, shape: bubbleShape))
        .clipShape(bubbleShape)
        .overlay(
            bubbleShape
                .stroke(theme.borderColor, lineWidth: theme.borderWidth)
        )
        .environment(\.colorScheme, theme.forcedColorScheme ?? systemColorScheme)
        .onAppear { searchFocused = true }
    }

    // MARK: - Footer bar (keyboard hints + count/page indicator)

    /// Whether the footer row would draw anything at all. Every piece of it is
    /// conditional — chips on the Appearance setting, the item count on there
    /// being no header to hold it, the pager on there being more than one page
    /// — so all three can be off at once. That's the *common* case for the
    /// menu-bar popup with "Show keyboard hints" off (the header always owns
    /// the count there, and ≤10 items is one page), and it used to leave a
    /// divider above an empty ~13pt strip. The gates below must stay in sync
    /// with `footerRow(hints:showsLabels:)`.
    private var footerHasContent: Bool {
        if !footerHints.isEmpty { return true }
        if !showsHeader && !items.isEmpty { return true }
        return pageCount > 1
    }

    /// Keyboard hints, most important first. The footer sheds them from the
    /// end when the full set won't fit. Empty when Appearance > "Show keyboard
    /// hints" is off — the footer keeps its count and pager either way, and
    /// every `ViewThatFits` candidate degenerates to that same bare row, so
    /// the fit chain stays valid rather than needing a second shape.
    private var footerHints: [PopupHint] {
        guard theme.showsHintChips else { return [] }
        var hints: [PopupHint] = [
            PopupHint(id: "navigate", symbol: "↑↓", text: L(.toNavigate)),
            PopupHint(id: "select", symbol: "↵", text: L(.toSelect)),
            PopupHint(id: "pastePlain", symbol: "⌥⇧↵", text: L(.toPastePlain), help: L(.pastePlainHint)),
            PopupHint(id: "pin", symbol: "⌥P", text: L(.toPin)),
            PopupHint(id: "delete", symbol: "⌘⌫", text: L(.toDelete)),
        ]
        if pageCount > 1 {
            hints.append(PopupHint(id: "page", symbol: "←→", text: L(.toPage)))
        }
        return hints
    }

    /// The hint row is the widest thing in the popup and the popup's width is
    /// fixed, so laying it out at its natural width overflows the frame and
    /// gets clipped on *both* edges — that's what used to cut the row icons
    /// off on the left. `ViewThatFits` picks the richest variant that
    /// actually fits the 440pt frame; the last candidate is small enough to
    /// fit in any locale, so the row can never overflow again.
    private var footerBar: some View {
        let hints = footerHints
        return ViewThatFits(in: .horizontal) {
            footerRow(hints: hints)
            footerRow(hints: Array(hints.prefix(4)))
            footerRow(hints: Array(hints.prefix(3)))
            footerRow(hints: Array(hints.prefix(2)))
            footerRow(hints: Array(hints.prefix(2)), showsLabels: false)
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.vertical, 6)
    }

    /// One candidate footer layout. Dropped labels stay reachable as tooltips
    /// so a narrowed row still explains itself on hover.
    private func footerRow(hints: [PopupHint], showsLabels: Bool = true) -> some View {
        HStack(spacing: 10) {
            ForEach(hints) { hint in
                HintChip(symbol: hint.symbol, text: showsLabels ? hint.text : nil)
                    .help(hint.help ?? hint.text)
            }
            Spacer(minLength: 0)
            if !showsHeader && !items.isEmpty {
                Text(itemCountLabel)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize()
            }
            if pageCount > 1 {
                pageControls
            }
        }
    }

    private var pageControls: some View {
        HStack(spacing: 6) {
            Button(action: { onPageChange(-1) }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .disabled(currentPage == 0)
            .opacity(currentPage == 0 ? 0.35 : 1)
            Text(LocalizationManager.shared.string(.pageIndicator, currentPage + 1, pageCount))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .fixedSize()
            Button(action: { onPageChange(1) }) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .disabled(currentPage == pageCount - 1)
            .opacity(currentPage == pageCount - 1 ? 0.35 : 1)
        }
    }

    // MARK: - Header bar (menu bar popup chrome)

    private var headerBar: some View {
        ZStack {
            if let historyCount {
                Text(LocalizationManager.shared.string(.itemsHeader, historyCount))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 12) {
                if let onOpenSettings {
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.plain)
                    .help(L(.settings))
                }
                if onClearUnpinned != nil || onClearAll != nil {
                    Divider()
                        .frame(height: 14)
                    Menu {
                        if let onClearUnpinned {
                            Button(L(.clearUnpinnedOnly), action: onClearUnpinned)
                        }
                        if let onClearAll {
                            Button(role: .destructive, action: onClearAll) {
                                Text(L(.clearEverything))
                            }
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L(.clearHistory))
                }
                Spacer(minLength: 0)
                if let onQuit {
                    Button(action: onQuit) {
                        Image(systemName: "power")
                    }
                    .buttonStyle(.plain)
                    .help(L(.quit))
                }
            }
            .font(.system(size: 13))
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Grouping

    private struct RowGroup: Identifiable {
        let id: Int
        let title: String?
        var rows: [(index: Int, item: ClipboardItem)]
    }

    /// Rows of the current page, grouped under "Pinned" / day headers
    /// ("Today", "Yesterday", …). Search results skip the headers — a filtered
    /// list reads better flat.
    private var rowGroups: [RowGroup] {
        guard searchQuery.isEmpty else {
            return [RowGroup(id: 0, title: nil, rows: Array(items.enumerated().map { ($0, $1) }))]
        }
        var groups: [RowGroup] = []
        for (index, item) in items.enumerated() {
            let title = item.isPinned
                ? L(.pinnedSection)
                : PopupItemMeta.sectionTitle(for: PopupItemMeta.dayKey(for: item.createdAt))
            if let lastIndex = groups.indices.last, groups[lastIndex].title == title {
                groups[lastIndex].rows.append((index, item))
            } else {
                groups.append(RowGroup(id: groups.count, title: title, rows: [(index, item)]))
            }
        }
        return groups
    }

    private var itemCountLabel: String {
        let count = totalItemCount ?? items.count
        let key: LocalizedString = count == 1 ? .itemCountSingular : .itemCountPlural
        return LocalizationManager.shared.string(key, count)
    }
}

/// One keyboard hint in the popup footer. `id` is a stable key (not the
/// label) so the hint list keeps its identity across locales.
struct PopupHint: Identifiable, Equatable {
    let id: String
    let symbol: String
    let text: String
    var help: String? = nil
}

/// Single ⌘+key/symbol chip used in the popup's hint bar. Pulled out so the
/// row stays scannable when more shortcuts are added. `text` is optional:
/// the footer drops labels before it drops whole chips when space is tight.
struct HintChip: View {
    let symbol: String
    var text: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            Text(symbol)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
            if let text {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Resolves a source bundle identifier to the app's display name + icon.
/// Cached — rows re-render on every selection move and NSWorkspace lookups
/// aren't free.
enum SourceAppInfo {
    private static var cache: [String: (name: String, icon: NSImage)?] = [:]

    static func lookup(_ bundleIdentifier: String?) -> (name: String, icon: NSImage)? {
        guard let bundleIdentifier else { return nil }
        if let cached = cache[bundleIdentifier] {
            return cached
        }
        var result: (name: String, icon: NSImage)? = nil
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            result = (name, NSWorkspace.shared.icon(forFile: url.path))
        }
        cache[bundleIdentifier] = result
        return result
    }
}

struct ClipboardItemRow: View {
    let index: Int
    let item: ClipboardItem
    let isSelected: Bool
    let blobDirectory: URL?
    let theme: PopupTheme
    let onSelect: () -> Void
    let onTogglePin: () -> Void

    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    /// Contrast-checked against this row's actual backdrop (background +
    /// highlight when selected), so text stays readable whatever colors the
    /// user picked.
    private var itemTextColor: Color {
        theme.resolvedTextColor(isSelected: isSelected, isDarkAppearance: colorScheme == .dark)
    }

    private var sourceApp: (name: String, icon: NSImage)? {
        SourceAppInfo.lookup(item.sourceBundleIdentifier)
    }

    private var linkURL: URL? {
        item.kind == .text ? PopupItemMeta.linkURL(from: item.displayText) : nil
    }

    private var colorSwatchHex: String? {
        guard item.kind == .text else { return nil }
        return PopupItemMeta.colorHex(from: item.displayText)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 8) {
                leadingIcon

                VStack(alignment: .leading, spacing: 2) {
                    titleLine
                    metaLine
                }

                Spacer(minLength: 0)

                trailingBadge

                // Pin toggle (visible on hover/selection)
                if isHovered || isSelected {
                    Button(action: onTogglePin) {
                        Image(systemName: item.isPinned ? "pin.slash" : "pin")
                            .font(.system(size: theme.metaFontSize))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? L(.unpin) : L(.pin))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(backgroundColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovered = hovering }
        .help(hoverPreview)
    }

    // MARK: - Leading icon (source app)

    /// The icon's slot is fixed to `theme.iconSize` (not flexible) so the
    /// icon is never the thing that gets squeezed when a row is tight — the
    /// title text compresses instead.
    @ViewBuilder
    private var leadingIcon: some View {
        if theme.showsSourceIcons {
            Group {
                if let app = sourceApp {
                    Image(nsImage: app.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.06))
                        .overlay(
                            kindIcon
                                .font(.system(size: theme.iconSize * 0.45))
                                .foregroundColor(.secondary)
                        )
                }
            }
            .frame(width: theme.iconSize, height: theme.iconSize)
            .layoutPriority(1)
        }
    }

    // MARK: - Title + meta

    @ViewBuilder
    private var titleLine: some View {
        if linkURL != nil {
            HStack(spacing: 5) {
                Image(systemName: "link")
                    .font(.system(size: theme.metaFontSize))
                Text(titleText)
                    .font(.system(size: theme.itemFontSize, weight: .medium))
                    .lineLimit(theme.titleLineLimit)
            }
            .foregroundColor(.accentColor)
        } else if item.kind == .richText,
                  theme.showsRichText,
                  let attributed = item.loadAttributedPreview(from: blobDirectory) {
            Text(attributed)
                .font(.system(size: theme.itemFontSize))
                .lineLimit(theme.titleLineLimit)
        } else {
            Text(titleText)
                .font(.system(size: theme.itemFontSize, weight: .medium))
                .foregroundColor(itemTextColor)
                .lineLimit(theme.titleLineLimit)
        }
    }

    /// Roughly one 400pt-wide line's worth of characters. The preview is
    /// truncated before it ever reaches `Text` so a multi-megabyte paste
    /// doesn't get laid out just to be clipped.
    private static let charactersPerTitleLine = 110

    private var titleText: String {
        switch item.kind {
        case .image:
            return "Image"
        default:
            // Both the character budget and the newline handling follow the
            // line limit: at 1 line, newlines flatten to spaces (the classic
            // one-line preview); above it they're kept, so a copied snippet
            // shows as the snippet rather than one long wrapped run.
            return truncate(
                item.displayText,
                max: Self.charactersPerTitleLine * theme.titleLineLimit,
                keepingNewlines: theme.titleLineLimit > 1
            )
        }
    }

    /// Collapses to nothing — rather than rendering an empty line — when
    /// there's nothing to say, so turning timestamps off tightens the rows of
    /// items that had only a timestamp to show. The pin marker lives here
    /// too, so a pinned item keeps the line either way.
    ///
    /// `metaText` is read exactly once: it stats the file for `.file` items,
    /// and rows re-render on every selection move.
    @ViewBuilder
    private var metaLine: some View {
        let text = metaText
        if item.isPinned || !text.isEmpty {
            HStack(spacing: 4) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8))
                        .foregroundColor(.accentColor)
                }
                Text(text)
                    .font(.system(size: theme.metaFontSize, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var metaText: String {
        var parts: [String] = []
        if let app = sourceApp {
            parts.append(app.name)
        }
        switch item.kind {
        case .text, .richText:
            parts.append(PopupItemMeta.statsLabel(for: item.displayText))
        case .image:
            if let format = imageFormatLabel {
                parts.append(format)
            }
            if let size = item.imagePixelSize {
                parts.append("\(Int(size.width))×\(Int(size.height))")
            }
            let bytes = PopupItemMeta.byteSize(of: item, blobDirectory: blobDirectory)
            if bytes > 0 {
                parts.append(PopupItemMeta.byteCountLabel(bytes))
            }
        case .file:
            if let first = item.fileURLs.first {
                let ext = first.pathExtension
                if !ext.isEmpty {
                    parts.append(ext.uppercased())
                }
                if let attrs = try? FileManager.default.attributesOfItem(atPath: first.path),
                   let size = attrs[.size] as? Int, size > 0 {
                    parts.append(PopupItemMeta.byteCountLabel(size))
                }
            }
        case .other:
            break
        }
        if theme.showsTimestamps {
            parts.append(PopupItemMeta.relativeTimeLabel(from: item.createdAt))
        }
        return PopupItemMeta.metaLine(parts)
    }

    private var imageFormatLabel: String? {
        for rep in item.representations {
            switch rep.type {
            case "public.png": return "PNG"
            case "public.jpeg": return "JPEG"
            case "public.tiff": return "TIFF"
            default: continue
            }
        }
        return nil
    }

    // MARK: - Trailing badge

    @ViewBuilder
    private var trailingBadge: some View {
        switch item.kind {
        case .image:
            imageThumbnail
        case .file:
            fileIcon
        default:
            if let hex = colorSwatchHex, let rgba = RGBA(hex: hex) {
                Circle()
                    .fill(Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: 1))
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .stroke(Color.primary.opacity(0.15), lineWidth: 0.5)
                    )
            }
        }
    }

    /// Full text shown when the user dwells on a row — the truncated preview
    /// in the row body would otherwise hide the rest of the content.
    private var hoverPreview: String {
        let raw = item.displayText
        // Cap at a reasonable length so a multi-megabyte paste doesn't
        // produce a giant tooltip.
        let limit = 600
        if raw.count <= limit { return raw }
        return String(raw.prefix(limit)) + "…"
    }

    /// Image previews get a slightly larger slot than the leading app icon so
    /// they stay recognizable at small icon sizes.
    private var thumbnailSize: CGFloat { theme.iconSize + 8 }

    @ViewBuilder
    private var imageThumbnail: some View {
        if let image = item.loadImage(from: blobDirectory) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: thumbnailSize, height: thumbnailSize)
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
        } else {
            Image(systemName: "photo")
                .font(.system(size: thumbnailSize * 0.45))
                .foregroundColor(.secondary)
                .frame(width: thumbnailSize, height: thumbnailSize)
        }
    }

    @ViewBuilder
    private var fileIcon: some View {
        if let first = item.fileURLs.first {
            Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: theme.iconSize, height: theme.iconSize)
        } else {
            Image(systemName: "doc")
                .font(.system(size: theme.iconSize * 0.6))
                .foregroundColor(.secondary)
        }
    }

    private var kindIcon: Image {
        switch item.kind {
        case .text: return Image(systemName: "text.alignleft")
        case .richText: return Image(systemName: "doc.richtext")
        case .image: return Image(systemName: "photo")
        case .file: return Image(systemName: "doc")
        case .other: return Image(systemName: "questionmark")
        }
    }

    private var backgroundColor: Color {
        if isSelected {
            return theme.selectionColor
        } else if isHovered {
            return theme.hoverColor
        }
        return Color.clear
    }

    private func truncate(_ text: String, max: Int, keepingNewlines: Bool = false) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keepingNewlines {
            trimmed = trimmed.replacingOccurrences(of: "\n", with: " ")
        }
        if trimmed.count > max {
            return String(trimmed.prefix(max)) + "…"
        }
        return trimmed
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - Preview helpers

#if DEBUG
#Preview("Popup - Items") {
    ClipboardPopupView(
        items: [
            .previewText("Most recent thing", pinned: true),
            .previewText("Another pinned item", pinned: true),
            .previewText("https://github.com/openai/whisper"),
            .previewText("func calculateTotal(_ items: [Item]) -> Decimal"),
            .previewText("Meeting notes: Q4 planning"),
            .previewText("#06c"),
        ],
        selectedIndex: 2,
        searchQuery: "",
        blobDirectory: nil,
        onSearchChange: { _ in },
        onSelect: { _ in },
        onTogglePin: { _ in }
    )
    .padding(20)
}

#Preview("Popup - Menu Bar (header + arrow)") {
    ClipboardPopupView(
        items: [
            .previewText("https://github.com/openai/whisper"),
            .previewText("func calculateTotal(_ items: [Item]) -> Decimal"),
            .previewText("#06c"),
        ],
        selectedIndex: 0,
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
    .padding(20)
}

#Preview("Popup - Search") {
    ClipboardPopupView(
        items: [
            .previewText("https://github.com/openai/whisper"),
            .previewText("github actions workflow"),
        ],
        selectedIndex: 0,
        searchQuery: "git",
        blobDirectory: nil,
        onSearchChange: { _ in },
        onSelect: { _ in },
        onTogglePin: { _ in }
    )
    .padding(20)
}

#Preview("Popup - Empty") {
    ClipboardPopupView(
        items: [],
        selectedIndex: 0,
        searchQuery: "",
        blobDirectory: nil,
        onSearchChange: { _ in },
        onSelect: { _ in },
        onTogglePin: { _ in }
    )
    .padding(20)
}
#endif
#endif // os(macOS)
