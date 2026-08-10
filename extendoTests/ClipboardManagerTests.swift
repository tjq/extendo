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

    // MARK: - Paste transformations

    func testPasteAsPlainTextWithTrimOnStripsSurroundingWhitespace() {
        SettingsManager.shared.trimWhitespaceOnPaste = true
        sut.setHistory(["  padded text  \n"])

        sut.pasteItem(at: 0, asPlainText: true)

        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "padded text")
    }

    func testPasteFullRepresentationOfTextItemWithTrimOnStripsSurroundingWhitespace() {
        SettingsManager.shared.trimWhitespaceOnPaste = true
        sut.setHistory(["  padded text  \n"])

        sut.pasteItem(at: 0) // asPlainText defaults false — full-representation path

        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "padded text")
    }

    func testPasteWithBothTransformationsOffIsByteIdenticalPassthrough() {
        SettingsManager.shared.trimWhitespaceOnPaste = false
        SettingsManager.shared.stripTrackingParamsOnPaste = false
        let raw = "  https://example.com/page?utm_source=x  \n"
        sut.setHistory([raw])

        sut.pasteItem(at: 0)

        XCTAssertEqual(NSPasteboard.general.string(forType: .string), raw)
    }

    func testPasteWithStripTrackingOnCleansALinkThatIsTheWholeItem() {
        SettingsManager.shared.stripTrackingParamsOnPaste = true
        sut.setHistory(["https://example.com/page?utm_source=newsletter&id=42"])

        sut.pasteItem(at: 0, asPlainText: true)

        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "https://example.com/page?id=42")
    }

    /// A rich-text item's RTF representation must pass through untouched even
    /// with trim on — the transformation is gated to `.text`-kind items only.
    func testPasteRichTextItemLeavesRTFRepresentationUntouchedWithTrimOn() throws {
        SettingsManager.shared.trimWhitespaceOnPaste = true

        let sourcePasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-\(UUID().uuidString)"))
        sourcePasteboard.declareTypes([.string, .rtf], owner: nil)
        sourcePasteboard.setString("  padded plain text  ", forType: .string)
        let rtfData = Data(repeating: 0x41, count: 64)
        sourcePasteboard.setData(rtfData, forType: .rtf)

        let item = try XCTUnwrap(ClipboardItem.snapshot(from: sourcePasteboard, blobDirectory: sut.blobDirectory))
        XCTAssertEqual(item.kind, .richText, "must exercise the rich-text (non-.text) branch")
        sut.setItems([item])

        sut.pasteItem(at: 0)

        XCTAssertEqual(NSPasteboard.general.data(forType: .rtf), rtfData)
        // The plain-text companion representation is untouched too — only
        // full-representation pastes of `.text`-kind items transform.
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "  padded plain text  ")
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

    // MARK: - Sensitive-item expiry

    /// A string the real classifier flags. Every test that uses it asserts
    /// `ContentSensitivity.isSensitive` on it first, so a classifier change
    /// that stopped matching would fail loudly instead of quietly turning
    /// these tests into no-ops.
    private static let sensitiveSample = "4111 1111 1111 1111"
    private static let plainSample = "just some meeting notes"

    private func item(_ text: String, createdAt: Date, pinned: Bool = false) -> ClipboardItem {
        var item = ClipboardItem.previewText(text, pinned: pinned)
        item.createdAt = createdAt
        return item
    }

    func testPruneExpiredSensitiveRemovesOnlyOldUnpinnedSensitiveItems() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample),
                      "sample must actually be classified sensitive or this test proves nothing")
        XCTAssertFalse(ContentSensitivity.isSensitive(Self.plainSample),
                       "control sample must not be classified sensitive")

        SettingsManager.shared.sensitiveItemLifetime = .fiveMinutes

        // Seed at t0, evaluate ten minutes later: everything created at t0 is
        // then 10 minutes old (outside the 5-minute window), and the item
        // created at the evaluation instant is brand new.
        let t0 = Date()
        let evaluatedAt = t0.addingTimeInterval(10 * 60)

        let oldSensitive = item(Self.sensitiveSample, createdAt: t0)
        let oldPlain = item(Self.plainSample, createdAt: t0)
        let oldPinnedSensitive = item(Self.sensitiveSample, createdAt: t0, pinned: true)
        let freshSensitive = item(Self.sensitiveSample, createdAt: evaluatedAt)
        sut.setItems([oldPinnedSensitive, oldSensitive, oldPlain, freshSensitive])

        let removed = sut.pruneExpiredSensitive(now: evaluatedAt)

        XCTAssertEqual(removed, [oldSensitive.id])
        XCTAssertEqual(
            Set(sut.items.map(\.id)),
            Set([oldPinnedSensitive.id, oldPlain.id, freshSensitive.id])
        )
    }

    func testPruneExpiredSensitiveWithOffLifetimeRemovesNothing() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        SettingsManager.shared.sensitiveItemLifetime = .off
        sut.setItems([item(Self.sensitiveSample, createdAt: Date(timeIntervalSinceNow: -86_400))])

        XCTAssertTrue(sut.pruneExpiredSensitive().isEmpty)
        XCTAssertEqual(sut.items.count, 1)
    }

    func testPruneExpiredSensitiveSchedulesNoTombstones() {
        // The other half of this rule — that the double isn't vacuously empty
        // — is guarded by `testLoweringCapStillSchedulesTombstones`.
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        let engine = RecordingSyncEngine()
        sut.syncEngine = engine
        SettingsManager.shared.sensitiveItemLifetime = .oneMinute
        let stale = item(Self.sensitiveSample, createdAt: Date(timeIntervalSinceNow: -600))
        sut.setItems([stale, ClipboardItem.previewText(Self.plainSample)])

        let removed = sut.pruneExpiredSensitive()

        // The prune really happened...
        XCTAssertEqual(removed, [stale.id])
        XCTAssertEqual(sut.items.map { $0.displayText }, [Self.plainSample])
        // ...and stayed on this device: sensitive expiry is a per-device
        // policy, exactly like retention.
        XCTAssertTrue(engine.tombstonedIDs.isEmpty)
    }

    func testSettingASensitiveLifetimePrunesExistingItems() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        sut.setItems([
            item(Self.sensitiveSample, createdAt: Date(timeIntervalSinceNow: -600)),
            ClipboardItem.previewText(Self.plainSample)
        ])

        SettingsManager.shared.sensitiveItemLifetime = .fiveMinutes

        // The observer runs on the main queue — let it drain.
        let exp = expectation(description: "prune runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(sut.items.map { $0.displayText }, [Self.plainSample])
    }

    func testExpiredSensitiveItemsArePrunedOnLoadAndTheRemovalIsPersisted() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        SettingsManager.shared.sensitiveItemLifetime = .fiveMinutes
        sut.setItems([
            item(Self.sensitiveSample, createdAt: Date(timeIntervalSinceNow: -600)),
            ClipboardItem.previewText(Self.plainSample)
        ])

        sut = nil
        let reloaded = ClipboardManager(storageDirectory: tempDir)
        reloaded.stopPolling()

        XCTAssertEqual(reloaded.items.map { $0.displayText }, [Self.plainSample])

        let reloadedAgain = ClipboardManager(storageDirectory: tempDir)
        reloadedAgain.stopPolling()
        XCTAssertEqual(reloadedAgain.items.map { $0.displayText }, [Self.plainSample])
    }

    // MARK: - Sensitive prune timer

    func testSensitivePruneTimerRunsOnlyWhileALifetimeIsSet() {
        XCTAssertFalse(sut.sensitivePruneTimerIsActive, "no timer should run while lifetime is .off")

        SettingsManager.shared.sensitiveItemLifetime = .oneMinute
        let started = expectation(description: "timer starts")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { started.fulfill() }
        wait(for: [started], timeout: 1.0)
        XCTAssertTrue(sut.sensitivePruneTimerIsActive)

        SettingsManager.shared.sensitiveItemLifetime = .off
        let stopped = expectation(description: "timer stops")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { stopped.fulfill() }
        wait(for: [stopped], timeout: 1.0)
        XCTAssertFalse(sut.sensitivePruneTimerIsActive)
    }

    func testManagerBuiltWithALifetimeAlreadySetStartsItsTimer() {
        SettingsManager.shared.sensitiveItemLifetime = .oneHour
        let manager = ClipboardManager(storageDirectory: tempDir)
        manager.stopPolling()

        XCTAssertTrue(manager.sensitivePruneTimerIsActive)
    }

    func testSensitivePruneTimerDoesNotOutliveTheManager() {
        SettingsManager.shared.sensitiveItemLifetime = .oneMinute
        weak var weakManager: ClipboardManager?

        autoreleasepool {
            let manager = ClipboardManager(storageDirectory: tempDir)
            manager.stopPolling()
            XCTAssertTrue(manager.sensitivePruneTimerIsActive)
            weakManager = manager
        }

        XCTAssertNil(weakManager, "the 60s prune timer must not keep the manager alive")
    }

    // MARK: - Never capture sensitive content

    func testNeverCaptureSkipsSensitiveItemsOnly() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        XCTAssertFalse(ContentSensitivity.isSensitive(Self.plainSample))
        SettingsManager.shared.neverCaptureSensitive = true

        XCTAssertFalse(sut.shouldCaptureItem(ClipboardItem.previewText(Self.sensitiveSample)))
        XCTAssertTrue(sut.shouldCaptureItem(ClipboardItem.previewText(Self.plainSample)))
    }

    func testSensitiveItemsAreCapturedWhenNeverCaptureIsOff() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))
        SettingsManager.shared.neverCaptureSensitive = false

        XCTAssertTrue(sut.shouldCaptureItem(ClipboardItem.previewText(Self.sensitiveSample)))
    }

    /// A rejected copy must leave nothing on disk. `snapshot` externalizes
    /// large representations *before* any capture rule gets a say, and a
    /// rejected item never enters `items`, so nothing else would ever clean
    /// them up.
    func testNeverCaptureDeletesBlobsSnapshotAlreadyWrote() throws {
        SettingsManager.shared.neverCaptureSensitive = true
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.sensitiveSample))

        // A formatted copy: a small plain-text rep (the secret, inline and so
        // still readable by the classifier) plus an oversized RTF rep that
        // lands in the blob directory.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string, .rtf], owner: nil)
        pasteboard.setString(Self.sensitiveSample, forType: .string)
        pasteboard.setData(Data(repeating: 0x41, count: 200 * 1024), forType: .rtf)

        let item = try XCTUnwrap(ClipboardItem.snapshot(
            from: pasteboard,
            blobDirectory: sut.blobDirectory
        ))
        let blobDirectory = try XCTUnwrap(sut.blobDirectory)
        let itemBlobs = blobDirectory.appendingPathComponent(item.id.uuidString, isDirectory: true)
        // Anti-vacuous guards: the payload really did go to disk, and the
        // classifier really does see the secret through the inline rep.
        XCTAssertTrue(FileManager.default.fileExists(atPath: itemBlobs.path),
                      "snapshot didn't externalize anything, so this test proves nothing")
        XCTAssertFalse(sut.shouldCaptureItem(item), "item must be one never-capture rejects")

        sut.captureOrDiscard(item)

        XCTAssertTrue(sut.items.isEmpty, "sensitive copy must not be recorded")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: itemBlobs.path),
            "rejected capture left the secret on disk as an orphaned blob"
        )
    }

    func testAcceptedCaptureStillReachesHistory() throws {
        // The other half of `captureOrDiscard`: it must not be a blanket drop.
        SettingsManager.shared.neverCaptureSensitive = true

        sut.captureOrDiscard(ClipboardItem.previewText(Self.plainSample))

        XCTAssertEqual(sut.items.map { $0.displayText }, [Self.plainSample])
    }

    // MARK: - Only text is classified

    /// A scanner's default filename is a long digit run, which matches the
    /// credit-card pattern. `searchableText` for a `.file` item is just its
    /// filenames, so classifying non-text kinds would silently expire — or
    /// refuse to capture — ordinary scanned documents.
    private static let digitRunFilename = "20240115123456789.pdf"

    private func scannedFileItem() -> ClipboardItem {
        ClipboardItem.previewFile(["/Users/someone/Scans/\(Self.digitRunFilename)"])
    }

    func testFileItemsWithDigitRunFilenamesDoNotExpire() {
        // The classifier itself *does* match this string — that's the trap.
        // If it ever stopped matching, these two tests would pass for the
        // wrong reason, so assert the trap is still armed.
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.digitRunFilename))

        SettingsManager.shared.sensitiveItemLifetime = .oneMinute
        var scan = scannedFileItem()
        scan.createdAt = Date(timeIntervalSinceNow: -600)
        XCTAssertEqual(scan.kind, .file)
        sut.setItems([scan])

        XCTAssertTrue(sut.pruneExpiredSensitive().isEmpty)
        XCTAssertEqual(sut.items.count, 1)
    }

    func testNeverCaptureDoesNotSkipFileItems() {
        XCTAssertTrue(ContentSensitivity.isSensitive(Self.digitRunFilename))
        SettingsManager.shared.neverCaptureSensitive = true
        let scan = scannedFileItem()
        XCTAssertEqual(scan.kind, .file)

        XCTAssertTrue(sut.shouldCaptureItem(scan))
    }

    // MARK: - Pattern-based ignore rules

    private static let fakeGithubToken = "ghp_abcdefghijklmnopqrstuvwxyz012345"
    private static let ignoredPatternGithubToken = "ghp_[A-Za-z0-9]{20,}"

    func testMatchesIgnoredPatternDetectsMatchingText() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: Self.ignoredPatternGithubToken))

        XCTAssertTrue(ClipboardManager.matchesIgnoredPattern(Self.fakeGithubToken, patterns: [regex]))
    }

    func testMatchesIgnoredPatternDoesNotMatchProse() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: Self.ignoredPatternGithubToken))

        XCTAssertFalse(ClipboardManager.matchesIgnoredPattern(Self.plainSample, patterns: [regex]))
    }

    func testMatchesIgnoredPatternWithEmptyPatternListMatchesNothing() {
        XCTAssertFalse(ClipboardManager.matchesIgnoredPattern(Self.fakeGithubToken, patterns: []))
    }

    // MARK: - Bounded-input mitigation (matching only scans a UTF-16 prefix)

    /// Proves the cap is real: a match placed entirely past the
    /// `maxPatternMatchLength` boundary must NOT be found. Without this, a
    /// regression that widened or dropped the cap would pass every other
    /// matcher test (they all match near the start of the string). Padding
    /// is plain ASCII, so its `Character` count and UTF-16 count coincide —
    /// this test doesn't distinguish the two units; that's what the
    /// zalgo test below is for.
    func testMatchesIgnoredPatternDoesNotMatchContentBeyondTheBoundary() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: Self.ignoredPatternGithubToken))
        let padding = String(repeating: "x", count: ClipboardManager.maxPatternMatchLength + 10)
        let text = padding + Self.fakeGithubToken

        XCTAssertFalse(ClipboardManager.matchesIgnoredPattern(text, patterns: [regex]))
    }

    /// The other half of the guarantee: content the cap is meant to catch —
    /// a token right at the start of an otherwise huge paste — still
    /// matches, so the cap trims cost without breaking the common case.
    func testMatchesIgnoredPatternStillMatchesATokenAtTheStartOfAHugeString() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: Self.ignoredPatternGithubToken))
        let padding = String(repeating: "x", count: ClipboardManager.maxPatternMatchLength * 4)
        let text = Self.fakeGithubToken + padding

        XCTAssertTrue(ClipboardManager.matchesIgnoredPattern(text, patterns: [regex]))
    }

    /// The regression this cap exists to close: a `Character`-count cap
    /// (the previous implementation, `String.prefix(4096)`) is no cap at
    /// all against "zalgo" text — a base character followed by hundreds of
    /// combining marks collapses into a *single* `Character` however many
    /// UTF-16 units it contains, so 100 such clusters is only 100
    /// `Character`s (nowhere near the old 4096-`Character` limit) while
    /// still exceeding 4096 *UTF-16* units by a wide margin. Clipboard text
    /// is webpage-controllable, so this is a realistic shape, not a
    /// contrived one. The matchable token sits well past the 4096th UTF-16
    /// unit, so a correct (UTF-16-bounded) implementation must not find it
    /// — and must return promptly, since bounding the `NSRange` up front
    /// means neither the match nor the length check ever walks a grapheme
    /// boundary.
    func testMatchesIgnoredPatternDoesNotMatchTokenPastZalgoTextExceedingTheUTF16Boundary() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: Self.ignoredPatternGithubToken))
        let combiningAcuteAccent = "\u{0301}"
        let marksPerCluster = 300
        let cluster = "a" + String(repeating: combiningAcuteAccent, count: marksPerCluster)
        let clusterCount = 100
        let zalgoText = String(repeating: cluster, count: clusterCount)

        // Anti-vacuous guards: the `Character` count stays tiny (proving the
        // old cap would have let this straight through) while the UTF-16
        // count blows well past the boundary (proving there's real content
        // there for a correct cap to exclude).
        XCTAssertEqual(zalgoText.count, clusterCount)
        XCTAssertGreaterThan(zalgoText.utf16.count, ClipboardManager.maxPatternMatchLength)

        let text = zalgoText + Self.fakeGithubToken

        XCTAssertFalse(ClipboardManager.matchesIgnoredPattern(text, patterns: [regex]))
    }

    /// `.withoutAnchoringBounds` regression: without it, `$` treats the
    /// truncated 4096-unit window as the real end of the string, so an
    /// anchored pattern would false-match on content that happens to have
    /// the anchored text sitting right at the cut point even though the
    /// real string continues well past it. A short string that genuinely
    /// ends with the anchored text must still match — the cap shouldn't
    /// break anchoring for content that never gets truncated.
    func testMatchesIgnoredPatternAnchoredPatternDoesNotFalseMatchAtTheBoundary() throws {
        let regex = try XCTUnwrap(try? NSRegularExpression(pattern: "secret\\.txt$"))

        let prefixPadding = String(repeating: "x", count: ClipboardManager.maxPatternMatchLength - "secret.txt".count)
        let truncatedAtBoundary = prefixPadding + "secret.txt" + " and then it just keeps going after that"
        XCTAssertFalse(ClipboardManager.matchesIgnoredPattern(truncatedAtBoundary, patterns: [regex]))

        let genuinelyEndsWithIt = "notes on where I put the secret.txt"
        XCTAssertTrue(ClipboardManager.matchesIgnoredPattern(genuinelyEndsWithIt, patterns: [regex]))
    }

    func testShouldCaptureItemRejectsTextMatchingAnIgnoredPattern() {
        SettingsManager.shared.addIgnoredContentPattern(Self.ignoredPatternGithubToken)
        sut = ClipboardManager(storageDirectory: tempDir)
        sut.stopPolling()

        XCTAssertFalse(sut.shouldCaptureItem(ClipboardItem.previewText(Self.fakeGithubToken)))
        XCTAssertTrue(sut.shouldCaptureItem(ClipboardItem.previewText(Self.plainSample)))
    }

    /// Unlike `looksSensitive`, pattern matching isn't kind-gated: a `.file`
    /// item's `searchableText` is its filename, and users may deliberately
    /// want to ignore files by a name pattern.
    func testShouldCaptureItemMatchesFileItemFilenames() {
        SettingsManager.shared.addIgnoredContentPattern("^secret-.*\\.txt$")
        sut = ClipboardManager(storageDirectory: tempDir)
        sut.stopPolling()

        let matching = ClipboardItem.previewFile(["/Users/someone/secret-notes.txt"])
        let nonMatching = ClipboardItem.previewFile(["/Users/someone/notes.txt"])

        XCTAssertFalse(sut.shouldCaptureItem(matching))
        XCTAssertTrue(sut.shouldCaptureItem(nonMatching))
    }

    /// Same guarantee as the never-capture-sensitive path: a pattern-rejected
    /// item must not leave orphaned blobs on disk.
    func testPatternRejectionDeletesBlobsSnapshotAlreadyWrote() throws {
        SettingsManager.shared.addIgnoredContentPattern(Self.ignoredPatternGithubToken)
        sut = ClipboardManager(storageDirectory: tempDir)
        sut.stopPolling()

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string, .rtf], owner: nil)
        pasteboard.setString(Self.fakeGithubToken, forType: .string)
        pasteboard.setData(Data(repeating: 0x41, count: 200 * 1024), forType: .rtf)

        let item = try XCTUnwrap(ClipboardItem.snapshot(
            from: pasteboard,
            blobDirectory: sut.blobDirectory
        ))
        let blobDirectory = try XCTUnwrap(sut.blobDirectory)
        let itemBlobs = blobDirectory.appendingPathComponent(item.id.uuidString, isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: itemBlobs.path),
                      "snapshot didn't externalize anything, so this test proves nothing")

        sut.captureOrDiscard(item)

        XCTAssertTrue(sut.items.isEmpty, "pattern-matched copy must not be recorded")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: itemBlobs.path),
            "rejected capture left content on disk as an orphaned blob"
        )
    }

    func testPatternCacheRebuildsWhenSettingsChangeAfterInit() {
        // No pattern registered yet — the freshly-built manager's cache is empty.
        XCTAssertTrue(sut.shouldCaptureItem(ClipboardItem.previewText(Self.fakeGithubToken)))

        SettingsManager.shared.addIgnoredContentPattern(Self.ignoredPatternGithubToken)

        let exp = expectation(description: "cache rebuild runs")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertFalse(sut.shouldCaptureItem(ClipboardItem.previewText(Self.fakeGithubToken)))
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

    // MARK: - Sound on copy

    func testNewItemPlaysSoundWhenSettingIsOn() {
        SettingsManager.shared.playSoundOnCopy = true
        var playCount = 0
        sut.soundPlayer = { playCount += 1 }

        sut.captureOrDiscard(ClipboardItem.previewText("A"))

        XCTAssertEqual(playCount, 1)
    }

    func testNewItemStaysSilentWhenSettingIsOff() {
        SettingsManager.shared.playSoundOnCopy = false
        var playCount = 0
        sut.soundPlayer = { playCount += 1 }

        sut.captureOrDiscard(ClipboardItem.previewText("A"))

        XCTAssertEqual(playCount, 0)
    }

    /// The ruling: re-copying content already at the top of history is a
    /// dedup refresh (timestamp bump + reorder), not a new item, so it must
    /// not play a sound even though the same content played one the first
    /// time around.
    func testDedupRefreshOfAnExistingItemStaysSilent() {
        SettingsManager.shared.playSoundOnCopy = true
        var playCount = 0
        sut.soundPlayer = { playCount += 1 }

        sut.captureOrDiscard(ClipboardItem.previewText("A"))
        sut.captureOrDiscard(ClipboardItem.previewText("A"))

        XCTAssertEqual(sut.items.count, 1, "dedup should not create a second row")
        XCTAssertEqual(playCount, 1, "only the first, genuinely-new copy should have played a sound")
    }

    /// Same silence guarantee when the existing match is pinned rather than
    /// unpinned — that branch returns before the sound gate is even reached.
    func testReCopyingAnAlreadyPinnedItemStaysSilent() {
        SettingsManager.shared.playSoundOnCopy = true
        var playCount = 0
        sut.soundPlayer = { playCount += 1 }

        sut.setHistory(["A"])
        sut.togglePin(at: 0)
        XCTAssertTrue(sut.items[0].isPinned)

        sut.captureOrDiscard(ClipboardItem.previewText("A"))

        XCTAssertEqual(playCount, 0)
    }
}
