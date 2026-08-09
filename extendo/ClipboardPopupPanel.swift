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
            let mouse = NSEvent.mouseLocation
            screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        }
        guard let visibleHeight = screen?.visibleFrame.height else {
            return ClipboardPopupView.defaultMaxListHeight
        }
        let chromeAllowance: CGFloat = 130
        return max(240, visibleHeight - chromeAllowance)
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
    /// pointer (default) or pinned to a corner of the screen the pointer is
    /// on, always clamped to that screen's visible frame.
    private func positionPanelFloating(_ panel: ClipboardPopupPanel) {
        let anchor = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main
        guard let screen = targetScreen else { return }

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
        hide(restoreFocus: false)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            appToActivate?.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                manager.pasteItem(at: actualIndex, asPlainText: plainText)
                // The clipboard is loaded and the previous app is frontmost
                // again — press ⌘V for the user. Untrusted posts are dropped
                // silently, so check first and leave the item on the
                // clipboard for a manual paste.
                if SettingsManager.shared.autoPasteEnabled && PasteSynthesizer.isTrusted {
                    PasteSynthesizer.synthesizeCmdV()
                }
            }
        }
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
        if y + panelSize.height > visibleFrame.maxY {
            y = visibleFrame.maxY - panelSize.height - mouseGap
        }
        return CGPoint(x: x, y: y)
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
