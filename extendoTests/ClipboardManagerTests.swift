import XCTest
import AppKit
@testable import extendo

/// Tests against the real ClipboardManager using a temporary on-disk storage
/// directory. The manager's clipboard-polling timer doesn't matter for these
/// tests because we manipulate `items` indirectly via the same public hooks
/// the app uses (`setHistory` in DEBUG, `togglePin`, `removeItem`, etc).
final class ClipboardManagerTests: XCTestCase {

    var sut: ClipboardManager!
    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        SettingsManager.shared.resetToDefaults()
        SettingsManager.shared.maxHistoryCount = 5
        sut = ClipboardManager(storageDirectory: tempDir)
        sut.stopPolling()
    }

    override func tearDown() {
        sut = nil
        try? FileManager.default.removeItem(at: tempDir)
        SettingsManager.shared.resetToDefaults()
        super.tearDown()
    }

    // MARK: - Initial state

    func testInitialHistoryIsEmpty() {
        XCTAssertTrue(sut.items.isEmpty)
        XCTAssertTrue(sut.history.isEmpty)
    }

    // MARK: - setHistory (debug seed)

    func testSetHistoryPopulatesItems() {
        sut.setHistory(["A", "B", "C"])

        XCTAssertEqual(sut.items.count, 3)
        XCTAssertEqual(sut.items[0].displayText, "A")
        XCTAssertEqual(sut.items[1].displayText, "B")
        XCTAssertEqual(sut.items[2].displayText, "C")
    }

    func testHistoryAsStringsMirrorsItems() {
        sut.setHistory(["First", "Second"])

        XCTAssertEqual(sut.history, ["First", "Second"])
    }

    // MARK: - Remove

    func testRemoveItemAtValidIndex() {
        sut.setHistory(["A", "B", "C"])

        sut.removeItem(at: 1)

        XCTAssertEqual(sut.items.count, 2)
        XCTAssertEqual(sut.items[0].displayText, "A")
        XCTAssertEqual(sut.items[1].displayText, "C")
    }

    func testRemoveItemAtInvalidIndexIsNoOp() {
        sut.setHistory(["A"])

        sut.removeItem(at: -1)
        sut.removeItem(at: 10)

        XCTAssertEqual(sut.items.count, 1)
    }

    // MARK: - Clear

    func testClearHistoryRemovesUnpinned() {
        sut.setHistory(["A", "B", "C"])

        sut.clearHistory()

        XCTAssertTrue(sut.items.isEmpty)
    }

    func testClearHistoryPreservesPinned() {
        sut.setHistory(["A", "B", "C"])
        sut.togglePin(at: 1) // pin "B"

        sut.clearHistory()

        XCTAssertEqual(sut.items.count, 1)
        XCTAssertEqual(sut.items[0].displayText, "B")
        XCTAssertTrue(sut.items[0].isPinned)
    }

    // MARK: - Pin / unpin

    func testTogglePinMovesItemToPinnedSection() {
        sut.setHistory(["A", "B", "C"])

        sut.togglePin(at: 2) // pin "C" (was at bottom)

        XCTAssertTrue(sut.items[0].isPinned)
        XCTAssertEqual(sut.items[0].displayText, "C")
    }

    func testUnpinReturnsItemToUnpinnedSection() {
        sut.setHistory(["A", "B"])
        sut.togglePin(at: 0) // pin "A"
        XCTAssertTrue(sut.items[0].isPinned)

        sut.togglePin(at: 0) // unpin "A"

        XCTAssertFalse(sut.items[0].isPinned)
    }

    func testPinnedItemsAreNotCountedTowardCap() {
        SettingsManager.shared.maxHistoryCount = 3
        sut.setHistory(["U1", "U2", "U3"])
        sut.togglePin(at: 0) // pin U1
        sut.togglePin(at: 1) // pin U2 (was at index 1 after pinning U1, so still U2)

        // We now have 2 pinned + 1 unpinned. The cap is 3 unpinned. We can
        // still ingest more unpinned without dropping the pinned ones.
        let pinned = sut.items.filter { $0.isPinned }
        XCTAssertEqual(pinned.count, 2)
    }

    // MARK: - Persistence

    func testHistoryPersistsAcrossRebuilds() {
        sut.setHistory(["A", "B"])
        sut.togglePin(at: 0)
        // Reload from disk via a fresh manager instance pointing at the same dir.
        sut = nil
        let reloaded = ClipboardManager(storageDirectory: tempDir)
        reloaded.stopPolling()

        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(reloaded.items.map { $0.displayText }.sorted(), ["A", "B"])
        XCTAssertTrue(reloaded.items.contains { $0.isPinned && $0.displayText == "A" })
    }

    // MARK: - Cap enforcement

    // MARK: - Clear all (incl. pinned)

    func testClearAllRemovesEverythingIncludingPinned() {
        sut.setHistory(["A", "B", "C"])
        sut.togglePin(at: 1) // pin "B"
        XCTAssertEqual(sut.items.filter { $0.isPinned }.count, 1)

        sut.clearAll()

        XCTAssertTrue(sut.items.isEmpty)
    }

    // MARK: - Skip next copy

    func testIgnoreNextCopySetsFlag() {
        XCTAssertFalse(sut.isIgnoringNextCopy)
        sut.ignoreNextCopy()
        XCTAssertTrue(sut.isIgnoringNextCopy)
    }

    // MARK: - Plain-text paste

    func testPasteAsPlainTextWritesOnlyStringRepresentation() {
        sut.setHistory(["hello world"])
        let pasteboard = NSPasteboard.general
        let initialChangeCount = pasteboard.changeCount

        sut.pasteItem(at: 0, asPlainText: true)

        XCTAssertGreaterThan(pasteboard.changeCount, initialChangeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "hello world")
        // Plain-text-only mode should not have written rich-text reps.
        XCTAssertNil(pasteboard.data(forType: .rtf))
        XCTAssertNil(pasteboard.data(forType: .html))
    }

    func testPasteItemKeepsItemAtItsIndex() {
        sut.setHistory(["A", "B", "C"])

        sut.pasteItem(at: 1)

        // Quick-paste shortcuts (⌘⌥N) are index-based, so pasting must not
        // reorder the history.
        XCTAssertEqual(sut.items.map { $0.displayText }, ["A", "B", "C"])
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "B")
    }

    func testLoweringCapTrimsExistingItems() {
        // Seed with 8 unpinned items (bypassing cap via setHistory).
        SettingsManager.shared.maxHistoryCount = 50
        sut.setHistory(["A", "B", "C", "D", "E", "F", "G", "H"])
        XCTAssertEqual(sut.items.count, 8)

        // Lowering the cap should trigger a re-trim via .historyCapDidChange.
        SettingsManager.shared.maxHistoryCount = 5

        // The observer runs on the main queue — let it drain.
        let exp = expectation(description: "trim runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertLessThanOrEqual(sut.items.filter { !$0.isPinned }.count, 5)
    }
}
