#if os(macOS)
import Cocoa
import Carbon

/// Registers the app's global shortcuts with the system via Carbon's
/// `RegisterEventHotKey`. Unlike a `CGEvent` tap, this does not observe the
/// keystroke stream — the WindowServer matches the combo and delivers a
/// targeted `kEventHotKeyPressed` event — so it does not require Input
/// Monitoring or Accessibility.
class HotkeyManager {
    private weak var clipboardManager: ClipboardManager?
    private var onShowPopup: (() -> Void)?
    private let settingsManager = SettingsManager.shared

    private var eventHandlerRef: EventHandlerRef?
    private var registeredRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var settingsObserver: NSObjectProtocol?

    /// Four-char-code signature used in every `EventHotKeyID` so the system
    /// can disambiguate our hotkeys from any other Carbon-registered ones in
    /// the process. Value: 'xtdo'.
    private static let hotKeySignature: OSType = 0x7874646F

    init(clipboardManager: ClipboardManager, onShowPopup: @escaping () -> Void) {
        self.clipboardManager = clipboardManager
        self.onShowPopup = onShowPopup
        installEventHandler()
        registerAllHotkeys()

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .shortcutsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.registerAllHotkeys()
        }
    }

    deinit {
        unregisterAllHotkeys()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Carbon event handler

    private func installEventHandler() {
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, eventRef, userData) -> OSStatus in
                guard let userData = userData, let eventRef = eventRef else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()

                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }

                manager.dispatch(id: hotKeyID.id)
                return noErr
            },
            1,
            &spec,
            context,
            &eventHandlerRef
        )
    }

    private func dispatch(id: UInt32) {
        // Carbon delivers hot-key events on the main thread when registered
        // against the application target, but dispatch through main anyway so
        // downstream UI code (popup, paste synthesis) runs in a predictable
        // context.
        if Thread.isMainThread {
            handlers[id]?()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.handlers[id]?()
            }
        }
    }

    // MARK: - Registration

    /// Registers, in priority order: the popup shortcut (⌘⌥V by default),
    /// the ten quick-paste slots (⌘⌥1–0), and — if the user has set one —
    /// the paste-latest-as-plain-text shortcut. All share the same fixed
    /// ⌘⌥ modifier chord, so a later registration attempt for a keyCode
    /// already claimed by an earlier one is simply refused by Carbon
    /// (`RegisterEventHotKey` returns an error, `register(keyCode:...)`
    /// no-ops) rather than double-firing.
    private func registerAllHotkeys() {
        unregisterAllHotkeys()

        let modifiers: UInt32 = UInt32(cmdKey | optionKey)

        // Popup shortcut (cmd+opt+V by default). Takes priority — if any of
        // the digit shortcuts collide with it, the digit is skipped so the
        // popup wins.
        let popupKeyCode = settingsManager.popupShortcut.map { Int64($0.keyCode) }
        if let popup = settingsManager.popupShortcut {
            register(keyCode: UInt32(popup.keyCode), modifiers: modifiers) { [weak self] in
                self?.onShowPopup?()
            }
        }

        // Quick-paste shortcuts (cmd+opt+1..0): set the clipboard to the
        // matching history item. With auto-paste enabled (and Accessibility
        // granted) the item is then pasted into the frontmost app for you;
        // otherwise it just waits on the clipboard for a manual Cmd+V.
        //
        // The plain-text default applies to text items, but ⌥ can't invert it
        // here the way it does in the popup — ⌥ is part of the chord that
        // fires this shortcut, so it's held every single time. That also
        // means a mis-applied default is unescapable on this path, which is
        // why `resolvePlainText` refuses to flatten images and files into
        // their labels.
        for (index, shortcut) in settingsManager.shortcuts.enumerated() {
            if let popupKey = popupKeyCode, popupKey == shortcut.keyCode { continue }
            let capturedIndex = index
            register(keyCode: UInt32(shortcut.keyCode), modifiers: modifiers) { [weak self] in
                guard let self, let manager = self.clipboardManager else { return }
                let kind = manager.items.indices.contains(capturedIndex)
                    ? manager.items[capturedIndex].kind
                    : ClipboardItem.Kind.other
                let plainText = PasteSynthesizer.resolvePlainText(
                    explicit: false,
                    defaultOn: self.settingsManager.pasteAsPlainTextByDefault,
                    optionHeld: false,
                    kind: kind
                )
                manager.pasteItem(at: capturedIndex, asPlainText: plainText)
                if self.settingsManager.autoPasteEnabled && PasteSynthesizer.isTrusted {
                    PasteSynthesizer.synthesizeCmdV()
                }
            }
        }

        // Paste-latest-as-plain-text shortcut (optional, off by default).
        // Unlike the quick-paste slots, this is an explicit plain-text
        // request — like the popup's ⌥⇧↩ — so it always writes the plain
        // representation, regardless of `pasteAsPlainTextByDefault` and
        // regardless of item kind. `SettingsManager.updatePlainTextPasteShortcut`
        // already refuses a keyCode claimed by the popup or a slot, so no
        // further collision check is needed here.
        if let plainTextShortcut = settingsManager.plainTextPasteShortcut {
            register(keyCode: UInt32(plainTextShortcut.keyCode), modifiers: modifiers) { [weak self] in
                guard let self, let manager = self.clipboardManager else { return }
                manager.pasteItem(at: 0, asPlainText: true)
                if self.settingsManager.autoPasteEnabled && PasteSynthesizer.isTrusted {
                    PasteSynthesizer.synthesizeCmdV()
                }
            }
        }
    }

    private func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        let id = nextHotKeyID
        nextHotKeyID += 1

        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: id)
        var ref: EventHotKeyRef?

        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref = ref else { return }
        registeredRefs[id] = ref
        handlers[id] = action
    }

    private func unregisterAllHotkeys() {
        for ref in registeredRefs.values {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        handlers.removeAll()
    }
}
#endif // os(macOS)
