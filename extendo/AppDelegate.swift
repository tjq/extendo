#if os(macOS)
import Cocoa
import SwiftUI
import CryptoKit

class AppDelegate: NSObject, NSApplicationDelegate {
    /// CloudKit container identifier. Must match the value enabled in the
    /// Apple Developer portal and listed in `extendo.entitlements`.
    private static let cloudContainerIdentifier = "iCloud.com.tjq.extendo"

    /// Direct handle to the live AppDelegate. `NSApp.delegate as? AppDelegate`
    /// is unreliable under `@NSApplicationDelegateAdaptor` + the SwiftUI
    /// `Settings` scene — it intermittently returns nil, breaking any
    /// settings-pane code that tried to reach back into managers. Populated in
    /// `applicationDidFinishLaunching`.
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem!
    private var clipboardManager: ClipboardManager!
    private var hotkeyManager: HotkeyManager!
    private var cloudSyncEngine: CloudSyncEngine?
    private var cloudSyncObserver: NSObjectProtocol?

    /// Read-only handle to the live clipboard manager. Exposed so the Pins
    /// settings pane can list and unpin items without us having to wire up a
    /// full publisher / dependency-injection scheme.
    var exposedClipboardManager: ClipboardManager? { clipboardManager }

    /// Read-only handle to the cloud sync engine for the Settings pane.
    var exposedCloudSyncEngine: CloudSyncEngine? { cloudSyncEngine }
    private var popupController: ClipboardPopupController!
    private var settingsWindowController: SettingsWindowController?

    /// Retained reference to the E2EE pairing window so it doesn't dealloc
    /// the moment its presenter goes out of scope. Cleared when the user
    /// closes the window.
    private var pairingWindowController: PairingWindowController?

    /// Make sure the E2EE primary key exists whenever iCloud sync is on.
    /// Called at launch and whenever the sync toggle flips. The Mac is the
    /// only device that generates a primary key — iOS only ever receives
    /// one via pairing, so this is macOS-only and lives here.
    func ensureE2EEKey() {
        guard SettingsManager.shared.isCloudSyncEnabled else { return }
        do {
            if try CryptoVault.loadPrimaryKey() == nil {
                let key = try CryptoVault.generateAndStorePrimaryKey()
                let fingerprint = CryptoVault.fingerprint(of: key)
                SettingsManager.shared.e2eeKeyFingerprint = fingerprint
                cloudSyncEngine?.reloadPrimaryKey()
                NSLog("[extendo] generated E2EE primary key (fingerprint=\(fingerprint))")
            } else if SettingsManager.shared.e2eeKeyFingerprint == nil,
                      let key = try CryptoVault.loadPrimaryKey() {
                // Key existed but our UI mirror lost track of it (e.g.,
                // UserDefaults was cleared but the Keychain row survived).
                SettingsManager.shared.e2eeKeyFingerprint = CryptoVault.fingerprint(of: key)
            }
        } catch {
            NSLog("[extendo] ensureE2EEKey failed: \(error)")
        }
    }

    /// Open (or front) the E2EE pairing window for a given primary key.
    /// Settings pane calls this rather than building the window itself so
    /// AppDelegate can own the strong reference.
    func showPairingWindow(primaryKey: SymmetricKey) {
        guard let engine = cloudSyncEngine else {
            NSLog("[extendo pair] showPairingWindow: no engine available")
            return
        }
        if let existing = pairingWindowController {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = PairingWindowController(engine: engine, primaryKey: primaryKey)
        pairingWindowController = controller
        // Clear our retained ref when the window closes so a future
        // "Pair a device…" tap can spin up a fresh controller.
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: controller.window,
            queue: .main
        ) { [weak self] _ in
            self?.pairingWindowController = nil
        }
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    private(set) var isScreenshotMode: Bool = false
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self

        LoginItemManager.shared.refreshFromSystem()

        #if DEBUG
        // Check for screenshot mode
        if CommandLine.arguments.contains("--screenshot-mode") {
            isScreenshotMode = true
        }
        #endif

        // Create status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = createStatusBarIcon()
            // Wire up a custom action: left-click opens the custom popup
            // panel, right-click shows the classic menu, Option-click is the
            // "Skip next copy" shortcut.
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Initialize managers
        clipboardManager = ClipboardManager()

        #if DEBUG
        if isScreenshotMode {
            setupScreenshotMode()
        }
        #endif

        popupController = ClipboardPopupController(
            clipboardManager: clipboardManager,
            blobDirectory: clipboardManager.blobDirectory
        )
        // Header actions for the menu-bar-anchored popup (gear / trash / power).
        popupController.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        popupController.onClearAll = { [weak self] in
            self?.clearAllWithConfirmation()
        }
        popupController.onQuit = {
            NSApplication.shared.terminate(nil)
        }
        hotkeyManager = HotkeyManager(clipboardManager: clipboardManager, onShowPopup: { [weak self] in
            self?.popupController.toggle()
        })

        configureCloudSync()

        // Listen for clipboard changes to update menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardDidChange),
            name: .clipboardDidChange,
            object: nil
        )

        // Listen for shortcut changes to update menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(shortcutsDidChange),
            name: .shortcutsDidChange,
            object: nil
        )

        // Listen for monitoring state changes to refresh icon + menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(monitoringStateDidChange),
            name: .monitoringStateDidChange,
            object: nil
        )

        // Listen for menu bar icon style / visibility changes.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(menuBarIconSettingDidChange),
            name: .menuBarIconDidChange,
            object: nil
        )

        // Listen for clipboard item set to provide visual feedback
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipboardItemWasSet(_:)),
            name: .clipboardItemSet,
            object: nil
        )

        refreshStatusItemIcon()

        // Register for silent CloudKit push notifications. The actual
        // subscription is created lazily by the engine on bootstrap; here we
        // just opt the process in so APNs is willing to deliver pushes.
        // Skipped on unentitled builds, where there is no sync to wake up.
        if CloudSyncEngine.isCloudKitEntitled {
            NSApplication.shared.registerForRemoteNotifications()
        }

        // Opt-in (default off), at most once a day, and silent: the result
        // only ever appears in Settings > Updates. Returns immediately on Mac
        // App Store builds, and under XCTest. See `UpdateChecker`.
        UpdateChecker.runLaunchCheck()
    }

    /// Escape hatch for `hideMenuBarIcon`: with the status item hidden there
    /// is no click target to reach Settings from, so relaunching extendo
    /// while it's already running (Finder, Spotlight, Dock) reopens Settings
    /// instead of doing nothing. The hotkey-summoned popup keeps working
    /// regardless of icon visibility.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Opt-in privacy backstop: drop the unpinned history on this Mac.
        // Pinned items are the user's deliberate keeps, so they survive — the
        // toggle's caption says so. Local-only: the sync engine's flush is
        // debounced onto a queue that won't outlive this call.
        if SettingsManager.shared.clearHistoryOnQuit {
            clipboardManager?.clearHistory(propagatesToSync: false)
        }
    }

    // MARK: - Remote notifications (CloudKit silent push)

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        guard let engine = cloudSyncEngine else { return }
        Task { await engine.handleRemoteNotification() }
    }

    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // We don't use the device token directly — CloudKit owns the channel —
        // but logging confirms APNs registration succeeded.
        NSLog("[extendo sync] APNs registered (\(deviceToken.count) bytes)")
    }

    func application(_ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NSLog("[extendo sync] APNs registration failed: \(error)")
    }

    // MARK: - Cloud sync

    private func configureCloudSync() {
        // Bail out before touching CloudKit on builds without the iCloud
        // entitlement — `CKContainer(identifier:)` traps rather than throwing,
        // so this check is the only way to survive. Leaves `cloudSyncEngine`
        // nil, which every consumer already handles via `guard let`.
        guard CloudSyncEngine.isCloudKitEntitled else {
            NSLog("[extendo sync] CloudKit entitlement absent — running without cloud sync.")
            return
        }

        let storageDir = ClipboardManager.defaultStorageDirectory()
        let syncStateURL = storageDir?.appendingPathComponent("sync-state.json")
        let store = SyncStateStore(fileURL: syncStateURL)

        let engine = CloudSyncEngine(
            containerIdentifier: Self.cloudContainerIdentifier,
            stateStore: store
        )

        // Wire callbacks — engine -> manager (apply remote changes) and
        // manager -> engine (look up items by ID for upload encoding).
        engine.onApplyRemoteUpsert = { [weak self] item in
            DispatchQueue.main.async {
                self?.clipboardManager.applyRemoteUpsert(item)
            }
        }
        engine.onApplyRemoteDelete = { [weak self] itemID in
            DispatchQueue.main.async {
                self?.clipboardManager.applyRemoteDelete(itemID: itemID)
            }
        }
        engine.onProvideItem = { [weak self] itemID in
            self?.clipboardManager.item(withID: itemID)
        }

        clipboardManager.syncEngine = engine
        cloudSyncEngine = engine

        cloudSyncObserver = NotificationCenter.default.addObserver(
            forName: .cloudSyncStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshCloudSyncRunningState()
        }

        refreshCloudSyncRunningState()
    }

    private func refreshCloudSyncRunningState() {
        guard let engine = cloudSyncEngine else { return }
        if SettingsManager.shared.isCloudSyncEnabled {
            // Make sure we have an E2EE primary key before the engine starts
            // uploading — if not, the encoder would fall back to plain.
            ensureE2EEKey()
            engine.start()
        } else {
            engine.stop()
        }
    }

    @objc private func clipboardDidChange() {
        // No menu rebuild here — the menu is built on demand in
        // statusItemClicked, so it always reflects the latest state.
    }

    @objc private func shortcutsDidChange() {
        // Same: menu is rebuilt on click.
    }

    @objc private func monitoringStateDidChange() {
        refreshStatusItemIcon()
    }

    @objc private func menuBarIconSettingDidChange() {
        refreshStatusItemIcon()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        // Header
        let headerItem = NSMenuItem(title: L(.clipboardHistory), action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(NSMenuItem.separator())

        // Clipboard history items
        let history = clipboardManager.history
        let items = clipboardManager.items
        let shortcuts = SettingsManager.shared.shortcuts
        let menuDisplayLimit = shortcuts.count

        if history.isEmpty {
            let emptyItem = NSMenuItem(title: L(.noItemsYet), action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            let displayed = history.prefix(menuDisplayLimit)
            for (index, item) in displayed.enumerated() {
                let title = truncateString(item, maxLength: 50)
                let keyName = index < shortcuts.count ? shortcuts[index].keyName : "\(index + 1)"
                let pinPrefix = (index < items.count && items[index].isPinned) ? "📌 " : ""

                let menuItem = NSMenuItem(
                    title: "⌘⌥\(keyName): \(pinPrefix)\(title)",
                    action: nil,
                    keyEquivalent: ""
                )
                // Hover preview: show the full untruncated text in a tooltip.
                menuItem.toolTip = item

                let submenu = NSMenu()

                let removeMenuItem = NSMenuItem(
                    title: L(.removeFromHistory),
                    action: #selector(removeItem(_:)),
                    keyEquivalent: ""
                )
                removeMenuItem.tag = index
                removeMenuItem.target = self
                submenu.addItem(removeMenuItem)

                if index < items.count {
                    let pinTitle = items[index].isPinned ? L(.unpin) : L(.pin)
                    let pinMenuItem = NSMenuItem(
                        title: pinTitle,
                        action: #selector(togglePinForItem(_:)),
                        keyEquivalent: ""
                    )
                    pinMenuItem.tag = index
                    pinMenuItem.target = self
                    submenu.addItem(pinMenuItem)
                }

                menuItem.submenu = submenu
                menu.addItem(menuItem)
            }

            if history.count > menuDisplayLimit {
                let overflowItem = NSMenuItem(
                    title: "… +\(history.count - menuDisplayLimit) more",
                    action: nil,
                    keyEquivalent: ""
                )
                overflowItem.isEnabled = false
                menu.addItem(overflowItem)
            }
        }

        menu.addItem(NSMenuItem.separator())

        // Skip-next-copy and monitoring toggles
        let skipNextCopyItem = NSMenuItem(
            title: L(.skipNextCopy),
            action: #selector(skipNextCopy),
            keyEquivalent: ""
        )
        skipNextCopyItem.target = self
        skipNextCopyItem.toolTip = L(.skipNextCopyHint)
        if clipboardManager.isIgnoringNextCopy {
            skipNextCopyItem.state = .on
        }
        menu.addItem(skipNextCopyItem)

        let monitoringItem = NSMenuItem(
            title: SettingsManager.shared.isMonitoringEnabled
                ? L(.pauseMonitoring)
                : L(.resumeMonitoring),
            action: #selector(toggleMonitoring),
            keyEquivalent: ""
        )
        monitoringItem.target = self
        menu.addItem(monitoringItem)

        menu.addItem(NSMenuItem.separator())

        // Clear submenu — separates "drop unpinned" from the destructive
        // "wipe everything including pinned" command.
        let clearItem = NSMenuItem(title: L(.clearHistory), action: nil, keyEquivalent: "")
        let clearSubmenu = NSMenu()

        let clearUnpinnedItem = NSMenuItem(
            title: L(.clearUnpinnedOnly),
            action: #selector(clearUnpinned),
            keyEquivalent: ""
        )
        clearUnpinnedItem.target = self
        clearSubmenu.addItem(clearUnpinnedItem)

        let clearAllItem = NSMenuItem(
            title: L(.clearEverything),
            action: #selector(clearAllWithConfirmation),
            keyEquivalent: ""
        )
        clearAllItem.target = self
        clearSubmenu.addItem(clearAllItem)

        clearItem.submenu = clearSubmenu
        menu.addItem(clearItem)

        menu.addItem(NSMenuItem.separator())

        // Settings
        let settingsItem = NSMenuItem(title: L(.settings), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        // Quit
        let quitItem = NSMenuItem(title: L(.quit), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let flags = event?.modifierFlags ?? []

        // Option-click on the menu icon → "Skip next copy" without opening the
        // menu, so users can dump a one-off password without it being recorded.
        if event?.type == .leftMouseUp,
           flags.contains(.option),
           !flags.contains(.control) {
            clipboardManager.ignoreNextCopy()
            flashStatusItemIcon()
            return
        }

        // Right-click / Control-click: the classic menu, which keeps the
        // utility actions (skip next copy, pause monitoring, clear, …)
        // reachable. Setting the menu *and then* sending a click is the
        // canonical way to show an NSMenu from a status item that has a
        // custom action.
        if event?.type == .rightMouseUp || flags.contains(.control) {
            let menu = buildMenu()
            statusItem.menu = menu
            sender.performClick(nil)
            statusItem.menu = nil
            return
        }

        // Left-click: the custom popup panel, anchored under the icon.
        popupController.toggle(anchoredTo: sender)
    }

    private func truncateString(_ string: String, maxLength: Int) -> String {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")

        if trimmed.count <= maxLength {
            return trimmed
        }
        return String(trimmed.prefix(maxLength)) + "..."
    }

    @objc private func removeItem(_ sender: NSMenuItem) {
        let index = sender.tag
        clipboardManager.removeItem(at: index)
    }

    @objc private func togglePinForItem(_ sender: NSMenuItem) {
        let index = sender.tag
        clipboardManager.togglePin(at: index)
    }

    @objc private func clearUnpinned() {
        clipboardManager.clearHistory()
    }

    @objc private func clearAllWithConfirmation() {
        let alert = NSAlert()
        alert.messageText = L(.clearEverythingConfirmTitle)
        alert.informativeText = L(.clearEverythingConfirmBody)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L(.clearEverythingConfirmButton))
        alert.addButton(withTitle: L(.cancel))
        // Default button (return) cancels — destructive action shouldn't be
        // the easy default.
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            clipboardManager.clearAll()
        }
    }

    @objc private func skipNextCopy() {
        clipboardManager.ignoreNextCopy()
        flashStatusItemIcon()
    }

    @objc private func toggleMonitoring() {
        SettingsManager.shared.isMonitoringEnabled.toggle()
    }

    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.showWindow()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    private func refreshStatusItemIcon() {
        statusItem.isVisible = !SettingsManager.shared.hideMenuBarIcon
        guard let button = statusItem.button else { return }
        button.image = statusBarIcon(for: SettingsManager.shared.menuBarIconStyle)
        // Dim when paused so users can see at a glance that we're not
        // capturing copies.
        button.alphaValue = SettingsManager.shared.isMonitoringEnabled ? 1.0 : 0.4
    }

    /// Renders the status item's icon for a given style. `.clipboard` keeps
    /// the app's custom drawn "e" glyph; every other style is a template SF
    /// Symbol so it tints correctly in light/dark and menu-bar-tinted modes.
    private func statusBarIcon(for style: MenuBarIconStyle) -> NSImage? {
        guard style != .clipboard else { return createStatusBarIcon() }
        let image = NSImage(systemSymbolName: style.symbolName, accessibilityDescription: L(.clipboardHistory))
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        let configured = image?.withSymbolConfiguration(config)
        configured?.isTemplate = true
        return configured
    }

    private func createStatusBarIcon() -> NSImage? {
        // Create a stretched white "e" for the status bar
        let size = NSSize(width: 22, height: 22)

        let image = NSImage(size: size, flipped: false) { rect in
            // Draw "e" using system font (bigger)
            let font = NSFont.systemFont(ofSize: 22, weight: .bold)
            let text = "e"

            // Create attributed string with white color
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black  // Will become white as template
            ]
            let attrString = NSAttributedString(string: text, attributes: attributes)
            let textSize = attrString.size()

            // Stretch horizontally (1.5x)
            let stretchedWidth = textSize.width * 1.5

            // Center in the icon (with slight upward adjustment for visual centering)
            let x = (rect.width - stretchedWidth) / 2
            let y = (rect.height - textSize.height) / 2 + 2

            // Draw stretched text using transform
            let context = NSGraphicsContext.current!.cgContext
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.scaleBy(x: 1.5, y: 1.0)
            attrString.draw(at: .zero)
            context.restoreGState()

            return true
        }

        image.isTemplate = true  // Makes it white in menu bar, adapts to light/dark
        return image
    }

    @objc private func clipboardItemWasSet(_ notification: Notification) {
        flashStatusItemIcon()
    }

    private func flashStatusItemIcon() {
        // Flash the menu bar icon to confirm clipboard was set or that the
        // skip-next-copy request was registered.
        guard let button = statusItem.button else { return }

        // Store original image
        let originalImage = button.image

        // Create highlighted version
        let highlightImage = createHighlightedStatusBarIcon()

        // Flash: show highlight briefly, then restore
        button.image = highlightImage
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            button.image = originalImage
            // Make sure the dim state is reapplied if monitoring is paused.
            self?.refreshStatusItemIcon()
        }
    }

    private func createHighlightedStatusBarIcon() -> NSImage? {
        // Create a filled/inverted version of the "e" icon for visual feedback
        let size = NSSize(width: 22, height: 22)

        let image = NSImage(size: size, flipped: false) { rect in
            // Draw filled background circle
            let circlePath = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
            NSColor.black.setFill()
            circlePath.fill()

            // Draw "e" in white (inverted)
            let font = NSFont.systemFont(ofSize: 18, weight: .bold)
            let text = "e"

            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white
            ]
            let attrString = NSAttributedString(string: text, attributes: attributes)
            let textSize = attrString.size()

            let stretchedWidth = textSize.width * 1.5
            let x = (rect.width - stretchedWidth) / 2
            let y = (rect.height - textSize.height) / 2 + 2

            let context = NSGraphicsContext.current!.cgContext
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.scaleBy(x: 1.5, y: 1.0)
            attrString.draw(at: .zero)
            context.restoreGState()

            return true
        }

        image.isTemplate = true
        return image
    }

    #if DEBUG
    private func setupScreenshotMode() {
        // Stop clipboard polling to prevent interference
        clipboardManager.stopPolling()

        // Pre-populate with sample data
        let sampleData = [
            "https://github.com/openai/whisper",
            "func calculateTotal(_ items: [Item]) -> Decimal",
            "Meeting notes: Q4 planning - discuss roadmap priorities",
            "ssh-rsa AAAAB3NzaC1yc2EAAAADAQAB...",
            "SELECT * FROM users WHERE created_at > '2024-01-01'"
        ]
        clipboardManager.setHistory(sampleData)
    }

    func showPopupForScreenshot() {
        popupController.show()
    }

    func hidePopup() {
        popupController.hide()
    }

    func showSettingsForScreenshot() {
        openSettings()
    }

    func getStatusItem() -> NSStatusItem? {
        return statusItem
    }
    #endif
}

#endif // os(macOS)
