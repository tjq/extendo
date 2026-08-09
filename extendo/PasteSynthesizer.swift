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

        // Every path that gets here fires while the triggering chord is still
        // physically down: ⌘⌥+digit runs its hotkey callback on the key-down,
        // and the popup's ⌥⇧↩ / ⌥⇧⌘-digit paste lands 150 ms later — well
        // inside a normal key hold. `.cghidEventTap` injects at hardware
        // level, where a session-state source merges what we post with what
        // is actually held, so the receiving app can see ⌘⌥V instead of ⌘V.
        // In Finder that is "Move Item Here" — a destructive move, not a
        // paste.
        //
        // Suppressing local *keyboard* events for the suppression interval
        // that follows our post means the app sees only the flags set below.
        // Mouse and system-defined events stay permitted so the pointer and
        // media keys don't freeze for that interval.
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        // Assignment, not `insert`: a freshly created event is born carrying
        // whatever modifiers are physically down, and the ⌥ from the chord
        // must not ride along. ⌘ stays down across both events — releasing it
        // between them reads as a bare "v" to anything watching modifier
        // state.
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

    /// Whether the plain-text *default* is meaningful for an item of this
    /// kind.
    ///
    /// Pasting as plain text writes `ClipboardItem.displayText`, which for a
    /// non-text item is a **label**, not content — "Image 1920×1080",
    /// "report.pdf", "Clipboard item". Applying a standing preference to
    /// those would quietly replace a copied image with a string describing
    /// it, and on the ⌘⌥-digit path there is no ⌥ left to invert with. So the
    /// default (and its ⌥ inversion) only reaches text and rich text.
    static func plainTextDefaultApplies(to kind: ClipboardItem.Kind) -> Bool {
        switch kind {
        case .text, .richText:
            return true
        case .image, .file, .other:
            return false
        }
    }

    /// The whole plain-text decision for one paste.
    ///
    /// - `explicit` is a caller that asked for plain text by name (the
    ///   popup's ⌥⇧↩ and ⌥⇧⌘-digit bindings). Those bindings hold ⌥, so
    ///   feeding them through the bare XOR with the default already on would
    ///   invert their request into a rich-text paste — an explicit request
    ///   therefore wins outright, for every kind, which is the behavior those
    ///   bindings have always had.
    /// - Otherwise the standing default (XOR ⌥) decides, but only for kinds
    ///   it can express; see `plainTextDefaultApplies(to:)`.
    static func resolvePlainText(
        explicit: Bool,
        defaultOn: Bool,
        optionHeld: Bool,
        kind: ClipboardItem.Kind
    ) -> Bool {
        if explicit { return true }
        guard plainTextDefaultApplies(to: kind) else { return false }
        return effectivePlainText(defaultOn: defaultOn, optionHeld: optionHeld)
    }
}
#endif // os(macOS)
