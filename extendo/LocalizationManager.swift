import Foundation

enum LocalizedString: String, CaseIterable {
    // Menu items
    case clipboardHistory
    case noItemsYet
    case clearHistory
    case settings
    case quit

    // Settings view
    case keyboardShortcuts
    case shortcutInstructions
    case resetToDefaults
    case pressAnyKey
    case recording
    case clipboard

    // Window titles
    case settingsWindowTitle
    
    // Context menu actions
    case paste
    case removeFromHistory

    // Permission prompts
    case copiedToClipboard

    // Icon colors
    case iconColor
    case colorSystem
    case colorPurple
    case colorBlue
    case colorGreen
    case colorOrange
    case colorPink
    case colorGradient

    // Key names (special keys that may need localization)
    case keySpace
    case keyReturn
    case keyTab
    case keyDelete
    case keyForwardDelete

    // Popup panel
    case popupShortcut
    case showPopup
    case toNavigate
    case toSelect
    case toPin
    case notSet
    case clear

    // Search & pinning
    case searchPlaceholder
    case noMatches
    case pin
    case unpin

    // History size & ignore list
    case historySettings
    case maxHistoryCount
    case maxHistoryCountHint
    case retentionLabel
    case retentionDay
    case retentionWeek
    case retentionMonth
    case retentionForever
    case clearOnQuitLabel
    case clearOnQuitCaption
    case clearHistoryNow
    case clearHistoryConfirm
    // Privacy: what happens to copies whose *contents* look sensitive
    case privacySection
    case sensitiveLifetimeLabel
    case sensitiveLifetimeCaption
    case sensitiveOff
    case sensitiveOneMinute
    case sensitiveFiveMinutes
    case sensitiveFifteenMinutes
    case sensitiveOneHour
    case neverCaptureSensitiveLabel
    // Capture filters (what gets recorded, unlike the appearance flags which
    // only change how already-captured items render)
    case captureSection
    case captureImagesLabel
    case captureFilesLabel
    case captureRichTextLabel
    case maxItemSizeLabel
    case ignoredApps
    case ignoredAppsHint
    case addBundleID
    case bundleIDPlaceholder
    case removeBundleID
    case contentPatternsSection
    case contentPatternsCaption
    case contentPatternAddPlaceholder
    case contentPatternInvalid
    case contentPatternDuplicate

    // Monitoring + skip-next-copy
    case skipNextCopy
    case skipNextCopyHint
    case pauseMonitoring
    case resumeMonitoring

    // Clear actions + confirmation dialog
    case clearUnpinnedOnly
    case clearEverything
    case clearEverythingConfirmTitle
    case clearEverythingConfirmBody
    case clearEverythingConfirmButton
    case cancel

    // Popup hints (extra)
    case toPastePlain
    case pastePlainHint
    case toDelete

    // Shortcuts summary (General pane)
    case pasteSlotsLabel
    case pasteSlotsHint
    case plainTextHotkeyLabel

    // Popup paging
    case toPage
    case pageIndicator
    case itemCountSingular
    case itemCountPlural
    case popupPageSize
    case popupPageSizeHint

    // Popup position
    case popupPositionLabel
    case popupPositionHint
    case popupPositionMouse
    case popupPositionTopLeft
    case popupPositionTopRight
    case popupPositionBottomLeft
    case popupPositionBottomRight

    // Popup target display
    case targetDisplayLabel
    case targetDisplayMouse
    case targetDisplayActiveApp

    // Settings panes
    case paneGeneral
    case paneShortcuts
    case paneSync
    case paneBlocklist

    // Settings search
    case searchSettings
    case searchNoResults

    // General pane (monitoring + polling)
    case pollIntervalLabel
    case pollIntervalHint
    case monitoringLabel
    case monitoringHint
    case launchAtLogin

    // Appearance pane
    case paneAppearance
    case appearancePopupStyle
    case appearancePopupStyleHint
    case presetSystem
    case presetLiquidGlass
    case presetHighContrastDark
    case presetHighContrastLight
    case presetCustom
    case appearanceCustomColor
    case appearanceCustomColorHint
    case appearanceRoundedCorners
    case appearanceHighlightColor
    case appearanceHighlightColorHint
    case appearanceTextColor
    case appearanceTextColorHint
    case appearanceShowRichText
    case appearanceShowRichTextHint
    case appearanceShowSourceIcons
    case appearanceShowSourceIconsHint
    case appearanceTitleLines
    case appearanceTitleLinesHint
    case appearanceShowTimestamps
    case appearanceShowTimestampsHint
    case appearanceShowHintChips
    case appearanceShowHintChipsHint
    case appearanceTextSize
    case appearanceIconSize
    case appearanceSizesHint
    case appearanceUseDefault
    case appearanceLowContrastWarning
    case appearancePreview
    case appearanceLiquidGlassNote

    // Menu bar popup header
    case itemsHeader
    case pinnedSection

    // Menu bar icon settings
    case menuBarSection
    case menuBarIconLabel
    case hideIconLabel
    case hideIconCaption

    // Paste behavior
    case pastingSection
    case autoPasteLabel
    case autoPasteNeedsPermission
    case grantAccessibility
    case plainTextDefaultLabel
    case plainTextInvertHint
    case trimWhitespaceLabel
    case stripTrackingLabel
    case fuzzySearchLabel
    case fuzzySearchCaption
    case closeAfterPasteLabel
    case closeAfterPasteCaption

    // Sound + language override
    case soundOnCopyLabel
    case languageLabel
    case languageSystem

    // Settings import/export
    case importExportSection
    case exportSettingsLabel
    case importSettingsLabel
    case importFailed
    case exportFailed

    // Update check (non-App Store builds only)
    case updatesSection
    case autoUpdateLabel
    case autoUpdateCaption
    case checkNowLabel
    case upToDateStatus
    case updateAvailableStatus
    case updateCheckFailed
}

struct LocaleInfo: Hashable {
    let language: String
    let region: String?

    init(language: String, region: String? = nil) {
        self.language = language
        self.region = region
    }

    static func current() -> LocaleInfo {
        let locale = Locale.current
        let language = locale.language.languageCode?.identifier ?? "en"
        let region = locale.region?.identifier
        return LocaleInfo(language: language, region: region)
    }
}

class LocalizationManager {
    static let shared = LocalizationManager()

    private var currentLocale: LocaleInfo
    private let translations: [String: [LocalizedString: String]]

    private init() {
        currentLocale = LocaleInfo.current()

        // Dictionary of language code -> translations
        translations = [
            // English (default)
            "en": [
                .clipboardHistory: "extendo",
                .noItemsYet: "No items yet",
                .clearHistory: "Clear History",
                .settings: "Settings...",
                .quit: "Quit",
                .keyboardShortcuts: "Keyboard Shortcuts",
                .shortcutInstructions: "Press ⌘⌥ (Cmd+Option) + the key below to paste from that clipboard slot.",
                .resetToDefaults: "Reset to Defaults",
                .pressAnyKey: "Press any key...",
                .recording: "Recording...",
                .clipboard: "Clipboard",
                .settingsWindowTitle: "Settings",
                .keySpace: "Space",
                .keyReturn: "Return",
                .keyTab: "Tab",
                .keyDelete: "Delete",
                .keyForwardDelete: "Forward Delete",
                .paste: "Paste",
                .removeFromHistory: "Remove from History",
                .copiedToClipboard: "Copied to clipboard",
                .iconColor: "Icon Color",
                .colorSystem: "System",
                .colorPurple: "Purple",
                .colorBlue: "Blue",
                .colorGreen: "Green",
                .colorOrange: "Orange",
                .colorPink: "Pink",
                .colorGradient: "Gradient",
                .popupShortcut: "Quick Access Popup",
                .showPopup: "Show popup",
                .toNavigate: "navigate",
                .toSelect: "select",
                .toPin: "pin",
                .notSet: "Not Set",
                .clear: "Clear",
                .searchPlaceholder: "Search clipboard…",
                .noMatches: "No matches",
                .pin: "Pin",
                .unpin: "Unpin",
                .historySettings: "History",
                .maxHistoryCount: "Maximum items",
                .maxHistoryCountHint: "Pinned items are kept regardless of this limit.",
                .retentionLabel: "Keep history",
                .retentionDay: "For a day",
                .retentionWeek: "For a week",
                .retentionMonth: "For a month",
                .retentionForever: "Forever",
                .clearOnQuitLabel: "Clear history on quit",
                .clearOnQuitCaption: "Clears unpinned items on this Mac only.",
                .clearHistoryNow: "Clear History…",
                .clearHistoryConfirm: "Delete all unpinned history? Pinned items are kept.",
                .privacySection: "Privacy",
                .sensitiveLifetimeLabel: "Remove sensitive items",
                .sensitiveLifetimeCaption: "Passwords, API keys and card numbers detected in history are removed after this long.",
                .sensitiveOff: "Never",
                .sensitiveOneMinute: "After 1 minute",
                .sensitiveFiveMinutes: "After 5 minutes",
                .sensitiveFifteenMinutes: "After 15 minutes",
                .sensitiveOneHour: "After 1 hour",
                .neverCaptureSensitiveLabel: "Don't capture sensitive content",
                .captureSection: "Capture",
                .captureImagesLabel: "Capture images",
                .captureFilesLabel: "Capture files",
                .captureRichTextLabel: "Capture rich text",
                .maxItemSizeLabel: "Skip items larger than",
                .ignoredApps: "Ignored apps",
                .ignoredAppsHint: "Clipboard activity from these apps will not be recorded. Password managers are excluded by default.",
                .addBundleID: "Add",
                .bundleIDPlaceholder: "Bundle identifier (e.g. com.example.app)",
                .contentPatternsSection: "Ignored content patterns",
                .contentPatternsCaption: "Clipboard text matching any of these regular expressions is never recorded.",
                .contentPatternAddPlaceholder: "Regular expression",
                .contentPatternInvalid: "Not a valid regular expression",
                .contentPatternDuplicate: "Already in the list.",
                .removeBundleID: "Remove",
                .skipNextCopy: "Skip Next Copy",
                .skipNextCopyHint: "The next thing you copy won't be saved to history. Tip: hold Option and click the menu bar icon for the same effect.",
                .pauseMonitoring: "Pause Monitoring",
                .resumeMonitoring: "Resume Monitoring",
                .clearUnpinnedOnly: "Clear Unpinned",
                .clearEverything: "Clear Everything…",
                .clearEverythingConfirmTitle: "Clear all clipboard history?",
                .clearEverythingConfirmBody: "This removes pinned items too. This action can't be undone.",
                .clearEverythingConfirmButton: "Clear Everything",
                .cancel: "Cancel",
                .toPastePlain: "paste plain",
                .pastePlainHint: "Paste without formatting (drops RTF/HTML).",
                .toDelete: "delete",
                .pasteSlotsLabel: "Paste items",
                .pasteSlotsHint: "Hold ⌘⌥ and press 1–9 to paste the 1st–9th most recent item; 0 pastes the 10th.",
                .toPage: "page",
                .pageIndicator: "%1$d of %2$d",
                .itemCountSingular: "%d item",
                .itemCountPlural: "%d items",
                .popupPageSize: "Items per page",
                .popupPageSizeHint: "How many history items the popup shows at once. Flip between pages with the ← and → arrow keys.",
                .popupPositionLabel: "Popup position",
                .popupPositionHint: "Where the popup appears when summoned with the keyboard shortcut. Opened from the menu bar, it always drops down from the icon.",
                .popupPositionMouse: "At the mouse pointer",
                .popupPositionTopLeft: "Top left",
                .popupPositionTopRight: "Top right",
                .popupPositionBottomLeft: "Bottom left",
                .popupPositionBottomRight: "Bottom right",
                .targetDisplayLabel: "Show popup on",
                .targetDisplayMouse: "Display with pointer",
                .targetDisplayActiveApp: "Display with active app",
                .paneGeneral: "General",
                .paneShortcuts: "Shortcuts",
                .paneSync: "Sync",
                .paneBlocklist: "Blocklist",
                .searchSettings: "Search",
                .searchNoResults: "No Results",
                .pollIntervalLabel: "Check the clipboard every",
                .pollIntervalHint: "How often extendo polls the system pasteboard for changes. Lower is more responsive but uses slightly more CPU.",
                .monitoringLabel: "Capture clipboard changes",
                .monitoringHint: "Turn off to temporarily stop recording new copies. Existing history stays intact.",
                .launchAtLogin: "Launch at login",
                .paneAppearance: "Appearance",
                .appearancePopupStyle: "Popup style",
                .appearancePopupStyleHint: "How the quick-access popup looks. High contrast styles use solid backgrounds and strong borders, similar to VS Code's high contrast themes.",
                .presetSystem: "System",
                .presetLiquidGlass: "Liquid Glass",
                .presetHighContrastDark: "High Contrast Dark",
                .presetHighContrastLight: "High Contrast Light",
                .presetCustom: "Custom Color",
                .appearanceCustomColor: "Popup color",
                .appearanceCustomColorHint: "Used by the Custom Color style. Text automatically switches between light and dark to stay legible.",
                .appearanceRoundedCorners: "Rounded corners",
                .appearanceHighlightColor: "Highlight color",
                .appearanceHighlightColorHint: "Background of the selected item in the popup.",
                .appearanceTextColor: "Text color",
                .appearanceTextColorHint: "Color of item text in the popup. The default adapts to the popup style.",
                .appearanceShowRichText: "Show rich text previews",
                .appearanceShowRichTextHint: "When off, formatted snippets (RTF/HTML) are shown as plain text using the popup's text color.",
                .appearanceShowSourceIcons: "Show app icons",
                .appearanceShowSourceIconsHint: "Shows the icon of the app each item was copied from. Turn off for a more compact list.",
                .appearanceTitleLines: "Preview lines",
                .appearanceTitleLinesHint: "How many lines of each item to show. More lines make rows taller, so fewer fit on screen.",
                .appearanceShowTimestamps: "Show timestamps",
                .appearanceShowTimestampsHint: "Shows how long ago each item was copied on the row's second line.",
                .appearanceShowHintChips: "Show keyboard hints",
                .appearanceShowHintChipsHint: "Shows the ↑↓ / ↵ shortcut chips along the bottom of the popup. The item count and page controls stay either way.",
                .appearanceTextSize: "Text size",
                .appearanceIconSize: "Icon size",
                .appearanceSizesHint: "Size of item text and app icons in the popup.",
                .appearanceUseDefault: "Use default",
                .appearanceLowContrastWarning: "This text color may be hard to read against the popup background or highlight.",
                .appearancePreview: "Preview",
                .appearanceLiquidGlassNote: "Liquid Glass uses the system glass material on macOS 26 and later; older versions show a translucent approximation.",
                .itemsHeader: "Items: %d",
                .pinnedSection: "Pinned",
                .menuBarSection: "Menu bar",
                .menuBarIconLabel: "Menu bar icon",
                .hideIconLabel: "Hide menu bar icon",
                .hideIconCaption: "Reopen extendo from Finder or Spotlight to show Settings.",
                .pastingSection: "Pasting",
                .autoPasteLabel: "Paste into the active app on selection",
                .autoPasteNeedsPermission: "Requires Accessibility access.",
                .grantAccessibility: "Grant Access…",
                .plainTextDefaultLabel: "Always paste as plain text",
                .plainTextInvertHint: "Hold ⌥ while selecting to invert.",
                .trimWhitespaceLabel: "Trim surrounding whitespace on paste",
                .stripTrackingLabel: "Remove tracking parameters from links",
                .fuzzySearchLabel: "Fuzzy search in popup",
                .fuzzySearchCaption: "Match scattered letters, not just exact text.",
                .plainTextHotkeyLabel: "Paste latest as plain text",
                .closeAfterPasteLabel: "Close popup after pasting",
                .closeAfterPasteCaption: "Turn off to keep the popup open and paste several items in a row.",
                .soundOnCopyLabel: "Play sound on copy",
                .languageLabel: "Language",
                .languageSystem: "System",
                .importExportSection: "Backup",
                .exportSettingsLabel: "Export Settings…",
                .importSettingsLabel: "Import Settings…",
                .importFailed: "Couldn't read that settings file.",
                .exportFailed: "Couldn't save the settings file.",
                .updatesSection: "Updates",
                .autoUpdateLabel: "Check for updates automatically",
                .autoUpdateCaption: "Asks GitHub for the latest version number once a day. Nothing is downloaded or installed for you.",
                .checkNowLabel: "Check Now",
                .upToDateStatus: "You're up to date.",
                // Format string — pass the version via
                // LocalizationManager.string(_:_:), as the popup's item count
                // does. See `GeneralPane.updateStatusText`.
                .updateAvailableStatus: "Version %@ is available",
                .updateCheckFailed: "Couldn't check for updates."
            ],

            // Spanish
            "es": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Sin elementos",
                .clearHistory: "Borrar Historial",
                .settings: "Configuración...",
                .quit: "Salir",
                .keyboardShortcuts: "Atajos de Teclado",
                .shortcutInstructions: "Presiona ⌘⌥ (Cmd+Option) + la tecla para pegar desde esa ranura.",
                .resetToDefaults: "Restaurar Predeterminados",
                .pressAnyKey: "Presiona cualquier tecla...",
                .recording: "Grabando...",
                .clipboard: "Portapapeles",
                .settingsWindowTitle: "Configuración",
                .keySpace: "Espacio",
                .keyReturn: "Retorno",
                .keyTab: "Tabulador",
                .keyDelete: "Suprimir",
                .keyForwardDelete: "Suprimir Adelante",
                .paste: "Pegar",
                .removeFromHistory: "Eliminar del historial",
                .copiedToClipboard: "Copiado al portapapeles",
                .iconColor: "Color del Icono",
                .colorSystem: "Sistema",
                .colorPurple: "Púrpura",
                .colorBlue: "Azul",
                .colorGreen: "Verde",
                .colorOrange: "Naranja",
                .colorPink: "Rosa",
                .colorGradient: "Gradiente",
                .popupShortcut: "Acceso Rápido",
                .showPopup: "Mostrar popup",
                .toNavigate: "para navegar",
                .toSelect: "para seleccionar",
                .toPin: "para fijar",
                .notSet: "No Configurado",
                .clear: "Borrar",
                .searchPlaceholder: "Buscar en portapapeles…",
                .noMatches: "Sin coincidencias",
                .pin: "Fijar",
                .unpin: "Desfijar",
                .historySettings: "Historial",
                .maxHistoryCount: "Máximo de elementos",
                .maxHistoryCountHint: "Los elementos fijados se conservan sin importar este límite.",
                .ignoredApps: "Apps ignoradas",
                .ignoredAppsHint: "La actividad del portapapeles de estas apps no se registrará. Los gestores de contraseñas se excluyen por defecto.",
                .addBundleID: "Añadir",
                .bundleIDPlaceholder: "Identificador de paquete (ej. com.example.app)",
                .removeBundleID: "Eliminar"
            ],

            // French
            "fr": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Aucun élément",
                .clearHistory: "Effacer l'Historique",
                .settings: "Paramètres...",
                .quit: "Quitter",
                .keyboardShortcuts: "Raccourcis Clavier",
                .shortcutInstructions: "Appuyez sur ⌘⌥ (Cmd+Option) + la touche pour coller depuis cet emplacement.",
                .resetToDefaults: "Réinitialiser",
                .pressAnyKey: "Appuyez sur une touche...",
                .recording: "Enregistrement...",
                .clipboard: "Presse-papiers",
                .settingsWindowTitle: "Paramètres",
                .keySpace: "Espace",
                .keyReturn: "Retour",
                .keyTab: "Tabulation",
                .keyDelete: "Supprimer",
                .keyForwardDelete: "Suppr. Avant",
                .paste: "Coller",
                .removeFromHistory: "Supprimer de l'historique",
                .copiedToClipboard: "Copié dans le presse-papiers",
                .iconColor: "Couleur de l'Icône",
                .colorSystem: "Système",
                .colorPurple: "Violet",
                .colorBlue: "Bleu",
                .colorGreen: "Vert",
                .colorOrange: "Orange",
                .colorPink: "Rose",
                .colorGradient: "Dégradé",
                .popupShortcut: "Accès Rapide",
                .showPopup: "Afficher le popup",
                .toNavigate: "pour naviguer",
                .toSelect: "pour sélectionner",
                .toPin: "pour épingler",
                .notSet: "Non Défini",
                .clear: "Effacer",
                .searchPlaceholder: "Rechercher dans le presse-papiers…",
                .noMatches: "Aucun résultat",
                .pin: "Épingler",
                .unpin: "Désépingler",
                .historySettings: "Historique",
                .maxHistoryCount: "Nombre maximum d'éléments",
                .maxHistoryCountHint: "Les éléments épinglés sont conservés indépendamment de cette limite.",
                .ignoredApps: "Apps ignorées",
                .ignoredAppsHint: "L'activité du presse-papiers de ces apps ne sera pas enregistrée. Les gestionnaires de mots de passe sont exclus par défaut.",
                .addBundleID: "Ajouter",
                .bundleIDPlaceholder: "Identifiant de bundle (ex. com.example.app)",
                .removeBundleID: "Supprimer"
            ],

            // German
            "de": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Keine Einträge",
                .clearHistory: "Verlauf Löschen",
                .settings: "Einstellungen...",
                .quit: "Beenden",
                .keyboardShortcuts: "Tastaturkürzel",
                .shortcutInstructions: "Drücken Sie ⌘⌥ (Cmd+Option) + die Taste, um aus diesem Slot einzufügen.",
                .resetToDefaults: "Standardwerte",
                .pressAnyKey: "Taste drücken...",
                .recording: "Aufnahme...",
                .clipboard: "Zwischenablage",
                .settingsWindowTitle: "Einstellungen",
                .keySpace: "Leertaste",
                .keyReturn: "Eingabe",
                .keyTab: "Tabulator",
                .keyDelete: "Löschen",
                .keyForwardDelete: "Entfernen",
                .paste: "Einfügen",
                .removeFromHistory: "Aus Verlauf entfernen",
                .copiedToClipboard: "In die Zwischenablage kopiert",
                .iconColor: "Symbolfarbe",
                .colorSystem: "System",
                .colorPurple: "Lila",
                .colorBlue: "Blau",
                .colorGreen: "Grün",
                .colorOrange: "Orange",
                .colorPink: "Rosa",
                .colorGradient: "Verlauf",
                .popupShortcut: "Schnellzugriff",
                .showPopup: "Popup anzeigen",
                .toNavigate: "zum Navigieren",
                .toSelect: "zum Auswählen",
                .toPin: "zum Anheften",
                .notSet: "Nicht Festgelegt",
                .clear: "Löschen",
                .searchPlaceholder: "Zwischenablage durchsuchen…",
                .noMatches: "Keine Treffer",
                .pin: "Anheften",
                .unpin: "Lösen",
                .historySettings: "Verlauf",
                .maxHistoryCount: "Maximale Einträge",
                .maxHistoryCountHint: "Angeheftete Einträge bleiben unabhängig von diesem Limit erhalten.",
                .ignoredApps: "Ignorierte Apps",
                .ignoredAppsHint: "Aktivität dieser Apps wird nicht aufgezeichnet. Passwort-Manager sind standardmäßig ausgeschlossen.",
                .addBundleID: "Hinzufügen",
                .bundleIDPlaceholder: "Bundle-Identifier (z. B. com.example.app)",
                .removeBundleID: "Entfernen"
            ],

            // Japanese
            "ja": [
                .clipboardHistory: "extendo",
                .noItemsYet: "アイテムなし",
                .clearHistory: "履歴を消去",
                .settings: "設定...",
                .quit: "終了",
                .keyboardShortcuts: "キーボードショートカット",
                .shortcutInstructions: "⌘⌥ (Cmd+Option) + 下のキーを押して、そのスロットから貼り付けます。",
                .resetToDefaults: "デフォルトに戻す",
                .pressAnyKey: "キーを押してください...",
                .recording: "記録中...",
                .clipboard: "クリップボード",
                .settingsWindowTitle: "設定",
                .keySpace: "スペース",
                .keyReturn: "リターン",
                .keyTab: "タブ",
                .keyDelete: "削除",
                .keyForwardDelete: "前方削除",
                .paste: "ペースト",
                .removeFromHistory: "履歴から削除",
                .copiedToClipboard: "クリップボードにコピーしました",
                .iconColor: "アイコンの色",
                .colorSystem: "システム",
                .colorPurple: "紫",
                .colorBlue: "青",
                .colorGreen: "緑",
                .colorOrange: "オレンジ",
                .colorPink: "ピンク",
                .colorGradient: "グラデーション",
                .popupShortcut: "クイックアクセス",
                .showPopup: "ポップアップを表示",
                .toNavigate: "移動",
                .toSelect: "選択",
                .toPin: "ピン留め",
                .notSet: "未設定",
                .clear: "クリア",
                .searchPlaceholder: "クリップボードを検索…",
                .noMatches: "一致するものなし",
                .pin: "ピン留め",
                .unpin: "ピン留め解除",
                .historySettings: "履歴",
                .maxHistoryCount: "最大項目数",
                .maxHistoryCountHint: "ピン留めされた項目はこの上限の対象外です。",
                .ignoredApps: "無視するアプリ",
                .ignoredAppsHint: "これらのアプリのクリップボード操作は記録されません。パスワード管理アプリはデフォルトで除外されます。",
                .addBundleID: "追加",
                .bundleIDPlaceholder: "バンドル ID (例: com.example.app)",
                .removeBundleID: "削除"
            ],

            // Chinese (Simplified)
            "zh": [
                .clipboardHistory: "extendo",
                .noItemsYet: "暂无内容",
                .clearHistory: "清除历史",
                .settings: "设置...",
                .quit: "退出",
                .keyboardShortcuts: "键盘快捷键",
                .shortcutInstructions: "按 ⌘⌥ (Cmd+Option) + 下方按键，从对应槽位粘贴。",
                .resetToDefaults: "恢复默认",
                .pressAnyKey: "按任意键...",
                .recording: "录制中...",
                .clipboard: "剪贴板",
                .settingsWindowTitle: "设置",
                .keySpace: "空格",
                .keyReturn: "回车",
                .keyTab: "制表符",
                .keyDelete: "删除",
                .keyForwardDelete: "向前删除",
                .paste: "粘贴",
                .removeFromHistory: "从历史中删除",
                .copiedToClipboard: "已复制到剪贴板",
                .iconColor: "图标颜色",
                .colorSystem: "系统",
                .colorPurple: "紫色",
                .colorBlue: "蓝色",
                .colorGreen: "绿色",
                .colorOrange: "橙色",
                .colorPink: "粉色",
                .colorGradient: "渐变",
                .popupShortcut: "快捷访问",
                .showPopup: "显示弹窗",
                .toNavigate: "导航",
                .toSelect: "选择",
                .toPin: "置顶",
                .notSet: "未设置",
                .clear: "清除",
                .searchPlaceholder: "搜索剪贴板…",
                .noMatches: "无匹配项",
                .pin: "置顶",
                .unpin: "取消置顶",
                .historySettings: "历史记录",
                .maxHistoryCount: "最多条目",
                .maxHistoryCountHint: "已置顶的条目不受此上限影响。",
                .ignoredApps: "已忽略的应用",
                .ignoredAppsHint: "这些应用的剪贴板活动将不被记录。密码管理器默认被排除。",
                .addBundleID: "添加",
                .bundleIDPlaceholder: "Bundle ID (例如 com.example.app)",
                .removeBundleID: "移除"
            ],

            // Korean
            "ko": [
                .clipboardHistory: "extendo",
                .noItemsYet: "항목 없음",
                .clearHistory: "기록 지우기",
                .settings: "설정...",
                .quit: "종료",
                .keyboardShortcuts: "키보드 단축키",
                .shortcutInstructions: "⌘⌥ (Cmd+Option) + 아래 키를 눌러 해당 슬롯에서 붙여넣기합니다.",
                .resetToDefaults: "기본값으로 재설정",
                .pressAnyKey: "아무 키나 누르세요...",
                .recording: "녹음 중...",
                .clipboard: "클립보드",
                .settingsWindowTitle: "설정",
                .keySpace: "스페이스",
                .keyReturn: "리턴",
                .keyTab: "탭",
                .keyDelete: "삭제",
                .keyForwardDelete: "앞으로 삭제",
                .paste: "붙여넣기",
                .removeFromHistory: "기록에서 삭제",
                .copiedToClipboard: "클립보드에 복사됨",
                .iconColor: "아이콘 색상",
                .colorSystem: "시스템",
                .colorPurple: "보라색",
                .colorBlue: "파란색",
                .colorGreen: "초록색",
                .colorOrange: "주황색",
                .colorPink: "분홍색",
                .colorGradient: "그라데이션",
                .popupShortcut: "빠른 접근",
                .showPopup: "팝업 표시",
                .toNavigate: "탐색",
                .toSelect: "선택",
                .toPin: "고정",
                .notSet: "설정 안 됨",
                .clear: "지우기",
                .searchPlaceholder: "클립보드 검색…",
                .noMatches: "일치 항목 없음",
                .pin: "고정",
                .unpin: "고정 해제",
                .historySettings: "기록",
                .maxHistoryCount: "최대 항목 수",
                .maxHistoryCountHint: "고정된 항목은 이 한도와 무관하게 유지됩니다.",
                .ignoredApps: "무시할 앱",
                .ignoredAppsHint: "이 앱들의 클립보드 활동은 기록되지 않습니다. 비밀번호 관리자는 기본적으로 제외됩니다.",
                .addBundleID: "추가",
                .bundleIDPlaceholder: "번들 식별자 (예: com.example.app)",
                .removeBundleID: "삭제"
            ],

            // Portuguese
            "pt": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Nenhum item",
                .clearHistory: "Limpar Histórico",
                .settings: "Configurações...",
                .quit: "Sair",
                .keyboardShortcuts: "Atalhos de Teclado",
                .shortcutInstructions: "Pressione ⌘⌥ (Cmd+Option) + a tecla para colar desse slot.",
                .resetToDefaults: "Restaurar Padrões",
                .pressAnyKey: "Pressione qualquer tecla...",
                .recording: "Gravando...",
                .clipboard: "Área de Transferência",
                .settingsWindowTitle: "Configurações",
                .keySpace: "Espaço",
                .keyReturn: "Retorno",
                .keyTab: "Tabulação",
                .keyDelete: "Apagar",
                .keyForwardDelete: "Apagar Adiante",
                .paste: "Colar",
                .removeFromHistory: "Remover do Histórico",
                .copiedToClipboard: "Copiado para a área de transferência",
                .iconColor: "Cor do Ícone",
                .colorSystem: "Sistema",
                .colorPurple: "Roxo",
                .colorBlue: "Azul",
                .colorGreen: "Verde",
                .colorOrange: "Laranja",
                .colorPink: "Rosa",
                .colorGradient: "Gradiente",
                .popupShortcut: "Acesso Rápido",
                .showPopup: "Mostrar popup",
                .toNavigate: "para navegar",
                .toSelect: "para selecionar",
                .toPin: "para fixar",
                .notSet: "Não Definido",
                .clear: "Limpar",
                .searchPlaceholder: "Pesquisar área de transferência…",
                .noMatches: "Nenhum resultado",
                .pin: "Fixar",
                .unpin: "Desafixar",
                .historySettings: "Histórico",
                .maxHistoryCount: "Máximo de itens",
                .maxHistoryCountHint: "Itens fixados são mantidos independentemente deste limite.",
                .ignoredApps: "Apps ignorados",
                .ignoredAppsHint: "A atividade da área de transferência destes apps não será registrada. Gerenciadores de senhas são excluídos por padrão.",
                .addBundleID: "Adicionar",
                .bundleIDPlaceholder: "Identificador do pacote (ex. com.example.app)",
                .removeBundleID: "Remover"
            ],

            // Italian
            "it": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Nessun elemento",
                .clearHistory: "Cancella Cronologia",
                .settings: "Impostazioni...",
                .quit: "Esci",
                .keyboardShortcuts: "Scorciatoie da Tastiera",
                .shortcutInstructions: "Premi ⌘⌥ (Cmd+Option) + il tasto per incollare da quello slot.",
                .resetToDefaults: "Ripristina Predefiniti",
                .pressAnyKey: "Premi un tasto...",
                .recording: "Registrazione...",
                .clipboard: "Appunti",
                .settingsWindowTitle: "Impostazioni",
                .keySpace: "Spazio",
                .keyReturn: "Invio",
                .keyTab: "Tabulazione",
                .keyDelete: "Cancella",
                .keyForwardDelete: "Canc. Avanti",
                .paste: "Incolla",
                .removeFromHistory: "Rimuovi dalla Cronologia",
                .copiedToClipboard: "Copiato negli appunti",
                .iconColor: "Colore Icona",
                .colorSystem: "Sistema",
                .colorPurple: "Viola",
                .colorBlue: "Blu",
                .colorGreen: "Verde",
                .colorOrange: "Arancione",
                .colorPink: "Rosa",
                .colorGradient: "Gradiente",
                .popupShortcut: "Accesso Rapido",
                .showPopup: "Mostra popup",
                .toNavigate: "per navigare",
                .toSelect: "per selezionare",
                .toPin: "per fissare",
                .notSet: "Non Impostato",
                .clear: "Cancella",
                .searchPlaceholder: "Cerca negli appunti…",
                .noMatches: "Nessuna corrispondenza",
                .pin: "Fissa",
                .unpin: "Sblocca",
                .historySettings: "Cronologia",
                .maxHistoryCount: "Numero massimo di elementi",
                .maxHistoryCountHint: "Gli elementi fissati vengono mantenuti indipendentemente da questo limite.",
                .ignoredApps: "App ignorate",
                .ignoredAppsHint: "L'attività degli appunti di queste app non verrà registrata. I gestori di password sono esclusi per impostazione predefinita.",
                .addBundleID: "Aggiungi",
                .bundleIDPlaceholder: "Identificatore bundle (es. com.example.app)",
                .removeBundleID: "Rimuovi"
            ],

            // Russian
            "ru": [
                .clipboardHistory: "extendo",
                .noItemsYet: "Нет элементов",
                .clearHistory: "Очистить Историю",
                .settings: "Настройки...",
                .quit: "Выход",
                .keyboardShortcuts: "Сочетания Клавиш",
                .shortcutInstructions: "Нажмите ⌘⌥ (Cmd+Option) + клавишу для вставки из этого слота.",
                .resetToDefaults: "Сбросить",
                .pressAnyKey: "Нажмите любую клавишу...",
                .recording: "Запись...",
                .clipboard: "Буфер",
                .settingsWindowTitle: "Настройки",
                .keySpace: "Пробел",
                .keyReturn: "Ввод",
                .keyTab: "Табуляция",
                .keyDelete: "Удалить",
                .keyForwardDelete: "Удалить Вперёд",
                .paste: "Вставить",
                .removeFromHistory: "Удалить из Истории",
                .copiedToClipboard: "Скопировано в буфер обмена",
                .iconColor: "Цвет Иконки",
                .colorSystem: "Системный",
                .colorPurple: "Фиолетовый",
                .colorBlue: "Синий",
                .colorGreen: "Зелёный",
                .colorOrange: "Оранжевый",
                .colorPink: "Розовый",
                .colorGradient: "Градиент",
                .popupShortcut: "Быстрый Доступ",
                .showPopup: "Показать меню",
                .toNavigate: "для навигации",
                .toSelect: "для выбора",
                .toPin: "закрепить",
                .notSet: "Не Задано",
                .clear: "Очистить",
                .searchPlaceholder: "Поиск в буфере…",
                .noMatches: "Совпадений нет",
                .pin: "Закрепить",
                .unpin: "Открепить",
                .historySettings: "История",
                .maxHistoryCount: "Максимум элементов",
                .maxHistoryCountHint: "Закреплённые элементы сохраняются независимо от этого ограничения.",
                .ignoredApps: "Игнорируемые приложения",
                .ignoredAppsHint: "Активность буфера обмена этих приложений не будет записываться. Менеджеры паролей исключены по умолчанию.",
                .addBundleID: "Добавить",
                .bundleIDPlaceholder: "Идентификатор пакета (напр. com.example.app)",
                .removeBundleID: "Удалить"
            ]
        ]
    }

    /// Language code actually used for lookups: `SettingsManager.languageOverride`
    /// wins when set, even if it names a language with no dictionary here (a
    /// typo, or a language dropped in some future release) — `string(_:)`'s
    /// English fallback below absorbs that case the same way it absorbs a
    /// missing key in a real language, so an invalid override degrades to
    /// English rather than crashing or silently reverting to the system
    /// locale. `nil` (the default) means "follow the system", i.e.
    /// `currentLocale`. Read fresh on every call rather than cached, so a
    /// settings change takes effect on the very next lookup.
    private var resolvedLanguageCode: String {
        SettingsManager.shared.languageOverride ?? currentLocale.language
    }

    /// Get localized string for the effective language (override, else system locale)
    func string(_ key: LocalizedString) -> String {
        // Try exact language match first
        if let langTranslations = translations[resolvedLanguageCode],
           let translation = langTranslations[key] {
            return translation
        }

        // Fall back to English
        return translations["en"]?[key] ?? key.rawValue
    }

    /// Get localized string with format arguments
    func string(_ key: LocalizedString, _ args: CVarArg...) -> String {
        let format = string(key)
        return String(format: format, arguments: args)
    }

    /// Refresh locale (call if system language changes)
    func refreshLocale() {
        currentLocale = LocaleInfo.current()
    }

    /// Get the effective language code (override, else system locale) — see
    /// `resolvedLanguageCode`.
    var currentLanguage: String {
        return resolvedLanguageCode
    }

    /// Get list of supported languages
    var supportedLanguages: [String] {
        return Array(translations.keys).sorted()
    }

    /// Native-name / English-name pairs for every supported language, sorted
    /// by native name — the source the language `Picker` in Settings reads to
    /// build its "System" + per-language row list. `Locale` renders a
    /// language's own name in that language when asked with its own
    /// identifier as the presentation locale (e.g. "Español" for "es"),
    /// falling back to the code itself if `Locale` doesn't recognize it.
    var supportedLanguageDisplayNames: [(code: String, nativeName: String)] {
        supportedLanguages.map { code in
            let presentationLocale = Locale(identifier: code)
            let name = presentationLocale.localizedString(forLanguageCode: code) ?? code
            return (code: code, nativeName: name.isEmpty ? code : name)
        }
    }
}

/// Posted whenever the effective UI language changes — currently only from
/// `SettingsManager.languageOverride`'s `didSet`. `LocalizationManager`
/// itself needs no observer: `string(_:)` re-reads the override on every
/// call, so already-drawn SwiftUI text still needs *something* to prompt a
/// redraw, which is what this notification is for (see `SettingsView`'s
/// `refreshToken` idiom). The popup panel only re-localizes the next time
/// it's shown — see task-3-report.md for why that's acceptable here.
extension Notification.Name {
    static let languageDidChange = Notification.Name("languageDidChange")
}

// Convenience global function for cleaner syntax
func L(_ key: LocalizedString) -> String {
    return LocalizationManager.shared.string(key)
}
