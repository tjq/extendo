#if os(macOS)
import Cocoa
import SwiftUI
import Carbon

class ClipboardPopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: ClipboardPopupView.width, height: 320),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )

        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }
}

class ClipboardPopupController {
    private var panel: ClipboardPopupPanel?
    private var hostingView: NSHostingView<ClipboardPopupView>?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private weak var clipboardManager: ClipboardManager?
    private let blobDirectory: URL?

    /// Header actions surfaced in the popup's top bar when it's opened from
    /// the menu bar. Wired up by AppDelegate; nil = the header stays hidden.
    var onOpenSettings: (() -> Void)?
    var onClearAll: (() -> Void)?
    var onQuit: (() -> Void)?

    private var selectedIndex: Int = 0
    private var searchQuery: String = ""
    private var filteredIndices: [Int] = []
    private var isVisible: Bool = false
    private var previousApp: NSRunningApplication?

    /// Status bar button the panel is anchored to (menu bar click), or nil
    /// when summoned by the hotkey (positioned at the mouse).
    private weak var anchorButton: NSStatusBarButton?
    /// Arrow x-offset in the panel's coordinates, derived from the anchor.
    private var arrowMidX: CGFloat?
    /// Screen holding the front window of the app the popup was summoned
    /// over, resolved once per `show()`. nil whenever it doesn't apply — the
    /// target-display setting is `.mouseDisplay`, the popup is menu-bar
    /// anchored, or that app has no locatable on-screen window — and the
    /// pointer's screen is used instead.
    ///
    /// Resolved once rather than on demand because the lookup is a
    /// CGWindowList sweep and `availableListHeight()` runs from
    /// `updateView()`, i.e. on every keystroke; caching also stops the popup
    /// hopping displays mid-search if the front window moves underneath it.
    private var activeAppScreen: NSScreen?
    /// Guards the delayed steps of the paste chain against a second pick
    /// landing mid-flight — see `PasteChainToken`.
    private var pasteChain = PasteChainToken()

    init(clipboardManager: ClipboardManager, blobDirectory: URL? = nil) {
        self.clipboardManager = clipboardManager
        self.blobDirectory = blobDirectory
    }

    func toggle(anchoredTo button: NSStatusBarButton? = nil) {
        if isVisible {
            hide()
        } else {
            show(anchoredTo: button)
        }
    }

    func show(anchoredTo button: NSStatusBarButton? = nil) {
        guard clipboardManager != nil else { return }

        selectedIndex = 0
        searchQuery = ""
        anchorButton = button
        arrowMidX = nil
        recomputeFilter()

        previousApp = NSWorkspace.shared.frontmostApplication
        activeAppScreen = (button == nil && SettingsManager.shared.popupTargetDisplay == .activeAppDisplay)
            ? resolveActiveAppScreen()
            : nil

        if panel == nil {
            panel = ClipboardPopupPanel()
        }

        guard let panel = panel else { return }

        updateView()
        positionPanel()

        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        isVisible = true

        setupEventMonitors()
    }

    func hide(restoreFocus: Bool = true) {
        panel?.orderOut(nil)
        isVisible = false
        anchorButton = nil
        arrowMidX = nil
        activeAppScreen = nil
        removeEventMonitors()

        if restoreFocus, let app = previousApp {
            app.activate(options: [])
        }
        previousApp = nil
    }

    // MARK: - Filtered indices

    private func recomputeFilter() {
        guard let manager = clipboardManager else { filteredIndices = []; return }
        let all = manager.items
        if searchQuery.isEmpty {
            filteredIndices = Array(all.indices)
        } else {
            // Fuzzy mode only broadens *matching* — it does not rank by
            // score. `filteredIndices` stays in history order either way, so
            // pagination and ↑/↓ selection remain stable.
            let fuzzy = SettingsManager.shared.popupFuzzySearch
            filteredIndices = all.indices.filter { idx in
                PopupSearchFilter.matches(query: searchQuery, candidate: all[idx].searchableText, fuzzy: fuzzy)
            }
        }
        if selectedIndex >= filteredIndices.count {
            selectedIndex = max(0, filteredIndices.count - 1)
        }
        if filteredIndices.isEmpty {
            selectedIndex = 0
        }
    }

    private var filteredItems: [ClipboardItem] {
        guard let manager = clipboardManager else { return [] }
        return filteredIndices.compactMap { manager.items.indices.contains($0) ? manager.items[$0] : nil }
    }

    // MARK: - Paging
    //
    // `selectedIndex` stays global (into the filtered list); the page is
    // derived from it. That way ↑/↓ cross page boundaries naturally and ←/→
    // just jump the selection by a whole page.

    private var pageSize: Int { SettingsManager.shared.popupPageSize }

    private var pageCount: Int {
        PopupPagination.pageCount(itemCount: filteredIndices.count, pageSize: pageSize)
    }

    private var currentPage: Int {
        PopupPagination.page(forSelection: selectedIndex, pageSize: pageSize)
    }

    private func movePage(by delta: Int) {
        let next = PopupPagination.selection(
            movingFrom: selectedIndex,
            byPages: delta,
            itemCount: filteredIndices.count,
            pageSize: pageSize
        )
        if next != selectedIndex {
            selectedIndex = next
            updateView()
        }
    }

    // MARK: - View

    private func updateView() {
        guard let panel = panel else { return }

        let items = filteredItems
        let pageRange = PopupPagination.pageRange(page: currentPage, itemCount: items.count, pageSize: pageSize)
        let pageStart = pageRange.lowerBound
        // Header actions only show for the menu-bar-anchored popup. Each one
        // dismisses the panel first (without bouncing focus back to the
        // previous app) so alerts/windows they open become key cleanly.
        let anchored = anchorButton != nil
        let view = ClipboardPopupView(
            items: Array(items[pageRange]),
            selectedIndex: selectedIndex - pageStart,
            searchQuery: searchQuery,
            blobDirectory: blobDirectory,
            onSearchChange: { [weak self] q in
                self?.searchQuery = q
                self?.recomputeFilter()
                self?.updateView()
            },
            onSelect: { [weak self] index in
                self?.selectVisibleItem(at: pageStart + index)
            },
            onTogglePin: { [weak self] index in
                self?.togglePinForVisibleItem(at: pageStart + index)
            },
            currentPage: currentPage,
            pageCount: pageCount,
            totalItemCount: items.count,
            onPageChange: { [weak self] delta in
                self?.movePage(by: delta)
            },
            historyCount: anchored ? clipboardManager?.items.count : nil,
            onOpenSettings: (anchored && onOpenSettings != nil) ? { [weak self] in
                self?.hide(restoreFocus: false)
                self?.onOpenSettings?()
            } : nil,
            onClearUnpinned: anchored ? { [weak self] in
                self?.clipboardManager?.clearHistory()
                self?.recomputeFilter()
                self?.updateView()
            } : nil,
            onClearAll: (anchored && onClearAll != nil) ? { [weak self] in
                self?.hide(restoreFocus: false)
                self?.onClearAll?()
            } : nil,
            onQuit: (anchored && onQuit != nil) ? { [weak self] in
                self?.onQuit?()
            } : nil,
            arrowMidX: arrowMidX,
            maxListHeight: availableListHeight()
        )

        if hostingView == nil {
            hostingView = NSHostingView(rootView: view)
            panel.contentView = hostingView
        } else {
            hostingView?.rootView = view
        }

        hostingView?.invalidateIntrinsicContentSize()
        if let size = hostingView?.fittingSize {
            panel.setContentSize(size)
        }

        // Content height changes (the arrow padding on first show, search
        // narrowing, paging) move the top edge; an anchored panel must stay
        // glued to the menu bar and a corner-pinned panel to its corner, so
        // re-derive the origin after every content change. Mouse-placed
        // panels keep their origin — re-deriving would make them chase the
        // pointer while the user types.
        if anchored || SettingsManager.shared.popupScreenPosition != .mouse {
            positionPanel()
        }
    }

    /// How tall the popup's item list may grow: the target screen's visible
    /// height minus an allowance for the popup chrome (header, search field,
    /// footer, arrow notch). A full page shows without scrolling; the list
    /// only scrolls again when a large page size meets a short screen.
    /// Deliberately conservative — `positionPanelUnderStatusItem` doesn't
    /// clamp the panel's bottom edge, so the allowance is what keeps an
    /// anchored panel on screen.
    private func availableListHeight() -> CGFloat {
        let screen: NSScreen?
        if let buttonWindow = anchorButton?.window {
            screen = buttonWindow.screen ?? NSScreen.main
        } else {
            screen = hotkeyTargetScreen()
        }
        guard let visibleHeight = screen?.visibleFrame.height else {
            return ClipboardPopupView.defaultMaxListHeight
        }
        let chromeAllowance: CGFloat = 130
        return max(240, visibleHeight - chromeAllowance)
    }

    // MARK: - Target display

    /// The screen the hotkey-summoned popup belongs on, per the
    /// `popupTargetDisplay` setting. Both the placement and the height
    /// allowance resolve their screen through here, so they can never
    /// disagree and size the panel for one display while putting it on
    /// another.
    private func hotkeyTargetScreen() -> NSScreen? {
        if let screen = activeAppScreen { return screen }
        return NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
    }

    /// The screen holding the front window of the app the popup is being
    /// summoned over, or nil if that can't be determined (no on-screen
    /// window, or the window sits on no screen).
    ///
    /// Only correct while called from `show()`, before `NSApp.activate` —
    /// after that `frontmostApplication` is extendo itself. `previousApp` is
    /// preferred anyway since `show()` has just captured it.
    private func resolveActiveAppScreen() -> NSScreen? {
        guard let pid = (previousApp ?? NSWorkspace.shared.frontmostApplication)?.processIdentifier,
              let primaryMaxY = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements],
                  kCGNullWindowID
              ) as? [[String: Any]] else {
            return nil
        }

        let screenFrames = NSScreen.screens.map { $0.frame }

        // The list comes back front-to-back, so the first window that belongs
        // to the app *and* lands on a screen is its front window. Layer 0 is
        // the normal window level — skipping everything else keeps a status
        // item or a floating palette from standing in for the real window.
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let boundsDict = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  let index = PopupScreenPlacement.screenIndex(
                      forWindowBounds: bounds,
                      screenFrames: screenFrames,
                      primaryScreenMaxY: primaryMaxY
                  ) else {
                continue
            }
            return NSScreen.screens[index]
        }
        return nil
    }

    // MARK: - Positioning

    private func positionPanel() {
        guard let panel = panel else { return }

        if let button = anchorButton, let buttonWindow = button.window {
            positionPanelUnderStatusItem(panel, buttonWindow: buttonWindow)
        } else {
            positionPanelFloating(panel)
        }
    }

    /// Menu bar mode: centered under the status item, top edge against the
    /// menu bar, with the bubble arrow pointing at the icon.
    private func positionPanelUnderStatusItem(_ panel: ClipboardPopupPanel, buttonWindow: NSWindow) {
        let panelSize = panel.frame.size
        let buttonFrame = buttonWindow.frame
        let iconMidX = buttonFrame.midX

        let targetScreen = buttonWindow.screen ?? NSScreen.main
        guard let screen = targetScreen else { return }
        let visibleFrame = screen.visibleFrame

        var x = iconMidX - panelSize.width / 2
        x = min(x, visibleFrame.maxX - panelSize.width - 8)
        x = max(x, visibleFrame.minX + 8)
        let y = buttonFrame.minY - panelSize.height

        panel.setFrameOrigin(NSPoint(x: x, y: y))

        // Arrow tracks the icon even when the panel got clamped at a screen
        // edge. Only push a new root view when the offset actually moved —
        // this runs from updateView and must not recurse forever.
        let newArrowMidX = iconMidX - x
        if arrowMidX == nil || abs((arrowMidX ?? 0) - newArrowMidX) > 0.5 {
            arrowMidX = newArrowMidX
            updateView()
        }
    }

    /// Hotkey mode: placed per the "popup position" setting — near the mouse
    /// pointer (default) or pinned to a corner of the target screen, always
    /// clamped to that screen's visible frame. Which screen is the target is
    /// the "show popup on" setting's business (`hotkeyTargetScreen`); when it
    /// isn't the pointer's screen, mouse mode's clamping is what pulls the
    /// panel back onto it.
    private func positionPanelFloating(_ panel: ClipboardPopupPanel) {
        let anchor = NSEvent.mouseLocation
        guard let screen = hotkeyTargetScreen() else { return }

        let origin = PopupScreenPlacement.origin(
            position: SettingsManager.shared.popupScreenPosition,
            panelSize: panel.frame.size,
            visibleFrame: screen.visibleFrame,
            mouseLocation: anchor
        )
        panel.setFrameOrigin(origin)
    }

    // MARK: - Event monitors

    private func setupEventMonitors() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if self?.handleKeyEvent(event) == true {
                return nil
            }
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleGlobalClick(event)
        }
    }

    private func removeEventMonitors() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
    }

    /// Returns true to consume the event (prevent it reaching the text field).
    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard isVisible else { return false }

        let keyCode = event.keyCode
        let flags = event.modifierFlags

        switch Int(keyCode) {
        case 126: // Up arrow
            moveSelection(by: -1)
            return true
        case 125: // Down arrow
            moveSelection(by: 1)
            return true
        case 123, 124: // Left / Right arrow — page through history
            // Only bare arrows page, and only when there is more than one
            // page. Modified arrows (⇧ selection, ⌥ word-jump, ⌘ line
            // start/end) and the single-page case stay with the search field
            // so text editing keeps working.
            let hasModifier = !flags.intersection([.command, .option, .shift, .control]).isEmpty
            if hasModifier || pageCount <= 1 {
                return false
            }
            movePage(by: Int(keyCode) == 123 ? -1 : 1)
            return true
        case 36: // Return
            // Option+Shift+Enter pastes the item as plain text (strips RTF/HTML).
            let plain = flags.contains(.option) && flags.contains(.shift)
            selectVisibleItem(at: selectedIndex, asPlainText: plain)
            return true
        case 53: // Escape
            if !searchQuery.isEmpty {
                searchQuery = ""
                recomputeFilter()
                updateView()
            } else {
                hide()
            }
            return true
        case 51, 117: // Delete (backspace) / Forward delete
            // Cmd+Delete removes the selected item from history. Bare Delete
            // is left alone so the search field still does normal editing.
            if flags.contains(.command) {
                removeVisibleItem(at: selectedIndex)
                return true
            }
            return false
        case 35: // P (for Option+P pinning)
            if flags.contains(.option) && !flags.contains(.command) {
                togglePinForVisibleItem(at: selectedIndex)
                return true
            }
            return false
        default:
            break
        }

        // Cmd+digit: select item by position on the *visible page* (1-9, 0 = 10),
        // matching what the user is looking at.
        if flags.contains(.command) {
            if let idx = digitIndex(forKeyCode: Int(keyCode)), idx < pageSize {
                let plain = flags.contains(.option) && flags.contains(.shift)
                selectVisibleItem(at: currentPage * pageSize + idx, asPlainText: plain)
                return true
            }
        }

        return false
    }

    private func digitIndex(forKeyCode keyCode: Int) -> Int? {
        // keyCodes for digit row: 1=18, 2=19, 3=20, 4=21, 5=23, 6=22, 7=26, 8=28, 9=25, 0=29
        switch keyCode {
        case 18: return 0
        case 19: return 1
        case 20: return 2
        case 21: return 3
        case 23: return 4
        case 22: return 5
        case 26: return 6
        case 28: return 7
        case 25: return 8
        case 29: return 9
        default: return nil
        }
    }

    private func moveSelection(by delta: Int) {
        let count = filteredIndices.count
        guard count > 0 else { return }
        let next = max(0, min(count - 1, selectedIndex + delta))
        if next != selectedIndex {
            selectedIndex = next
            updateView()
        }
    }

    private func handleGlobalClick(_ event: NSEvent) {
        guard isVisible, let panel = panel else { return }
        let panelFrame = panel.frame
        let screenLocation = NSEvent.mouseLocation
        if !panelFrame.contains(screenLocation) {
            hide()
        }
    }

    // MARK: - Actions on items (the visible/filtered list)

    /// `asPlainText: true` means a caller asked for plain text by name
    /// (⌥⇧↩, ⌥⇧⌘-digit). Everything else — the plain-text default and the
    /// bare ⌥ inversion — is resolved here, so a mouse click gets the same
    /// treatment as the keyboard paths.
    private func selectVisibleItem(at visibleIndex: Int, asPlainText: Bool = false) {
        guard let manager = clipboardManager,
              visibleIndex >= 0 && visibleIndex < filteredIndices.count else {
            hide()
            return
        }

        let actualIndex = filteredIndices[visibleIndex]

        // Read the modifiers before hiding: `hide()` bounces focus, and the
        // asyncAfter blocks below run long after ⌥ has been released. The
        // item's kind is read here too — pasting as plain text writes a
        // label for anything that isn't text, so the standing default has to
        // know what it's about to flatten.
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        let kind = manager.items.indices.contains(actualIndex)
            ? manager.items[actualIndex].kind
            : ClipboardItem.Kind.other
        let plainText = PasteSynthesizer.resolvePlainText(
            explicit: asPlainText,
            defaultOn: SettingsManager.shared.pasteAsPlainTextByDefault,
            optionHeld: optionHeld,
            kind: kind
        )

        let appToActivate = previousApp

        // Supersede any chain still in flight from an earlier pick. In
        // keep-open mode the panel stays clickable while its own paste is
        // still working through its delays, so a fast second click would
        // otherwise interleave the two chains — see `PasteChainToken`.
        let token = pasteChain.begin()

        // "Close popup after pasting" off means the panel survives the paste
        // so the next item is one click away; `previousApp` is deliberately
        // left set, so the *next* selection can activate the same app again.
        let keepOpen = !SettingsManager.shared.closePopupAfterPaste

        // Whether a ⌘V is actually going to be typed — decided up front
        // because it's the only reason to hand focus to the other app at
        // all. Untrusted posts are dropped silently, so an untrusted app
        // just leaves the item on the clipboard for a manual paste.
        let willSynthesizePaste = SettingsManager.shared.autoPasteEnabled && PasteSynthesizer.isTrusted

        if !keepOpen {
            hide(restoreFocus: false)
        } else if !willSynthesizePaste {
            // Nothing is going to be typed into the other app, so there's
            // nothing to hand focus over for: stage the clipboard and let the
            // popup keep the keyboard. Otherwise every pick in this mode
            // would flash the user out of the popup and straight back into
            // it. Focus returns to their app when they dismiss the popup.
            manager.pasteItem(at: actualIndex, asPlainText: plainText)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard self?.pasteChain.isCurrent(token) == true else { return }
            appToActivate?.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard self?.pasteChain.isCurrent(token) == true else { return }
                // The clipboard is loaded and the previous app is frontmost
                // again — press ⌘V for the user.
                manager.pasteItem(at: actualIndex, asPlainText: plainText)
                if willSynthesizePaste {
                    PasteSynthesizer.synthesizeCmdV()
                }
                if keepOpen {
                    // Delay is for the ⌘V above: it's a posted CGEvent, and
                    // pulling activation back before the target app has taken
                    // it off its queue would paste into the popup's own search
                    // field instead.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                        guard self?.pasteChain.isCurrent(token) == true else { return }
                        self?.reclaimKeyFocus()
                    }
                }
            }
        }
    }

    /// Gives key focus back to a popup that stayed open through a paste.
    ///
    /// Without this the panel would still be on screen but deaf: its key
    /// monitor is a *local* one, so ↑/↓/Return/Esc stop reaching it the
    /// moment the app being pasted into becomes frontmost, and the only ways
    /// left to dismiss it would be a click outside or the global hotkey. The
    /// panel is `.nonactivatingPanel`, so this is the only place activation
    /// bounces back — a plain click on a row does not steal focus from the
    /// app underneath.
    private func reclaimKeyFocus() {
        guard isVisible, let panel = panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func togglePinForVisibleItem(at visibleIndex: Int) {
        guard let manager = clipboardManager,
              visibleIndex >= 0 && visibleIndex < filteredIndices.count else { return }
        let actualIndex = filteredIndices[visibleIndex]
        manager.togglePin(at: actualIndex)
        // Items got reordered — recompute filter and refresh.
        recomputeFilter()
        updateView()
    }

    private func removeVisibleItem(at visibleIndex: Int) {
        guard let manager = clipboardManager,
              visibleIndex >= 0 && visibleIndex < filteredIndices.count else { return }
        let actualIndex = filteredIndices[visibleIndex]
        manager.removeItem(at: actualIndex)
        recomputeFilter()
        // Keep the selection roughly where it was so a long delete-spree feels
        // continuous instead of jumping back to the top.
        if selectedIndex >= filteredIndices.count {
            selectedIndex = max(0, filteredIndices.count - 1)
        }
        updateView()
    }
}

/// Pure geometry for the hotkey popup's on-screen placement, kept off the
/// controller so corner pinning and mouse clamping are unit-testable
/// without a panel or a live screen. Coordinates are AppKit-style
/// (origin = bottom-left).
enum PopupScreenPlacement {
    /// Gap between a corner-pinned panel and the screen edge.
    static let cornerMargin: CGFloat = 12
    /// Offset from the pointer in mouse mode.
    static let mouseGap: CGFloat = 10

    static func origin(
        position: PopupScreenPosition,
        panelSize: CGSize,
        visibleFrame: CGRect,
        mouseLocation: CGPoint
    ) -> CGPoint {
        switch position {
        case .mouse:
            return mouseOrigin(panelSize: panelSize, visibleFrame: visibleFrame, mouseLocation: mouseLocation)
        case .topLeft:
            return CGPoint(
                x: visibleFrame.minX + cornerMargin,
                y: visibleFrame.maxY - panelSize.height - cornerMargin
            )
        case .topRight:
            return CGPoint(
                x: visibleFrame.maxX - panelSize.width - cornerMargin,
                y: visibleFrame.maxY - panelSize.height - cornerMargin
            )
        case .bottomLeft:
            return CGPoint(
                x: visibleFrame.minX + cornerMargin,
                y: visibleFrame.minY + cornerMargin
            )
        case .bottomRight:
            return CGPoint(
                x: visibleFrame.maxX - panelSize.width - cornerMargin,
                y: visibleFrame.minY + cornerMargin
            )
        }
    }

    /// Which of `screenFrames` holds the midpoint of a CoreGraphics window
    /// rect — the pure half of the `.activeAppDisplay` target policy.
    ///
    /// `windowBounds` is a `kCGWindowBounds` rect: flipped relative to
    /// AppKit, with its origin at the top-left of the primary display and y
    /// growing downward. `primaryScreenMaxY` (`NSScreen.screens.first?.frame.maxY`)
    /// is the line the two coordinate systems are mirrored about. The
    /// midpoint — not the origin — decides, so a window straddling two
    /// screens goes with whichever holds most of it.
    ///
    /// Returns nil when the midpoint is on no screen at all (an off-screen
    /// or stale window rect); callers fall back to the pointer's screen.
    static func screenIndex(
        forWindowBounds windowBounds: CGRect,
        screenFrames: [CGRect],
        primaryScreenMaxY: CGFloat
    ) -> Int? {
        let midpoint = CGPoint(
            x: windowBounds.midX,
            y: primaryScreenMaxY - windowBounds.midY
        )
        return screenFrames.firstIndex(where: { $0.contains(midpoint) })
    }

    /// Below-right of the pointer, flipped above it when there's no room
    /// underneath, clamped to the visible frame on every edge.
    private static func mouseOrigin(
        panelSize: CGSize,
        visibleFrame: CGRect,
        mouseLocation: CGPoint
    ) -> CGPoint {
        var x = mouseLocation.x + mouseGap
        var y = mouseLocation.y - panelSize.height - mouseGap

        if x + panelSize.width > visibleFrame.maxX {
            x = visibleFrame.maxX - panelSize.width - mouseGap
        }
        if x < visibleFrame.minX {
            x = visibleFrame.minX + mouseGap
        }
        if y < visibleFrame.minY {
            y = mouseLocation.y + mouseGap
        }
        // Both y candidates above are *pointer*-relative, and with
        // `popupTargetDisplay == .activeAppDisplay` the pointer need not be on
        // the target screen at all — so finish by clamping into the target's
        // visible frame on both edges, the way x already is. Without the lower
        // bound, a target display stacked above the pointer's leaves the panel
        // in the dead space between them, on no screen. Same-screen placement
        // is unaffected: there, y is already inside the frame by construction.
        y = min(y, visibleFrame.maxY - panelSize.height - mouseGap)
        y = max(y, visibleFrame.minY + mouseGap)
        return CGPoint(x: x, y: y)
    }
}

/// Serializes the popup's multi-step paste chain, so that only the most
/// recent selection's steps are allowed to run.
///
/// Pasting is three delayed steps — activate the target app, write the
/// clipboard and press ⌘V, then (in keep-open mode) take key focus back —
/// and keep-open mode leaves the panel clickable throughout. Two picks in
/// quick succession therefore interleave: without this, pick A's focus
/// hand-back can land *between* pick B's activate and pick B's ⌘V, and
/// B's paste goes into the popup's own search field.
///
/// Each selection takes a fresh token; a step whose token is no longer the
/// current one is a leftover from a superseded pick and does nothing. The
/// latest pick always wins — it never drops the user's newer selection to
/// protect an older one.
struct PasteChainToken: Equatable {
    private var current: Int = 0

    /// Starts a new chain and returns its token, superseding any in flight.
    mutating func begin() -> Int {
        current &+= 1
        return current
    }

    /// Whether `token`'s chain is still the current one, i.e. whether the
    /// step holding it may proceed.
    func isCurrent(_ token: Int) -> Bool {
        token == current
    }
}

/// Pure page math for the popup, kept off the controller so the boundary
/// behavior (round-up page counts, short last pages, edge clamping) is
/// unit-testable without a panel.
enum PopupPagination {
    static func pageCount(itemCount: Int, pageSize: Int) -> Int {
        guard pageSize > 0, itemCount > 0 else { return 1 }
        return (itemCount + pageSize - 1) / pageSize
    }

    static func page(forSelection selectedIndex: Int, pageSize: Int) -> Int {
        guard pageSize > 0 else { return 0 }
        return max(0, selectedIndex) / pageSize
    }

    /// Index range of the given page within the full item list. The last page
    /// may be shorter than `pageSize`.
    static func pageRange(page: Int, itemCount: Int, pageSize: Int) -> Range<Int> {
        guard pageSize > 0, itemCount > 0 else { return 0..<0 }
        let start = min(max(0, page) * pageSize, itemCount)
        return start..<min(start + pageSize, itemCount)
    }

    /// Selection index after moving by whole pages. Keeps the same row offset
    /// within the page where possible, clamping on a short last page; returns
    /// the input unchanged when already at the first/last page.
    static func selection(movingFrom selectedIndex: Int, byPages delta: Int, itemCount: Int, pageSize: Int) -> Int {
        guard pageSize > 0, itemCount > 0 else { return 0 }
        let pages = pageCount(itemCount: itemCount, pageSize: pageSize)
        let current = page(forSelection: selectedIndex, pageSize: pageSize)
        let target = max(0, min(pages - 1, current + delta))
        guard target != current else { return selectedIndex }
        return min(itemCount - 1, target * pageSize + selectedIndex % pageSize)
    }
}
#endif // os(macOS)
