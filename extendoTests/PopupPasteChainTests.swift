#if os(macOS)
import XCTest
@testable import extendo

/// Tests for `PasteChainToken`, the guard that keeps two overlapping popup
/// pastes from corrupting each other.
///
/// The bug it exists for: pasting is three delayed steps (activate the target
/// app → write the clipboard and press ⌘V → hand key focus back to the
/// popup), and with "close popup after pasting" off the panel stays clickable
/// the whole time. A second pick a quarter-second after the first used to
/// interleave — the *first* pick's focus hand-back landing between the second
/// pick's activate and its ⌘V, so the second paste went into the popup's own
/// search field instead of the user's document.
///
/// The chain steps themselves are `DispatchQueue.asyncAfter` blocks inside a
/// private method driven by real NSEvents, which XCTest can't drive; the
/// decision they all hang off is this token, which is why it's a separate
/// value type rather than an `Int` on the controller.
final class PopupPasteChainTests: XCTestCase {

    func testFirstChainIsCurrentWhileNothingSupersedesIt() {
        var chain = PasteChainToken()
        let token = chain.begin()

        XCTAssertTrue(chain.isCurrent(token))
    }

    /// The whole point: a second pick invalidates the first pick's remaining
    /// steps, so they no-op instead of firing into the newer chain.
    func testStartingASecondChainSupersedesTheFirst() {
        var chain = PasteChainToken()
        let first = chain.begin()
        let second = chain.begin()

        XCTAssertFalse(chain.isCurrent(first))
        XCTAssertTrue(chain.isCurrent(second))
    }

    /// The latest pick always wins — the guard must never protect an older
    /// chain by dropping the user's newer selection.
    func testLatestChainAlwaysWins() {
        var chain = PasteChainToken()
        var tokens: [Int] = []
        for _ in 0..<5 {
            tokens.append(chain.begin())
        }

        for stale in tokens.dropLast() {
            XCTAssertFalse(chain.isCurrent(stale))
        }
        XCTAssertTrue(chain.isCurrent(tokens.last!))
    }

    /// Tokens are distinct, so two chains can't be confused for one another
    /// no matter how many pastes a session runs.
    func testTokensAreDistinct() {
        var chain = PasteChainToken()
        let tokens = (0..<50).map { _ in chain.begin() }

        XCTAssertEqual(Set(tokens).count, tokens.count)
    }

    /// A token that was never issued is never current — a step can only run
    /// on the strength of a token it was actually handed.
    func testUnissuedTokenIsNotCurrent() {
        var chain = PasteChainToken()
        let token = chain.begin()

        XCTAssertFalse(chain.isCurrent(token + 1))
        XCTAssertFalse(chain.isCurrent(0))
    }
}
#endif // os(macOS)
