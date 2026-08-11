import Foundation
import Combine

public struct KeyboardShortcut: Codable, Equatable {
    public var keyCode: Int64
    public var keyName: String

    public init(keyCode: Int64, keyName: String) {
        self.keyCode = keyCode
        self.keyName = keyName
    }

    public static let defaultShortcuts: [KeyboardShortcut] = [
        KeyboardShortcut(keyCode: 18, keyName: "1"),
        KeyboardShortcut(keyCode: 19, keyName: "2"),
        KeyboardShortcut(keyCode: 20, keyName: "3"),
        KeyboardShortcut(keyCode: 21, keyName: "4"),
        KeyboardShortcut(keyCode: 23, keyName: "5"),
        KeyboardShortcut(keyCode: 22, keyName: "6"),
        KeyboardShortcut(keyCode: 26, keyName: "7"),
        KeyboardShortcut(keyCode: 28, keyName: "8"),
        KeyboardShortcut(keyCode: 25, keyName: "9"),
        KeyboardShortcut(keyCode: 29, keyName: "0"),
    ]

    public static let defaultPopupShortcut = KeyboardShortcut(keyCode: 9, keyName: "V")
}

/// Where the hotkey-summoned popup appears on screen. Raw values are
/// persisted in UserDefaults — don't rename cases without a migration.
/// The menu-bar popup ignores this and always drops down from its icon.
public enum PopupScreenPosition: String, Codable, CaseIterable {
    case mouse
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var localizedTitle: String {
        switch self {
        case .mouse: return L(.popupPositionMouse)
        case .topLeft: return L(.popupPositionTopLeft)
        case .topRight: return L(.popupPositionTopRight)
        case .bottomLeft: return L(.popupPositionBottomLeft)
        case .bottomRight: return L(.popupPositionBottomRight)
        }
    }
}

/// Which display the hotkey-summoned popup is shown on. Raw values are
/// persisted in UserDefaults — don't rename cases without a migration.
/// Orthogonal to `PopupScreenPosition`, which decides *where* on that
/// display the popup lands. The menu-bar popup ignores this and always drops
/// down from its icon, on whichever display the menu bar was clicked.
public enum PopupTargetDisplay: String, Codable, CaseIterable {
    /// The display the mouse pointer is on (the historical behavior).
    case mouseDisplay
    /// The display holding the front window of the app you were just using —
    /// so the popup shows up where you are typing, not where you left the
    /// pointer. Falls back to `mouseDisplay` when that app has no on-screen
    /// window to locate.
    case activeAppDisplay

    public var localizedTitle: String {
        switch self {
        case .mouseDisplay: return L(.targetDisplayMouse)
        case .activeAppDisplay: return L(.targetDisplayActiveApp)
        }
    }
}

/// How long unpinned history items are kept before they're pruned
/// automatically. Raw values are persisted in UserDefaults — don't rename
/// cases without a migration. Pinned items are never pruned.
public enum HistoryRetentionPeriod: String, Codable, CaseIterable {
    case day
    case week
    case month
    case forever

    /// How old an item may get before it expires; `nil` means "never expires".
    public var maxAge: TimeInterval? {
        switch self {
        case .day: return 86_400
        case .week: return 604_800
        case .month: return 2_592_000
        case .forever: return nil
        }
    }

    public var localizedTitle: String {
        switch self {
        case .day: return L(.retentionDay)
        case .week: return L(.retentionWeek)
        case .month: return L(.retentionMonth)
        case .forever: return L(.retentionForever)
        }
    }
}

/// How long an item whose *contents* look sensitive — a password, API key or
/// card number, per `ContentSensitivity` — survives in history before being
/// pruned automatically. Raw values are persisted in UserDefaults — don't
/// rename cases without a migration. Pinned items are never pruned.
///
/// Deliberately minutes-scale, unlike `HistoryRetentionPeriod`: the point is
/// that a secret you pasted a moment ago doesn't linger.
public enum SensitiveItemLifetime: String, Codable, CaseIterable {
    case off
    case oneMinute
    case fiveMinutes
    case fifteenMinutes
    case oneHour

    /// How old a sensitive item may get before it expires; `nil` means
    /// "never expires", i.e. the feature is off.
    public var maxAge: TimeInterval? {
        switch self {
        case .off: return nil
        case .oneMinute: return 60
        case .fiveMinutes: return 300
        case .fifteenMinutes: return 900
        case .oneHour: return 3_600
        }
    }

    public var localizedTitle: String {
        switch self {
        case .off: return L(.sensitiveOff)
        case .oneMinute: return L(.sensitiveOneMinute)
        case .fiveMinutes: return L(.sensitiveFiveMinutes)
        case .fifteenMinutes: return L(.sensitiveFifteenMinutes)
        case .oneHour: return L(.sensitiveOneHour)
        }
    }
}

/// Status item icon in the menu bar. Raw values are persisted in
/// UserDefaults — don't rename cases without a migration.
public enum MenuBarIconStyle: String, Codable, CaseIterable {
    case clipboard
    case paperclip
    case docOnClipboard
    case listClipboard

    /// SF Symbol name for this style. `.clipboard` means "use the app's
    /// custom drawn icon" instead — `AppDelegate.createStatusBarIcon()`'s
    /// stretched "e" glyph, not a system symbol — so this value is never
    /// read when rendering the actual status item. The settings picker does
    /// read it, though, to draw a symbol-shaped swatch for every case; it
    /// still returns a real symbol name so the property stays total rather
    /// than partial.
    public var symbolName: String {
        switch self {
        case .clipboard: return "clipboard"
        case .paperclip: return "paperclip"
        case .docOnClipboard: return "doc.on.clipboard"
        case .listClipboard: return "list.clipboard"
        }
    }
}

/// Result of `SettingsManager.addIgnoredContentPattern(_:)`. A plain `Bool`
/// can't tell "already in the list" apart from "doesn't compile as a regex" —
/// and the settings UI shows a different message for each, so collapsing
/// them would mean telling a user re-adding a perfectly valid pattern that
/// it's invalid.
public enum PatternAddResult: Equatable {
    case added
    case empty
    case duplicate
    case invalid
}

public class SettingsManager: ObservableObject {
    public static let shared = SettingsManager()

    private let shortcutsKey = "clipboardShortcuts"
    private let popupShortcutKey = "popupShortcut"
    private let plainTextPasteShortcutKey = "plainTextPasteShortcut"
    private let maxHistoryCountKey = "maxHistoryCount"
    private let ignoredBundleIdentifiersKey = "ignoredBundleIdentifiers"
    private let ignoredContentPatternsKey = "ignoredContentPatterns"
    private let isMonitoringEnabledKey = "isMonitoringEnabled"
    private let clipboardCheckIntervalKey = "clipboardCheckInterval"
    private let isCloudSyncEnabledKey = "isCloudSyncEnabled"
    private let syncSensitiveItemsKey = "syncSensitiveItems"
    private let e2eeKeyFingerprintKey = "e2ee.fingerprint"
    private let deviceIDKey = "deviceID"
    private let popupThemePresetKey = "popupThemePreset"
    private let popupCustomColorHexKey = "popupCustomColorHex"
    private let popupRoundedCornersKey = "popupRoundedCorners"
    private let popupHighlightColorHexKey = "popupHighlightColorHex"
    private let popupTextColorHexKey = "popupTextColorHex"
    private let popupShowsRichTextKey = "popupShowsRichText"
    private let popupShowsSourceIconsKey = "popupShowsSourceIcons"
    private let popupTitleLineLimitKey = "popupTitleLineLimit"
    private let popupShowsTimestampsKey = "popupShowsTimestamps"
    private let popupShowsHintChipsKey = "popupShowsHintChips"
    private let popupPageSizeKey = "popupPageSize"
    private let popupScreenPositionKey = "popupScreenPosition"
    private let popupTargetDisplayKey = "popupTargetDisplay"
    private let closePopupAfterPasteKey = "closePopupAfterPaste"
    private let popupFontSizeKey = "popupFontSize"
    private let popupIconSizeKey = "popupIconSize"
    private let historyRetentionPeriodKey = "historyRetentionPeriod"
    private let sensitiveItemLifetimeKey = "sensitiveItemLifetime"
    private let neverCaptureSensitiveKey = "neverCaptureSensitive"
    private let clearHistoryOnQuitKey = "clearHistoryOnQuit"
    private let captureImagesKey = "captureImages"
    private let captureFilesKey = "captureFiles"
    private let captureRichTextKey = "captureRichText"
    private let maxItemBytesKey = "maxItemBytes"
    private let menuBarIconStyleKey = "menuBarIconStyle"
    private let hideMenuBarIconKey = "hideMenuBarIcon"
    private let autoPasteEnabledKey = "autoPasteEnabled"
    private let pasteAsPlainTextByDefaultKey = "pasteAsPlainTextByDefault"
    private let trimWhitespaceOnPasteKey = "trimWhitespaceOnPaste"
    private let stripTrackingParamsOnPasteKey = "stripTrackingParamsOnPaste"
    private let popupFuzzySearchKey = "popupFuzzySearch"
    private let playSoundOnCopyKey = "playSoundOnCopy"
    private let languageOverrideKey = "languageOverride"
    private let checkForUpdatesAutomaticallyKey = "checkForUpdatesAutomatically"

    public static let defaultMaxHistoryCount = 200
    public static let minHistoryCount = 5
    public static let maxAllowedHistoryCount = 1000

    /// Item-size cap, in bytes. Megabytes are decimal (1 MB = 1,000,000) so the
    /// settings stepper's "50 MB" means exactly `defaultMaxItemBytes`.
    public static let defaultMaxItemBytes = 50_000_000
    public static let minItemBytes = 1_000_000
    public static let maxAllowedItemBytes = 500_000_000
    public static let bytesPerMegabyte = 1_000_000

    /// The same bounds in MB, for the settings stepper.
    public static let minItemMegabytes = minItemBytes / bytesPerMegabyte
    public static let maxAllowedItemMegabytes = maxAllowedItemBytes / bytesPerMegabyte

    public static let defaultPopupPageSize = 10
    public static let minPopupPageSize = 5
    public static let maxPopupPageSize = 20

    public static let defaultClipboardCheckInterval: Double = 0.5
    public static let minClipboardCheckInterval: Double = 0.1
    public static let maxClipboardCheckInterval: Double = 5.0

    public static let defaultPopupCustomColorHex = "#28303E"

    public static let defaultPopupFontSize: Double = 12
    public static let minPopupFontSize: Double = 10
    public static let maxPopupFontSize: Double = 16

    public static let defaultPopupIconSize: Double = 20
    public static let minPopupIconSize: Double = 14
    public static let maxPopupIconSize: Double = 32

    /// How many lines of an item's preview text a popup row may show. Capped
    /// at 3 deliberately: rows are the popup's unit of height, and the panel
    /// is sized from the content, so a larger cap would let a page of long
    /// items outgrow the screen.
    public static let defaultPopupTitleLineLimit = 1
    public static let minPopupTitleLineLimit = 1
    public static let maxPopupTitleLineLimit = 3

    /// `formatVersion` written into `exportSettings()`'s payload and checked
    /// by `importSettings(from:)`. Bump this — and give `importSettings`
    /// a migration path for the old value — the day the export shape changes
    /// in a way older code couldn't read; until then, a mismatch (including
    /// a file from some hypothetical future version) is rejected outright
    /// rather than guessed at.
    public static let settingsFormatVersion = 1

    @Published public var shortcuts: [KeyboardShortcut] {
        didSet {
            saveShortcuts()
            NotificationCenter.default.post(name: .shortcutsDidChange, object: nil)
        }
    }

    @Published public var popupShortcut: KeyboardShortcut? {
        didSet {
            savePopupShortcut()
            NotificationCenter.default.post(name: .shortcutsDidChange, object: nil)
        }
    }

    /// Global hotkey that pastes the most recent history item as plain text
    /// — a deliberate gesture, like the popup's ⌥⇧↩, so it applies to every
    /// item kind rather than deferring to `pasteAsPlainTextByDefault`. `nil`
    /// (the default) means the hotkey is disabled. Persisted exactly like
    /// `popupShortcut`, including the empty-`Data` = cleared convention —
    /// except there is no non-nil factory default to fall back to here.
    @Published public var plainTextPasteShortcut: KeyboardShortcut? {
        didSet {
            savePlainTextPasteShortcut()
            NotificationCenter.default.post(name: .shortcutsDidChange, object: nil)
        }
    }

    /// Maximum number of *unpinned* clipboard items kept in history. Pinned
    /// items are kept regardless of this cap.
    @Published public var maxHistoryCount: Int {
        didSet {
            // Clamp to the allowed range so a corrupt write can't poison things.
            let clamped = max(Self.minHistoryCount, min(Self.maxAllowedHistoryCount, maxHistoryCount))
            if clamped != maxHistoryCount {
                maxHistoryCount = clamped
                return
            }
            UserDefaults.standard.set(maxHistoryCount, forKey: maxHistoryCountKey)
            NotificationCenter.default.post(name: .historyCapDidChange, object: nil)
        }
    }

    /// How long unpinned items survive before being pruned. Independent of
    /// `maxHistoryCount`: an item has to satisfy both rules to stay.
    @Published public var historyRetentionPeriod: HistoryRetentionPeriod {
        didSet {
            UserDefaults.standard.set(historyRetentionPeriod.rawValue, forKey: historyRetentionPeriodKey)
            NotificationCenter.default.post(name: .historyRetentionDidChange, object: nil)
        }
    }

    /// How long unpinned items that *look* sensitive survive. Layered on top
    /// of `historyRetentionPeriod`, never instead of it: whichever window is
    /// shorter retires the item first.
    @Published public var sensitiveItemLifetime: SensitiveItemLifetime {
        didSet {
            UserDefaults.standard.set(sensitiveItemLifetime.rawValue, forKey: sensitiveItemLifetimeKey)
            NotificationCenter.default.post(name: .sensitiveLifetimeDidChange, object: nil)
        }
    }

    /// When true, a copy whose contents look sensitive is never recorded at
    /// all — stricter than `sensitiveItemLifetime`, which records it and then
    /// expires it. Only affects new captures; existing history is untouched.
    @Published public var neverCaptureSensitive: Bool {
        didSet {
            UserDefaults.standard.set(neverCaptureSensitive, forKey: neverCaptureSensitiveKey)
        }
    }

    /// When true, quitting the app clears unpinned history items on this Mac
    /// only. Pinned items are untouched, and any other devices synced via
    /// iCloud keep their own copies — this does not wipe history everywhere.
    @Published public var clearHistoryOnQuit: Bool {
        didSet {
            UserDefaults.standard.set(clearHistoryOnQuit, forKey: clearHistoryOnQuitKey)
        }
    }

    /// When false, images are dropped as a pasteboard copy is captured — an
    /// image-only copy is not recorded at all. Only affects new captures.
    @Published public var captureImages: Bool {
        didSet {
            UserDefaults.standard.set(captureImages, forKey: captureImagesKey)
        }
    }

    /// When false, copied Finder files (file URLs) are not recorded.
    @Published public var captureFiles: Bool {
        didSet {
            UserDefaults.standard.set(captureFiles, forKey: captureFilesKey)
        }
    }

    /// When false, only the plain-text representation of a formatted copy is
    /// recorded. Distinct from `popupShowsRichText`, which is a rendering
    /// choice applied to items that were already captured.
    @Published public var captureRichText: Bool {
        didSet {
            UserDefaults.standard.set(captureRichText, forKey: captureRichTextKey)
        }
    }

    /// Copies whose total payload exceeds this many bytes are skipped outright,
    /// so a giant screenshot or file never reaches the history or disk.
    @Published public var maxItemBytes: Int {
        didSet {
            let clamped = max(Self.minItemBytes, min(Self.maxAllowedItemBytes, maxItemBytes))
            if clamped != maxItemBytes {
                maxItemBytes = clamped
                return
            }
            UserDefaults.standard.set(maxItemBytes, forKey: maxItemBytesKey)
        }
    }

    /// How many history items the quick-access popup shows per page. The rest
    /// of the history stays reachable by paging with the ←/→ arrow keys.
    @Published public var popupPageSize: Int {
        didSet {
            let clamped = max(Self.minPopupPageSize, min(Self.maxPopupPageSize, popupPageSize))
            if clamped != popupPageSize {
                popupPageSize = clamped
                return
            }
            UserDefaults.standard.set(popupPageSize, forKey: popupPageSizeKey)
        }
    }

    /// Where the hotkey-summoned popup appears (mouse pointer or a screen
    /// corner). The menu-bar popup always anchors to its status item.
    @Published public var popupScreenPosition: PopupScreenPosition {
        didSet {
            UserDefaults.standard.set(popupScreenPosition.rawValue, forKey: popupScreenPositionKey)
        }
    }

    /// Which display the hotkey-summoned popup opens on. Combines with
    /// `popupScreenPosition`: this picks the screen, that picks the spot on
    /// it. Irrelevant on a single-display Mac.
    @Published public var popupTargetDisplay: PopupTargetDisplay {
        didSet {
            UserDefaults.standard.set(popupTargetDisplay.rawValue, forKey: popupTargetDisplayKey)
        }
    }

    /// When true (the default, and the only behavior before this setting
    /// existed), choosing an item dismisses the popup. When false the popup
    /// stays up so several items can be pasted in a row, and keeps the
    /// keyboard throughout: it only hands focus to the app being pasted into
    /// when `autoPasteEnabled` means there's a ⌘V to type there, and takes it
    /// back once that has gone through. See
    /// `ClipboardPopupController.selectVisibleItem`.
    @Published public var closePopupAfterPaste: Bool {
        didSet {
            UserDefaults.standard.set(closePopupAfterPaste, forKey: closePopupAfterPasteKey)
        }
    }

    /// Point size of item titles in the popup; meta lines render smaller.
    @Published public var popupFontSize: Double {
        didSet {
            let clamped = max(Self.minPopupFontSize, min(Self.maxPopupFontSize, popupFontSize))
            if clamped != popupFontSize {
                popupFontSize = clamped
                return
            }
            UserDefaults.standard.set(popupFontSize, forKey: popupFontSizeKey)
        }
    }

    /// Square edge (points) of the leading source-app icon in popup rows.
    @Published public var popupIconSize: Double {
        didSet {
            let clamped = max(Self.minPopupIconSize, min(Self.maxPopupIconSize, popupIconSize))
            if clamped != popupIconSize {
                popupIconSize = clamped
                return
            }
            UserDefaults.standard.set(popupIconSize, forKey: popupIconSizeKey)
        }
    }

    /// Bundle identifiers of apps whose clipboard activity should be ignored.
    @Published public var ignoredBundleIdentifiers: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(ignoredBundleIdentifiers), forKey: ignoredBundleIdentifiersKey)
        }
    }

    /// Regular expressions checked against `ClipboardItem.searchableText`; a
    /// match means the copy is skipped entirely, same strictness as
    /// `neverCaptureSensitive` but user-authored instead of heuristic. Only
    /// ever mutated through `addIgnoredContentPattern`/`removeIgnoredContentPattern`
    /// so a pattern that can't compile never lands here.
    @Published public var ignoredContentPatterns: [String] {
        didSet {
            UserDefaults.standard.set(ignoredContentPatterns, forKey: ignoredContentPatternsKey)
            NotificationCenter.default.post(name: .ignoredPatternsDidChange, object: nil)
        }
    }

    /// When false, the clipboard manager stops capturing new items. Existing
    /// history (and the menu / popup) still works normally.
    @Published public var isMonitoringEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isMonitoringEnabled, forKey: isMonitoringEnabledKey)
            NotificationCenter.default.post(name: .monitoringStateDidChange, object: nil)
        }
    }

    /// How often (in seconds) to poll the system pasteboard for changes.
    @Published public var clipboardCheckInterval: Double {
        didSet {
            let clamped = max(Self.minClipboardCheckInterval, min(Self.maxClipboardCheckInterval, clipboardCheckInterval))
            if clamped != clipboardCheckInterval {
                clipboardCheckInterval = clamped
                return
            }
            UserDefaults.standard.set(clipboardCheckInterval, forKey: clipboardCheckIntervalKey)
            NotificationCenter.default.post(name: .pollIntervalDidChange, object: nil)
        }
    }

    /// Opt-in iCloud sync. Items live in the user's iCloud private database
    /// and are always sealed with the app-managed primary key in
    /// `CryptoVault` before upload — CloudKit only ever sees ciphertext.
    /// Lose every paired device and the history is unrecoverable.
    @Published public var isCloudSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isCloudSyncEnabled, forKey: isCloudSyncEnabledKey)
            NotificationCenter.default.post(name: .cloudSyncStateDidChange, object: nil)
        }
    }

    /// When false (default), items whose content matches a `ContentSensitivity`
    /// heuristic — credit cards, API keys, TOTP, etc. — are kept local only.
    /// True is "trust the user knows what they're copying."
    @Published public var syncSensitiveItems: Bool {
        didSet {
            UserDefaults.standard.set(syncSensitiveItems, forKey: syncSensitiveItemsKey)
        }
    }

    /// UI mirror of the active primary-key fingerprint — purely for display
    /// so the Sync settings pane can show "Key fingerprint: …" without
    /// reaching into the Keychain on every redraw. Source of truth for the
    /// actual key material is `CryptoVault`. `nil` means "no key has been
    /// established on this device yet" (Mac generates one automatically
    /// when sync is enabled; iPhone receives one via pairing).
    @Published public var e2eeKeyFingerprint: String? {
        didSet {
            if let value = e2eeKeyFingerprint {
                UserDefaults.standard.set(value, forKey: e2eeKeyFingerprintKey)
            } else {
                UserDefaults.standard.removeObject(forKey: e2eeKeyFingerprintKey)
            }
        }
    }

    /// Visual style of the quick-access popup. The popup view observes this
    /// directly, so changes apply live — even while the popup is open.
    @Published public var popupThemePreset: PopupThemePreset {
        didSet {
            UserDefaults.standard.set(popupThemePreset.rawValue, forKey: popupThemePresetKey)
        }
    }

    /// Background color ("#RRGGBB") used when `popupThemePreset` is `.custom`.
    @Published public var popupCustomColorHex: String {
        didSet {
            // Only persist parseable values so a bad write can't wedge the UI.
            guard PopupColorHex.components(from: popupCustomColorHex) != nil else {
                popupCustomColorHex = oldValue
                return
            }
            UserDefaults.standard.set(popupCustomColorHex, forKey: popupCustomColorHexKey)
        }
    }

    /// Rounded (default) vs. square popup corners.
    @Published public var popupRoundedCorners: Bool {
        didSet {
            UserDefaults.standard.set(popupRoundedCorners, forKey: popupRoundedCornersKey)
        }
    }

    /// Selected-row background ("#RRGGBBAA"); nil = accent-based default.
    @Published public var popupHighlightColorHex: String? {
        didSet {
            if let value = popupHighlightColorHex {
                guard PopupColorHex.components(from: value) != nil else {
                    popupHighlightColorHex = oldValue
                    return
                }
                UserDefaults.standard.set(value, forKey: popupHighlightColorHexKey)
            } else {
                UserDefaults.standard.removeObject(forKey: popupHighlightColorHexKey)
            }
        }
    }

    /// Item text color ("#RRGGBB"); nil = adapts to the popup style.
    @Published public var popupTextColorHex: String? {
        didSet {
            if let value = popupTextColorHex {
                guard PopupColorHex.components(from: value) != nil else {
                    popupTextColorHex = oldValue
                    return
                }
                UserDefaults.standard.set(value, forKey: popupTextColorHexKey)
            } else {
                UserDefaults.standard.removeObject(forKey: popupTextColorHexKey)
            }
        }
    }

    /// When false, rich-text items render as plain text in the popup.
    @Published public var popupShowsRichText: Bool {
        didSet {
            UserDefaults.standard.set(popupShowsRichText, forKey: popupShowsRichTextKey)
        }
    }

    /// When false, the popup hides each row's leading source-app icon for a
    /// more compact list.
    @Published public var popupShowsSourceIcons: Bool {
        didSet {
            UserDefaults.standard.set(popupShowsSourceIcons, forKey: popupShowsSourceIconsKey)
        }
    }

    /// How many lines of preview text each popup row shows (1…3). Rows grow
    /// to fit, so this is also the popup's main height knob.
    @Published public var popupTitleLineLimit: Int {
        didSet {
            let clamped = max(Self.minPopupTitleLineLimit, min(Self.maxPopupTitleLineLimit, popupTitleLineLimit))
            if clamped != popupTitleLineLimit {
                popupTitleLineLimit = clamped
                return
            }
            UserDefaults.standard.set(popupTitleLineLimit, forKey: popupTitleLineLimitKey)
        }
    }

    /// When false, popup rows drop the "2m ago" component of their meta line.
    /// A row whose meta line has nothing left drops the line entirely.
    @Published public var popupShowsTimestamps: Bool {
        didSet {
            UserDefaults.standard.set(popupShowsTimestamps, forKey: popupShowsTimestampsKey)
        }
    }

    /// When false, the popup footer hides its keyboard-hint chips. The item
    /// count and page controls stay — they're state, not a tutorial.
    @Published public var popupShowsHintChips: Bool {
        didSet {
            UserDefaults.standard.set(popupShowsHintChips, forKey: popupShowsHintChipsKey)
        }
    }

    /// Status item icon. `.clipboard` (default) draws the app's custom "e"
    /// glyph; other styles render an SF Symbol instead. AppDelegate observes
    /// `.menuBarIconDidChange` to redraw the status item live.
    @Published public var menuBarIconStyle: MenuBarIconStyle {
        didSet {
            UserDefaults.standard.set(menuBarIconStyle.rawValue, forKey: menuBarIconStyleKey)
            NotificationCenter.default.post(name: .menuBarIconDidChange, object: nil)
        }
    }

    /// When true, the status item is hidden entirely — extendo becomes
    /// reachable only via its global hotkey and the Dock/Spotlight relaunch
    /// escape hatch (`applicationShouldHandleReopen`, which reopens Settings).
    @Published public var hideMenuBarIcon: Bool {
        didSet {
            UserDefaults.standard.set(hideMenuBarIcon, forKey: hideMenuBarIconKey)
            NotificationCenter.default.post(name: .menuBarIconDidChange, object: nil)
        }
    }

    /// When true, choosing an item doesn't just put it on the clipboard — the
    /// app synthesizes ⌘V so it lands in the app you were just using. Needs
    /// Accessibility trust; see `PasteSynthesizer` (macOS-only, which is why
    /// this flag is only ever read behind an `os(macOS)` guard).
    @Published public var autoPasteEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoPasteEnabled, forKey: autoPasteEnabledKey)
        }
    }

    /// When true, pasting strips formatting (RTF/HTML) by default. Holding ⌥
    /// while selecting inverts it for that one paste, either direction.
    @Published public var pasteAsPlainTextByDefault: Bool {
        didSet {
            UserDefaults.standard.set(pasteAsPlainTextByDefault, forKey: pasteAsPlainTextByDefaultKey)
        }
    }

    /// When true, pasted text has leading/trailing whitespace and newlines
    /// trimmed. See `PasteTransformations.apply`.
    @Published public var trimWhitespaceOnPaste: Bool {
        didSet {
            UserDefaults.standard.set(trimWhitespaceOnPaste, forKey: trimWhitespaceOnPasteKey)
        }
    }

    /// When true, pasted text that is *entirely* a URL has known tracking
    /// query parameters (utm_*, fbclid, etc.) stripped. See
    /// `PasteTransformations.strippingTrackingParams`.
    @Published public var stripTrackingParamsOnPaste: Bool {
        didSet {
            UserDefaults.standard.set(stripTrackingParamsOnPaste, forKey: stripTrackingParamsOnPasteKey)
        }
    }

    /// When true, the popup's search box also matches scattered-letter
    /// subsequences (via `FuzzyMatch`), not just exact substrings. See
    /// `PopupSearchFilter`.
    @Published public var popupFuzzySearch: Bool {
        didSet {
            UserDefaults.standard.set(popupFuzzySearch, forKey: popupFuzzySearchKey)
        }
    }

    /// When true, a genuinely new clipboard item — not an existing one merely
    /// refreshed to the top by a repeat copy — plays a short system sound as
    /// it lands. See `ClipboardManager.ingest` for the new-vs-refresh split,
    /// and its `soundPlayer` seam for how tests observe this without playing
    /// real audio.
    @Published public var playSoundOnCopy: Bool {
        didSet {
            UserDefaults.standard.set(playSoundOnCopy, forKey: playSoundOnCopyKey)
        }
    }

    /// User-selected UI language, overriding the system locale. `nil` (the
    /// default) means "follow the system" — `LocalizationManager` reads this
    /// property directly at lookup time rather than being pushed a copy, so
    /// there's nothing here to keep in sync. A value that names a language
    /// with no dictionary in `LocalizationManager` isn't validated or
    /// rejected here; its per-key English fallback absorbs that. Posts
    /// `.languageDidChange` so already-drawn UI observing that notification
    /// knows to re-render — see `SettingsView`'s `refreshToken` idiom. Skips
    /// the post when the new value equals the old one (e.g. `resetToDefaults()`
    /// or an import that doesn't touch the language), since a full Settings
    /// re-render tears down transient pane `@State` like a mid-recording
    /// shortcut for no actual change.
    @Published public var languageOverride: String? {
        didSet {
            if let value = languageOverride {
                UserDefaults.standard.set(value, forKey: languageOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: languageOverrideKey)
            }
            guard oldValue != languageOverride else { return }
            NotificationCenter.default.post(name: .languageDidChange, object: nil)
        }
    }

    /// When true, extendo asks GitHub for the newest release at launch — at
    /// most once a day, and never on Mac App Store builds. Default **off**:
    /// this is the app's only non-iCloud network call, so it stays something
    /// the user turns on rather than something they have to find and turn
    /// off. See `UpdateChecker` for the throttle and the store-build check.
    @Published public var checkForUpdatesAutomatically: Bool {
        didSet {
            UserDefaults.standard.set(checkForUpdatesAutomatically, forKey: checkForUpdatesAutomaticallyKey)
        }
    }

    /// Stable identifier for this Mac, persisted across launches. Used so a
    /// receiving iOS device can label items "from your MacBook" without
    /// CloudKit telling it which device pushed.
    public let deviceID: String

    private init() {
        shortcuts = SettingsManager.loadShortcuts()
        popupShortcut = SettingsManager.loadPopupShortcut()
        plainTextPasteShortcut = SettingsManager.loadPlainTextPasteShortcut()
        maxHistoryCount = SettingsManager.loadMaxHistoryCount()
        popupPageSize = SettingsManager.loadPopupPageSize()
        historyRetentionPeriod = SettingsManager.loadHistoryRetentionPeriod()
        sensitiveItemLifetime = SettingsManager.loadSensitiveItemLifetime()
        neverCaptureSensitive = SettingsManager.loadNeverCaptureSensitive()
        clearHistoryOnQuit = SettingsManager.loadClearHistoryOnQuit()
        captureImages = SettingsManager.loadCaptureFlag(forKey: "captureImages")
        captureFiles = SettingsManager.loadCaptureFlag(forKey: "captureFiles")
        captureRichText = SettingsManager.loadCaptureFlag(forKey: "captureRichText")
        maxItemBytes = SettingsManager.loadMaxItemBytes()
        popupScreenPosition = SettingsManager.loadPopupScreenPosition()
        popupTargetDisplay = SettingsManager.loadPopupTargetDisplay()
        closePopupAfterPaste = SettingsManager.loadClosePopupAfterPaste()
        popupFontSize = SettingsManager.loadPopupFontSize()
        popupIconSize = SettingsManager.loadPopupIconSize()
        ignoredBundleIdentifiers = SettingsManager.loadIgnoredBundleIdentifiers()
        ignoredContentPatterns = SettingsManager.loadIgnoredContentPatterns()
        isMonitoringEnabled = SettingsManager.loadIsMonitoringEnabled()
        clipboardCheckInterval = SettingsManager.loadClipboardCheckInterval()
        isCloudSyncEnabled = SettingsManager.loadIsCloudSyncEnabled()
        syncSensitiveItems = SettingsManager.loadSyncSensitiveItems()
        e2eeKeyFingerprint = SettingsManager.loadE2EEKeyFingerprint()
        popupThemePreset = SettingsManager.loadPopupThemePreset()
        popupCustomColorHex = SettingsManager.loadPopupCustomColorHex()
        popupRoundedCorners = SettingsManager.loadPopupRoundedCorners()
        popupHighlightColorHex = SettingsManager.loadOptionalColorHex(forKey: "popupHighlightColorHex")
        popupTextColorHex = SettingsManager.loadOptionalColorHex(forKey: "popupTextColorHex")
        popupShowsRichText = SettingsManager.loadPopupShowsRichText()
        popupShowsSourceIcons = SettingsManager.loadPopupShowsSourceIcons()
        popupTitleLineLimit = SettingsManager.loadPopupTitleLineLimit()
        popupShowsTimestamps = SettingsManager.loadPopupShowsTimestamps()
        popupShowsHintChips = SettingsManager.loadPopupShowsHintChips()
        menuBarIconStyle = SettingsManager.loadMenuBarIconStyle()
        hideMenuBarIcon = SettingsManager.loadHideMenuBarIcon()
        autoPasteEnabled = SettingsManager.loadAutoPasteEnabled()
        pasteAsPlainTextByDefault = SettingsManager.loadPasteAsPlainTextByDefault()
        trimWhitespaceOnPaste = SettingsManager.loadTrimWhitespaceOnPaste()
        stripTrackingParamsOnPaste = SettingsManager.loadStripTrackingParamsOnPaste()
        popupFuzzySearch = SettingsManager.loadPopupFuzzySearch()
        playSoundOnCopy = SettingsManager.loadPlaySoundOnCopy()
        languageOverride = SettingsManager.loadLanguageOverride()
        checkForUpdatesAutomatically = SettingsManager.loadCheckForUpdatesAutomatically()
        deviceID = SettingsManager.loadOrSeedDeviceID()
    }

    private static func loadShortcuts() -> [KeyboardShortcut] {
        guard let data = UserDefaults.standard.data(forKey: "clipboardShortcuts"),
              let decoded = try? JSONDecoder().decode([KeyboardShortcut].self, from: data),
              decoded.count == 10 else {
            return KeyboardShortcut.defaultShortcuts
        }
        return decoded
    }

    private static func loadPopupShortcut() -> KeyboardShortcut? {
        if UserDefaults.standard.object(forKey: "popupShortcut") == nil {
            return KeyboardShortcut.defaultPopupShortcut
        }
        guard let data = UserDefaults.standard.data(forKey: "popupShortcut"),
              let decoded = try? JSONDecoder().decode(KeyboardShortcut.self, from: data) else {
            return nil
        }
        return decoded
    }

    /// Unlike `loadPopupShortcut`, there's no factory default to fall back
    /// to when the key has never been written — an absent key and an
    /// explicitly-cleared (empty `Data`) one both mean "disabled", and both
    /// fail to decode here, so they collapse to the same `nil` naturally.
    private static func loadPlainTextPasteShortcut() -> KeyboardShortcut? {
        guard let data = UserDefaults.standard.data(forKey: "plainTextPasteShortcut"),
              let decoded = try? JSONDecoder().decode(KeyboardShortcut.self, from: data) else {
            return nil
        }
        return decoded
    }

    private static func loadMaxHistoryCount() -> Int {
        let raw = UserDefaults.standard.object(forKey: "maxHistoryCount") as? Int
        let value = raw ?? defaultMaxHistoryCount
        return max(minHistoryCount, min(maxAllowedHistoryCount, value))
    }

    private static func loadPopupPageSize() -> Int {
        let raw = UserDefaults.standard.object(forKey: "popupPageSize") as? Int
        let value = raw ?? defaultPopupPageSize
        return max(minPopupPageSize, min(maxPopupPageSize, value))
    }

    /// Non-private (unlike its siblings) so tests can exercise the
    /// unrecognized-raw-value fallback without rebuilding the singleton.
    static func loadHistoryRetentionPeriod() -> HistoryRetentionPeriod {
        guard let raw = UserDefaults.standard.string(forKey: "historyRetentionPeriod"),
              let period = HistoryRetentionPeriod(rawValue: raw) else {
            // Default: keep everything. Silently deleting a user's history is
            // the kind of thing that has to be opted into.
            return .forever
        }
        return period
    }

    /// Non-private (unlike its siblings) so tests can exercise the
    /// unrecognized-raw-value fallback without rebuilding the singleton.
    static func loadSensitiveItemLifetime() -> SensitiveItemLifetime {
        guard let raw = UserDefaults.standard.string(forKey: "sensitiveItemLifetime"),
              let lifetime = SensitiveItemLifetime(rawValue: raw) else {
            // Default: off. Deleting history behind the user's back has to be
            // opted into, same reasoning as `historyRetentionPeriod`.
            return .off
        }
        return lifetime
    }

    private static func loadNeverCaptureSensitive() -> Bool {
        // Default: off — capturing your own card number to paste it into a
        // checkout flow is normal, so this is opt-in.
        return UserDefaults.standard.bool(forKey: "neverCaptureSensitive")
    }

    /// Capture flags default to *on*: `UserDefaults.bool(forKey:)` would report
    /// false for a key that was never written, which would silently stop
    /// capturing on first launch.
    private static func loadCaptureFlag(forKey key: String) -> Bool {
        guard let raw = UserDefaults.standard.object(forKey: key) as? Bool else { return true }
        return raw
    }

    private static func loadMaxItemBytes() -> Int {
        let raw = UserDefaults.standard.object(forKey: "maxItemBytes") as? Int
        let value = raw ?? defaultMaxItemBytes
        return max(minItemBytes, min(maxAllowedItemBytes, value))
    }

    private static func loadClearHistoryOnQuit() -> Bool {
        // Default: off.
        return UserDefaults.standard.bool(forKey: "clearHistoryOnQuit")
    }

    private static func loadPopupScreenPosition() -> PopupScreenPosition {
        guard let raw = UserDefaults.standard.string(forKey: "popupScreenPosition"),
              let position = PopupScreenPosition(rawValue: raw) else {
            return .mouse
        }
        return position
    }

    /// Non-private (unlike its siblings) so tests can exercise the
    /// unrecognized-raw-value fallback without rebuilding the singleton.
    static func loadPopupTargetDisplay() -> PopupTargetDisplay {
        guard let raw = UserDefaults.standard.string(forKey: "popupTargetDisplay"),
              let display = PopupTargetDisplay(rawValue: raw) else {
            return .mouseDisplay
        }
        return display
    }

    /// Defaults to *on*, so it has to check for the key's presence:
    /// `UserDefaults.bool(forKey:)` reports false for a key that was never
    /// written, which would silently flip every existing install into the
    /// stay-open mode on first launch. Non-private so tests can exercise
    /// that unwritten-key path directly.
    static func loadClosePopupAfterPaste() -> Bool {
        guard let raw = UserDefaults.standard.object(forKey: "closePopupAfterPaste") as? Bool else {
            return true
        }
        return raw
    }

    private static func loadPopupFontSize() -> Double {
        let raw = UserDefaults.standard.object(forKey: "popupFontSize") as? Double
        let value = raw ?? defaultPopupFontSize
        return max(minPopupFontSize, min(maxPopupFontSize, value))
    }

    private static func loadPopupIconSize() -> Double {
        let raw = UserDefaults.standard.object(forKey: "popupIconSize") as? Double
        let value = raw ?? defaultPopupIconSize
        return max(minPopupIconSize, min(maxPopupIconSize, value))
    }

    private static func loadIgnoredBundleIdentifiers() -> Set<String> {
        if let stored = UserDefaults.standard.array(forKey: "ignoredBundleIdentifiers") as? [String] {
            return Set(stored)
        }
        // First run — seed with the well-known password-manager defaults.
        return ClipboardItem.defaultIgnoredBundleIdentifiers
    }

    private static func loadIgnoredContentPatterns() -> [String] {
        return UserDefaults.standard.array(forKey: "ignoredContentPatterns") as? [String] ?? []
    }

    private static func loadIsMonitoringEnabled() -> Bool {
        if UserDefaults.standard.object(forKey: "isMonitoringEnabled") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "isMonitoringEnabled")
    }

    private static func loadClipboardCheckInterval() -> Double {
        let raw = UserDefaults.standard.object(forKey: "clipboardCheckInterval") as? Double
        let value = raw ?? defaultClipboardCheckInterval
        return max(minClipboardCheckInterval, min(maxClipboardCheckInterval, value))
    }

    private static func loadIsCloudSyncEnabled() -> Bool {
        // Default: off. Sync ships secrets off-device by definition; opt-in.
        return UserDefaults.standard.bool(forKey: "isCloudSyncEnabled")
    }

    private static func loadSyncSensitiveItems() -> Bool {
        // Default: off. Heuristically-sensitive items stay local.
        return UserDefaults.standard.bool(forKey: "syncSensitiveItems")
    }

    private static func loadE2EEKeyFingerprint() -> String? {
        return UserDefaults.standard.string(forKey: "e2ee.fingerprint")
    }

    private static func loadPopupThemePreset() -> PopupThemePreset {
        guard let raw = UserDefaults.standard.string(forKey: "popupThemePreset"),
              let preset = PopupThemePreset(rawValue: raw) else {
            // Liquid Glass by default: real glass material on macOS 26+, a
            // translucent HUD approximation on older systems. Users who ever
            // picked a preset keep their choice (it's persisted).
            return .liquidGlass
        }
        return preset
    }

    private static func loadPopupCustomColorHex() -> String {
        guard let stored = UserDefaults.standard.string(forKey: "popupCustomColorHex"),
              PopupColorHex.components(from: stored) != nil else {
            return defaultPopupCustomColorHex
        }
        return stored
    }

    private static func loadPopupRoundedCorners() -> Bool {
        if UserDefaults.standard.object(forKey: "popupRoundedCorners") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "popupRoundedCorners")
    }

    private static func loadOptionalColorHex(forKey key: String) -> String? {
        guard let stored = UserDefaults.standard.string(forKey: key),
              PopupColorHex.components(from: stored) != nil else {
            return nil
        }
        return stored
    }

    private static func loadPopupShowsRichText() -> Bool {
        if UserDefaults.standard.object(forKey: "popupShowsRichText") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "popupShowsRichText")
    }

    private static func loadPopupShowsSourceIcons() -> Bool {
        if UserDefaults.standard.object(forKey: "popupShowsSourceIcons") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "popupShowsSourceIcons")
    }

    /// Non-private (unlike its siblings) so tests can exercise the
    /// clamp on a hand-edited defaults value without rebuilding the singleton.
    static func loadPopupTitleLineLimit() -> Int {
        let raw = UserDefaults.standard.object(forKey: "popupTitleLineLimit") as? Int
        let value = raw ?? defaultPopupTitleLineLimit
        return max(minPopupTitleLineLimit, min(maxPopupTitleLineLimit, value))
    }

    /// Defaults to *on*, so it has to check for the key's presence rather than
    /// use `UserDefaults.bool(forKey:)` — same reasoning as
    /// `loadClosePopupAfterPaste`. Non-private so tests can cover that path.
    static func loadPopupShowsTimestamps() -> Bool {
        guard let raw = UserDefaults.standard.object(forKey: "popupShowsTimestamps") as? Bool else {
            return true
        }
        return raw
    }

    /// Defaults to *on*; see `loadPopupShowsTimestamps`.
    static func loadPopupShowsHintChips() -> Bool {
        guard let raw = UserDefaults.standard.object(forKey: "popupShowsHintChips") as? Bool else {
            return true
        }
        return raw
    }

    /// Non-private (unlike its siblings) so tests can exercise the
    /// unrecognized-raw-value fallback without rebuilding the singleton.
    static func loadMenuBarIconStyle() -> MenuBarIconStyle {
        guard let raw = UserDefaults.standard.string(forKey: "menuBarIconStyle"),
              let style = MenuBarIconStyle(rawValue: raw) else {
            return .clipboard
        }
        return style
    }

    private static func loadHideMenuBarIcon() -> Bool {
        // Default: off (icon visible).
        return UserDefaults.standard.bool(forKey: "hideMenuBarIcon")
    }

    private static func loadAutoPasteEnabled() -> Bool {
        // Default: off — it needs Accessibility trust the user hasn't
        // granted yet, so an on-by-default flag would just silently no-op.
        return UserDefaults.standard.bool(forKey: "autoPasteEnabled")
    }

    private static func loadPasteAsPlainTextByDefault() -> Bool {
        // Default: off (paste keeps whatever formatting was captured).
        return UserDefaults.standard.bool(forKey: "pasteAsPlainTextByDefault")
    }

    private static func loadTrimWhitespaceOnPaste() -> Bool {
        // Default: off (paste leaves the copied text exactly as captured).
        return UserDefaults.standard.bool(forKey: "trimWhitespaceOnPaste")
    }

    private static func loadStripTrackingParamsOnPaste() -> Bool {
        // Default: off (paste leaves link query strings exactly as captured).
        return UserDefaults.standard.bool(forKey: "stripTrackingParamsOnPaste")
    }

    private static func loadPopupFuzzySearch() -> Bool {
        // Default: off (popup search matches exact substrings only).
        return UserDefaults.standard.bool(forKey: "popupFuzzySearch")
    }

    private static func loadPlaySoundOnCopy() -> Bool {
        // Default: off — silent unless explicitly turned on.
        return UserDefaults.standard.bool(forKey: "playSoundOnCopy")
    }

    private static func loadCheckForUpdatesAutomatically() -> Bool {
        // Default: off — no network call unless the user asks for one.
        return UserDefaults.standard.bool(forKey: "checkForUpdatesAutomatically")
    }

    private static func loadLanguageOverride() -> String? {
        return UserDefaults.standard.string(forKey: "languageOverride")
    }

    private static func loadOrSeedDeviceID() -> String {
        if let existing = UserDefaults.standard.string(forKey: "deviceID") {
            return existing
        }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "deviceID")
        return new
    }

    private func saveShortcuts() {
        if let encoded = try? JSONEncoder().encode(shortcuts) {
            UserDefaults.standard.set(encoded, forKey: shortcutsKey)
        }
    }

    private func savePopupShortcut() {
        if let shortcut = popupShortcut,
           let encoded = try? JSONEncoder().encode(shortcut) {
            UserDefaults.standard.set(encoded, forKey: popupShortcutKey)
        } else {
            UserDefaults.standard.set(Data(), forKey: popupShortcutKey)
        }
    }

    private func savePlainTextPasteShortcut() {
        if let shortcut = plainTextPasteShortcut,
           let encoded = try? JSONEncoder().encode(shortcut) {
            UserDefaults.standard.set(encoded, forKey: plainTextPasteShortcutKey)
        } else {
            UserDefaults.standard.set(Data(), forKey: plainTextPasteShortcutKey)
        }
    }

    public func resetToDefaults() {
        shortcuts = KeyboardShortcut.defaultShortcuts
        popupShortcut = KeyboardShortcut.defaultPopupShortcut
        plainTextPasteShortcut = nil
        maxHistoryCount = Self.defaultMaxHistoryCount
        popupPageSize = Self.defaultPopupPageSize
        historyRetentionPeriod = .forever
        sensitiveItemLifetime = .off
        neverCaptureSensitive = false
        clearHistoryOnQuit = false
        captureImages = true
        captureFiles = true
        captureRichText = true
        maxItemBytes = Self.defaultMaxItemBytes
        popupScreenPosition = .mouse
        popupTargetDisplay = .mouseDisplay
        closePopupAfterPaste = true
        popupFontSize = Self.defaultPopupFontSize
        popupIconSize = Self.defaultPopupIconSize
        ignoredBundleIdentifiers = ClipboardItem.defaultIgnoredBundleIdentifiers
        ignoredContentPatterns = []
        isMonitoringEnabled = true
        clipboardCheckInterval = Self.defaultClipboardCheckInterval
        isCloudSyncEnabled = false
        syncSensitiveItems = false
        popupThemePreset = .system
        popupCustomColorHex = Self.defaultPopupCustomColorHex
        popupRoundedCorners = true
        popupHighlightColorHex = nil
        popupTextColorHex = nil
        popupShowsRichText = true
        popupShowsSourceIcons = true
        popupTitleLineLimit = Self.defaultPopupTitleLineLimit
        popupShowsTimestamps = true
        popupShowsHintChips = true
        menuBarIconStyle = .clipboard
        hideMenuBarIcon = false
        autoPasteEnabled = false
        pasteAsPlainTextByDefault = false
        trimWhitespaceOnPaste = false
        stripTrackingParamsOnPaste = false
        popupFuzzySearch = false
        playSoundOnCopy = false
        languageOverride = nil
        checkForUpdatesAutomatically = false
        // E2EE state is not reset here: the actual key material lives in
        // CryptoVault (Keychain) and needs an explicit user-confirmed unpair
        // before deletion. Callers that want a hard reset should call
        // `CryptoVault.deletePrimaryKey()` and clear `isE2EEEnabled` /
        // `e2eeKeyFingerprint` themselves.
        // deviceID is not reset — keeping it stable across resets lets the
        // iOS app continue to label items from this Mac correctly.
    }

    /// Sets a numeric quick-paste slot's shortcut, rejecting (and leaving
    /// the slot untouched) if `keyCode` is already claimed by
    /// `popupShortcut` or `plainTextPasteShortcut` — the same two other
    /// consumers of the chord space that `updatePlainTextPasteShortcut`
    /// guards against, checked here in the other direction. Returns whether
    /// the assignment took.
    @discardableResult
    public func updateShortcut(at index: Int, keyCode: Int64, keyName: String) -> Bool {
        guard index >= 0 && index < shortcuts.count else { return false }
        guard popupShortcut?.keyCode != keyCode && plainTextPasteShortcut?.keyCode != keyCode else {
            return false
        }
        shortcuts[index] = KeyboardShortcut(keyCode: keyCode, keyName: keyName)
        return true
    }

    /// Sets the popup shortcut, rejecting (and leaving the current value
    /// untouched) if `keyCode` is already claimed by `plainTextPasteShortcut`
    /// — the reciprocal of `updatePlainTextPasteShortcut`'s guard. Does
    /// *not* check the numeric slots: unlike the slot guard on
    /// `updateShortcut(at:)`, a popup-vs-slot collision is resolved
    /// defensively at registration time instead, where the popup wins — see
    /// `HotkeyManager.registerAllHotkeys` — so guarding here too would be
    /// redundant, not a gap. Returns whether the assignment took.
    @discardableResult
    public func updatePopupShortcut(keyCode: Int64, keyName: String) -> Bool {
        guard plainTextPasteShortcut?.keyCode != keyCode else { return false }
        popupShortcut = KeyboardShortcut(keyCode: keyCode, keyName: keyName)
        return true
    }

    public func clearPopupShortcut() {
        popupShortcut = nil
    }

    /// Sets the plain-text-paste hotkey, rejecting (and leaving the current
    /// value untouched) if `keyCode` is already claimed by a quick-paste slot
    /// or the popup shortcut — those are the two other consumers of the same
    /// ⌘⌥ chord space, checked via the same lookups `HotkeyManager`'s
    /// registration priority relies on. Returns whether the assignment took.
    @discardableResult
    public func updatePlainTextPasteShortcut(keyCode: Int64, keyName: String) -> Bool {
        guard getIndexForKeyCode(keyCode) == nil && !isPopupShortcut(keyCode) else { return false }
        plainTextPasteShortcut = KeyboardShortcut(keyCode: keyCode, keyName: keyName)
        return true
    }

    public func clearPlainTextPasteShortcut() {
        plainTextPasteShortcut = nil
    }

    public func getIndexForKeyCode(_ keyCode: Int64) -> Int? {
        if let popup = popupShortcut, popup.keyCode == keyCode {
            return nil
        }
        if let plainText = plainTextPasteShortcut, plainText.keyCode == keyCode {
            return nil
        }
        return shortcuts.firstIndex(where: { $0.keyCode == keyCode })
    }

    public func isPopupShortcut(_ keyCode: Int64) -> Bool {
        return popupShortcut?.keyCode == keyCode
    }

    public func addIgnoredBundleIdentifier(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ignoredBundleIdentifiers.insert(trimmed)
    }

    public func removeIgnoredBundleIdentifier(_ id: String) {
        ignoredBundleIdentifiers.remove(id)
    }

    /// Adds a regex to the ignore list. Trims whitespace, then rejects (and
    /// leaves the list untouched) if the trimmed pattern is empty, a
    /// duplicate of one already stored, or fails to compile as
    /// `NSRegularExpression` — mirroring the defensive pattern used for the
    /// popup color hex fields: an unparseable value never gets persisted.
    @discardableResult
    public func addIgnoredContentPattern(_ pattern: String) -> PatternAddResult {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard !ignoredContentPatterns.contains(trimmed) else { return .duplicate }
        guard (try? NSRegularExpression(pattern: trimmed)) != nil else { return .invalid }
        ignoredContentPatterns.append(trimmed)
        return .added
    }

    public func removeIgnoredContentPattern(_ pattern: String) {
        ignoredContentPatterns.removeAll { $0 == pattern }
    }

    // MARK: - Import / export

    /// Serializes every user-facing preference to
    /// `["formatVersion": settingsFormatVersion, "settings": [key: value]]`,
    /// keyed by the same names `UserDefaults` uses internally so a round-trip
    /// through `importSettings(from:)` is a straight lookup. Deliberately
    /// excludes `deviceID`, `e2eeKeyFingerprint` (key material's home is
    /// `CryptoVault`/Keychain, not a JSON file) and `isCloudSyncEnabled`
    /// (per-device enrollment state, not a preference to carry between
    /// Macs). Launch-at-login is likewise absent — it's owned by
    /// `SMAppService`'s own registration state, not a `UserDefaults` key, so
    /// there's nothing here to serialize; importing a settings file never
    /// changes whether extendo launches at login. Shortcuts are included —
    /// they're ordinary preferences — encoded
    /// as plain `{"keyCode": _, "keyName": _}` objects (or `null` when unset)
    /// rather than the opaque `Data` blobs `UserDefaults` stores them as, so
    /// the exported file stays human-readable.
    public func exportSettings() -> Data {
        func shortcutJSON(_ shortcut: KeyboardShortcut?) -> Any {
            guard let shortcut else { return NSNull() }
            return ["keyCode": shortcut.keyCode, "keyName": shortcut.keyName]
        }

        var settings: [String: Any] = [:]
        settings[shortcutsKey] = shortcuts.map { ["keyCode": $0.keyCode, "keyName": $0.keyName] }
        settings[popupShortcutKey] = shortcutJSON(popupShortcut)
        settings[plainTextPasteShortcutKey] = shortcutJSON(plainTextPasteShortcut)
        settings[maxHistoryCountKey] = maxHistoryCount
        settings[historyRetentionPeriodKey] = historyRetentionPeriod.rawValue
        settings[sensitiveItemLifetimeKey] = sensitiveItemLifetime.rawValue
        settings[neverCaptureSensitiveKey] = neverCaptureSensitive
        settings[clearHistoryOnQuitKey] = clearHistoryOnQuit
        settings[captureImagesKey] = captureImages
        settings[captureFilesKey] = captureFiles
        settings[captureRichTextKey] = captureRichText
        settings[maxItemBytesKey] = maxItemBytes
        settings[popupPageSizeKey] = popupPageSize
        settings[popupScreenPositionKey] = popupScreenPosition.rawValue
        settings[popupTargetDisplayKey] = popupTargetDisplay.rawValue
        settings[closePopupAfterPasteKey] = closePopupAfterPaste
        settings[popupFontSizeKey] = popupFontSize
        settings[popupIconSizeKey] = popupIconSize
        settings[ignoredBundleIdentifiersKey] = Array(ignoredBundleIdentifiers)
        settings[ignoredContentPatternsKey] = ignoredContentPatterns
        settings[isMonitoringEnabledKey] = isMonitoringEnabled
        settings[clipboardCheckIntervalKey] = clipboardCheckInterval
        settings[syncSensitiveItemsKey] = syncSensitiveItems
        settings[popupThemePresetKey] = popupThemePreset.rawValue
        settings[popupCustomColorHexKey] = popupCustomColorHex
        settings[popupRoundedCornersKey] = popupRoundedCorners
        settings[popupHighlightColorHexKey] = popupHighlightColorHex ?? NSNull()
        settings[popupTextColorHexKey] = popupTextColorHex ?? NSNull()
        settings[popupShowsRichTextKey] = popupShowsRichText
        settings[popupShowsSourceIconsKey] = popupShowsSourceIcons
        settings[popupTitleLineLimitKey] = popupTitleLineLimit
        settings[popupShowsTimestampsKey] = popupShowsTimestamps
        settings[popupShowsHintChipsKey] = popupShowsHintChips
        settings[menuBarIconStyleKey] = menuBarIconStyle.rawValue
        settings[hideMenuBarIconKey] = hideMenuBarIcon
        settings[autoPasteEnabledKey] = autoPasteEnabled
        settings[pasteAsPlainTextByDefaultKey] = pasteAsPlainTextByDefault
        settings[trimWhitespaceOnPasteKey] = trimWhitespaceOnPaste
        settings[stripTrackingParamsOnPasteKey] = stripTrackingParamsOnPaste
        settings[popupFuzzySearchKey] = popupFuzzySearch
        settings[playSoundOnCopyKey] = playSoundOnCopy
        settings[languageOverrideKey] = languageOverride ?? NSNull()
        settings[checkForUpdatesAutomaticallyKey] = checkForUpdatesAutomatically

        let payload: [String: Any] = [
            "formatVersion": Self.settingsFormatVersion,
            "settings": settings,
        ]
        // The payload is built entirely from JSON-legal leaves (String, Int,
        // Double, Bool, Array, Dictionary, NSNull) above, so serialization
        // only fails if that invariant is ever broken — falling back to an
        // empty `Data` rather than an empty JSON object so a caller can't
        // mistake it for "no settings were customized".
        return (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    /// Applies a payload produced by `exportSettings()`. Returns `false` —
    /// without touching a single property — if `data` isn't valid JSON, isn't
    /// shaped like `["formatVersion": _, "settings": _]`, or carries a
    /// `formatVersion` other than `settingsFormatVersion`; an unrecognized
    /// key inside `settings` is ignored rather than treated as a failure, so
    /// a file exported by a newer build still imports cleanly on this one.
    /// `deviceID`, `e2eeKeyFingerprint` and `isCloudSyncEnabled` are never
    /// read from the payload even if a hand-edited file includes them —
    /// there's simply no code path here that looks them up.
    ///
    /// Every value that *is* recognized is applied through the matching
    /// `@Published` setter (or, for the popup/plain-text shortcuts, their
    /// collision-guarded `update…` methods) rather than written to
    /// `UserDefaults` directly, so the usual clamps, hex validation and
    /// change notifications all fire exactly as if the user had edited the
    /// setting by hand.
    ///
    /// Shortcut application order matters: `updatePopupShortcut` and
    /// `updatePlainTextPasteShortcut` each reject a `keyCode` already claimed
    /// by *current* state, and importing is exactly the case where current
    /// state is stale (about to be replaced) rather than a real conflict. To
    /// avoid that without also erasing a shortcut the file doesn't mention,
    /// only the optional shortcut(s) actually present in the file are
    /// cleared first (an absent key must stay untouched, same as every other
    /// field); then the numeric slots are applied (a direct property
    /// assignment — unguarded, so slot order doesn't matter); then the popup
    /// shortcut, then the plain-text shortcut last. So a file that touches
    /// only one optional shortcut leaves the other one's current value
    /// exactly as it was, and a collision against that untouched value is a
    /// *real* conflict — the guard correctly rejects it. A file that touches
    /// both — even one that swaps their keycodes — clears both first, so
    /// each guard only ever sees the incoming data, not stale state.
    @discardableResult
    public func importSettings(from data: Data) -> Bool {
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let root = raw as? [String: Any],
              let formatVersion = (root["formatVersion"] as? NSNumber)?.intValue,
              formatVersion == Self.settingsFormatVersion,
              let settings = root["settings"] as? [String: Any] else {
            return false
        }

        func stringValue(_ key: String) -> String? {
            settings[key] as? String
        }
        /// `nil` (outer) = key absent or malformed, so leave the current
        /// value untouched; `.some(nil)` = key present as JSON `null`, an
        /// explicit "clear this".
        func optionalStringValue(_ key: String) -> String?? {
            guard let raw = settings[key] else { return nil }
            if raw is NSNull { return .some(nil) }
            guard let str = raw as? String else { return nil }
            return .some(str)
        }
        func intValue(_ key: String) -> Int? {
            (settings[key] as? NSNumber)?.intValue
        }
        func doubleValue(_ key: String) -> Double? {
            (settings[key] as? NSNumber)?.doubleValue
        }
        func boolValue(_ key: String) -> Bool? {
            (settings[key] as? NSNumber)?.boolValue
        }
        func stringArrayValue(_ key: String) -> [String]? {
            settings[key] as? [String]
        }
        /// Same absent/`null`/malformed-vs-present convention as
        /// `optionalStringValue`, decoding a `{"keyCode": _, "keyName": _}`
        /// object into a `KeyboardShortcut`.
        func shortcutValue(_ key: String) -> KeyboardShortcut?? {
            guard let raw = settings[key] else { return nil }
            if raw is NSNull { return .some(nil) }
            guard let dict = raw as? [String: Any],
                  let keyCode = (dict["keyCode"] as? NSNumber)?.int64Value,
                  let keyName = dict["keyName"] as? String else {
                return nil
            }
            return .some(KeyboardShortcut(keyCode: keyCode, keyName: keyName))
        }

        if let v = intValue(maxHistoryCountKey) { maxHistoryCount = v }
        if let raw = stringValue(historyRetentionPeriodKey), let v = HistoryRetentionPeriod(rawValue: raw) {
            historyRetentionPeriod = v
        }
        if let raw = stringValue(sensitiveItemLifetimeKey), let v = SensitiveItemLifetime(rawValue: raw) {
            sensitiveItemLifetime = v
        }
        if let v = boolValue(neverCaptureSensitiveKey) { neverCaptureSensitive = v }
        if let v = boolValue(clearHistoryOnQuitKey) { clearHistoryOnQuit = v }
        if let v = boolValue(captureImagesKey) { captureImages = v }
        if let v = boolValue(captureFilesKey) { captureFiles = v }
        if let v = boolValue(captureRichTextKey) { captureRichText = v }
        if let v = intValue(maxItemBytesKey) { maxItemBytes = v }
        if let v = intValue(popupPageSizeKey) { popupPageSize = v }
        if let raw = stringValue(popupScreenPositionKey), let v = PopupScreenPosition(rawValue: raw) {
            popupScreenPosition = v
        }
        if let raw = stringValue(popupTargetDisplayKey), let v = PopupTargetDisplay(rawValue: raw) {
            popupTargetDisplay = v
        }
        if let v = boolValue(closePopupAfterPasteKey) { closePopupAfterPaste = v }
        if let v = doubleValue(popupFontSizeKey) { popupFontSize = v }
        if let v = doubleValue(popupIconSizeKey) { popupIconSize = v }
        if let v = stringArrayValue(ignoredBundleIdentifiersKey) { ignoredBundleIdentifiers = Set(v) }
        if let v = stringArrayValue(ignoredContentPatternsKey) { ignoredContentPatterns = v }
        if let v = boolValue(isMonitoringEnabledKey) { isMonitoringEnabled = v }
        if let v = doubleValue(clipboardCheckIntervalKey) { clipboardCheckInterval = v }
        if let v = boolValue(syncSensitiveItemsKey) { syncSensitiveItems = v }
        if let raw = stringValue(popupThemePresetKey), let v = PopupThemePreset(rawValue: raw) {
            popupThemePreset = v
        }
        if let v = stringValue(popupCustomColorHexKey) { popupCustomColorHex = v }
        if let v = boolValue(popupRoundedCornersKey) { popupRoundedCorners = v }
        if let v = optionalStringValue(popupHighlightColorHexKey) { popupHighlightColorHex = v }
        if let v = optionalStringValue(popupTextColorHexKey) { popupTextColorHex = v }
        if let v = boolValue(popupShowsRichTextKey) { popupShowsRichText = v }
        if let v = boolValue(popupShowsSourceIconsKey) { popupShowsSourceIcons = v }
        if let v = intValue(popupTitleLineLimitKey) { popupTitleLineLimit = v }
        if let v = boolValue(popupShowsTimestampsKey) { popupShowsTimestamps = v }
        if let v = boolValue(popupShowsHintChipsKey) { popupShowsHintChips = v }
        if let raw = stringValue(menuBarIconStyleKey), let v = MenuBarIconStyle(rawValue: raw) {
            menuBarIconStyle = v
        }
        if let v = boolValue(hideMenuBarIconKey) { hideMenuBarIcon = v }
        if let v = boolValue(autoPasteEnabledKey) { autoPasteEnabled = v }
        if let v = boolValue(pasteAsPlainTextByDefaultKey) { pasteAsPlainTextByDefault = v }
        if let v = boolValue(trimWhitespaceOnPasteKey) { trimWhitespaceOnPaste = v }
        if let v = boolValue(stripTrackingParamsOnPasteKey) { stripTrackingParamsOnPaste = v }
        if let v = boolValue(popupFuzzySearchKey) { popupFuzzySearch = v }
        if let v = boolValue(playSoundOnCopyKey) { playSoundOnCopy = v }
        if let v = optionalStringValue(languageOverrideKey) { languageOverride = v }
        if let v = boolValue(checkForUpdatesAutomaticallyKey) { checkForUpdatesAutomatically = v }

        // Shortcuts last, in the order documented above: clear only the
        // optional shortcut(s) the file actually touches — clearing the
        // *other* one too (whenever either key was present) was the bug this
        // replaced: a file specifying only `plainTextPasteShortcut` would
        // wipe `popupShortcut` even though `popupShortcut` wasn't present in
        // the file, breaking the "absent key = untouched" convention every
        // other field follows. Clearing just the field(s) about to be
        // reapplied still dodges *false* collisions (the guard would
        // otherwise reject the incoming value because it collides with its
        // own current, about-to-be-replaced value) while leaving an
        // untouched shortcut's guard check meaningful: if the file's one
        // touched shortcut collides with the other, genuinely-untouched one,
        // that's a real conflict and `update…Shortcut` correctly rejects it.
        let popupValue = shortcutValue(popupShortcutKey)
        let plainTextValue = shortcutValue(plainTextPasteShortcutKey)
        if popupValue != nil {
            popupShortcut = nil
        }
        if plainTextValue != nil {
            plainTextPasteShortcut = nil
        }
        if let decoded = settings[shortcutsKey] as? [[String: Any]] {
            let parsed = decoded.compactMap { dict -> KeyboardShortcut? in
                guard let keyCode = (dict["keyCode"] as? NSNumber)?.int64Value,
                      let keyName = dict["keyName"] as? String else {
                    return nil
                }
                return KeyboardShortcut(keyCode: keyCode, keyName: keyName)
            }
            // Only apply a fully-decoded set of the expected size — a
            // partially-malformed array would otherwise silently shrink the
            // slot count below what `loadShortcuts()` requires.
            if parsed.count == decoded.count && parsed.count == KeyboardShortcut.defaultShortcuts.count {
                shortcuts = parsed
            }
        }
        if let popupValue, let shortcut = popupValue {
            updatePopupShortcut(keyCode: shortcut.keyCode, keyName: shortcut.keyName)
        }
        if let plainTextValue, let shortcut = plainTextValue {
            updatePlainTextPasteShortcut(keyCode: shortcut.keyCode, keyName: shortcut.keyName)
        }

        return true
    }
}

extension Notification.Name {
    public static let shortcutsDidChange = Notification.Name("shortcutsDidChange")
    public static let historyCapDidChange = Notification.Name("historyCapDidChange")
    public static let historyRetentionDidChange = Notification.Name("historyRetentionDidChange")
    public static let sensitiveLifetimeDidChange = Notification.Name("sensitiveLifetimeDidChange")
    public static let monitoringStateDidChange = Notification.Name("monitoringStateDidChange")
    public static let pollIntervalDidChange = Notification.Name("pollIntervalDidChange")
    public static let cloudSyncStateDidChange = Notification.Name("cloudSyncStateDidChange")
    public static let menuBarIconDidChange = Notification.Name("menuBarIconDidChange")
    public static let ignoredPatternsDidChange = Notification.Name("ignoredPatternsDidChange")
}
