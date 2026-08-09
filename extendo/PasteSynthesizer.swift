#if os(macOS)
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

/// Synthesizes the ⌘V keystroke that turns "copy to the clipboard" into
/// "paste into whatever app is frontmost", plus the small amount of decision
/// logic that decides *how* an item is pasted.
///
/// **Accessibility trust is required.** `CGEvent.post(tap: .cghidEventTap)`
/// is silently dropped unless the process is listed (and ticked) under
/// System Settings → Privacy & Security → Accessibility. `isTrusted` reports
/// that state without prompting; `requestPermission()` is the one call that
/// prompts, and it must only ever run from an explicit user action.
///
/// The App Sandbox does permit this once the user has granted trust — several
/// sandboxed Mac App Store clipboard managers (Paste, Maccy's MAS build) ship
/// exactly this. That is a release-channel note rather than a code concern:
/// verify it on the MAS build before shipping, and expect App Review to want
/// notes explaining the Accessibility usage.
enum PasteSynthesizer {

    /// `kVK_ANSI_V` — the physical "V" key. Layout-independent: the keycode
    /// addresses the key position, so ⌘V still lands on Dvorak/AZERTY.
    static let vKeyCode = CGKeyCode(kVK_ANSI_V)

    /// Whether this process may post synthetic events. Never prompts.
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Opens the system Accessibility prompt. User-initiated only — the
    /// prompt is modal-ish and macOS rate-limits repeats.
    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Posts ⌘V as a key-down/key-up pair.
    ///
    /// `postEvent` is injectable so tests can assert what gets constructed
    /// without the test runner holding Accessibility trust (and without a
    /// stray paste landing in whatever app is frontmost). Production callers
    /// use the default, which posts to the HID event tap — the same level a
    /// real keypress enters at, so apps that read the modifier state directly
    /// see a coherent chord.
    ///
    /// Callers are responsible for checking `isTrusted` first; an untrusted
    /// post is a no-op, not an error.
    static func synthesizeCmdV(postEvent: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        // ⌘ stays down across both events; releasing it between them reads as
        // a bare "v" to anything watching the modifier state.
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        postEvent(keyDown)
        postEvent(keyUp)
    }

    /// Whether a selection should paste as plain text, given the user's
    /// default and whether ⌥ was held. ⌥ *inverts* the default (Maccy-style):
    /// with the default off it strips formatting for one paste; with the
    /// default on it lets one paste keep its formatting.
    static func effectivePlainText(defaultOn: Bool, optionHeld: Bool) -> Bool {
        defaultOn != optionHeld
    }

    /// The same decision, composed with a caller that asked for plain text by
    /// name (the popup's ⌥⇧↩ and ⌥⇧⌘-digit bindings).
    ///
    /// Those bindings hold ⌥, so feeding them through the bare XOR with the
    /// plain-text default already on would invert their explicit request into
    /// a rich-text paste. An explicit request therefore wins outright, and the
    /// XOR only decides the cases where nobody asked for anything specific.
    static func resolvePlainText(explicit: Bool, defaultOn: Bool, optionHeld: Bool) -> Bool {
        explicit || effectivePlainText(defaultOn: defaultOn, optionHeld: optionHeld)
    }
}
#endif // os(macOS)
