#if os(macOS)
import Cocoa

extension Notification.Name {
    static let clipboardDidChange = Notification.Name("clipboardDidChange")
    static let clipboardItemSet = Notification.Name("clipboardItemSet")
}

/// The slice of `CloudSyncEngine` the clipboard manager actually talks to.
/// Narrow on purpose: it lets tests stand in a recording double and assert
/// which local mutations do and don't propagate. The real engine silently
/// drops every call until `start()` has reached CloudKit, which would make
/// those assertions vacuous.
protocol ClipboardSyncScheduling: AnyObject {
    func scheduleUpload(_ item: ClipboardItem)
    func scheduleTombstone(_ itemID: UUID)
    func schedulePinChange(_ item: ClipboardItem)
}

extension CloudSyncEngine: ClipboardSyncScheduling {}

/// Captures the user's clipboard history, persists it across launches, and
/// pastes items back into the focused app on demand.
class ClipboardManager {
    private(set) var items: [ClipboardItem] = []
    private var lastChangeCount: Int
    private var pollTimer: Timer?

    /// Repeating sweep for `sensitiveItemLifetime`. Runs only while a lifetime
    /// is configured; invalidated in `deinit`.
    private var sensitivePruneTimer: Timer?

    /// Compiled form of `settings.ignoredContentPatterns`, rebuilt at init and
    /// whenever `.ignoredPatternsDidChange` fires so `shouldCaptureItem`
    /// never has to pay `NSRegularExpression` compile cost on the hot path
    /// (`checkForChanges` polls on a timer).
    private var ignoredPatternRegexes: [NSRegularExpression] = []

    /// Set to true to skip ingesting the *next* pasteboard change. Used by the
    /// "Skip next copy" status-bar shortcut so users can copy a one-off
    /// password or token without it being recorded.
    private var skipNextChange: Bool = false

    /// Directory under Application Support where the manager persists history
    /// metadata and any large blobs (e.g. images) referenced by items.
    private let storageDirectory: URL?
    private let historyFileURL: URL?
    let blobDirectory: URL?

    /// Optional cloud sync engine. Set by `AppDelegate` after construction;
    /// when present, local mutations are mirrored to CloudKit and remote
    /// mutations are applied via `applyRemoteUpsert` / `applyRemoteDelete`.
    var syncEngine: ClipboardSyncScheduling?

    /// Injectable seam for `settings.playSoundOnCopy` — tests substitute a
    /// no-op so the suite never plays real audio. Defaults to the system
    /// "Pop" sound, played only for a genuinely new item; see `ingest`.
    var soundPlayer: () -> Void = { NSSound(named: "Pop")?.play() }

    private let settings: SettingsManager

    /// Watches the storage *directory* rather than `history.json` itself: every
    /// writer (us and the `extendo` CLI) replaces the file via temp+rename,
    /// which swaps the inode out from under a file-level watcher. The
    /// directory's descriptor survives the rename.
    private var storageWatcher: DispatchSourceFileSystemObject?

    /// Debounces the burst of directory events a single temp+rename produces so
    /// we read the file once, after it has settled.
    private var reloadWorkItem: DispatchWorkItem?

    /// The exact bytes last read from or written to `history.json`. Lets the
    /// watcher recognise — and ignore — the events caused by our own writes.
    private var lastKnownData: Data?

    init(settings: SettingsManager = .shared, storageDirectory: URL? = ClipboardManager.defaultStorageDirectory()) {
        self.settings = settings
        self.storageDirectory = storageDirectory
        self.historyFileURL = storageDirectory?.appendingPathComponent("history.json")
        self.blobDirectory = storageDirectory?.appendingPathComponent("blobs", isDirectory: true)
        self.lastChangeCount = NSPasteboard.general.changeCount

        loadFromDisk()
        rebuildIgnoredPatternCache()
        startMonitoring()

        capChangeObserver = NotificationCenter.default.addObserver(
            forName: .historyCapDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleHistoryCapChanged()
        }

        monitoringObserver = NotificationCenter.default.addObserver(
            forName: .monitoringStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleMonitoringStateChanged()
        }

        pollIntervalObserver = NotificationCenter.default.addObserver(
            forName: .pollIntervalDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handlePollIntervalChanged()
        }

        retentionObserver = NotificationCenter.default.addObserver(
            forName: .historyRetentionDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleRetentionChanged()
        }

        sensitiveLifetimeObserver = NotificationCenter.default.addObserver(
            forName: .sensitiveLifetimeDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleSensitiveLifetimeChanged()
        }

        ignoredPatternsObserver = NotificationCenter.default.addObserver(
            forName: .ignoredPatternsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.rebuildIgnoredPatternCache()
        }

        startWatchingStorageDirectory()

        // Retire anything that expired while the app was closed.
        pruneExpired()
        pruneExpiredSensitive()
        startSensitivePruneTimer()
    }

    private var capChangeObserver: NSObjectProtocol?
    private var monitoringObserver: NSObjectProtocol?
    private var pollIntervalObserver: NSObjectProtocol?
    private var retentionObserver: NSObjectProtocol?
    private var sensitiveLifetimeObserver: NSObjectProtocol?
    private var ignoredPatternsObserver: NSObjectProtocol?

    deinit {
        stopMonitoring()
        stopSensitivePruneTimer()
        reloadWorkItem?.cancel()
        storageWatcher?.cancel()
        let observers = [
            capChangeObserver,
            monitoringObserver,
            pollIntervalObserver,
            retentionObserver,
            sensitiveLifetimeObserver,
            ignoredPatternsObserver,
        ]
        for observer in observers.compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func handleHistoryCapChanged() {
        let removedIDs = trimToMaxCount()
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        for removedID in removedIDs {
            syncEngine?.scheduleTombstone(removedID)
        }
    }

    private func handleRetentionChanged() {
        // Local-only, like every other prune path — see `pruneExpired`.
        pruneExpired()
    }

    private func handleSensitiveLifetimeChanged() {
        // Local-only, like every other prune path — see `pruneExpiredSensitive`.
        pruneExpiredSensitive()
        // The timer only runs while there's a window to enforce.
        startSensitivePruneTimer()
    }

    /// Recompiles `ignoredPatternRegexes` from `settings.ignoredContentPatterns`.
    /// Patterns are validated at write time in `SettingsManager.addIgnoredContentPattern`,
    /// so `try?` here is just defense in depth, not the real gate.
    private func rebuildIgnoredPatternCache() {
        ignoredPatternRegexes = settings.ignoredContentPatterns.compactMap { try? NSRegularExpression(pattern: $0) }
    }

    private func handleMonitoringStateChanged() {
        if settings.isMonitoringEnabled {
            // Resync the change count so anything copied while monitoring was
            // off doesn't get ingested the moment we re-enable.
            lastChangeCount = NSPasteboard.general.changeCount
            startMonitoring()
        } else {
            stopMonitoring()
        }
    }

    private func handlePollIntervalChanged() {
        guard settings.isMonitoringEnabled else { return }
        startMonitoring()
    }

    // MARK: - Backwards-compatible string view

    /// Plain-text view of the history, used by code paths that only know about
    /// strings (menus, simple shortcut paste). Non-text items are surfaced via
    /// their display label so they still appear in numeric paste shortcuts.
    var history: [String] {
        return items.map { $0.displayText }
    }

    /// True if there's any item (pinned or unpinned) in history. Cheap shortcut
    /// for menu / popup logic.
    var isEmpty: Bool { items.isEmpty }

    // MARK: - Polling

    private func startMonitoring() {
        stopMonitoring()
        guard settings.isMonitoringEnabled else { return }
        let interval = settings.clipboardCheckInterval
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkForChanges()
        }
    }

    private func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Sensitive-item expiry timer

    /// How often the sensitive-item sweep runs. A minutes-scale promise can't
    /// be event-driven the way day-scale retention can: "gone after a minute"
    /// has to hold even if the user never copies anything else, so this is the
    /// one prune path that ticks on its own.
    private static let sensitivePruneInterval: TimeInterval = 60

    /// Start (or restart) the sweep. No-op while the feature is off, so the
    /// common case costs nothing.
    private func startSensitivePruneTimer() {
        stopSensitivePruneTimer()
        guard settings.sensitiveItemLifetime.maxAge != nil else { return }
        let timer = Timer.scheduledTimer(
            withTimeInterval: Self.sensitivePruneInterval,
            repeats: true
        ) { [weak self] _ in
            self?.pruneExpiredSensitive()
        }
        // Coalescing hint only: a "gone after ~a minute" promise has no
        // sub-second precision requirement, so let the run loop batch this
        // wakeup with other timers instead of firing it exactly on the tick.
        timer.tolerance = 5
        sensitivePruneTimer = timer
    }

    private func stopSensitivePruneTimer() {
        sensitivePruneTimer?.invalidate()
        sensitivePruneTimer = nil
    }

    private func checkForChanges() {
        let pasteboard = NSPasteboard.general
        let currentChangeCount = pasteboard.changeCount

        guard currentChangeCount != lastChangeCount else { return }
        lastChangeCount = currentChangeCount

        // One-shot ignore for the "Skip next copy" status-bar shortcut.
        if skipNextChange {
            skipNextChange = false
            return
        }

        let sourceBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        // Skip sensitive / ignored apps before we even allocate any data.
        if ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: settings.ignoredBundleIdentifiers,
            sourceBundleIdentifier: sourceBundle
        ) {
            return
        }

        var options = ClipboardItem.CaptureOptions()
        options.includeImages = settings.captureImages
        options.includeFiles = settings.captureFiles
        options.includeRichText = settings.captureRichText
        options.maxItemBytes = settings.maxItemBytes

        guard let item = ClipboardItem.snapshot(
            from: pasteboard,
            sourceBundleIdentifier: sourceBundle,
            blobDirectory: blobDirectory,
            options: options
        ) else { return }

        captureOrDiscard(item)
    }

    /// Record a freshly snapshotted copy, or throw it away if a capture rule
    /// rejects it. Split out of `checkForChanges` so the never-capture path can
    /// be exercised without driving the real pasteboard.
    ///
    /// Discarding has to delete blobs: `ClipboardItem.snapshot` externalizes
    /// large representations to `blobDirectory` *before* any capture rule gets
    /// a say, and a rejected item never enters `items`, so nothing downstream
    /// would ever clean them up. Skipping this would leave the very content the
    /// user asked us not to keep sitting on disk, unreachable, forever.
    func captureOrDiscard(_ item: ClipboardItem) {
        guard shouldCaptureItem(item) else {
            deleteBlobs(for: item)
            return
        }
        ingest(item)
    }

    /// Whether a freshly snapshotted copy should be recorded at all.
    ///
    /// Note this drops the item entirely rather than expiring it later — it's
    /// the stricter sibling of `sensitiveItemLifetime`, which records first.
    ///
    /// The user-authored pattern check runs first and unconditionally
    /// (independent of `neverCaptureSensitive`): unlike `looksSensitive`,
    /// which is deliberately gated to `.text`/`.richText` because a `.file`
    /// item's `searchableText` is just its filename, pattern matching runs
    /// against `searchableText` for every kind. That's intentional here — a
    /// user who writes a pattern to ignore files by name (say, a scanner's
    /// export-name convention) is asking for exactly that.
    func shouldCaptureItem(_ item: ClipboardItem) -> Bool {
        if Self.matchesIgnoredPattern(item.searchableText, patterns: ignoredPatternRegexes) {
            return false
        }
        guard settings.neverCaptureSensitive else { return true }
        return !looksSensitive(item)
    }

    /// How much of `searchableText` a pattern match evaluates, in UTF-16 code
    /// units — the same unit `NSRange`/`NSRegularExpression` use natively.
    /// `NSRegularExpression` has no evaluation timeout, so this is a
    /// bounded-input mitigation rather than a real one: a copy can be up to
    /// `maxItemBytes` (50MB by default), and `firstMatch` runs on the main
    /// thread inside `checkForChanges`'s poll — an unbounded scan over that
    /// much text would hang the UI, including the Settings window someone
    /// would need to open to remove the offending pattern.
    ///
    /// Deliberately a UTF-16 bound, not a `Character` (grapheme cluster)
    /// count: extended grapheme clusters have no size limit — a base
    /// character followed by hundreds of combining marks (`"a" + "\u{0301}"
    /// * 500`, i.e. "zalgo" text) or a long ZWJ sequence is a *single*
    /// `Character` no matter how many UTF-16 units it contains. Clipboard
    /// text is webpage-controllable, so packing most of a 50MB paste into a
    /// few thousand `Character`s is a realistic input shape, not a
    /// theoretical one — a `Character`-count cap (`String.prefix(_:)`)
    /// wouldn't bound the scan at all in that case, and computing the
    /// prefix would itself walk every oversized cluster's grapheme boundary
    /// unboundedly to find where to cut. `matchesIgnoredPattern` avoids that
    /// walk entirely by bounding the `NSRange` passed to `firstMatch`
    /// instead of slicing the `String` first — an `NSString` bridge is O(1)
    /// (it doesn't copy or re-encode) and `.length` is UTF-16 count, no
    /// grapheme-boundary computation involved.
    static let maxPatternMatchLength = 4096

    /// Whether `text` matches any of `patterns`, checked over the first
    /// `maxPatternMatchLength` UTF-16 code units. Extracted as a static,
    /// pure function so pattern logic is directly testable without spinning
    /// up a `ClipboardManager`.
    ///
    /// Residual risk, accepted rather than solved: bounding the input
    /// bounds the *amount* of text scanned, not the *cost* of scanning it —
    /// a deliberately catastrophic pattern (`^(a+)+$` against a long
    /// non-match) can still burn CPU against the 4096-unit window. These
    /// patterns are the user's own local configuration, not
    /// attacker-supplied, so that residual cost is accepted rather than
    /// engineered away (which would mean either banning backtracking regex
    /// features or running matches off the main thread with a hard timeout
    /// — both bigger changes than this feature warrants). A split surrogate
    /// pair exactly at the boundary is harmless: it just can't itself be
    /// part of a match, same as anything else past the cut.
    static func matchesIgnoredPattern(_ text: String, patterns: [NSRegularExpression]) -> Bool {
        guard !patterns.isEmpty else { return false }
        let ns = text as NSString
        let range = NSRange(location: 0, length: min(ns.length, maxPatternMatchLength))
        // `.withoutAnchoringBounds`: without it, `^`/`$` treat the artificial
        // 4096-unit cap as the real start/end of the string, so an anchored
        // pattern like `secret\.txt$` would false-match text that merely
        // happens to have "secret.txt" sitting at the cut point, with
        // arbitrary content continuing past it.
        return patterns.contains {
            $0.firstMatch(in: text, options: [.withoutAnchoringBounds], range: range) != nil
        }
    }

    /// Whether the content-sensitivity classifier considers this item a secret.
    ///
    /// Gated to text kinds, matching `CloudSyncEngine.shouldSync` — the only
    /// other caller of the classifier, which returns early for
    /// `.image`/`.file`/`.other` before classifying. The gate isn't just
    /// consistency: `searchableText` for a `.file` item is its *filenames*, and
    /// a scanner's default `20240115123456789.pdf` matches the credit-card
    /// pattern, so classifying file items would silently expire — or refuse to
    /// capture — ordinary scanned documents. For `.image`/`.other` it's a
    /// constant that carries no user content at all.
    private func looksSensitive(_ item: ClipboardItem) -> Bool {
        switch item.kind {
        case .text, .richText:
            break
        case .image, .file, .other:
            return false
        }
        return ContentSensitivity.isSensitive(item.searchableText)
    }

    /// Tell the manager to drop the very next pasteboard change instead of
    /// recording it. Idempotent — repeated calls before a change happens just
    /// keep the flag set.
    func ignoreNextCopy() {
        skipNextChange = true
    }

    /// Whether an "ignore next copy" request is pending (for menu state).
    var isIgnoringNextCopy: Bool { skipNextChange }

    /// Insert a captured item into history with dedup, pinning, and trim rules.
    private func ingest(_ item: ClipboardItem) {
        // A new copy is the app's natural heartbeat — the moment to retire
        // anything that has aged out since the last one.
        pruneExpired()
        pruneExpiredSensitive()

        let signature = contentSignature(for: item)

        // Look for an existing non-pinned item with the same content; if found,
        // refresh its timestamp and move it to the top of the unpinned section.
        let uploadedItem: ClipboardItem
        // Whether this call landed a genuinely new item, as opposed to just
        // refreshing an existing one's recency — the sound (below) only ever
        // plays for the former; ruling is that re-copying something already
        // in history should stay silent.
        let isNewItem: Bool
        if let existingIndex = items.firstIndex(where: { contentSignature(for: $0) == signature && !$0.isPinned }) {
            var existing = items.remove(at: existingIndex)
            existing.createdAt = Date()
            insertUnpinnedAtTop(existing)
            uploadedItem = existing
            isNewItem = false
        } else if let existing = items.first(where: { contentSignature(for: $0) == signature && $0.isPinned }) {
            // Already pinned: skip — no need to duplicate.
            // Still re-upload the pinned version so a remote unpinned copy
            // doesn't out-vote it.
            syncEngine?.scheduleUpload(existing)
            return
        } else {
            insertUnpinnedAtTop(item)
            uploadedItem = item
            isNewItem = true
        }

        let removedIDs = trimToMaxCount()
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)

        if isNewItem && settings.playSoundOnCopy {
            soundPlayer()
        }

        syncEngine?.scheduleUpload(uploadedItem)
        for removedID in removedIDs {
            syncEngine?.scheduleTombstone(removedID)
        }
    }

    private func insertUnpinnedAtTop(_ item: ClipboardItem) {
        let firstUnpinned = items.firstIndex(where: { !$0.isPinned }) ?? items.count
        items.insert(item, at: firstUnpinned)
    }

    private func contentSignature(for item: ClipboardItem) -> String {
        // Use type+payload-hash pairs as the dedup key. We can't simply compare
        // displayText because two different items can share the same text but
        // different RTF formatting, and vice versa.
        return item.representations
            .map { rep in
                let payloadHash: Int
                switch rep.payload {
                case .inline(let d): payloadHash = d.hashValue
                case .external(let p): payloadHash = p.hashValue
                }
                return "\(rep.type)#\(payloadHash)"
            }
            .joined(separator: "|")
    }

    @discardableResult
    private func trimToMaxCount() -> [UUID] {
        let max = settings.maxHistoryCount
        // Pinned items never count toward the cap.
        let unpinnedCount = items.filter { !$0.isPinned }.count
        guard unpinnedCount > max else { return [] }

        var toRemove = unpinnedCount - max
        var removedIDs: [UUID] = []
        // Drop oldest unpinned items first (they live at the end of the array).
        var idx = items.count - 1
        while toRemove > 0 && idx >= 0 {
            if !items[idx].isPinned {
                let removed = items.remove(at: idx)
                deleteBlobs(for: removed)
                removedIDs.append(removed.id)
                toRemove -= 1
            }
            idx -= 1
        }
        return removedIDs
    }

    /// Drop unpinned items older than the configured retention window,
    /// deleting their blobs and persisting the result. Pinned items never
    /// expire, and `.forever` prunes nothing.
    ///
    /// **Local-only.** Retention is a per-device policy, so no call site
    /// schedules sync tombstones for what this removes — otherwise a Mac set
    /// to "keep for a day" would delete history off an iPhone set to
    /// "forever". The accepted cost: a synced copy pruned here can reappear
    /// on a full CloudKit refetch, and is simply pruned again at the next
    /// prune point. (The count cap in `trimToMaxCount` is a different rule
    /// and does still propagate.)
    ///
    /// - Parameter now: The instant to measure ages against; injectable for
    ///   tests.
    /// - Returns: The IDs removed, for callers that want to report on them.
    @discardableResult
    func pruneExpired(now: Date = Date()) -> [UUID] {
        guard let maxAge = settings.historyRetentionPeriod.maxAge else { return [] }
        let cutoff = now.addingTimeInterval(-maxAge)

        var removedIDs: [UUID] = []
        // Walk backwards so removals don't shift the indices still to check.
        var idx = items.count - 1
        while idx >= 0 {
            let item = items[idx]
            if !item.isPinned && item.createdAt < cutoff {
                items.remove(at: idx)
                deleteBlobs(for: item)
                removedIDs.append(item.id)
            }
            idx -= 1
        }

        // Nothing expired: skip the disk write and the UI refresh. This runs
        // on every ingest, so the common case has to be free.
        guard !removedIDs.isEmpty else { return [] }

        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        return removedIDs
    }

    /// Drop unpinned items whose *contents* look sensitive — see
    /// `ContentSensitivity` — once they're older than
    /// `settings.sensitiveItemLifetime`. Pinned items never expire, and `.off`
    /// prunes nothing. Only text kinds are ever classified; see
    /// `looksSensitive(_:)` for why a `.file` item is never treated as a
    /// secret.
    ///
    /// **Local-only**, for the same reason as `pruneExpired`: this is a
    /// per-device policy, so no call site schedules sync tombstones for what
    /// it removes.
    ///
    /// - Parameter now: The instant to measure ages against; injectable for
    ///   tests.
    /// - Returns: The IDs removed, for callers that want to report on them.
    @discardableResult
    func pruneExpiredSensitive(now: Date = Date()) -> [UUID] {
        guard let maxAge = settings.sensitiveItemLifetime.maxAge else { return [] }
        let cutoff = now.addingTimeInterval(-maxAge)

        var removedIDs: [UUID] = []
        // Walk backwards so removals don't shift the indices still to check.
        var idx = items.count - 1
        while idx >= 0 {
            let item = items[idx]
            // Cheap checks first — the classifier runs a dozen regexes, and
            // this sweep fires every 60 seconds.
            if !item.isPinned,
               item.createdAt < cutoff,
               looksSensitive(item) {
                items.remove(at: idx)
                deleteBlobs(for: item)
                removedIDs.append(item.id)
            }
            idx -= 1
        }

        guard !removedIDs.isEmpty else { return [] }

        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        return removedIDs
    }

    // MARK: - Pasting

    /// Set the system pasteboard to the item at `index`. When auto-paste is
    /// enabled and the app is trusted for Accessibility, a synthesized
    /// Cmd+V follows automatically; otherwise the user pastes manually.
    /// Posts `.clipboardItemSet` for UI feedback.
    ///
    /// - Parameter asPlainText: When true, only the plain-text representation
    ///   is written to the pasteboard, dropping any RTF/HTML/image data.
    func pasteItem(at index: Int, asPlainText: Bool = false) {
        guard index >= 0 && index < items.count else { return }
        let item = items[index]
        let pasteboard = NSPasteboard.general

        // Read both settings here (rather than at call sites) so every
        // caller — popup, ⌘⌥-digit shortcuts — gets them for free.
        let trim = settings.trimWhitespaceOnPaste
        let stripTracking = settings.stripTrackingParamsOnPaste

        let transformationsActive = trim || stripTracking

        if asPlainText {
            let text = transformationsActive
                ? PasteTransformations.apply(item.displayText, trim: trim, stripTracking: stripTracking)
                : item.displayText
            pasteboard.clearContents()
            pasteboard.declareTypes([.string], owner: nil)
            pasteboard.setString(text, forType: .string)
        } else if item.kind == .text && transformationsActive {
            // A `.text`-kind item is nothing but plain-string content — every
            // representation on it is a different UTI encoding of the same
            // string — so the full-representation path can transform each of
            // them in place. Rich text, images, and files always fall through
            // to the untouched `item.write` below; so does a `.text` item
            // when both settings are off, for a true byte-identical
            // passthrough rather than a decode/re-encode round trip that
            // merely happens to be lossless.
            let transformed = ClipboardItem(
                id: item.id,
                createdAt: item.createdAt,
                isPinned: item.isPinned,
                sourceBundleIdentifier: item.sourceBundleIdentifier,
                representations: transformedTextRepresentations(for: item, trim: trim, stripTracking: stripTracking)
            )
            transformed.write(to: pasteboard, blobDirectory: blobDirectory)
        } else {
            item.write(to: pasteboard, blobDirectory: blobDirectory)
        }
        lastChangeCount = pasteboard.changeCount

        // Deliberately leave the item where it is: the ⌘⌥N shortcuts and menu
        // labels are index-based, so reordering here would remap every number
        // the moment one is used.
        NotificationCenter.default.post(name: .clipboardItemSet, object: item.displayText)
    }

    /// Resolves, transforms, and re-inlines every representation of a
    /// `.text`-kind item's payload. Called only from the `pasteItem` branch
    /// that already checked `item.kind == .text`; any representation whose
    /// data can't be resolved or decoded as UTF-8 is passed through
    /// unmodified rather than dropped, so a decode failure degrades to "paste
    /// untransformed" instead of "paste nothing".
    private func transformedTextRepresentations(
        for item: ClipboardItem,
        trim: Bool,
        stripTracking: Bool
    ) -> [ClipboardItem.Representation] {
        item.representations.map { rep in
            let data: Data?
            switch rep.payload {
            case .inline(let inlineData):
                data = inlineData
            case .external(let relativePath):
                guard let blobDirectory = blobDirectory else { return rep }
                data = try? Data(contentsOf: blobDirectory.appendingPathComponent(relativePath))
            }
            guard let data = data, let string = String(data: data, encoding: .utf8) else { return rep }
            let transformed = PasteTransformations.apply(string, trim: trim, stripTracking: stripTracking)
            return ClipboardItem.Representation(type: rep.type, payload: .inline(Data(transformed.utf8)))
        }
    }

    // MARK: - Mutations

    /// Wipe history. Pinned items are preserved.
    ///
    /// - Parameter propagatesToSync: Pass false to keep the wipe on this Mac.
    ///   Used by the clear-on-quit path: the sync engine's flush is debounced
    ///   onto a background queue that dies with the process, so tombstones
    ///   enqueued at termination would never be sent — and an implicit
    ///   cross-device delete isn't wanted there anyway. The explicit
    ///   cross-device wipe lives in Settings → Sync.
    func clearHistory(propagatesToSync: Bool = true) {
        let kept = items.filter { $0.isPinned }
        let removed = items.filter { !$0.isPinned }
        items = kept
        removed.forEach { deleteBlobs(for: $0) }
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        guard propagatesToSync else { return }
        for r in removed {
            syncEngine?.scheduleTombstone(r.id)
        }
    }

    /// Wipe history *including* pinned items. The destructive variant — the
    /// menu confirms before calling this.
    func clearAll() {
        let removed = items
        items = []
        removed.forEach { deleteBlobs(for: $0) }
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        for r in removed {
            syncEngine?.scheduleTombstone(r.id)
        }
    }

    func removeItem(at index: Int) {
        guard index >= 0 && index < items.count else { return }
        let removed = items.remove(at: index)
        deleteBlobs(for: removed)
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        syncEngine?.scheduleTombstone(removed.id)
    }

    /// Flip the pinned state of the item at `index`. Pinned items bubble to
    /// the top section; unpinned ones drop into the recency-ordered section.
    func togglePin(at index: Int) {
        guard index >= 0 && index < items.count else { return }
        var item = items.remove(at: index)
        item.isPinned.toggle()

        if item.isPinned {
            // Insert at end of pinned section.
            let insertAt = items.firstIndex(where: { !$0.isPinned }) ?? items.count
            items.insert(item, at: insertAt)
        } else {
            insertUnpinnedAtTop(item)
        }

        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        syncEngine?.schedulePinChange(item)
    }

    // MARK: - Remote-apply (cloud sync)

    /// Look up an item by ID. The sync engine uses this to fetch the current
    /// state of an item before encoding it for upload.
    func item(withID id: UUID) -> ClipboardItem? {
        items.first(where: { $0.id == id })
    }

    /// Apply an item received from a remote device (the iOS companion).
    /// Skips the sync engine so we don't bounce it back, and inserts/updates
    /// in place by ID — content-signature dedup is left to the originating
    /// device.
    func applyRemoteUpsert(_ item: ClipboardItem) {
        if let existingIndex = items.firstIndex(where: { $0.id == item.id }) {
            // Replace in place; preserve the existing position so a remote
            // pin flap doesn't reshuffle the list under the user.
            items[existingIndex] = item
        } else {
            // New from remote: insert into the recency-ordered section by
            // createdAt so older items don't suddenly jump to the top.
            insertByCreatedAt(item)
            trimToMaxCount()
        }
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
    }

    /// Apply a remote delete. Skips the sync engine.
    func applyRemoteDelete(itemID: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        let removed = items.remove(at: idx)
        deleteBlobs(for: removed)
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
    }

    private func insertByCreatedAt(_ item: ClipboardItem) {
        // Place inside the right section (pinned vs unpinned), at the
        // position that keeps the section sorted newest-first.
        let section: (ClipboardItem) -> Bool = item.isPinned
            ? { $0.isPinned }
            : { !$0.isPinned }
        var insertAt = items.count
        for (i, candidate) in items.enumerated() {
            guard section(candidate) else { continue }
            if item.createdAt > candidate.createdAt {
                insertAt = i
                break
            }
        }
        if !item.isPinned {
            // Make sure we don't land above the pinned section.
            let firstUnpinned = items.firstIndex(where: { !$0.isPinned }) ?? items.count
            insertAt = max(insertAt, firstUnpinned)
        }
        items.insert(item, at: insertAt)
    }

    // MARK: - Persistence

    static func defaultStorageDirectory() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("extendo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func loadFromDisk() {
        guard let url = historyFileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ClipboardItem].self, from: data) else {
            return
        }
        items = decoded
        lastKnownData = data
    }

    private func persistToDisk() {
        guard let url = historyFileURL else { return }
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: url, options: .atomic)
            lastKnownData = data
        } catch {
            #if DEBUG
            NSLog("[extendo] failed to persist history: \(error)")
            #endif
        }
    }

    // MARK: - External edits (extendo CLI)

    /// Start watching the storage directory so edits made by another process —
    /// the `extendo` CLI toggling a pin or deleting an item — are picked up
    /// instead of being clobbered by our next `persistToDisk`.
    private func startWatchingStorageDirectory() {
        guard let directory = storageDirectory else { return }

        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            NSLog("[extendo] failed to watch storage directory: errno \(errno)")
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: .write,
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.scheduleExternalReload()
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        storageWatcher = source
    }

    /// Coalesce a burst of directory events (temp file created, renamed into
    /// place, temp file removed) into a single read once things settle.
    private func scheduleExternalReload() {
        reloadWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reloadIfChangedExternally()
        }
        reloadWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func reloadIfChangedExternally() {
        guard let url = historyFileURL,
              let data = try? Data(contentsOf: url) else { return }

        // Our own writes land here too; the bytes we recorded identify them.
        guard data != lastKnownData else { return }

        do {
            let decoded = try JSONDecoder().decode([ClipboardItem].self, from: data)
            items = decoded
            lastKnownData = data
            NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
        } catch {
            // Keep the current history: a torn read of a half-written file must
            // not wipe it. The write that completes it fires another event.
            NSLog("[extendo] failed to decode externally modified history: \(error)")
        }
    }

    private func deleteBlobs(for item: ClipboardItem) {
        guard let blobDirectory = blobDirectory else { return }
        // Each item's external blobs live in a folder named after its UUID.
        let dir = blobDirectory.appendingPathComponent(item.id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - Debug / screenshot hooks

    #if DEBUG
    func setHistory(_ items: [String]) {
        self.items = items.map { string in
            let data = Data(string.utf8)
            let rep = ClipboardItem.Representation(
                type: NSPasteboard.PasteboardType.string.rawValue,
                payload: .inline(data)
            )
            return ClipboardItem(representations: [rep])
        }
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
    }

    /// Seed history with fully-formed items, for tests that need fields
    /// `setHistory(_:)` can't express — a backdated `createdAt`, say. Unlike
    /// `setHistory(_:)` this persists, so a freshly built manager pointed at
    /// the same directory sees the same history.
    func setItems(_ items: [ClipboardItem]) {
        self.items = items
        persistToDisk()
        NotificationCenter.default.post(name: .clipboardDidChange, object: nil)
    }

    func stopPolling() {
        stopMonitoring()
    }

    /// Whether the 60-second sensitive-item sweep is currently scheduled, so
    /// tests can assert it starts and stops with the setting.
    var sensitivePruneTimerIsActive: Bool {
        sensitivePruneTimer?.isValid == true
    }
    #endif
}
#endif // os(macOS)
