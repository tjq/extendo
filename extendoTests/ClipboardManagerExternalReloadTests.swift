import XCTest
import AppKit
@testable import extendo

/// Tests the file-watcher that keeps a running app in sync with external
/// writers of `history.json` — currently the `extendo` CLI, which toggles pins
/// and deletes items behind the app's back. Without the watcher, the app's next
/// `persistToDisk` would clobber those edits.
final class ClipboardManagerExternalReloadTests: XCTestCase {

    var sut: ClipboardManager!
    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        SettingsManager.shared.resetToDefaults()
        sut = ClipboardManager(storageDirectory: tempDir)
        sut.stopPolling()
    }

    override func tearDown() {
        sut = nil
        try? FileManager.default.removeItem(at: tempDir)
        SettingsManager.shared.resetToDefaults()
        super.tearDown()
    }

    private func textItem(_ text: String, isPinned: Bool = false) -> ClipboardItem {
        ClipboardItem(
            isPinned: isPinned,
            representations: [
                .init(type: "public.utf8-plain-text", payload: .inline(Data(text.utf8)))
            ]
        )
    }

    private func writeHistory(_ items: [ClipboardItem]) throws {
        try JSONEncoder().encode(items)
            .write(to: tempDir.appendingPathComponent("history.json"), options: .atomic)
    }

    // MARK: - External writes

    func testReloadsWhenHistoryChangesExternally() throws {
        XCTAssertTrue(sut.history.isEmpty)

        let exp = expectation(forNotification: .clipboardDidChange, object: nil)
        try writeHistory([textItem("from the CLI")])
        wait(for: [exp], timeout: 3)

        XCTAssertEqual(sut.history, ["from the CLI"])
    }

    func testExternalPinToggleIsPickedUp() throws {
        sut.setHistory(["A", "B"])
        var items = sut.items
        items[1].isPinned = true

        let exp = expectation(forNotification: .clipboardDidChange, object: nil)
        try writeHistory(items)
        wait(for: [exp], timeout: 3)

        XCTAssertTrue(sut.items.contains { $0.displayText == "B" && $0.isPinned })
    }

    func testUnchangedBytesDoNotTriggerAReload() throws {
        sut.setHistory(["A"])
        // Force a persist so `lastKnownData` matches what's on disk, then write
        // those exact bytes back — the watcher should treat it as a no-op.
        sut.togglePin(at: 0)
        let onDisk = try Data(contentsOf: tempDir.appendingPathComponent("history.json"))

        let exp = expectation(forNotification: .clipboardDidChange, object: nil)
        exp.isInverted = true
        try onDisk.write(to: tempDir.appendingPathComponent("history.json"), options: .atomic)
        wait(for: [exp], timeout: 1)
    }

    func testUndecodableFileLeavesHistoryIntact() throws {
        sut.setHistory(["keep me"])
        sut.togglePin(at: 0)

        // A half-written / corrupt file must never wipe the in-memory history.
        try Data("{ not json".utf8)
            .write(to: tempDir.appendingPathComponent("history.json"), options: .atomic)

        let settle = expectation(description: "watcher settles")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settle.fulfill() }
        wait(for: [settle], timeout: 2)

        XCTAssertEqual(sut.history, ["keep me"])
    }
}
