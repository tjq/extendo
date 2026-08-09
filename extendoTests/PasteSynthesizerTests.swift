#if os(macOS)
import XCTest
import CoreGraphics
@testable import extendo

/// These tests never post a real event and never ask for Accessibility.
/// `synthesizeCmdV` takes an injectable poster so the *construction* of the
/// two key events can be asserted without the process being trusted (and
/// without a stray ⌘V landing in whatever app happens to be frontmost while
/// the suite runs).
final class PasteSynthesizerTests: XCTestCase {

    // MARK: - effectivePlainText (⌥ inverts the default — XOR)

    func testDefaultOffWithoutOptionPastesRichText() {
        XCTAssertFalse(PasteSynthesizer.effectivePlainText(defaultOn: false, optionHeld: false))
    }

    func testOptionInvertsTheOffDefaultToPlainText() {
        XCTAssertTrue(PasteSynthesizer.effectivePlainText(defaultOn: false, optionHeld: true))
    }

    func testDefaultOnWithoutOptionPastesPlainText() {
        XCTAssertTrue(PasteSynthesizer.effectivePlainText(defaultOn: true, optionHeld: false))
    }

    func testOptionInvertsTheOnDefaultBackToRichText() {
        XCTAssertFalse(PasteSynthesizer.effectivePlainText(defaultOn: true, optionHeld: true))
    }

    // MARK: - resolvePlainText (an explicit request is never inverted away)

    func testExplicitPlainTextRequestSurvivesThePlainTextDefault() {
        // ⌥⇧↩ asks for plain text by name. It also holds ⌥, so the bare XOR
        // would read it as "invert the (already-on) default" and paste rich —
        // the opposite of what the key combo means.
        XCTAssertTrue(PasteSynthesizer.resolvePlainText(explicit: true, defaultOn: true, optionHeld: true))
    }

    func testExplicitPlainTextRequestWinsWithTheDefaultOff() {
        XCTAssertTrue(PasteSynthesizer.resolvePlainText(explicit: true, defaultOn: false, optionHeld: true))
    }

    func testWithoutAnExplicitRequestResolveIsJustTheXor() {
        for defaultOn in [false, true] {
            for optionHeld in [false, true] {
                XCTAssertEqual(
                    PasteSynthesizer.resolvePlainText(explicit: false, defaultOn: defaultOn, optionHeld: optionHeld),
                    PasteSynthesizer.effectivePlainText(defaultOn: defaultOn, optionHeld: optionHeld),
                    "defaultOn: \(defaultOn), optionHeld: \(optionHeld)"
                )
            }
        }
    }

    // MARK: - synthesizeCmdV event construction

    func testSynthesizeCmdVPostsExactlyTwoEvents() {
        var posted: [CGEvent] = []
        PasteSynthesizer.synthesizeCmdV(postEvent: { posted.append($0) })

        XCTAssertEqual(posted.count, 2, "expected a key-down and a key-up")
    }

    func testSynthesizeCmdVPostsKeyDownThenKeyUp() {
        var posted: [CGEvent] = []
        PasteSynthesizer.synthesizeCmdV(postEvent: { posted.append($0) })

        guard posted.count == 2 else { return XCTFail("expected 2 events, got \(posted.count)") }
        XCTAssertEqual(posted[0].type, .keyDown)
        XCTAssertEqual(posted[1].type, .keyUp)
    }

    func testSynthesizeCmdVUsesTheVKeycodeOnBothEvents() {
        var posted: [CGEvent] = []
        PasteSynthesizer.synthesizeCmdV(postEvent: { posted.append($0) })

        for event in posted {
            XCTAssertEqual(event.getIntegerValueField(.keyboardEventKeycode),
                           Int64(PasteSynthesizer.vKeyCode))
        }
        XCTAssertEqual(PasteSynthesizer.vKeyCode, 9, "kVK_ANSI_V")
    }

    func testSynthesizeCmdVHoldsCommandForBothEvents() {
        var posted: [CGEvent] = []
        PasteSynthesizer.synthesizeCmdV(postEvent: { posted.append($0) })

        // The modifier has to still be down on the key-up, otherwise the
        // receiving app sees ⌘ released mid-chord.
        for event in posted {
            XCTAssertTrue(event.flags.contains(.maskCommand),
                          "\(event.type) is missing the command flag")
        }
    }
}
#endif // os(macOS)
