import Foundation

/// Per-item sync metadata kept alongside the clipboard history.
///
/// We keep this *separate* from `ClipboardItem` so:
///   1. History persistence stays untouched when the cloud sync feature is
///      off (no migrations, no version bumps).
///   2. Tombstones (records for items already deleted locally but not yet
///      uploaded as deletes) can live longer than the items themselves.
public struct SyncRecord: Codable, Equatable {
    /// Matches `ClipboardItem.id` so we can look up either side of the pair.
    public let itemID: UUID

    /// CloudKit record name once we've uploaded. Nil means the item has
    /// never been seen by the server.
    public var serverRecordName: String?

    /// `CKRecord.recordChangeTag` of the last successful upload/fetch.
    /// Used to detect server-side conflicts (`serverRecordChanged`).
    public var serverChangeTag: String?

    public var lastSyncedAt: Date?

    /// Local mutation that hasn't reached the server yet. Set by mutations,
    /// cleared by the engine on success.
    public var pendingUpload: Bool

    /// Item was deleted locally; we still need to tell the server. Tombstones
    /// outlive their items so iOS can't accidentally resurrect them.
    public var pendingDelete: Bool

    /// When the tombstone was created. We purge tombstones older than the
    /// configured retention window so the sidecar doesn't grow unbounded.
    public var tombstonedAt: Date?

    public init(
        itemID: UUID,
        serverRecordName: String? = nil,
        serverChangeTag: String? = nil,
        lastSyncedAt: Date? = nil,
        pendingUpload: Bool = true,
        pendingDelete: Bool = false,
        tombstonedAt: Date? = nil
    ) {
        self.itemID = itemID
        self.serverRecordName = serverRecordName
        self.serverChangeTag = serverChangeTag
        self.lastSyncedAt = lastSyncedAt
        self.pendingUpload = pendingUpload
        self.pendingDelete = pendingDelete
        self.tombstonedAt = tombstonedAt
    }
}

/// Persists sync state to `sync-state.json` and exposes a small mutation API.
///
/// The store is not thread-safe on its own; callers (the sync engine) drive
/// all mutations from a serial queue.
public final class SyncStateStore {
    public private(set) var records: [UUID: SyncRecord] = [:]

    /// Server-side change token for the database — drives incremental fetch.
    public private(set) var serverChangeToken: Data?

    /// How long tombstones are kept before being purged. Anything older has
    /// almost certainly been seen by every device by now.
    public static let defaultTombstoneRetention: TimeInterval = 60 * 60 * 24 * 30

    private let fileURL: URL?
    private let tombstoneRetention: TimeInterval

    public init(
        fileURL: URL?,
        tombstoneRetention: TimeInterval = SyncStateStore.defaultTombstoneRetention
    ) {
        self.fileURL = fileURL
        self.tombstoneRetention = tombstoneRetention
        loadFromDisk()
        purgeStaleTombstones(now: Date())
    }

    // MARK: - Lookups

    public func record(for itemID: UUID) -> SyncRecord? {
        records[itemID]
    }

    /// Items that need to be uploaded — either new or modified locally.
    /// Excludes pending deletes; those are returned by `pendingTombstones`.
    public var pendingUploads: [SyncRecord] {
        records.values.filter { $0.pendingUpload && !$0.pendingDelete }
    }

    /// Records that need a delete pushed to the server.
    public var pendingTombstones: [SyncRecord] {
        records.values.filter { $0.pendingDelete }
    }

    // MARK: - Mutations

    /// Mark a newly-captured or modified item as needing upload.
    public func upsertPendingUpload(for itemID: UUID) {
        if var existing = records[itemID] {
            existing.pendingUpload = true
            existing.pendingDelete = false
            existing.tombstonedAt = nil
            records[itemID] = existing
        } else {
            records[itemID] = SyncRecord(itemID: itemID)
        }
        persist()
    }

    /// Mark an item as deleted. Keeps the row so we remember to push the
    /// delete on the next sync, even if the local item is already gone.
    public func markDeleted(_ itemID: UUID, at date: Date = Date()) {
        if var existing = records[itemID] {
            existing.pendingDelete = true
            existing.pendingUpload = false
            existing.tombstonedAt = date
            records[itemID] = existing
        } else {
            // Item was never uploaded — no need to push anything. Skip.
            return
        }
        persist()
    }

    /// Called after a successful upload.
    public func recordUploaded(
        itemID: UUID,
        serverRecordName: String,
        serverChangeTag: String?,
        at date: Date = Date()
    ) {
        guard var existing = records[itemID] else {
            records[itemID] = SyncRecord(
                itemID: itemID,
                serverRecordName: serverRecordName,
                serverChangeTag: serverChangeTag,
                lastSyncedAt: date,
                pendingUpload: false
            )
            persist()
            return
        }
        existing.serverRecordName = serverRecordName
        existing.serverChangeTag = serverChangeTag
        existing.lastSyncedAt = date
        existing.pendingUpload = false
        records[itemID] = existing
        persist()
    }

    /// Called after a successful delete. We keep the tombstone row for the
    /// retention window so a delayed iOS fetch can't resurrect the item.
    public func recordDeleted(_ itemID: UUID, at date: Date = Date()) {
        guard var existing = records[itemID] else { return }
        existing.pendingDelete = false
        existing.pendingUpload = false
        existing.tombstonedAt = date
        existing.serverChangeTag = nil
        records[itemID] = existing
        persist()
    }

    public func updateServerChangeToken(_ token: Data?) {
        serverChangeToken = token
        persist()
    }

    /// Drop every record and the server change token. Used after a manual
    /// "Wipe iCloud history" so the next bootstrap starts from a clean slate.
    public func wipeAll() {
        records.removeAll()
        serverChangeToken = nil
        persist()
    }

    /// Drop tombstones older than the retention window. Called on load and
    /// periodically by the sync engine.
    @discardableResult
    public func purgeStaleTombstones(now: Date) -> Int {
        let cutoff = now.addingTimeInterval(-tombstoneRetention)
        let stale = records.values.filter { record in
            guard let when = record.tombstonedAt else { return false }
            return !record.pendingDelete && when < cutoff
        }
        for record in stale {
            records.removeValue(forKey: record.itemID)
        }
        if !stale.isEmpty {
            persist()
        }
        return stale.count
    }

    // MARK: - Persistence

    private struct DiskFormat: Codable {
        var schemaVersion: Int
        var records: [SyncRecord]
        var serverChangeToken: Data?
    }

    private func loadFromDisk() {
        guard let fileURL = fileURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(DiskFormat.self, from: data) else {
            return
        }
        records = Dictionary(uniqueKeysWithValues: decoded.records.map { ($0.itemID, $0) })
        serverChangeToken = decoded.serverChangeToken
    }

    private func persist() {
        guard let fileURL = fileURL else { return }
        let payload = DiskFormat(
            schemaVersion: 1,
            records: Array(records.values),
            serverChangeToken: serverChangeToken
        )
        do {
            let data = try JSONEncoder().encode(payload)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            #if DEBUG
            NSLog("[extendo sync] failed to persist sync state: \(error)")
            #endif
        }
    }
}
