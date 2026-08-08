import XCTest
@testable import extendo

final class SyncRecordStoreTests: XCTestCase {

    private var tempDir: URL!
    private var storeURL: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-sync-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        storeURL = tempDir.appendingPathComponent("sync-state.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testUpsertPendingUploadCreatesRecord() {
        let store = SyncStateStore(fileURL: storeURL)
        let id = UUID()

        store.upsertPendingUpload(for: id)

        let record = store.record(for: id)
        XCTAssertNotNil(record)
        XCTAssertTrue(record?.pendingUpload ?? false)
        XCTAssertFalse(record?.pendingDelete ?? true)
        XCTAssertEqual(store.pendingUploads.count, 1)
    }

    func testUpsertPendingUploadIsIdempotent() {
        let store = SyncStateStore(fileURL: storeURL)
        let id = UUID()
        store.upsertPendingUpload(for: id)
        store.upsertPendingUpload(for: id)
        XCTAssertEqual(store.pendingUploads.count, 1)
    }

    func testUpsertResurrectsTombstoneCorrectly() {
        let store = SyncStateStore(fileURL: storeURL)
        let id = UUID()
        store.recordUploaded(itemID: id, serverRecordName: "rn", serverChangeTag: "tag1")
        store.markDeleted(id)
        XCTAssertEqual(store.pendingTombstones.count, 1)

        // If the same ID comes back in (theoretically — same item being
        // re-captured), upsert clears the tombstone.
        store.upsertPendingUpload(for: id)
        XCTAssertEqual(store.pendingTombstones.count, 0)
        XCTAssertEqual(store.pendingUploads.count, 1)
    }

    func testMarkDeletedNoOpsForUnknownItem() {
        let store = SyncStateStore(fileURL: storeURL)
        store.markDeleted(UUID())
        XCTAssertTrue(store.pendingTombstones.isEmpty)
    }

    func testRecordUploadedClearsPending() {
        let store = SyncStateStore(fileURL: storeURL)
        let id = UUID()
        store.upsertPendingUpload(for: id)
        store.recordUploaded(itemID: id, serverRecordName: "rn", serverChangeTag: "tag")

        XCTAssertTrue(store.pendingUploads.isEmpty)
        XCTAssertEqual(store.record(for: id)?.serverRecordName, "rn")
        XCTAssertEqual(store.record(for: id)?.serverChangeTag, "tag")
    }

    func testPersistenceRoundTrip() {
        let id = UUID()
        do {
            let store = SyncStateStore(fileURL: storeURL)
            store.upsertPendingUpload(for: id)
            store.recordUploaded(itemID: id, serverRecordName: "rn", serverChangeTag: "tag")
            let token = "fake-token".data(using: .utf8)
            store.updateServerChangeToken(token)
        }
        let reloaded = SyncStateStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.record(for: id)?.serverRecordName, "rn")
        XCTAssertEqual(reloaded.serverChangeToken, "fake-token".data(using: .utf8))
    }

    func testPurgesStaleTombstones() {
        let store = SyncStateStore(
            fileURL: storeURL,
            tombstoneRetention: 60 // 1 minute window
        )
        let recent = UUID()
        let old = UUID()

        store.recordUploaded(itemID: recent, serverRecordName: "r1", serverChangeTag: "t1")
        store.recordUploaded(itemID: old, serverRecordName: "r2", serverChangeTag: "t2")

        store.recordDeleted(recent, at: Date())
        store.recordDeleted(old, at: Date().addingTimeInterval(-3600))

        let purged = store.purgeStaleTombstones(now: Date())
        XCTAssertEqual(purged, 1)
        XCTAssertNotNil(store.record(for: recent))
        XCTAssertNil(store.record(for: old))
    }

    func testPendingDeleteIsExposedForFlush() {
        let store = SyncStateStore(fileURL: storeURL)
        let id = UUID()
        store.recordUploaded(itemID: id, serverRecordName: "rn", serverChangeTag: "tag")
        store.markDeleted(id)

        XCTAssertEqual(store.pendingTombstones.count, 1)
        // Pending tombstones aren't returned as pending uploads.
        XCTAssertTrue(store.pendingUploads.isEmpty)
    }
}
