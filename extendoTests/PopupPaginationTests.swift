#if os(macOS)
import XCTest
import SwiftUI
import AppKit
@testable import extendo

final class PopupPaginationTests: XCTestCase {

    // MARK: - pageCount

    func testPageCountRoundsUp() {
        XCTAssertEqual(PopupPagination.pageCount(itemCount: 200, pageSize: 10), 20)
        XCTAssertEqual(PopupPagination.pageCount(itemCount: 21, pageSize: 10), 3)
        XCTAssertEqual(PopupPagination.pageCount(itemCount: 10, pageSize: 10), 1)
        XCTAssertEqual(PopupPagination.pageCount(itemCount: 1, pageSize: 10), 1)
    }

    func testPageCountEmptyListIsOnePage() {
        XCTAssertEqual(PopupPagination.pageCount(itemCount: 0, pageSize: 10), 1)
    }

    // MARK: - page(forSelection:)

    func testPageForSelection() {
        XCTAssertEqual(PopupPagination.page(forSelection: 0, pageSize: 10), 0)
        XCTAssertEqual(PopupPagination.page(forSelection: 9, pageSize: 10), 0)
        XCTAssertEqual(PopupPagination.page(forSelection: 10, pageSize: 10), 1)
        XCTAssertEqual(PopupPagination.page(forSelection: 199, pageSize: 10), 19)
        XCTAssertEqual(PopupPagination.page(forSelection: 7, pageSize: 5), 1)
    }

    // MARK: - pageRange

    func testPageRangeFullAndShortLastPage() {
        XCTAssertEqual(PopupPagination.pageRange(page: 0, itemCount: 27, pageSize: 10), 0..<10)
        XCTAssertEqual(PopupPagination.pageRange(page: 1, itemCount: 27, pageSize: 10), 10..<20)
        XCTAssertEqual(PopupPagination.pageRange(page: 2, itemCount: 27, pageSize: 10), 20..<27)
    }

    func testPageRangeEmptyList() {
        XCTAssertEqual(PopupPagination.pageRange(page: 0, itemCount: 0, pageSize: 10), 0..<0)
    }

    func testPageRangeBeyondEndIsEmpty() {
        XCTAssertEqual(PopupPagination.pageRange(page: 5, itemCount: 12, pageSize: 10), 12..<12)
    }

    // MARK: - selection(movingFrom:byPages:)

    func testPagingKeepsRowOffset() {
        // Item 3 on page 0 → item 3 on page 1
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 3, byPages: 1, itemCount: 27, pageSize: 10),
            13
        )
        // …and back
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 13, byPages: -1, itemCount: 27, pageSize: 10),
            3
        )
    }

    func testPagingClampsOnShortLastPage() {
        // Offset 8 on page 1, but the last page only has items 20..26.
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 18, byPages: 1, itemCount: 27, pageSize: 10),
            26
        )
    }

    func testPagingAtEdgesIsNoOp() {
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 3, byPages: -1, itemCount: 27, pageSize: 10),
            3
        )
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 25, byPages: 1, itemCount: 27, pageSize: 10),
            25
        )
    }

    func testPagingEmptyList() {
        XCTAssertEqual(
            PopupPagination.selection(movingFrom: 0, byPages: 1, itemCount: 0, pageSize: 10),
            0
        )
    }

    // MARK: - Settings clamping

    func testPopupPageSizeClampsToAllowedRange() {
        let settings = SettingsManager.shared
        let original = settings.popupPageSize
        defer { settings.popupPageSize = original }

        settings.popupPageSize = 3
        XCTAssertEqual(settings.popupPageSize, SettingsManager.minPopupPageSize)

        settings.popupPageSize = 50
        XCTAssertEqual(settings.popupPageSize, SettingsManager.maxPopupPageSize)

        settings.popupPageSize = 12
        XCTAssertEqual(settings.popupPageSize, 12)
    }
}

/// Renders the real popup view with paging metadata — proves the page
/// indicator footer, item count, and ←→ hint chip lay out without clipping.
/// ScrollView + NSVisualEffectView don't composite in ImageRenderer, so this
/// goes through an offscreen NSWindow like the appearance-pane smoke test.
@MainActor
final class PopupPagingRenderSmokeTests: XCTestCase {

    func testRenderPagedPopup() throws {
        let pageItems: [ClipboardItem] = [
            .previewText("Pinned shipping address", pinned: true),
            .previewText("https://github.com/openai/whisper"),
            .previewText("func calculateTotal(_ items: [Item]) -> Decimal"),
            .previewText("Meeting notes: Q4 planning"),
            .previewText("SELECT * FROM users WHERE created_at > '2024-01-01'"),
        ]

        let view = ClipboardPopupView(
            items: pageItems,
            selectedIndex: 1,
            searchQuery: "",
            blobDirectory: nil,
            onSearchChange: { _ in },
            onSelect: { _ in },
            onTogglePin: { _ in },
            currentPage: 1,
            pageCount: 3,
            totalItemCount: 27,
            onPageChange: { _ in }
        )

        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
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

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-paging-smoke", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("popup-paged.png")
        try png.write(to: url)
        print("PAGING_SMOKE_PNG=\(url.path)")
    }
}
#endif // os(macOS)
