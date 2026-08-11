#if os(macOS)
import Foundation

/// One searchable row in the Settings window. `title` is a closure (rather
/// than a stored `String`) so it re-resolves live if the UI language
/// changes; `englishTitle` and `keywords` stay fixed in English so search
/// matches regardless of the active locale — see `LocalizationManager`'s
/// per-key English fallback.
struct SettingsSearchEntry: Identifiable {
    let id: String            // stable, "pane.row" convention, e.g. "general.maxHistory"
    let pane: SettingsPane
    let title: () -> String   // closure so localization stays live; usually { L(.someKey) }
    let englishTitle: String  // always matchable regardless of UI language
    let keywords: [String]    // English synonyms users might type
}

/// Static registry mapping every user-visible row in `SettingsView` to a
/// stable ID, so Tasks 3 (ranking) and 5 (UI anchoring) can find and jump to
/// a specific settings row from a search query.
///
/// Keep this in sync with `SettingsView.swift`: when a row is added there,
/// add a matching entry here (and bump the floor in
/// `SettingsSearchIndexTests.testCoversKnownSettingsSurface`).
enum SettingsSearchIndex {
    static let entries: [SettingsSearchEntry] = [
        // MARK: General

        SettingsSearchEntry(
            id: "general.popupShortcut",
            pane: .general,
            title: { L(.showPopup) },
            englishTitle: "Popup shortcut",
            keywords: ["hotkey", "keybinding", "summon", "open"]
        ),
        SettingsSearchEntry(
            id: "general.plainTextHotkey",
            pane: .general,
            title: { L(.plainTextHotkeyLabel) },
            englishTitle: "Paste latest as plain text",
            keywords: ["hotkey", "shortcut", "plain text", "paste", "keyboard"]
        ),
        SettingsSearchEntry(
            id: "general.numberShortcuts",
            pane: .general,
            title: { L(.pasteSlotsLabel) },
            englishTitle: "Keyboard shortcuts",
            keywords: ["paste", "slots", "1-9", "numeric", "hotkey"]
        ),
        SettingsSearchEntry(
            id: "general.monitoring",
            pane: .general,
            title: { L(.monitoringLabel) },
            englishTitle: "Clipboard monitoring",
            keywords: ["pause", "capture", "enable", "watch"]
        ),
        SettingsSearchEntry(
            id: "general.launchAtLogin",
            pane: .general,
            title: { L(.launchAtLogin) },
            englishTitle: "Launch at login",
            keywords: ["startup", "login item", "start automatically", "boot"]
        ),
        SettingsSearchEntry(
            id: "general.soundOnCopy",
            pane: .general,
            title: { L(.soundOnCopyLabel) },
            englishTitle: "Play sound on copy",
            keywords: ["sound", "audio", "feedback", "beep", "pop"]
        ),
        SettingsSearchEntry(
            id: "general.language",
            pane: .general,
            title: { L(.languageLabel) },
            englishTitle: "Language",
            keywords: ["language", "locale", "translation"]
        ),
        SettingsSearchEntry(
            id: "general.checkInterval",
            pane: .general,
            title: { L(.pollIntervalLabel) },
            englishTitle: "Check interval",
            keywords: ["poll", "frequency", "seconds", "speed"]
        ),
        SettingsSearchEntry(
            id: "general.maxHistory",
            pane: .general,
            title: { L(.maxHistoryCount) },
            englishTitle: "Maximum history count",
            keywords: ["limit", "size", "items", "cap"]
        ),
        SettingsSearchEntry(
            id: "general.pageSize",
            pane: .general,
            title: { L(.popupPageSize) },
            englishTitle: "Items per page",
            keywords: ["popup", "count", "page"]
        ),
        SettingsSearchEntry(
            id: "general.captureImages",
            pane: .general,
            title: { L(.captureImagesLabel) },
            englishTitle: "Capture images",
            keywords: ["pictures", "png", "screenshots", "ignore images"]
        ),
        SettingsSearchEntry(
            id: "general.captureFiles",
            pane: .general,
            title: { L(.captureFilesLabel) },
            englishTitle: "Capture files",
            keywords: ["finder", "documents", "ignore files"]
        ),
        SettingsSearchEntry(
            id: "general.captureRichText",
            pane: .general,
            title: { L(.captureRichTextLabel) },
            englishTitle: "Capture rich text",
            keywords: ["formatting", "rtf", "plain text only"]
        ),
        SettingsSearchEntry(
            id: "general.maxItemSize",
            pane: .general,
            title: { L(.maxItemSizeLabel) },
            englishTitle: "Skip items larger than",
            keywords: ["size limit", "large", "megabytes", "skip big"]
        ),
        SettingsSearchEntry(
            id: "general.retention",
            pane: .general,
            title: { L(.retentionLabel) },
            englishTitle: "Keep history",
            keywords: ["keep", "expire", "age", "auto delete", "days"]
        ),
        SettingsSearchEntry(
            id: "general.clearOnQuit",
            pane: .general,
            title: { L(.clearOnQuitLabel) },
            englishTitle: "Clear history on quit",
            keywords: ["privacy", "quit", "erase"]
        ),
        SettingsSearchEntry(
            id: "general.clearHistory",
            pane: .general,
            title: { L(.clearHistoryNow) },
            englishTitle: "Clear history",
            keywords: ["delete all", "wipe", "erase", "clear"]
        ),
        SettingsSearchEntry(
            id: "general.sensitiveLifetime",
            pane: .general,
            title: { L(.sensitiveLifetimeLabel) },
            englishTitle: "Remove sensitive items",
            keywords: ["password", "secret", "api key", "credit card", "expire", "auto delete", "security"]
        ),
        SettingsSearchEntry(
            id: "general.neverCaptureSensitive",
            pane: .general,
            title: { L(.neverCaptureSensitiveLabel) },
            englishTitle: "Don't capture sensitive content",
            keywords: ["password", "secret", "skip", "ignore", "private"]
        ),
        SettingsSearchEntry(
            id: "general.autoPaste",
            pane: .general,
            title: { L(.autoPasteLabel) },
            englishTitle: "Auto-paste on selection",
            keywords: ["paste automatically", "accessibility", "direct paste", "type"]
        ),
        SettingsSearchEntry(
            id: "general.plainTextDefault",
            pane: .general,
            title: { L(.plainTextDefaultLabel) },
            englishTitle: "Always paste as plain text",
            keywords: ["formatting", "strip", "plain", "option key"]
        ),
        SettingsSearchEntry(
            id: "general.trimWhitespace",
            pane: .general,
            title: { L(.trimWhitespaceLabel) },
            englishTitle: "Trim surrounding whitespace on paste",
            keywords: ["whitespace", "trim", "spaces", "newline", "clean"]
        ),
        SettingsSearchEntry(
            id: "general.stripTracking",
            pane: .general,
            title: { L(.stripTrackingLabel) },
            englishTitle: "Remove tracking parameters from links",
            keywords: ["utm", "tracking", "url", "link", "clean", "privacy"]
        ),
        SettingsSearchEntry(
            id: "general.popupPosition",
            pane: .general,
            title: { L(.popupPositionLabel) },
            englishTitle: "Popup position",
            keywords: ["corner", "mouse", "screen", "location"]
        ),
        SettingsSearchEntry(
            id: "general.targetDisplay",
            pane: .general,
            title: { L(.targetDisplayLabel) },
            englishTitle: "Show popup on",
            keywords: ["monitor", "display", "screen", "multi"]
        ),
        SettingsSearchEntry(
            id: "general.closeAfterPaste",
            pane: .general,
            title: { L(.closeAfterPasteLabel) },
            englishTitle: "Close popup after pasting",
            keywords: ["close", "stay open", "dismiss", "paste"]
        ),
        SettingsSearchEntry(
            id: "general.fuzzySearch",
            pane: .general,
            title: { L(.fuzzySearchLabel) },
            englishTitle: "Fuzzy search in popup",
            keywords: ["fuzzy", "search", "filter", "matching", "find"]
        ),
        SettingsSearchEntry(
            id: "general.resetDefaults",
            pane: .general,
            title: { L(.resetToDefaults) },
            englishTitle: "Reset to defaults",
            keywords: ["restore", "factory"]
        ),
        SettingsSearchEntry(
            id: "general.importExport",
            pane: .general,
            title: { L(.importExportSection) },
            englishTitle: "Import / export settings",
            keywords: ["backup", "export", "import", "transfer", "json"]
        ),
        // Indexed unconditionally even though the row itself is hidden on Mac
        // App Store builds (`UpdateChecker.isMASBuild`): the index is a static
        // registry, and a store user searching "update" landing on the General
        // pane with nothing highlighted is a far smaller wart than making the
        // whole table runtime-conditional.
        SettingsSearchEntry(
            id: "general.updates",
            pane: .general,
            title: { L(.updatesSection) },
            englishTitle: "Updates",
            keywords: ["update", "version", "new release", "check"]
        ),

        // MARK: Appearance

        SettingsSearchEntry(
            id: "appearance.preview",
            pane: .appearance,
            title: { L(.appearancePreview) },
            englishTitle: "Preview",
            keywords: ["appearance", "live"]
        ),
        SettingsSearchEntry(
            id: "appearance.theme",
            pane: .appearance,
            title: { L(.appearancePopupStyle) },
            englishTitle: "Theme",
            keywords: ["preset", "liquid glass", "dark", "light", "style"]
        ),
        SettingsSearchEntry(
            id: "appearance.customColor",
            pane: .appearance,
            title: { L(.appearanceCustomColor) },
            englishTitle: "Background color",
            keywords: ["custom", "hex", "tint"]
        ),
        SettingsSearchEntry(
            id: "appearance.corners",
            pane: .appearance,
            title: { L(.appearanceRoundedCorners) },
            englishTitle: "Rounded corners",
            keywords: ["square", "radius", "shape"]
        ),
        SettingsSearchEntry(
            id: "appearance.highlightColor",
            pane: .appearance,
            title: { L(.appearanceHighlightColor) },
            englishTitle: "Highlight color",
            keywords: ["selection", "accent", "row"]
        ),
        SettingsSearchEntry(
            id: "appearance.textColor",
            pane: .appearance,
            title: { L(.appearanceTextColor) },
            englishTitle: "Text color",
            keywords: ["font color", "foreground"]
        ),
        SettingsSearchEntry(
            id: "appearance.richText",
            pane: .appearance,
            title: { L(.appearanceShowRichText) },
            englishTitle: "Rich text",
            keywords: ["formatting", "plain", "RTF"]
        ),
        SettingsSearchEntry(
            id: "appearance.sourceIcons",
            pane: .appearance,
            title: { L(.appearanceShowSourceIcons) },
            englishTitle: "Source icons",
            keywords: ["app icon", "row", "compact"]
        ),
        SettingsSearchEntry(
            id: "appearance.titleLines",
            pane: .appearance,
            title: { L(.appearanceTitleLines) },
            englishTitle: "Preview lines",
            keywords: ["lines", "preview", "wrap", "row height"]
        ),
        SettingsSearchEntry(
            id: "appearance.timestamps",
            pane: .appearance,
            title: { L(.appearanceShowTimestamps) },
            englishTitle: "Show timestamps",
            keywords: ["time", "ago", "date", "meta"]
        ),
        SettingsSearchEntry(
            id: "appearance.hintChips",
            pane: .appearance,
            title: { L(.appearanceShowHintChips) },
            englishTitle: "Show keyboard hints",
            keywords: ["hints", "footer", "shortcuts", "chips"]
        ),
        SettingsSearchEntry(
            id: "appearance.fontSize",
            pane: .appearance,
            title: { L(.appearanceTextSize) },
            englishTitle: "Font size",
            keywords: ["text size", "scale"]
        ),
        SettingsSearchEntry(
            id: "appearance.iconSize",
            pane: .appearance,
            title: { L(.appearanceIconSize) },
            englishTitle: "Icon size",
            keywords: ["scale"]
        ),
        SettingsSearchEntry(
            id: "appearance.menuBarIcon",
            pane: .appearance,
            title: { L(.menuBarIconLabel) },
            englishTitle: "Menu bar icon",
            keywords: ["glyph", "symbol", "status bar"]
        ),
        SettingsSearchEntry(
            id: "appearance.hideMenuBarIcon",
            pane: .appearance,
            title: { L(.hideIconLabel) },
            englishTitle: "Hide menu bar icon",
            keywords: ["invisible", "hotkey only", "headless", "hide icon"]
        ),

        // MARK: Sync

        SettingsSearchEntry(
            id: "sync.enable",
            pane: .sync,
            title: { "Sync clipboard history to iCloud" },
            englishTitle: "iCloud sync",
            keywords: ["cloud", "devices", "iPhone", "share"]
        ),
        SettingsSearchEntry(
            id: "sync.sensitive",
            pane: .sync,
            title: { "Also sync items that look sensitive" },
            englishTitle: "Sync sensitive items",
            keywords: ["passwords", "secrets", "credit card", "API key"]
        ),
        SettingsSearchEntry(
            id: "sync.e2ee",
            pane: .sync,
            title: { "End-to-end encryption" },
            englishTitle: "End-to-end encryption",
            keywords: ["E2EE", "key", "fingerprint", "pairing", "security"]
        ),
        SettingsSearchEntry(
            id: "sync.status",
            pane: .sync,
            title: { "Status" },
            englishTitle: "Status",
            keywords: ["last sync", "account"]
        ),
        // Not in the original task-2 brief table — found while reading
        // SettingsView.swift's SyncPane. It's a distinct, user-visible,
        // destructive settings action, so it gets its own searchable entry.
        SettingsSearchEntry(
            id: "sync.wipeHistory",
            pane: .sync,
            title: { "Wipe iCloud history…" },
            englishTitle: "Wipe iCloud history",
            keywords: ["erase", "delete", "remove", "clear", "iCloud"]
        ),

        // MARK: Blocklist

        SettingsSearchEntry(
            id: "blocklist.apps",
            pane: .blocklist,
            title: { L(.ignoredApps) },
            englishTitle: "Ignored applications",
            keywords: ["blocklist", "exclude", "private", "password manager"]
        ),
        SettingsSearchEntry(
            id: "blocklist.contentPatterns",
            pane: .blocklist,
            title: { L(.contentPatternsSection) },
            englishTitle: "Ignored content patterns",
            keywords: ["regex", "pattern", "filter", "token", "secret", "exclude", "never record"]
        )
    ]
}
#endif // os(macOS)
