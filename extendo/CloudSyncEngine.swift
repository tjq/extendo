import Foundation
import CloudKit
import CryptoKit
import Security

/// Drives one-way + reverse sync of clipboard history between this Mac and
/// the iOS companion app via CloudKit's private database.
///
/// **Scope (v1):** plain-text and rich-text items only. Items with external
/// (file-backed) representations are skipped — see `shouldSync(_:)`. Asset
/// support will be added once the iOS companion is shipped.
///
/// **Privacy:** records live in the user's CloudKit *private* database, which
/// is already scoped to their iCloud account. User-content fields
/// (`representations`, `sourceBundleID`) are written as plain `CKRecord`
/// fields — the prior v1.1.0 schema put them in `CKRecord.encryptedValues`,
/// which required iCloud Keychain on every device and was silently dropping
/// records on devices without it. Heuristically sensitive items (matched by
/// `ContentSensitivity`) are filtered out unless the user has explicitly
/// opted in via `syncSensitiveItems`.
///
/// **Conflict resolution:** last-write-wins on `createdAt` for the item as
/// a whole; `isPinned` is merged separately (newest `isPinned` change wins)
/// so pinning on one device doesn't lose a recency bump from the other.
public final class CloudSyncEngine {
    // MARK: - Public configuration

    public static let zoneName = "ClipboardHistory"

    /// Default record TTL in the "recently applied" set. Anything we just
    /// pushed *or* received within this window is ignored when the local
    /// clipboard manager would otherwise try to re-ingest it.
    public static let recentlyAppliedTTL: TimeInterval = 10

    /// One-shot iCloud account check. Wraps `CKContainer.accountStatus()` so
    /// the Settings UI can display a status line without depending on the
    /// engine being started.
    ///
    /// Returns `nil` on a thrown error (vs `couldNotDetermine`, which is a
    /// real status value meaning "Apple's daemons don't know yet"). Logs
    /// the error in both Debug and Release builds — silent failures here
    /// have been a recurring source of "why isn't sync working?" mysteries.
    public func accountStatus() async -> CKAccountStatus? {
        do {
            return try await container.accountStatus()
        } catch {
            NSLog("[extendo sync] accountStatus error: \(error)")
            return nil
        }
    }

    /// The container identifier the engine is using. Surface this to the
    /// Settings UI so the user can see exactly what we're talking to.
    public var containerIdentifier: String { container.containerIdentifier ?? "(unknown)" }

    /// Snapshot counts for the Settings UI.
    public var pendingUploadCount: Int { stateStore.pendingUploads.count }
    public var pendingTombstoneCount: Int { stateStore.pendingTombstones.count }
    public var lastSyncedAt: Date? {
        stateStore.records.values.compactMap { $0.lastSyncedAt }.max()
    }

    /// Callbacks for talking to the clipboard manager. Set after init; the
    /// engine retains nothing about the manager itself.
    public var onApplyRemoteUpsert: ((ClipboardItem) -> Void)?
    public var onApplyRemoteDelete: ((UUID) -> Void)?
    public var onApplyRemotePin: ((UUID, Bool) -> Void)?
    public var onProvideItem: ((UUID) -> ClipboardItem?)?

    // MARK: - Internals

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private let stateStore: SyncStateStore
    private let settings: SettingsManager
    private let queue: DispatchQueue
    /// Recently-applied content signatures (and the date they expire) used to
    /// suppress the re-ingest loop where a sync push back-fires through the
    /// pasteboard observer.
    private var recentlyAppliedSignatures: [String: Date] = [:]

    private var isStarted: Bool = false
    private var hasEnsuredZone: Bool = false
    private var hasEnsuredSubscription: Bool = false
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval = 2.0

    /// E2EE primary key for sealing/opening clipboard payloads. `nil` when no
    /// key has been generated locally (Mac) or paired in from another device
    /// (iPhone). Only touched on `queue` to keep encode/decode race-free.
    private var primaryKey: SymmetricKey?

    /// Stable subscription identifier so we only ever create one. Reusing the
    /// same ID across launches makes the modify call a no-op when the server
    /// already has it.
    public static let databaseSubscriptionID = "extendo-database-subscription"

    /// Whether this process carries the CloudKit entitlement the engine needs.
    ///
    /// `CKContainer(identifier:)` **traps** (`EXC_BREAKPOINT`) rather than
    /// throwing or returning nil when `com.apple.developer.icloud-services` is
    /// absent, so there is no way to recover once the container is
    /// constructed — callers must check this *before* creating an engine.
    ///
    /// Builds without the entitlement are a normal, supported case: CI runs
    /// with entitlements stripped (no signing team is available), and anyone
    /// building from source without an Apple Developer team gets the same.
    /// Those builds simply run without cloud sync instead of crashing at
    /// launch.
    ///
    /// The `SecTask` API this reads is macOS-only — `SecTask.h` ships in no
    /// iOS SDK — and `ExtendoCore` builds these sources for iOS too, so the
    /// check has to be platform-split or the package won't compile at all.
    /// The unentitled case only arises on the Mac anyway: the iOS companion
    /// is always built with a signing team, whereas the Mac app is routinely
    /// built by CI and from source without one.
#if os(macOS)
    public static var isCloudKitEntitled: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(
            task,
            "com.apple.developer.icloud-services" as CFString,
            nil
        )
        guard let services = value as? [String] else { return false }
        return services.contains("CloudKit") || services.contains("CloudKit-Anonymous")
    }
#else
    public static var isCloudKitEntitled: Bool { true }
#endif

    public init(
        containerIdentifier: String,
        stateStore: SyncStateStore,
        settings: SettingsManager = .shared,
        queue: DispatchQueue = DispatchQueue(label: "com.tjq.extendo.cloudsync", qos: .utility)
    ) {
        self.container = CKContainer(identifier: containerIdentifier)
        self.database = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        self.stateStore = stateStore
        self.settings = settings
        self.queue = queue
    }

    // MARK: - Lifecycle

    public func start() {
        queue.async { [weak self] in
            guard let self = self, !self.isStarted else { return }
            self.isStarted = true
            self.primaryKey = (try? CryptoVault.loadPrimaryKey()) ?? nil
            Task { [weak self] in
                await self?.bootstrap()
            }
        }
    }

    /// Pull the E2EE primary key from the local Keychain. Call after the
    /// user pairs, unpairs, or toggles encryption on/off so the next
    /// `encode`/`decode` picks up the new state.
    public func reloadPrimaryKey() {
        queue.async { [weak self] in
            guard let self = self else { return }
            do {
                self.primaryKey = try CryptoVault.loadPrimaryKey()
                NSLog("[extendo sync] primary key reloaded (present=\(self.primaryKey != nil))")
            } catch {
                NSLog("[extendo sync] reloadPrimaryKey failed: \(error)")
                self.primaryKey = nil
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.isStarted = false
            self.debounceWorkItem?.cancel()
            self.debounceWorkItem = nil
        }
    }

    /// Force a pull of remote changes without waiting for the debounce window
    /// — used by the iOS app's pull-to-refresh control.
    public func refresh() async {
        guard isStarted else {
            await bootstrap()
            return
        }
        do {
            try await ensureZone()
        } catch {
            NSLog("[extendo sync] refresh ensureZone failed: \(error)")
            return
        }
        await fetchChanges()
    }

    /// Delete the ClipboardHistory zone (and every record in it) from the user's
    /// private CloudKit DB, then clear our local sync state so the next launch
    /// starts from scratch. Used by the Advanced settings "Wipe iCloud" action.
    public func wipeAllRecords() async throws {
        NSLog("[extendo sync] wipeAllRecords: deleting zone \(Self.zoneName)")
        _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID])
        stateStore.wipeAll()
        hasEnsuredZone = false
        hasEnsuredSubscription = false
        NSLog("[extendo sync] wipeAllRecords: done")
    }

    // MARK: - Local mutation hooks (called from ClipboardManager)

    /// The clipboard manager just ingested or refreshed an item — enqueue it
    /// for upload. Sensitive-item filtering happens here.
    public func scheduleUpload(_ item: ClipboardItem) {
        if !isStarted {
            NSLog("[extendo sync] scheduleUpload skipped: engine not started (item=\(item.id))")
            return
        }
        if !shouldSync(item) {
            NSLog("[extendo sync] scheduleUpload skipped: shouldSync=false (kind=\(item.kind), id=\(item.id))")
            return
        }
        NSLog("[extendo sync] scheduleUpload queued for \(item.id)")
        queue.async { [weak self] in
            guard let self = self else { return }
            self.stateStore.upsertPendingUpload(for: item.id)
            self.scheduleFlush()
        }
    }

    /// The clipboard manager removed an item. We push a delete if we ever
    /// uploaded it; otherwise we just drop the local sync row.
    public func scheduleTombstone(_ itemID: UUID) {
        guard isStarted else { return }
        queue.async { [weak self] in
            guard let self = self else { return }
            self.stateStore.markDeleted(itemID)
            self.scheduleFlush()
        }
    }

    /// Pin state changed locally. Same upload path — the record's `isPinned`
    /// field is just one of several being re-written.
    public func schedulePinChange(_ item: ClipboardItem) {
        scheduleUpload(item)
    }

    /// Enqueue a metadata-only change (e.g. a pin toggle) for an item that is
    /// already present in cloud sync, re-using its existing representations.
    ///
    /// This exists for *mirror* devices such as the iOS companion, which never
    /// originate clipboard content: they hold decrypted items (and, once paired,
    /// the E2EE primary key) that were synced from another device. Unlike
    /// `scheduleUpload`, this deliberately bypasses the *sensitivity* content
    /// filter — the content is already in the user's private database, so a pin
    /// toggle must not be silently dropped just because the text happens to
    /// match a sensitivity heuristic. Structural constraints (text/rich-text,
    /// inline representations) and an "already uploaded" guard still apply, so
    /// no *new* content can ever leak out through this path.
    ///
    /// The originating (Mac) app keeps using `schedulePinChange`; this method is
    /// purely additive and does not change that behaviour.
    public func schedulePinOnlyUpdate(_ item: ClipboardItem) {
        guard isStarted else {
            NSLog("[extendo sync] schedulePinOnlyUpdate skipped: engine not started (item=\(item.id))")
            return
        }
        // Structural safety: never push image/file/external items through the
        // text-only v1 schema, even for a metadata-only change.
        switch item.kind {
        case .text, .richText:
            break
        case .image, .file, .other:
            NSLog("[extendo sync] schedulePinOnlyUpdate skipped: unsupported kind \(item.kind) (id=\(item.id))")
            return
        }
        for rep in item.representations {
            if case .external = rep.payload {
                NSLog("[extendo sync] schedulePinOnlyUpdate skipped: external representation (id=\(item.id))")
                return
            }
        }
        queue.async { [weak self] in
            guard let self = self else { return }
            // Only take the sensitivity-bypass path for items we already have a
            // server record for (i.e. the content is already in iCloud). If we
            // somehow never uploaded this item, fall back to the normal filtered
            // path so this can't be used to originate new sensitive content.
            if self.stateStore.record(for: item.id)?.serverRecordName == nil,
               !self.shouldSync(item) {
                NSLog("[extendo sync] schedulePinOnlyUpdate skipped: unsynced item failed shouldSync (id=\(item.id))")
                return
            }
            self.stateStore.upsertPendingUpload(for: item.id)
            self.scheduleFlush()
        }
    }

    // MARK: - Reverse-sync guard

    /// Returns true if the engine just applied this content from a remote
    /// fetch (so the local pasteboard observer shouldn't re-ingest it).
    public func wasRecentlyApplied(signature: String) -> Bool {
        queue.sync {
            purgeExpiredSignatures(now: Date())
            return recentlyAppliedSignatures[signature] != nil
        }
    }

    private func rememberAppliedSignature(_ signature: String, now: Date = Date()) {
        recentlyAppliedSignatures[signature] = now.addingTimeInterval(Self.recentlyAppliedTTL)
    }

    private func purgeExpiredSignatures(now: Date) {
        recentlyAppliedSignatures = recentlyAppliedSignatures.filter { $0.value > now }
    }

    // MARK: - Filtering

    /// Whether an item is a candidate for cloud sync in this scope.
    ///
    /// The conservative v1 rule: text / rich-text only, all reps inline,
    /// content doesn't match a sensitivity heuristic (unless the user
    /// opted in to syncing those too).
    public func shouldSync(_ item: ClipboardItem) -> Bool {
        switch item.kind {
        case .text, .richText:
            break
        case .image, .file, .other:
            return false
        }

        for rep in item.representations {
            if case .external = rep.payload {
                return false
            }
        }

        if !settings.syncSensitiveItems {
            let text = item.searchableText
            if !text.isEmpty, ContentSensitivity.isSensitive(text) {
                return false
            }
        }

        return true
    }

    // MARK: - Bootstrap

    private func bootstrap() async {
        NSLog("[extendo sync] bootstrap starting; container=\(containerIdentifier)")
        do {
            let status = try await container.accountStatus()
            guard status == .available else {
                NSLog("[extendo sync] iCloud not available (status=\(status.rawValue)); idling")
                return
            }
            try await ensureZone()
            NSLog("[extendo sync] zone ensured: \(Self.zoneName)")
            await ensureSubscription()
            await fetchChanges()
            scheduleFlush()
        } catch {
            NSLog("[extendo sync] bootstrap failed: \(error)")
        }
    }

    private func ensureZone() async throws {
        guard !hasEnsuredZone else { return }
        let zone = CKRecordZone(zoneID: zoneID)
        // saveRecordZone is idempotent — saving an existing zone returns it
        // unchanged. We avoid a "does it exist" probe round-trip.
        _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
        hasEnsuredZone = true
    }

    /// Register a silent CKDatabaseSubscription so the OS wakes us up via
    /// remote notification whenever the private DB sees a new change. Without
    /// this we'd be limited to "pull to refresh" (iOS) or "fetch on app
    /// launch" (Mac) and a copy on one device wouldn't reach the other until
    /// the user manually refreshed.
    ///
    /// Idempotent: re-saving the same subscription ID is a server-side no-op
    /// so we don't bother probing for existence.
    private func ensureSubscription() async {
        guard !hasEnsuredSubscription else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: Self.databaseSubscriptionID)
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true // silent push, no badge/alert/sound
        subscription.notificationInfo = info
        do {
            _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])
            hasEnsuredSubscription = true
            NSLog("[extendo sync] subscription ensured: \(Self.databaseSubscriptionID)")
        } catch {
            // Don't propagate — sync still works without push, just no longer
            // real-time. The fetch-on-app-foreground path still runs.
            NSLog("[extendo sync] ensureSubscription failed: \(error)")
        }
    }

    /// Called by the platform AppDelegate when CloudKit pushes a silent
    /// remote notification. We don't decode the payload — just refresh the
    /// zone so any new records are pulled in.
    public func handleRemoteNotification() async {
        NSLog("[extendo sync] remote notification received; refreshing")
        await refresh()
    }

    // MARK: - Upload / delete flush

    private func scheduleFlush() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.isStarted else { return }
            Task { [weak self] in
                await self?.flushPending()
            }
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private func flushPending() async {
        guard isStarted else {
            NSLog("[extendo sync] flushPending skipped: engine not started")
            return
        }
        do {
            try await ensureZone()
        } catch {
            NSLog("[extendo sync] ensureZone failed: \(error)")
            return
        }

        let uploads = stateStore.pendingUploads
        let deletes = stateStore.pendingTombstones
        NSLog("[extendo sync] flushPending uploads=\(uploads.count) deletes=\(deletes.count)")

        for syncRecord in uploads {
            guard let item = onProvideItem?(syncRecord.itemID) else {
                // Item was deleted locally between schedule and flush —
                // convert to a tombstone if we ever uploaded it.
                if syncRecord.serverRecordName != nil {
                    stateStore.markDeleted(syncRecord.itemID)
                }
                continue
            }
            await uploadOne(syncRecord: syncRecord, item: item)
        }

        for syncRecord in deletes {
            await deleteOne(syncRecord)
        }

        await fetchChanges()
        stateStore.purgeStaleTombstones(now: Date())
    }

    private func uploadOne(syncRecord: SyncRecord, item: ClipboardItem) async {
        let recordName = syncRecord.serverRecordName ?? item.id.uuidString
        let ckRecordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        let ckRecord: CKRecord

        // If we have a server change tag, fetch first so our save carries the
        // right tag — otherwise it would be rejected as a conflict on update.
        if syncRecord.serverChangeTag != nil {
            do {
                ckRecord = try await database.record(for: ckRecordID)
            } catch let error as CKError where error.code == .unknownItem {
                ckRecord = CKRecord(recordType: RecordType.historyItem, recordID: ckRecordID)
            } catch {
                NSLog("[extendo sync] fetch-before-update failed for \(recordName): \(error)")
                return
            }
        } else {
            ckRecord = CKRecord(recordType: RecordType.historyItem, recordID: ckRecordID)
        }

        do {
            try encode(item, into: ckRecord)
        } catch {
            NSLog("[extendo sync] encode failed for \(item.id): \(error)")
            return
        }

        do {
            let saved = try await database.save(ckRecord)
            NSLog("[extendo sync] uploaded \(item.id) → \(saved.recordID.recordName)")
            stateStore.recordUploaded(
                itemID: item.id,
                serverRecordName: saved.recordID.recordName,
                serverChangeTag: saved.recordChangeTag
            )
        } catch let error as CKError where error.code == .serverRecordChanged {
            // Conflict — pull the server copy, apply locally if newer, and
            // requeue with our local changes if we still have something to
            // contribute. For v1 we trust last-write-wins: take the server
            // copy and stop fighting.
            if let serverRecord = error.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord {
                applyRemote(serverRecord)
                stateStore.recordUploaded(
                    itemID: item.id,
                    serverRecordName: serverRecord.recordID.recordName,
                    serverChangeTag: serverRecord.recordChangeTag
                )
            }
        } catch {
            NSLog("[extendo sync] save failed for \(item.id): \(error)")
        }
    }

    private func deleteOne(_ syncRecord: SyncRecord) async {
        guard let recordName = syncRecord.serverRecordName else {
            stateStore.recordDeleted(syncRecord.itemID)
            return
        }
        let ckRecordID = CKRecord.ID(recordName: recordName, zoneID: zoneID)
        do {
            _ = try await database.deleteRecord(withID: ckRecordID)
            stateStore.recordDeleted(syncRecord.itemID)
        } catch let error as CKError where error.code == .unknownItem {
            // Server already lost it — fine, mark done.
            stateStore.recordDeleted(syncRecord.itemID)
        } catch {
            NSLog("[extendo sync] delete failed for \(syncRecord.itemID): \(error)")
        }
    }

    // MARK: - Incremental fetch

    private func fetchChanges() async {
        do {
            let token = stateStore.serverChangeToken
                .flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }

            let result = try await database.recordZoneChanges(
                inZoneWith: zoneID,
                since: token
            )

            for change in result.modificationResultsByID {
                switch change.value {
                case .success(let modification):
                    applyRemote(modification.record)
                case .failure(let error):
                    NSLog("[extendo sync] modification result failed for \(change.key): \(error)")
                }
            }

            for deletion in result.deletions {
                let recordName = deletion.recordID.recordName
                if let uuid = UUID(uuidString: recordName) {
                    rememberAppliedSignature(uuid.uuidString)
                    onApplyRemoteDelete?(uuid)
                }
            }

            if let data = try? NSKeyedArchiver.archivedData(withRootObject: result.changeToken, requiringSecureCoding: true) {
                stateStore.updateServerChangeToken(data)
            }
        } catch let error as CKError where error.code == .changeTokenExpired {
            // Token is too old — wipe it and refetch from scratch next time.
            stateStore.updateServerChangeToken(nil)
        } catch {
            NSLog("[extendo sync] fetch failed: \(error)")
        }
    }

    private func applyRemote(_ ckRecord: CKRecord) {
        if ckRecord.recordType == PairingRecordType.pairingEnvelope {
            // Pairing envelopes are read on-demand by the pairing flow; the
            // change feed surfaces them too but they're not history items.
            return
        }
        do {
            let item = try decode(ckRecord)
            let deviceID = ckRecord[Field.deviceID] as? String
            if deviceID == settings.deviceID {
                // Echo of our own upload. Just record the change tag and move on.
                stateStore.recordUploaded(
                    itemID: item.id,
                    serverRecordName: ckRecord.recordID.recordName,
                    serverChangeTag: ckRecord.recordChangeTag
                )
                return
            }

            // Remember the content signature so the pasteboard observer doesn't
            // capture it back if the user immediately pastes this item.
            rememberAppliedSignature(item.id.uuidString)

            stateStore.recordUploaded(
                itemID: item.id,
                serverRecordName: ckRecord.recordID.recordName,
                serverChangeTag: ckRecord.recordChangeTag
            )
            onApplyRemoteUpsert?(item)
        } catch {
            NSLog("[extendo sync] decode failed for \(ckRecord.recordID.recordName): \(error)")
        }
    }

    // MARK: - CKRecord encoding

    public enum RecordType {
        public static let historyItem = "HistoryItem"
    }

    public enum Field {
        public static let createdAt = "createdAt"
        public static let isPinned = "isPinned"
        public static let kind = "kind"
        public static let deviceID = "deviceID"
        public static let schemaVersion = "schemaVersion"
        // v3 plain fields. The originals (`sourceBundleID`, `representations`,
        // `previewText`) were declared as ENCRYPTED_* in the v1.1.0 schema,
        // and CloudKit field types are immutable once promoted to Production
        // — so the v2 rewrite that switched them to plain values was rejected
        // by the server. We write to fresh field names instead, and the
        // decoder still reads the legacy names so any in-flight v1.1.0
        // records remain readable until they age out.
        public static let appBundleID = "appBundleID"
        public static let payload = "payload"
        // Legacy v1.x field names. Read-only — never written.
        public static let legacySourceBundleID = "sourceBundleID"
        public static let legacyRepresentations = "representations"
        // v4 E2EE fields. When the user has opted in to E2EE and a primary
        // key is present, the encoder writes only these two and leaves
        // `appBundleID`/`payload` unset. `cipherBlob` is an AES-GCM sealed
        // box of the JSON-encoded `SealedEnvelope` below; `keyFingerprint`
        // is 8 bytes of SHA-256(key) for fast key-mismatch detection.
        //
        // Schema deployment note: before shipping, these field names must
        // exist on `HistoryItem` in the Production CloudKit schema — promote
        // them from Development via the dashboard.
        public static let cipherBlob = "cipherBlob"
        public static let keyFingerprint = "keyFingerprint"
    }

    /// Record type + fields for the ephemeral pairing-envelope record used
    /// to ship the E2EE primary key from a paired device to a new device
    /// via a 6-digit code. Lives in the same `ClipboardHistory` zone under
    /// a fixed record name so the iPhone can fetch it deterministically.
    public enum PairingRecordType {
        public static let pairingEnvelope = "PairingEnvelope"
        public static let pairingEnvelopeName = "pairing-envelope-current"
    }

    public enum PairingField {
        public static let wrappedKey = "wrappedKey"
        public static let salt = "salt"
        public static let iterations = "iterations"
        public static let expiresAt = "expiresAt"
    }

    public static let currentSchemaVersion: Int64 = 4
    public static let previewLength: Int = 200

    /// Wire shape of the JSON blob sealed into `cipherBlob`. Short keys keep
    /// the ciphertext tight; the field meanings match `appBundleID`/`payload`.
    private struct SealedEnvelope: Codable {
        let representations: [ClipboardItem.Representation]
        let sourceBundleID: String?

        enum CodingKeys: String, CodingKey {
            case representations = "r"
            case sourceBundleID = "b"
        }
    }

    private func encode(_ item: ClipboardItem, into record: CKRecord) throws {
        record[Field.createdAt] = item.createdAt as CKRecordValue
        record[Field.isPinned] = (item.isPinned ? 1 : 0) as CKRecordValue
        record[Field.kind] = encodeKind(item.kind) as CKRecordValue
        record[Field.deviceID] = settings.deviceID as CKRecordValue
        record[Field.schemaVersion] = Self.currentSchemaVersion as CKRecordValue

        // E2EE is mandatory whenever sync is on. The primary key is auto-
        // generated by the Mac when sync is first enabled (see
        // AppDelegate.ensureE2EEKey) and shared with iOS via the pairing
        // ceremony. We only ever fall back to plain fields during the
        // brief window before key generation finishes after a fresh
        // install — and even then, the legacy plain path exists for v1.1.x
        // records that haven't aged out of iCloud yet.
        if let key = primaryKey {
            let sealed = SealedEnvelope(
                representations: item.representations,
                sourceBundleID: item.sourceBundleIdentifier
            )
            let plaintext = try JSONEncoder().encode(sealed)
            let cipher = try CryptoVault.seal(plaintext, with: key)
            record[Field.cipherBlob] = cipher as CKRecordValue
            record[Field.keyFingerprint] = CryptoVault.fingerprint(of: key) as CKRecordValue
            record[Field.appBundleID] = nil
            record[Field.payload] = nil
        } else {
            record[Field.appBundleID] = item.sourceBundleIdentifier as CKRecordValue?
            let payload = try JSONEncoder().encode(item.representations)
            record[Field.payload] = payload as CKRecordValue
            record[Field.cipherBlob] = nil
            record[Field.keyFingerprint] = nil
        }
    }

    private func decode(_ record: CKRecord) throws -> ClipboardItem {
        guard let uuid = UUID(uuidString: record.recordID.recordName) else {
            throw SyncDecodeError.malformedRecordID
        }
        guard let createdAt = record[Field.createdAt] as? Date else {
            throw SyncDecodeError.missingField(Field.createdAt)
        }
        let pinnedInt = (record[Field.isPinned] as? Int64) ?? (record[Field.isPinned] as? Int).map(Int64.init) ?? 0

        // E2EE path: if the record carries a cipherBlob, it is authoritative.
        if let cipher = record[Field.cipherBlob] as? Data {
            guard let key = primaryKey else {
                throw SyncDecodeError.encryptedAwaitingPairing
            }
            let localFingerprint = CryptoVault.fingerprint(of: key)
            if let recordFingerprint = record[Field.keyFingerprint] as? String,
               recordFingerprint != localFingerprint {
                throw SyncDecodeError.keyMismatch(
                    expected: recordFingerprint,
                    actual: localFingerprint
                )
            }
            let plaintext: Data
            do {
                plaintext = try CryptoVault.open(cipher, with: key)
            } catch {
                throw SyncDecodeError.openFailed
            }
            let sealed = try JSONDecoder().decode(SealedEnvelope.self, from: plaintext)
            return ClipboardItem(
                id: uuid,
                createdAt: createdAt,
                isPinned: pinnedInt != 0,
                sourceBundleIdentifier: sealed.sourceBundleID,
                representations: sealed.representations
            )
        }

        // Plain path: v3 fields first, then legacy v1.x names (plain or
        // encryptedValues) so any in-flight records still decode for users
        // mid-upgrade.
        let sourceBundleID = (record[Field.appBundleID] as? String)
            ?? (record[Field.legacySourceBundleID] as? String)
            ?? (record.encryptedValues[Field.legacySourceBundleID] as? String)
        let payload = (record[Field.payload] as? Data)
            ?? (record[Field.legacyRepresentations] as? Data)
            ?? (record.encryptedValues[Field.legacyRepresentations] as? Data)
        guard let payload else {
            throw SyncDecodeError.missingField(Field.payload)
        }
        let representations = try JSONDecoder().decode([ClipboardItem.Representation].self, from: payload)

        return ClipboardItem(
            id: uuid,
            createdAt: createdAt,
            isPinned: pinnedInt != 0,
            sourceBundleIdentifier: sourceBundleID,
            representations: representations
        )
    }

    private func encodeKind(_ kind: ClipboardItem.Kind) -> String {
        switch kind {
        case .text: return "text"
        case .richText: return "richText"
        case .image: return "image"
        case .file: return "file"
        case .other: return "other"
        }
    }

    // MARK: - Pairing envelope (E2EE bootstrap)

    /// Upload (or overwrite) the well-known pairing-envelope record so a new
    /// device can fetch it during the pair ceremony. Uses `.allKeys` save
    /// policy so a stale envelope at the same record name is replaced.
    public func uploadPairingEnvelope(_ envelope: PairingEnvelope) async throws {
        try await ensureZone()
        let recordID = CKRecord.ID(
            recordName: PairingRecordType.pairingEnvelopeName,
            zoneID: zoneID
        )
        let record = CKRecord(
            recordType: PairingRecordType.pairingEnvelope,
            recordID: recordID
        )
        record[PairingField.wrappedKey] = envelope.wrappedKey as CKRecordValue
        record[PairingField.salt] = envelope.salt as CKRecordValue
        record[PairingField.iterations] = Int64(envelope.iterations) as CKRecordValue
        record[PairingField.expiresAt] = envelope.expiresAt as CKRecordValue

        _ = try await database.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: .allKeys,
            atomically: true
        )
    }

    /// Fetch the current pairing envelope, if any. Returns nil if no record
    /// exists at the well-known name (i.e., no pairing is in progress).
    public func fetchPairingEnvelope() async throws -> PairingEnvelope? {
        try await ensureZone()
        let recordID = CKRecord.ID(
            recordName: PairingRecordType.pairingEnvelopeName,
            zoneID: zoneID
        )
        do {
            let record = try await database.record(for: recordID)
            guard
                let wrappedKey = record[PairingField.wrappedKey] as? Data,
                let salt = record[PairingField.salt] as? Data,
                let expiresAt = record[PairingField.expiresAt] as? Date
            else {
                return nil
            }
            let iterations = (record[PairingField.iterations] as? Int64).map(Int.init)
                ?? (record[PairingField.iterations] as? Int)
                ?? PairingEnvelope.defaultIterations
            return PairingEnvelope(
                wrappedKey: wrappedKey,
                salt: salt,
                iterations: iterations,
                expiresAt: expiresAt
            )
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// Delete the pairing envelope. Called by the Mac on window close/timeout
    /// and by the iPhone after a successful unwrap.
    public func deletePairingEnvelope() async throws {
        let recordID = CKRecord.ID(
            recordName: PairingRecordType.pairingEnvelopeName,
            zoneID: zoneID
        )
        do {
            _ = try await database.deleteRecord(withID: recordID)
        } catch let error as CKError where error.code == .unknownItem {
            // Already gone — that's fine.
            return
        }
    }
}

public enum SyncDecodeError: Error {
    case malformedRecordID
    case missingField(String)
    /// Record is sealed but this device has no primary key. UI should show
    /// a "pair this device to read N items" hint.
    case encryptedAwaitingPairing
    /// Record was sealed under a different key than this device holds. The
    /// fingerprints differ — almost always means the user re-paired and
    /// rotated the key without re-uploading old records.
    case keyMismatch(expected: String, actual: String)
    /// AES-GCM authentication tag verification failed even though
    /// fingerprints matched. Indicates corruption — extremely rare.
    case openFailed
}
