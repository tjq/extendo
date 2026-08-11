#if os(macOS)
import SwiftUI
import Carbon
import CloudKit
import Combine
import UniformTypeIdentifiers

struct SettingsView: View {
    @State private var selectedPane: SettingsPane
    @StateObject private var search = SettingsSearchModel()
    @StateObject private var highlight = SettingsHighlightState()

    /// Bumped on `.languageDidChange` and applied via `.id(_:)` to the
    /// sidebar and the active pane below — forcing SwiftUI to throw away
    /// already-rendered `L()` text and redraw with the new language. Kept
    /// off `selectedPane`/`search` themselves so switching the language
    /// doesn't also snap the user back to whatever pane/query they started
    /// on. Panes lose their own transient `@State` (e.g. a shortcut mid-
    /// recording) on a language switch — an accepted, rare-edge-case cost.
    @State private var languageRefreshToken: Int = 0

    init(initialPane: SettingsPane = .general) {
        _selectedPane = State(initialValue: initialPane)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField(L(.searchSettings), text: $search.query)
                        .textFieldStyle(.plain)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                .padding(8)

                if search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    List(selection: $selectedPane) {
                        ForEach(SettingsPane.allCases, id: \.self) { pane in
                            SidebarRow(pane: pane).tag(pane)
                        }
                    }
                    .listStyle(.sidebar)
                    .id(languageRefreshToken)
                } else if search.results.isEmpty {
                    Spacer()
                    Text(L(.searchNoResults)).foregroundColor(.secondary)
                    Spacer()
                } else {
                    List(search.results) { result in
                        Button {
                            // Ordering is load-bearing: selectedPane must switch before flash()
                            // fires, or the outgoing pane's onChange(of: highlight.scrollTarget)
                            // can consume the scroll target before the destination pane mounts.
                            selectedPane = result.entry.pane
                            highlight.flash(result.entry.id)
                            search.query = ""
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(result.entry.title())
                                Text(result.entry.pane.title)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.sidebar)
                }
            }
            .frame(width: 190)

            Divider()

            Group {
                switch selectedPane {
                case .general: GeneralPane()
                case .appearance: AppearancePane()
                case .sync: SyncPane()
                case .blocklist: BlocklistPane()
                }
            }
            .environmentObject(highlight)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(languageRefreshToken)
        }
        .frame(width: 680, height: 500)
        .onReceive(NotificationCenter.default.publisher(for: .languageDidChange)) { _ in
            languageRefreshToken &+= 1
        }
    }
}

enum SettingsPane: String, Hashable, CaseIterable {
    case general
    case appearance
    case sync
    case blocklist

    var title: String {
        switch self {
        case .general: return L(.paneGeneral)
        case .appearance: return L(.paneAppearance)
        case .sync: return L(.paneSync)
        case .blocklist: return L(.paneBlocklist)
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintbrush.fill"
        case .sync: return "icloud.fill"
        case .blocklist: return "hand.raised.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .general: return .gray
        case .appearance: return .pink
        case .sync: return .blue
        case .blocklist: return .red
        }
    }
}

private struct SidebarRow: View {
    let pane: SettingsPane

    var body: some View {
        Label {
            Text(pane.title)
        } icon: {
            Image(systemName: pane.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(pane.iconColor))
        }
        .padding(.vertical, 1)
    }
}

// MARK: - General pane

private struct GeneralPane: View {
    @ObservedObject private var settingsManager = SettingsManager.shared
    @ObservedObject private var loginItems = LoginItemManager.shared
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @EnvironmentObject private var highlight: SettingsHighlightState
    @State private var isRecordingPopup: Bool = false
    @State private var isRecordingPlainTextPaste: Bool = false
    @State private var localMonitor: Any? = nil
    @State private var showingClearHistoryConfirm: Bool = false
    @State private var importExportError: LocalizedString? = nil
    /// Accessibility trust isn't observable, and granting it happens in
    /// System Settings — so it's sampled here and re-sampled whenever extendo
    /// comes back to the front (i.e. when the user returns from granting it).
    @State private var accessibilityTrusted: Bool = PasteSynthesizer.isTrusted

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: Binding(
                            get: { settingsManager.isMonitoringEnabled },
                            set: { settingsManager.isMonitoringEnabled = $0 }
                        )) {
                            Text(L(.monitoringLabel))
                        }
                        Text(L(.monitoringHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.monitoring")

                    Toggle(L(.launchAtLogin), isOn: $loginItems.launchAtLogin)
                        .settingsSearchAnchor("general.launchAtLogin")

                    Toggle(L(.soundOnCopyLabel), isOn: Binding(
                        get: { settingsManager.playSoundOnCopy },
                        set: { settingsManager.playSoundOnCopy = $0 }
                    ))
                    .settingsSearchAnchor("general.soundOnCopy")

                    Picker(L(.languageLabel), selection: Binding<String?>(
                        get: { settingsManager.languageOverride },
                        set: { settingsManager.languageOverride = $0 }
                    )) {
                        Text(L(.languageSystem)).tag(String?.none)
                        ForEach(LocalizationManager.shared.supportedLanguageDisplayNames, id: \.code) { entry in
                            Text(entry.nativeName).tag(String?.some(entry.code))
                        }
                    }
                    .settingsSearchAnchor("general.language")
                }

                Section(L(.keyboardShortcuts)) {
                    VStack(alignment: .leading, spacing: 4) {
                        PopupShortcutRow(
                            shortcut: settingsManager.popupShortcut,
                            label: L(.showPopup),
                            isRecording: isRecordingPopup,
                            onStartRecording: { startRecordingPopup() },
                            onStopRecording: { stopRecording() },
                            onClear: { settingsManager.clearPopupShortcut() }
                        )
                        if isRecordingPopup {
                            Text(L(.pressAnyKey))
                                .foregroundColor(.orange)
                                .font(.caption)
                        }
                    }
                    .settingsSearchAnchor("general.popupShortcut")

                    VStack(alignment: .leading, spacing: 4) {
                        PopupShortcutRow(
                            shortcut: settingsManager.plainTextPasteShortcut,
                            label: L(.plainTextHotkeyLabel),
                            isRecording: isRecordingPlainTextPaste,
                            onStartRecording: { startRecordingPlainTextPaste() },
                            onStopRecording: { stopRecording() },
                            onClear: { settingsManager.clearPlainTextPasteShortcut() }
                        )
                        if isRecordingPlainTextPaste {
                            Text(L(.pressAnyKey))
                                .foregroundColor(.orange)
                                .font(.caption)
                        }
                    }
                    .settingsSearchAnchor("general.plainTextHotkey")

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L(.pasteSlotsLabel))
                                .frame(width: 100, alignment: .leading)
                            HStack {
                                Text("⌘⌥")
                                    .foregroundColor(.secondary)
                                Text("1–0")
                                    .fontWeight(.medium)
                            }
                            .frame(minWidth: 120)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(6)
                            Spacer()
                        }
                        Text(L(.pasteSlotsHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.numberShortcuts")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L(.popupPositionLabel), selection: Binding(
                            get: { settingsManager.popupScreenPosition },
                            set: { settingsManager.popupScreenPosition = $0 }
                        )) {
                            ForEach(PopupScreenPosition.allCases, id: \.self) { position in
                                Text(position.localizedTitle).tag(position)
                            }
                        }
                        Text(L(.popupPositionHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.popupPosition")

                    Picker(L(.targetDisplayLabel), selection: Binding(
                        get: { settingsManager.popupTargetDisplay },
                        set: { settingsManager.popupTargetDisplay = $0 }
                    )) {
                        ForEach(PopupTargetDisplay.allCases, id: \.self) { display in
                            Text(display.localizedTitle).tag(display)
                        }
                    }
                    .settingsSearchAnchor("general.targetDisplay")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.closeAfterPasteLabel), isOn: Binding(
                            get: { settingsManager.closePopupAfterPaste },
                            set: { settingsManager.closePopupAfterPaste = $0 }
                        ))
                        Text(L(.closeAfterPasteCaption))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.closeAfterPaste")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.fuzzySearchLabel), isOn: Binding(
                            get: { settingsManager.popupFuzzySearch },
                            set: { settingsManager.popupFuzzySearch = $0 }
                        ))
                        Text(L(.fuzzySearchCaption))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.fuzzySearch")
                }

                Section(L(.pastingSection)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.autoPasteLabel), isOn: Binding(
                            get: { settingsManager.autoPasteEnabled },
                            set: {
                                settingsManager.autoPasteEnabled = $0
                                // Trust may have been granted since the pane
                                // was drawn; re-check before deciding whether
                                // to nag about it.
                                accessibilityTrusted = PasteSynthesizer.isTrusted
                            }
                        ))
                        if settingsManager.autoPasteEnabled && !accessibilityTrusted {
                            HStack(spacing: 8) {
                                Text(L(.autoPasteNeedsPermission))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Button(L(.grantAccessibility)) {
                                    PasteSynthesizer.requestPermission()
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .settingsSearchAnchor("general.autoPaste")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.plainTextDefaultLabel), isOn: Binding(
                            get: { settingsManager.pasteAsPlainTextByDefault },
                            set: { settingsManager.pasteAsPlainTextByDefault = $0 }
                        ))
                        Text(L(.plainTextInvertHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.plainTextDefault")

                    Toggle(L(.trimWhitespaceLabel), isOn: Binding(
                        get: { settingsManager.trimWhitespaceOnPaste },
                        set: { settingsManager.trimWhitespaceOnPaste = $0 }
                    ))
                    .settingsSearchAnchor("general.trimWhitespace")

                    Toggle(L(.stripTrackingLabel), isOn: Binding(
                        get: { settingsManager.stripTrackingParamsOnPaste },
                        set: { settingsManager.stripTrackingParamsOnPaste = $0 }
                    ))
                    .settingsSearchAnchor("general.stripTracking")
                }

                Section(L(.captureSection)) {
                    Toggle(L(.captureImagesLabel), isOn: Binding(
                        get: { settingsManager.captureImages },
                        set: { settingsManager.captureImages = $0 }
                    ))
                    .settingsSearchAnchor("general.captureImages")

                    Toggle(L(.captureFilesLabel), isOn: Binding(
                        get: { settingsManager.captureFiles },
                        set: { settingsManager.captureFiles = $0 }
                    ))
                    .settingsSearchAnchor("general.captureFiles")

                    Toggle(L(.captureRichTextLabel), isOn: Binding(
                        get: { settingsManager.captureRichText },
                        set: { settingsManager.captureRichText = $0 }
                    ))
                    .settingsSearchAnchor("general.captureRichText")

                    HStack {
                        Text(L(.maxItemSizeLabel))
                        Spacer()
                        Stepper(
                            value: Binding(
                                get: { settingsManager.maxItemBytes / SettingsManager.bytesPerMegabyte },
                                set: { settingsManager.maxItemBytes = $0 * SettingsManager.bytesPerMegabyte }
                            ),
                            in: SettingsManager.minItemMegabytes...SettingsManager.maxAllowedItemMegabytes,
                            step: 5
                        ) {
                            Text("\(settingsManager.maxItemBytes / SettingsManager.bytesPerMegabyte) MB")
                                .font(.system(.body, design: .monospaced))
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                    .settingsSearchAnchor("general.maxItemSize")
                }

                Section(L(.historySettings)) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L(.maxHistoryCount))
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { settingsManager.maxHistoryCount },
                                    set: { settingsManager.maxHistoryCount = $0 }
                                ),
                                in: SettingsManager.minHistoryCount...SettingsManager.maxAllowedHistoryCount,
                                step: 10
                            ) {
                                Text("\(settingsManager.maxHistoryCount)")
                                    .font(.system(.body, design: .monospaced))
                                    .frame(minWidth: 50, alignment: .trailing)
                            }
                        }
                        Text(L(.maxHistoryCountHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.maxHistory")

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L(.popupPageSize))
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { settingsManager.popupPageSize },
                                    set: { settingsManager.popupPageSize = $0 }
                                ),
                                in: SettingsManager.minPopupPageSize...SettingsManager.maxPopupPageSize,
                                step: 1
                            ) {
                                Text("\(settingsManager.popupPageSize)")
                                    .font(.system(.body, design: .monospaced))
                                    .frame(minWidth: 50, alignment: .trailing)
                            }
                        }
                        Text(L(.popupPageSizeHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.pageSize")

                    Picker(L(.retentionLabel), selection: Binding(
                        get: { settingsManager.historyRetentionPeriod },
                        set: { settingsManager.historyRetentionPeriod = $0 }
                    )) {
                        ForEach(HistoryRetentionPeriod.allCases, id: \.self) { period in
                            Text(period.localizedTitle).tag(period)
                        }
                    }
                    .settingsSearchAnchor("general.retention")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.clearOnQuitLabel), isOn: Binding(
                            get: { settingsManager.clearHistoryOnQuit },
                            set: { settingsManager.clearHistoryOnQuit = $0 }
                        ))
                        Text(L(.clearOnQuitCaption))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.clearOnQuit")

                    Button(L(.clearHistoryNow), role: .destructive) {
                        showingClearHistoryConfirm = true
                    }
                    .confirmationDialog(
                        L(.clearHistoryConfirm),
                        isPresented: $showingClearHistoryConfirm,
                        titleVisibility: .visible
                    ) {
                        Button(L(.clearUnpinnedOnly), role: .destructive) {
                            AppDelegate.shared?.exposedClipboardManager?.clearHistory()
                        }
                        Button(L(.cancel), role: .cancel) {}
                    }
                    .settingsSearchAnchor("general.clearHistory")
                }

                Section(L(.privacySection)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L(.sensitiveLifetimeLabel), selection: Binding(
                            get: { settingsManager.sensitiveItemLifetime },
                            set: { settingsManager.sensitiveItemLifetime = $0 }
                        )) {
                            ForEach(SensitiveItemLifetime.allCases, id: \.self) { lifetime in
                                Text(lifetime.localizedTitle).tag(lifetime)
                            }
                        }
                        Text(L(.sensitiveLifetimeCaption))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.sensitiveLifetime")

                    Toggle(L(.neverCaptureSensitiveLabel), isOn: Binding(
                        get: { settingsManager.neverCaptureSensitive },
                        set: { settingsManager.neverCaptureSensitive = $0 }
                    ))
                    .settingsSearchAnchor("general.neverCaptureSensitive")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L(.pollIntervalLabel))
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { settingsManager.clipboardCheckInterval },
                                    set: { settingsManager.clipboardCheckInterval = $0 }
                                ),
                                in: SettingsManager.minClipboardCheckInterval...SettingsManager.maxClipboardCheckInterval,
                                step: 0.1
                            ) {
                                Text(String(format: "%.1fs", settingsManager.clipboardCheckInterval))
                                    .font(.system(.body, design: .monospaced))
                                    .frame(minWidth: 50, alignment: .trailing)
                            }
                        }
                        Text(L(.pollIntervalHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("general.checkInterval")
                }

                Section {
                    Button(L(.resetToDefaults)) {
                        settingsManager.resetToDefaults()
                    }
                    .settingsSearchAnchor("general.resetDefaults")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Button(L(.exportSettingsLabel)) {
                                exportSettings()
                            }
                            Button(L(.importSettingsLabel)) {
                                importSettings()
                            }
                        }
                        if let importExportError {
                            Text(L(importExportError))
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    .settingsSearchAnchor("general.importExport")
                } header: {
                    Text(L(.importExportSection))
                }

                // Mac App Store and TestFlight copies update through the
                // store, so they never see this section at all — see
                // `UpdateChecker.isMASBuild`.
                if !UpdateChecker.isMASBuild {
                    Section(L(.updatesSection)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(L(.autoUpdateLabel), isOn: Binding(
                                get: { settingsManager.checkForUpdatesAutomatically },
                                set: { settingsManager.checkForUpdatesAutomatically = $0 }
                            ))
                            Text(L(.autoUpdateCaption))
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack {
                                Button(L(.checkNowLabel)) {
                                    updateChecker.check()
                                }
                                .disabled(updateChecker.status == .checking)
                                updateStatusView
                            }
                        }
                        .settingsSearchAnchor("general.updates")
                    }
                }
            }
            .formStyle(.grouped)
            .onDisappear { stopRecording() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                accessibilityTrusted = PasteSynthesizer.isTrusted
            }
            .onChange(of: highlight.scrollTarget) { _, target in
                guard let target else { return }
                scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                highlight.scrollTarget = nil
            }
            .onAppear {
                accessibilityTrusted = PasteSynthesizer.isTrusted
                // The pane may have just been switched to by a search hit, in
                // which case scrollTarget was set before this pane existed.
                if let target = highlight.scrollTarget {
                    DispatchQueue.main.async {
                        scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                        highlight.scrollTarget = nil
                    }
                }
            }
        }
    }

    /// The one place an update-check result ever surfaces — no alerts, no
    /// notifications. `.idle` renders nothing, so the row is just the button
    /// until something has actually been checked.
    @ViewBuilder
    private var updateStatusView: some View {
        switch updateChecker.status {
        case .idle:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .upToDate:
            Text(L(.upToDateStatus))
                .font(.caption)
                .foregroundColor(.secondary)
        case .available(let version, let url):
            Link(LocalizationManager.shared.string(.updateAvailableStatus, version), destination: url)
                .font(.caption)
        case .failed:
            Text(L(.updateCheckFailed))
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func startRecordingPopup() {
        stopRecording()
        isRecordingPopup = true
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = Int64(event.keyCode)
            let keyName = keyNameFromEvent(event)
            DispatchQueue.main.async {
                self.settingsManager.updatePopupShortcut(keyCode: keyCode, keyName: keyName)
                self.stopRecording()
            }
            return nil
        }
    }

    /// Rejected (colliding) key codes are silently discarded — the row just
    /// falls back to showing "Not Set" or its previous value — same as the
    /// popup row makes no attempt to validate what the user pressed.
    private func startRecordingPlainTextPaste() {
        stopRecording()
        isRecordingPlainTextPaste = true
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = Int64(event.keyCode)
            let keyName = keyNameFromEvent(event)
            DispatchQueue.main.async {
                self.settingsManager.updatePlainTextPasteShortcut(keyCode: keyCode, keyName: keyName)
                self.stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        isRecordingPopup = false
        isRecordingPlainTextPaste = false
    }

    /// Writes `SettingsManager.exportSettings()` to a user-chosen file,
    /// showing the inline `exportFailed` message if the write fails (e.g. an
    /// unwritable destination). Cancelling the panel (`url == nil`) is not an
    /// error — it just leaves any previous `importExportError` on screen from
    /// an earlier import or export.
    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "extendo-settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try settingsManager.exportSettings().write(to: url)
            importExportError = nil
        } catch {
            importExportError = .exportFailed
        }
    }

    /// Reads a user-chosen file and applies it via
    /// `SettingsManager.importSettings(from:)`, showing the inline
    /// `importFailed` message (idiom shared with `BlocklistPane`'s
    /// content-pattern row) when the file can't be read or doesn't parse as
    /// a settings export. A successful import clears any earlier error.
    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), settingsManager.importSettings(from: data) else {
            importExportError = .importFailed
            return
        }
        importExportError = nil
    }
}

// MARK: - Appearance pane

// Internal (not private) so the render smoke tests can snapshot the pane.
struct AppearancePane: View {
    @ObservedObject private var settingsManager = SettingsManager.shared
    @EnvironmentObject private var highlight: SettingsHighlightState
    @Environment(\.colorScheme) private var colorScheme

    private var theme: PopupTheme { .current() }

    /// True when the chosen text color fails WCAG AA against the popup
    /// backdrop (normal or selected rows). The color is still used — this
    /// only drives the visibility warning.
    private var textOverrideHasLowContrast: Bool {
        guard let contrast = theme.textOverrideContrast(
            isDarkAppearance: (theme.forcedColorScheme ?? colorScheme) == .dark
        ) else { return false }
        return contrast < PopupTheme.minReadableContrast
    }

    /// Editing the color implies the user wants to see it — switch to the
    /// Custom Color style so the change is visible immediately.
    private var customColorBinding: Binding<Color> {
        Binding(
            get: { theme.customColor },
            set: { newColor in
                if let hex = PopupTheme.hexString(from: newColor) {
                    settingsManager.popupCustomColorHex = hex
                }
                settingsManager.popupThemePreset = .custom
            }
        )
    }

    private var highlightColorBinding: Binding<Color> {
        Binding(
            get: { theme.selectionColor },
            set: { newColor in
                if let hex = PopupTheme.hexString(from: newColor, includeAlpha: true) {
                    settingsManager.popupHighlightColorHex = hex
                }
            }
        )
    }

    private var textColorBinding: Binding<Color> {
        Binding(
            get: { theme.textColor ?? Color(nsColor: .labelColor) },
            set: { newColor in
                if let hex = PopupTheme.hexString(from: newColor) {
                    settingsManager.popupTextColorHex = hex
                }
            }
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section(L(.appearancePreview)) {
                    AppearancePreview(theme: theme)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 8)
                        .settingsSearchAnchor("appearance.preview")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L(.appearancePopupStyle), selection: Binding(
                            get: { settingsManager.popupThemePreset },
                            set: { settingsManager.popupThemePreset = $0 }
                        )) {
                            ForEach(PopupThemePreset.allCases, id: \.self) { preset in
                                Text(preset.localizedTitle).tag(preset)
                            }
                        }
                        Text(L(.appearancePopupStyleHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if settingsManager.popupThemePreset == .liquidGlass {
                            Text(L(.appearanceLiquidGlassNote))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .settingsSearchAnchor("appearance.theme")

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 0) {
                            colorColumn(
                                label: L(.appearanceCustomColor),
                                binding: customColorBinding,
                                supportsOpacity: false,
                                isOverridden: false,
                                onReset: {}
                            )
                            .settingsSearchAnchor("appearance.customColor")
                            colorColumn(
                                label: L(.appearanceHighlightColor),
                                binding: highlightColorBinding,
                                supportsOpacity: true,
                                isOverridden: settingsManager.popupHighlightColorHex != nil,
                                onReset: { settingsManager.popupHighlightColorHex = nil }
                            )
                            .settingsSearchAnchor("appearance.highlightColor")
                            colorColumn(
                                label: L(.appearanceTextColor),
                                binding: textColorBinding,
                                supportsOpacity: false,
                                isOverridden: settingsManager.popupTextColorHex != nil,
                                showsWarning: textOverrideHasLowContrast,
                                onReset: { settingsManager.popupTextColorHex = nil }
                            )
                            .settingsSearchAnchor("appearance.textColor")
                        }
                        if textOverrideHasLowContrast {
                            Label(L(.appearanceLowContrastWarning), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }

                    Toggle(L(.appearanceRoundedCorners), isOn: Binding(
                        get: { settingsManager.popupRoundedCorners },
                        set: { settingsManager.popupRoundedCorners = $0 }
                    ))
                    .settingsSearchAnchor("appearance.corners")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.appearanceShowRichText), isOn: Binding(
                            get: { settingsManager.popupShowsRichText },
                            set: { settingsManager.popupShowsRichText = $0 }
                        ))
                        Text(L(.appearanceShowRichTextHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.richText")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.appearanceShowSourceIcons), isOn: Binding(
                            get: { settingsManager.popupShowsSourceIcons },
                            set: { settingsManager.popupShowsSourceIcons = $0 }
                        ))
                        Text(L(.appearanceShowSourceIconsHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.sourceIcons")

                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L(.appearanceTitleLines), selection: Binding(
                            get: { settingsManager.popupTitleLineLimit },
                            set: { settingsManager.popupTitleLineLimit = $0 }
                        )) {
                            ForEach(
                                SettingsManager.minPopupTitleLineLimit...SettingsManager.maxPopupTitleLineLimit,
                                id: \.self
                            ) { lines in
                                Text("\(lines)").tag(lines)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(L(.appearanceTitleLinesHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.titleLines")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.appearanceShowTimestamps), isOn: Binding(
                            get: { settingsManager.popupShowsTimestamps },
                            set: { settingsManager.popupShowsTimestamps = $0 }
                        ))
                        Text(L(.appearanceShowTimestampsHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.timestamps")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.appearanceShowHintChips), isOn: Binding(
                            get: { settingsManager.popupShowsHintChips },
                            set: { settingsManager.popupShowsHintChips = $0 }
                        ))
                        Text(L(.appearanceShowHintChipsHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.hintChips")

                    VStack(alignment: .leading, spacing: 4) {
                        sizeStepper(
                            label: L(.appearanceTextSize),
                            value: Binding(
                                get: { settingsManager.popupFontSize },
                                set: { settingsManager.popupFontSize = $0 }
                            ),
                            range: SettingsManager.minPopupFontSize...SettingsManager.maxPopupFontSize
                        )
                        .settingsSearchAnchor("appearance.fontSize")
                        sizeStepper(
                            label: L(.appearanceIconSize),
                            value: Binding(
                                get: { settingsManager.popupIconSize },
                                set: { settingsManager.popupIconSize = $0 }
                            ),
                            range: SettingsManager.minPopupIconSize...SettingsManager.maxPopupIconSize
                        )
                        .settingsSearchAnchor("appearance.iconSize")
                        Text(L(.appearanceSizesHint))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section(L(.menuBarSection)) {
                    Picker(L(.menuBarIconLabel), selection: Binding(
                        get: { settingsManager.menuBarIconStyle },
                        set: { settingsManager.menuBarIconStyle = $0 }
                    )) {
                        ForEach(MenuBarIconStyle.allCases, id: \.self) { style in
                            if style == .clipboard {
                                // The real status item uses a custom-drawn
                                // stretched "e" glyph here, not an SF Symbol —
                                // approximate it so the swatch matches what
                                // actually shows in the menu bar.
                                Text("e")
                                    .font(.system(size: 15, weight: .bold, design: .default))
                                    .frame(width: 18)
                                    .tag(style)
                            } else {
                                Image(systemName: style.symbolName).tag(style)
                            }
                        }
                    }
                    .settingsSearchAnchor("appearance.menuBarIcon")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L(.hideIconLabel), isOn: Binding(
                            get: { settingsManager.hideMenuBarIcon },
                            set: { settingsManager.hideMenuBarIcon = $0 }
                        ))
                        Text(L(.hideIconCaption))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("appearance.hideMenuBarIcon")
                }
            }
            .formStyle(.grouped)
            .onChange(of: highlight.scrollTarget) { _, target in
                guard let target else { return }
                scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                highlight.scrollTarget = nil
            }
            .onAppear {
                // The pane may have just been switched to by a search hit, in
                // which case scrollTarget was set before this pane existed.
                if let target = highlight.scrollTarget {
                    DispatchQueue.main.async {
                        scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                        highlight.scrollTarget = nil
                    }
                }
            }
        }
    }

    private func sizeStepper(
        label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        HStack {
            Text(label)
            Spacer()
            Stepper(value: value, in: range, step: 1) {
                Text("\(Int(value.wrappedValue)) pt")
                    .font(.system(.body, design: .monospaced))
                    .frame(minWidth: 50, alignment: .trailing)
            }
        }
    }

    /// One label-above-swatch column of the color row. A fixed-height slot
    /// under the picker holds the "Use default" reset so the row doesn't
    /// jump when an override appears.
    private func colorColumn(
        label: String,
        binding: Binding<Color>,
        supportsOpacity: Bool,
        isOverridden: Bool,
        showsWarning: Bool = false,
        onReset: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.secondary)
                if showsWarning {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                        .help(L(.appearanceLowContrastWarning))
                }
            }
            CustomColorPicker(color: binding, supportsOpacity: supportsOpacity)
            Group {
                if isOverridden {
                    Button(L(.appearanceUseDefault), action: onReset)
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text(" ").font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Non-interactive miniature of the popup so style changes are visible
/// without summoning the real panel. Internal (not private) so the render
/// smoke tests can snapshot each preset.
struct AppearancePreview: View {
    let theme: PopupTheme
    @Environment(\.colorScheme) private var systemColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text(L(.searchPlaceholder))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            ForEach(Self.rows) { row in
                previewRow(row)
            }

            if theme.showsHintChips {
                Divider()
                footer
            }
        }
        .padding(.bottom, 4)
        .frame(width: 320)
        .background(PopupThemeBackground(theme: theme))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.borderColor, lineWidth: theme.borderWidth)
        )
        .environment(\.colorScheme, theme.forcedColorScheme ?? systemColorScheme)
    }

    private struct PreviewRow: Identifiable {
        let id: Int
        let icon: String
        let text: String
        let source: String
        let stats: String
        let age: String
        let selected: Bool
    }

    /// The middle row is deliberately long enough to wrap past one line, so
    /// changing "Preview lines" visibly changes the preview.
    private static let rows: [PreviewRow] = [
        PreviewRow(
            id: 0, icon: "pin.fill", text: "https://github.com/openai/whisper",
            source: "Safari", stats: "33 chars", age: "2m ago", selected: true
        ),
        PreviewRow(
            id: 1, icon: "text.alignleft",
            text: "func calculateTotal(_ items: [Item]) -> Decimal {\n    items.reduce(0) { $0 + $1.price }\n}",
            source: "Xcode", stats: "14 words", age: "1h ago", selected: false
        ),
        PreviewRow(
            id: 2, icon: "text.alignleft", text: "Meeting notes: Q4 planning",
            source: "Notes", stats: "4 words", age: "1d ago", selected: false
        ),
    ]

    private func previewRow(_ row: PreviewRow) -> some View {
        let isDark = (theme.forcedColorScheme ?? systemColorScheme) == .dark
        // Assembled through the same helper the real row uses, so the
        // timestamp toggle drops the same component here and an empty result
        // collapses the line the same way.
        let meta = PopupItemMeta.metaLine(
            [row.source, row.stats] + (theme.showsTimestamps ? [row.age] : [])
        )
        // Single-line mode flattens newlines exactly like `ClipboardItemRow`.
        let text = theme.titleLineLimit > 1
            ? row.text
            : row.text.replacingOccurrences(of: "\n", with: " ")
        return HStack(alignment: .top, spacing: 8) {
            if theme.showsSourceIcons {
                Image(systemName: row.icon)
                    .font(.system(size: theme.iconSize * 0.5))
                    .foregroundColor(row.selected ? .accentColor : .secondary)
                    .frame(width: theme.iconSize * 0.7)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(size: theme.itemFontSize))
                    .foregroundColor(theme.resolvedTextColor(isSelected: row.selected, isDarkAppearance: isDark))
                    .lineLimit(theme.titleLineLimit)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: theme.metaFontSize, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(row.selected ? theme.selectionColor : Color.clear)
    }

    /// Mirrors the popup's hint row — including its fit discipline. The
    /// preview is a fixed 320pt wide and `HintChip` is `.fixedSize`, so an
    /// unguarded row would overflow and be clipped on both edges in a longer
    /// locale, exactly as the real footer used to.
    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            hintRow(showsLabels: true)
            hintRow(showsLabels: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func hintRow(showsLabels: Bool) -> some View {
        HStack(spacing: 10) {
            HintChip(symbol: "↑↓", text: showsLabels ? L(.toNavigate) : nil)
            HintChip(symbol: "↵", text: showsLabels ? L(.toSelect) : nil)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Sync pane

private struct SyncPane: View {
    @ObservedObject private var settingsManager = SettingsManager.shared
    @EnvironmentObject private var highlight: SettingsHighlightState
    @State private var accountStatus: CKAccountStatus?
    @State private var accountStatusError: Bool = false
    @State private var pendingUploads: Int = 0
    @State private var pendingTombstones: Int = 0
    @State private var lastSyncedAt: Date?
    @State private var containerID: String = "(unknown)"
    @State private var refreshToken: Int = 0

    @State private var e2eeError: String? = nil

    @State private var showingWipeConfirm: Bool = false
    @State private var isWiping: Bool = false
    @State private var wipeError: String? = nil

    private let refreshTimer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: Binding(
                            get: { settingsManager.isCloudSyncEnabled },
                            set: { settingsManager.isCloudSyncEnabled = $0 }
                        )) {
                            Text("Sync clipboard history to iCloud")
                        }
                        Text("Items are end-to-end encrypted with a 256-bit key that lives only on devices you've paired — CloudKit only ever sees ciphertext. Text and rich text only in this version; images and files stay local. If you lose every paired device, the encrypted history is unrecoverable.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("sync.enable")

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: Binding(
                            get: { settingsManager.syncSensitiveItems },
                            set: { settingsManager.syncSensitiveItems = $0 }
                        )) {
                            Text("Also sync items that look sensitive")
                        }
                        .disabled(!settingsManager.isCloudSyncEnabled)
                        Text("By default, items that match patterns like credit cards, API keys, JWTs, or one-time codes stay on this Mac. Turn this on if you'd rather have everything synced.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .settingsSearchAnchor("sync.sensitive")
                }

                if settingsManager.isCloudSyncEnabled {
                    Section("End-to-end encryption") {
                        e2eeSection
                            .settingsSearchAnchor("sync.e2ee")
                    }
                }

                Section("Status") {
                    statusSection
                        .id(refreshToken)
                        .settingsSearchAnchor("sync.status")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Button(role: .destructive) {
                            showingWipeConfirm = true
                        } label: {
                            if isWiping {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Wipe iCloud history…")
                            }
                        }
                        .disabled(isWiping)
                        Text("Deletes the ClipboardHistory zone in your iCloud private database and clears the local sync state. Other devices will lose synced history on their next refresh.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if let wipeError {
                            Text(wipeError)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    .confirmationDialog(
                        "Wipe iCloud clipboard history?",
                        isPresented: $showingWipeConfirm,
                        titleVisibility: .visible
                    ) {
                        Button("Wipe iCloud history", role: .destructive) {
                            Task { await performWipe() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Removes every synced clipboard record from iCloud. Local history on this Mac stays unless you also choose 'Clear all' from the menu bar.")
                    }
                    .settingsSearchAnchor("sync.wipeHistory")
                }
            }
            .formStyle(.grouped)
            .onReceive(refreshTimer) { _ in refreshStatus() }
            .onChange(of: highlight.scrollTarget) { _, target in
                guard let target else { return }
                scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                highlight.scrollTarget = nil
            }
            .onAppear {
                refreshStatus()
                // The pane may have just been switched to by a search hit, in
                // which case scrollTarget was set before this pane existed.
                if let target = highlight.scrollTarget {
                    DispatchQueue.main.async {
                        scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                        highlight.scrollTarget = nil
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var e2eeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fingerprint = settingsManager.e2eeKeyFingerprint {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Key fingerprint:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(fingerprint)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    Button("Pair a device…") {
                        openPairingWindow()
                    }
                    .controlSize(.regular)
                    Text("Generates a one-time 6-digit code so a new iPhone (or another Mac) can read your synced clipboard. Compare the fingerprint above against the one shown on the other device after pairing.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                Text("Setting up the encryption key…")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if let error = e2eeError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private func openPairingWindow() {
        do {
            guard let key = try CryptoVault.loadPrimaryKey() else {
                // Shouldn't happen — ensureE2EEKey runs on sync-enable —
                // but recover defensively by generating one now.
                let key = try CryptoVault.generateAndStorePrimaryKey()
                settingsManager.e2eeKeyFingerprint = CryptoVault.fingerprint(of: key)
                AppDelegate.shared?.exposedCloudSyncEngine?.reloadPrimaryKey()
                AppDelegate.shared?.showPairingWindow(primaryKey: key)
                return
            }
            AppDelegate.shared?.showPairingWindow(primaryKey: key)
            e2eeError = nil
        } catch {
            e2eeError = "Couldn't open pairing window: \(error)"
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("iCloud").foregroundColor(.secondary)
                Text(accountStatusLabel)
                    .foregroundColor(accountStatusColor)
            }
            GridRow {
                Text("Container").foregroundColor(.secondary)
                Text(containerID)
                    .font(.system(.caption, design: .monospaced))
            }
            GridRow {
                Text("Pending upload").foregroundColor(.secondary)
                Text("\(pendingUploads)")
            }
            GridRow {
                Text("Pending delete").foregroundColor(.secondary)
                Text("\(pendingTombstones)")
            }
            GridRow {
                Text("Last sync").foregroundColor(.secondary)
                Text(lastSyncLabel)
            }
        }
        .font(.system(.body, design: .default))
    }

    private var accountStatusLabel: String {
        if accountStatusError { return "Error querying iCloud (see Console)" }
        guard let status = accountStatus else { return "Checking…" }
        switch status {
        case .available: return "Available"
        case .noAccount: return "Not signed into iCloud"
        case .restricted: return "Restricted by parental controls or MDM"
        case .temporarilyUnavailable: return "Temporarily unavailable"
        case .couldNotDetermine: return "Could not determine"
        @unknown default: return "Unknown"
        }
    }

    private var accountStatusColor: Color {
        if accountStatusError { return .red }
        guard let status = accountStatus else { return .secondary }
        switch status {
        case .available: return .green
        default: return .orange
        }
    }

    private var lastSyncLabel: String {
        guard let date = lastSyncedAt else { return "Never" }
        let relative = RelativeDateTimeFormatter()
        relative.unitsStyle = .abbreviated
        return relative.localizedString(for: date, relativeTo: Date())
    }

    private func refreshStatus() {
        guard let appDelegate = AppDelegate.shared,
              let engine = appDelegate.exposedCloudSyncEngine else { return }
        pendingUploads = engine.pendingUploadCount
        pendingTombstones = engine.pendingTombstoneCount
        lastSyncedAt = engine.lastSyncedAt
        containerID = engine.containerIdentifier
        Task { @MainActor in
            if let status = await engine.accountStatus() {
                self.accountStatus = status
                self.accountStatusError = false
            } else {
                self.accountStatusError = true
            }
            self.refreshToken &+= 1
        }
    }

    @MainActor
    private func performWipe() async {
        guard let appDelegate = AppDelegate.shared,
              let engine = appDelegate.exposedCloudSyncEngine else {
            wipeError = "Cloud sync engine unavailable."
            return
        }
        isWiping = true
        wipeError = nil
        defer { isWiping = false }
        do {
            try await engine.wipeAllRecords()
        } catch {
            wipeError = "Wipe failed: \(error.localizedDescription)"
        }
    }
}

// MARK: - Blocklist pane

private struct BlocklistPane: View {
    @ObservedObject private var settingsManager = SettingsManager.shared
    @EnvironmentObject private var highlight: SettingsHighlightState
    @State private var newBundleID: String = ""
    @State private var newContentPattern: String = ""
    @State private var contentPatternError: LocalizedString?

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    Text(L(.ignoredAppsHint))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        TextField(L(.bundleIDPlaceholder), text: $newBundleID)
                            .textFieldStyle(.roundedBorder)
                        Button(L(.addBundleID)) {
                            settingsManager.addIgnoredBundleIdentifier(newBundleID)
                            newBundleID = ""
                        }
                        .disabled(newBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .settingsSearchAnchor("blocklist.apps")
                } header: {
                    Text(L(.ignoredApps))
                }

                if !settingsManager.ignoredBundleIdentifiers.isEmpty {
                    Section {
                        ForEach(Array(settingsManager.ignoredBundleIdentifiers).sorted(), id: \.self) { bundleID in
                            HStack {
                                Text(bundleID)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button(L(.removeBundleID)) {
                                    settingsManager.removeIgnoredBundleIdentifier(bundleID)
                                }
                                .buttonStyle(.plain)
                                .font(.caption)
                                .foregroundColor(.red)
                            }
                        }
                    }
                }

                Section {
                    Text(L(.contentPatternsCaption))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        TextField(L(.contentPatternAddPlaceholder), text: $newContentPattern)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: newContentPattern) { _, _ in
                                contentPatternError = nil
                            }
                        Button(L(.addBundleID)) {
                            let result = settingsManager.addIgnoredContentPattern(newContentPattern)
                            if result == .added {
                                newContentPattern = ""
                            }
                            contentPatternError = contentPatternErrorMessage(for: result)
                        }
                        .disabled(newContentPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .settingsSearchAnchor("blocklist.contentPatterns")

                    if let contentPatternError {
                        Text(L(contentPatternError))
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                } header: {
                    Text(L(.contentPatternsSection))
                }

                if !settingsManager.ignoredContentPatterns.isEmpty {
                    Section {
                        ForEach(settingsManager.ignoredContentPatterns, id: \.self) { pattern in
                            HStack {
                                Text(pattern)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button(L(.removeBundleID)) {
                                    settingsManager.removeIgnoredContentPattern(pattern)
                                }
                                .buttonStyle(.plain)
                                .font(.caption)
                                .foregroundColor(.red)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: highlight.scrollTarget) { _, target in
                guard let target else { return }
                scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                highlight.scrollTarget = nil
            }
            .onAppear {
                // The pane may have just been switched to by a search hit, in
                // which case scrollTarget was set before this pane existed.
                if let target = highlight.scrollTarget {
                    DispatchQueue.main.async {
                        scrollToSearchHit(proxy, target, unanimated: highlight.scrollsWithoutAnimation)
                        highlight.scrollTarget = nil
                    }
                }
            }
        }
    }
}

/// Maps a `SettingsManager.addIgnoredContentPattern` outcome to the message
/// `BlocklistPane` shows below the add row, or `nil` for no message.
/// `.empty` has no message of its own — the Add button stays disabled while
/// the field is empty, so this case is defensive (a `paste`-and-submit race,
/// say) rather than a path the UI normally exercises. Extracted as a plain,
/// non-private function (rather than inlined in the view) so the
/// error/no-error decision is directly testable without rendering SwiftUI.
func contentPatternErrorMessage(for result: PatternAddResult) -> LocalizedString? {
    switch result {
    case .added, .empty:
        return nil
    case .duplicate:
        return .contentPatternDuplicate
    case .invalid:
        return .contentPatternInvalid
    }
}

// MARK: - Shared shortcut helpers (used by GeneralPane's popup recorder)

private func keyNameFromEvent(_ event: NSEvent) -> String {
    if let chars = event.charactersIgnoringModifiers, !chars.isEmpty {
        let char = chars.uppercased()
        if char.unicodeScalars.first?.isASCII == true && char.first?.isLetter == true || char.first?.isNumber == true {
            return char
        }
    }
    return keyNameFromKeyCode(Int64(event.keyCode))
}

private func keyNameFromKeyCode(_ keyCode: Int64) -> String {
    let keyNames: [Int64: String] = [
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5",
        22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E",
        3: "F", 5: "G", 4: "H", 34: "I", 38: "J",
        40: "K", 37: "L", 46: "M", 45: "N", 31: "O",
        35: "P", 12: "Q", 15: "R", 1: "S", 17: "T",
        32: "U", 9: "V", 13: "W", 7: "X", 16: "Y",
        6: "Z",
        122: "F1", 120: "F2", 99: "F3", 118: "F4",
        96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        49: L(.keySpace), 36: L(.keyReturn), 48: L(.keyTab),
        51: L(.keyDelete), 117: L(.keyForwardDelete),
        123: "←", 124: "→", 125: "↓", 126: "↑",
        27: "-", 24: "=", 33: "[", 30: "]",
        41: ";", 39: "'", 43: ",", 47: ".",
        44: "/", 42: "\\", 50: "`"
    ]
    return keyNames[keyCode] ?? "Key \(keyCode)"
}

struct PopupShortcutRow: View {
    let shortcut: KeyboardShortcut?
    let label: String
    let isRecording: Bool
    let onStartRecording: () -> Void
    let onStopRecording: () -> Void
    let onClear: () -> Void

    var body: some View {
        HStack {
            Text(label)
                .frame(width: 100, alignment: .leading)

            Button(action: {
                if isRecording {
                    onStopRecording()
                } else {
                    onStartRecording()
                }
            }) {
                HStack {
                    Text("⌘⌥")
                        .foregroundColor(.secondary)
                    Text(displayText)
                        .fontWeight(isRecording ? .regular : .medium)
                }
                .frame(minWidth: 120)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isRecording ? Color.orange.opacity(0.2) : Color.secondary.opacity(0.1))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isRecording ? Color.orange : Color.clear, lineWidth: 2)
                )
            }
            .buttonStyle(.plain)

            if shortcut != nil && !isRecording {
                Button(L(.clear)) {
                    onClear()
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .font(.caption)
            }

            Spacer()
        }
    }

    private var displayText: String {
        if isRecording {
            return L(.recording)
        }
        if let shortcut = shortcut {
            return shortcut.keyName
        }
        return L(.notSet)
    }
}

class SettingsWindowController: NSWindowController {
    convenience init() {
        let hostingController = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: hostingController)
        window.title = L(.settingsWindowTitle)
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 680, height: 500))
        window.center()

        self.init(window: window)
    }

    func showWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Previews

#Preview("Settings Window") {
    SettingsView()
}

// MARK: - Settings search highlight state

/// Marks a settings row as a search-navigation target: gives it a stable
/// scroll ID and a brief accent flash when it's the active search hit.
private struct SettingsSearchAnchor: ViewModifier {
    @EnvironmentObject private var highlight: SettingsHighlightState
    let anchorID: String

    func body(content: Content) -> some View {
        content
            .id(anchorID)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(highlight.highlightedID == anchorID ? 0.22 : 0))
            )
            .animation(.easeOut(duration: 0.35), value: highlight.highlightedID)
    }
}

extension View {
    /// Registers this row as the scroll/flash target for the matching
    /// `SettingsSearchIndex` entry. The ID must match the entry's `id`.
    func settingsSearchAnchor(_ id: String) -> some View {
        modifier(SettingsSearchAnchor(anchorID: id))
    }
}

/// Scrolls a pane to a chosen search hit. Animated for the user; instant when
/// the caller opts out.
///
/// The opt-out exists only for `SettingsSearchRenderSmokeTests`, which drives
/// this from an offscreen `NSWindow`. SwiftUI's animation clock is display
/// driven, so on a machine whose display has slept (long headless CI/automation
/// sessions) the animation never advances a single frame — the scroll is not
/// slow, it is frozen at its starting offset indefinitely, and no amount of
/// waiting brings the target row above the fold. Committing the scroll
/// unanimated lets that test assert the scroll *happened* without depending on
/// the host's display state. Never set outside tests.
@MainActor
private func scrollToSearchHit(
    _ proxy: ScrollViewProxy,
    _ target: String,
    unanimated: Bool
) {
    if unanimated {
        proxy.scrollTo(target, anchor: .center)
    } else {
        withAnimation { proxy.scrollTo(target, anchor: .center) }
    }
}

/// Shared between the search results list and the panes: which row to
/// scroll to and flash after a search hit is chosen.
final class SettingsHighlightState: ObservableObject {
    @Published var highlightedID: String?
    @Published var scrollTarget: String?

    /// Test-only: commit search-hit scrolls without animation. See
    /// `scrollToSearchHit(_:_:unanimated:)` for why the smoke tests need it.
    var scrollsWithoutAnimation = false

    func flash(_ id: String) {
        scrollTarget = id
        highlightedID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.highlightedID == id { self?.highlightedID = nil }
        }
    }
}
#endif // os(macOS)
