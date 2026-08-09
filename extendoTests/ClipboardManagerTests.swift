import XCTest
import AppKit
@testable import extendo

/// Tests against the real ClipboardManager using a temporary on-disk storage
/// directory. The manager's clipboard-polling timer doesn't matter for these
/// tests because we manipulate `items` indirectly via the same public hooks
/// the app uses (`setHistory` in DEBUG, `togglePin`, `removeItem`, etc).
/// Records what the manager would have pushed to CloudKit. The real
/// `CloudSyncEngine` drops every call until `start()` has reached the network,
/// so asserting against it would pass no matter what the manager did.
private final class RecordingSyncEngine: ClipboardSyncScheduling {
    var tombstonedIDs: [UUID] = []
    var uploadedIDs: [UUID] = []
    var pinChangedIDs: [UUID] = []

    func scheduleUpload(_ item: ClipboardItem) { uploadedIDs.append(item.id) }
    func scheduleTombstone(_ itemID: UUID) { tombstonedIDs.append(itemID) }
    func schedulePinChange(_ item: ClipboardItem) { pinChangedIDs.append(item.id) }
}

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

    // MARK: - Retention pruning

    /// Plain-text item backdated by `daysAgo` so retention windows can be
    /// exercised without waiting for real time to pass.
    private func agedItem(_ text: String, daysAgo: Double, pinned: Bool = false) -> ClipboardItem {
        var item = ClipboardItem.previewText(text, pinned: pinned)
        item.createdAt = Date(timeIntervalSinceNow: -daysAgo * 86_400)
        return item
    }

    func testPruneExpiredRemovesOldUnpinnedOnly() {
        SettingsManager.shared.historyRetentionPeriod = .day
        let old = agedItem("old", daysAgo: 2)
        let oldPinned = agedItem("old-pinned", daysAgo: 2, pinned: true)
        let fresh = ClipboardItem.previewText("fresh")
        sut.setItems([oldPinned, old, fresh])

        let removed = sut.pruneExpired()

        XCTAssertEqual(removed, [old.id])
        XCTAssertEqual(sut.items.map { $0.displayText }.sorted(), ["fresh", "old-pinned"])
    }

    func testPruneExpiredKeepsItemsInsideTheWindow() {
        SettingsManager.shared.historyRetentionPeriod = .week
        sut.setItems([agedItem("three-days-old", daysAgo: 3)])

        XCTAssertTrue(sut.pruneExpired().isEmpty)
        XCTAssertEqual(sut.items.count, 1)
    }

    func testPruneExpiredWithForeverRetentionRemovesNothing() {
        SettingsManager.shared.historyRetentionPeriod = .forever
        sut.setItems([agedItem("ancient", daysAgo: 365, pinned: false)])

        XCTAssertTrue(sut.pruneExpired().isEmpty)
        XCTAssertEqual(sut.items.count, 1)
    }

    func testPruneExpiredMeasuresAgeAgainstTheSuppliedNow() {
        SettingsManager.shared.historyRetentionPeriod = .month
        // 20 days old today — inside the month window now, outside it if we
        // ask the manager to evaluate the history 15 days from now.
        sut.setItems([agedItem("twenty-days-old", daysAgo: 20)])

        XCTAssertTrue(sut.pruneExpired().isEmpty)

        let removed = sut.pruneExpired(now: Date(timeIntervalSinceNow: 15 * 86_400))

        XCTAssertEqual(removed.count, 1)
        XCTAssertTrue(sut.items.isEmpty)
    }

    func testExpiredItemsArePrunedOnLoadAndTheRemovalIsPersisted() {
        SettingsManager.shared.historyRetentionPeriod = .day
        sut.setItems([agedItem("old", daysAgo: 2), ClipboardItem.previewText("fresh")])

        sut = nil
        let reloaded = ClipboardManager(storageDirectory: tempDir)
        reloaded.stopPolling()

        XCTAssertEqual(reloaded.items.map { $0.displayText }, ["fresh"])

        // And the prune was written back, so a second load agrees.
        let reloadedAgain = ClipboardManager(storageDirectory: tempDir)
        reloadedAgain.stopPolling()
        XCTAssertEqual(reloadedAgain.items.map { $0.displayText }, ["fresh"])
    }

    // MARK: - Retention is local-only

    func testPruneExpiredSchedulesNoTombstones() {
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        SettingsManager.shared.historyRetentionPeriod = .day
        sut.setItems([agedItem("old", daysAgo: 2), ClipboardItem.previewText("fresh")])

        let removed = sut.pruneExpired()

        // The prune really happened...
        XCTAssertEqual(removed.count, 1)
        XCTAssertEqual(sut.items.map { $0.displayText }, ["fresh"])
        // ...and none of it propagated: retention is a per-device policy, so
        // expiring an item here must not delete it off the user's iPhone.
        XCTAssertTrue(engine.tombstonedIDs.isEmpty)
    }

    func testTighteningRetentionSchedulesNoTombstones() {
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        sut.setItems([agedItem("old", daysAgo: 2), ClipboardItem.previewText("fresh")])

        SettingsManager.shared.historyRetentionPeriod = .day

        let exp = expectation(description: "prune runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(sut.items.map { $0.displayText }, ["fresh"])
        XCTAssertTrue(engine.tombstonedIDs.isEmpty)
    }

    func testLoweringCapStillSchedulesTombstones() {
        // Guards the other half of the rule: the *count* cap is a shared
        // policy and does propagate, so the double isn't just always-empty.
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        SettingsManager.shared.maxHistoryCount = 50
        sut.setItems(["A", "B", "C", "D", "E", "F", "G", "H"].map { ClipboardItem.previewText($0) })

        // 8 items, cap drops to the minimum of 5 — three have to go.
        SettingsManager.shared.maxHistoryCount = SettingsManager.minHistoryCount

        let exp = expectation(description: "trim runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(sut.items.count, 5)
        XCTAssertEqual(engine.tombstonedIDs.count, 3)
    }

    // MARK: - Clear-on-quit path

    func testQuitTimeClearRemovesUnpinnedOnlyAndDoesNotPropagate() {
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        let pinned = ClipboardItem.previewText("keep-me", pinned: true)
        sut.setItems([pinned, ClipboardItem.previewText("scratch")])

        // Exactly what `applicationWillTerminate` calls.
        sut.clearHistory(propagatesToSync: false)

        XCTAssertEqual(sut.items.map { $0.displayText }, ["keep-me"])
        XCTAssertTrue(sut.items[0].isPinned)
        XCTAssertTrue(engine.tombstonedIDs.isEmpty)
    }

    func testClearHistoryPropagatesToSyncByDefault() {
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        let scratch = ClipboardItem.previewText("scratch")
        sut.setItems([ClipboardItem.previewText("keep-me", pinned: true), scratch])

        sut.clearHistory()

        XCTAssertEqual(engine.tombstonedIDs, [scratch.id])
    }

    func testTighteningRetentionPrunesExistingItems() {
        sut.setItems([agedItem("old", daysAgo: 2), ClipboardItem.previewText("fresh")])
        XCTAssertEqual(sut.items.count, 2)

        SettingsManager.shared.historyRetentionPeriod = .day

        // The observer runs on the main queue — let it drain.
        let exp = expectation(description: "prune runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(sut.items.map { $0.displayText }, ["fresh"])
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
