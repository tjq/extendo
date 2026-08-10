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

        try renderPNG(view, named: "menubar-popup.png", key: "MENUBAR_POPUP_SMOKE")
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

    /// The tall extreme of the Appearance content knobs: 3 preview lines at
    /// the maximum page size (20 items), hint chips and timestamps on. Rows
    /// grow vertically, which is the safe axis for the fixed-width popup —
    /// this render is the proof that nothing gets clipped horizontally on the
    /// way (wrapped title text must stay inside the row, and the footer must
    /// still fit around the pager).
    func testRenderPopupAtMaxTitleLinesAndPageSize() throws {
        let settings = SettingsManager.shared
        let original = settings.popupTitleLineLimit
        defer { settings.popupTitleLineLimit = original }
        settings.popupTitleLineLimit = SettingsManager.maxPopupTitleLineLimit

        let now = Date()
        let items = (0..<SettingsManager.maxPopupPageSize).map { i in
            item(
                "row \(i) — StorageClass, ingress, TLS, and backups before it can host anything, which is a long enough preview to need every one of the three lines this setting allows\nfunc calculateTotal(_ items: [Item]) -> Decimal {\n    items.reduce(0) { $0 + $1.price }\n}",
                createdAt: now.addingTimeInterval(-Double(i) * 300),
                pinned: i == 0,
                source: i.isMultiple(of: 2) ? "com.apple.Safari" : "com.googlecode.iterm2"
            )
        }

        let view = ClipboardPopupView(
            items: items,
            selectedIndex: 1,
            searchQuery: "",
            blobDirectory: nil,
            onSearchChange: { _ in },
            onSelect: { _ in },
            onTogglePin: { _ in },
            currentPage: 0,
            pageCount: 3,
            totalItemCount: 60,
            onPageChange: { _ in },
            // Deliberately generous so the whole page renders instead of
            // scrolling — a clipped row would otherwise hide behind the
            // ScrollView rather than show up in the PNG.
            maxListHeight: 4000
        )
        .padding(16)

        try renderPNG(view, named: "popup-lines3-maxpage.png", key: "LINES3_MAXPAGE_SMOKE")
    }

    /// The short extreme: one preview line, timestamps off and hint chips off.
    /// The meta line collapses on rows that have nothing left to say, and the
    /// footer keeps its count and pager without the chips.
    func testRenderPopupWithTimestampsAndHintChipsHidden() throws {
        let settings = SettingsManager.shared
        let original = (settings.popupShowsTimestamps, settings.popupShowsHintChips, settings.popupTitleLineLimit)
        defer {
            settings.popupShowsTimestamps = original.0
            settings.popupShowsHintChips = original.1
            settings.popupTitleLineLimit = original.2
        }
        settings.popupShowsTimestamps = false
        settings.popupShowsHintChips = false
        settings.popupTitleLineLimit = 1

        let now = Date()
        let items: [ClipboardItem] = [
            item("shipping address: 415 Mission St, Suite 4200", createdAt: now, pinned: true),
            item("notarized", createdAt: now, source: "com.googlecode.iterm2"),
            item("brew install --cask claude-code", createdAt: now.addingTimeInterval(-18 * 3600)),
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
            totalItemCount: 6,
            onPageChange: { _ in }
        )
        .padding(16)

        try renderPNG(view, named: "popup-no-timestamps-no-hints.png", key: "NO_TIMESTAMPS_HINTS_SMOKE")
    }

    /// Rows are the popup's unit of height and nothing downstream assumes a
    /// fixed one — `PopupPagination` is pure index math and the panel's height
    /// allowance is screen-derived — so raising the line limit has to actually
    /// make the popup taller rather than clip inside a fixed row.
    func testTitleLineLimitGrowsRowHeight() {
        let settings = SettingsManager.shared
        let original = settings.popupTitleLineLimit
        defer { settings.popupTitleLineLimit = original }

        let now = Date()
        let long = "StorageClass, ingress, TLS, and backups before it can host anything, which is comfortably more text than one line of a 400pt popup can show"
        func fittingHeight(lines: Int) -> CGFloat {
            settings.popupTitleLineLimit = lines
            let items = (0..<5).map { item("\($0) \(long)", createdAt: now, source: "com.apple.Safari") }
            let view = ClipboardPopupView(
                items: items,
                selectedIndex: 0,
                searchQuery: "",
                blobDirectory: nil,
                onSearchChange: { _ in },
                onSelect: { _ in },
                onTogglePin: { _ in },
                maxListHeight: 4000
            )
            return NSHostingView(rootView: view).fittingSize.height
        }

        let one = fittingHeight(lines: 1)
        let three = fittingHeight(lines: 3)
        XCTAssertGreaterThan(three, one + 5 * 20, "3-line rows should add roughly two lines of height per row")
    }

    /// The setting's main entry point: the menu-bar popup with a header (so
    /// the item count lives up there, not in the footer) and a single page (so
    /// there's no pager). Turning the chips off leaves the footer with nothing
    /// to draw, so the whole bar — divider included — has to go rather than
    /// render as an empty strip. Structural check: the popup must get
    /// *shorter*, by about a footer's worth.
    func testHidingHintChipsDropsAnEmptyFooterInTheAnchoredPopup() {
        let settings = SettingsManager.shared
        let original = settings.popupShowsHintChips
        defer { settings.popupShowsHintChips = original }

        let now = Date()
        let items = (0..<3).map { item("row \($0)", createdAt: now, source: "com.apple.Safari") }
        func fittingHeight() -> CGFloat {
            let view = ClipboardPopupView(
                items: items,
                selectedIndex: 0,
                searchQuery: "",
                blobDirectory: nil,
                onSearchChange: { _ in },
                onSelect: { _ in },
                onTogglePin: { _ in },
                currentPage: 0,
                pageCount: 1,
                totalItemCount: items.count,
                onPageChange: { _ in },
                historyCount: items.count,
                onOpenSettings: {},
                onClearUnpinned: {},
                onClearAll: {},
                onQuit: {},
                arrowMidX: 220
            )
            return NSHostingView(rootView: view).fittingSize.height
        }

        settings.popupShowsHintChips = true
        let withChips = fittingHeight()
        settings.popupShowsHintChips = false
        let withoutChips = fittingHeight()

        // The margin has to discriminate, not just detect "got shorter":
        // dropping the chips shrinks the footer *row* by ~14pt even when the
        // bar itself survives, so a loose margin passes on the buggy code too.
        // Measured on this fixture: chips-on 246pt both ways; chips-off 232pt
        // with the bar left in place (Δ14, the chip row alone) versus 219pt
        // with it removed (Δ27 — the extra ~13pt is the divider plus the empty
        // bar's vertical padding, which is exactly what this test exists to
        // catch). 20pt sits between the two worlds. Verified by mutation:
        // reinstating the unconditional divider + footer fails this assertion.
        XCTAssertLessThan(
            withoutChips,
            withChips - 20,
            "an empty footer bar must not survive as a divider plus dead space"
        )
    }

    /// The same anchored/no-chips/single-page fixture as the structural test
    /// above, rendered: the popup must end at the last row, with no divider and
    /// no empty strip below it.
    func testRenderAnchoredPopupWithHintChipsHiddenAndSinglePage() throws {
        let settings = SettingsManager.shared
        let original = settings.popupShowsHintChips
        defer { settings.popupShowsHintChips = original }
        settings.popupShowsHintChips = false

        let now = Date()
        let items: [ClipboardItem] = [
            item("shipping address: 415 Mission St, Suite 4200", createdAt: now, pinned: true),
            item("https://github.com/openai/whisper", createdAt: now.addingTimeInterval(-300), source: "com.apple.Safari"),
            item("brew install --cask claude-code", createdAt: now.addingTimeInterval(-3600), source: "com.googlecode.iterm2"),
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
            pageCount: 1,
            totalItemCount: items.count,
            onPageChange: { _ in },
            historyCount: 3,
            onOpenSettings: {},
            onClearUnpinned: {},
            onClearAll: {},
            onQuit: {},
            arrowMidX: 220
        )
        .padding(16)

        try renderPNG(view, named: "popup-anchored-no-hints.png", key: "ANCHORED_NO_HINTS_SMOKE")
    }

    /// Hiding the hint chips must not take the item count or pager with them —
    /// they're state, not a tutorial. (The footer only disappears when it would
    /// be *entirely* empty; see the anchored single-page test above.)
    func testHidingHintChipsKeepsFooterWhenCountOrPagerRemain() {
        let settings = SettingsManager.shared
        let original = settings.popupShowsHintChips
        defer { settings.popupShowsHintChips = original }

        let now = Date()
        let items = (0..<3).map { item("row \($0)", createdAt: now) }
        func fittingHeight() -> CGFloat {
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
                totalItemCount: 6,
                onPageChange: { _ in }
            )
            return NSHostingView(rootView: view).fittingSize.height
        }

        settings.popupShowsHintChips = true
        let withChips = fittingHeight()
        settings.popupShowsHintChips = false
        let withoutChips = fittingHeight()

        // The footer survives (it still carries the count and the pager), so
        // the popup keeps essentially the same height rather than losing a row.
        XCTAssertEqual(withoutChips, withChips, accuracy: 4)
    }

    /// A full page must fit without internal scrolling. The list's height cap
    /// used to be a fixed 360pt, which forced a default page (10 items) to
    /// scroll; now the cap is screen-derived and the popup grows instead.
    /// Five extra rows must add roughly five rows of height — under the old
    /// clamp the 10-item popup stopped growing and the delta collapsed.
    func testPopupGrowsToFitFullPageWithoutScrolling() {
        let now = Date()
        func fittingHeight(itemCount: Int) -> CGFloat {
            let items = (0..<itemCount).map {
                item("row \($0) — some clipboard text", createdAt: now.addingTimeInterval(-Double($0) * 60), source: "com.googlecode.iterm2")
            }
            let view = ClipboardPopupView(
                items: items,
                selectedIndex: 0,
                searchQuery: "",
                blobDirectory: nil,
                onSearchChange: { _ in },
                onSelect: { _ in },
                onTogglePin: { _ in }
            )
            return NSHostingView(rootView: view).fittingSize.height
        }

        let five = fittingHeight(itemCount: 5)
        let ten = fittingHeight(itemCount: 10)
        XCTAssertGreaterThan(ten - five, 5 * 35, "popup should grow by ~5 rows, not clamp and scroll")
    }

    // MARK: - Render helper

    @discardableResult
    private func renderPNG<V: View>(_ view: V, named filename: String, key: String) throws -> URL {
        let hosting = NSHostingView(rootView: view)
        // Size the window to the popup's fitting size, the same way the
        // shipping panel does (`panel.setContentSize(hostingView.fittingSize)`).
        // A fixed oversized window would let the list's ScrollView greedily
        // stretch to its height cap, rendering a blank band the real popup
        // never shows.
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        let window = NSWindow(
            contentRect: hosting.frame,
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
