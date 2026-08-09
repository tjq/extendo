import XCTest
@testable import extendo

final class PasteTransformationsTests: XCTestCase {

    // MARK: - Trim

    func testTrimRemovesSurroundingWhitespaceAndNewlines() {
        let result = PasteTransformations.apply("  \n hello world \t\n", trim: true, stripTracking: false)
        XCTAssertEqual(result, "hello world")
    }

    func testTrimDoesNotTouchInteriorWhitespace() {
        let result = PasteTransformations.apply("  hello   world  ", trim: true, stripTracking: false)
        XCTAssertEqual(result, "hello   world")
    }

    // MARK: - Tracking-param stripping

    func testStripperRemovesKnownTrackingParamsKeepingOthersAndFragment() {
        let input = "https://example.com/page?utm_source=newsletter&id=42&utm_campaign=fall&fbclid=abc123#section"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/page?id=42#section")
    }

    func testStripperDropsEmptyQueryEntirely() {
        let input = "https://example.com/page?utm_source=newsletter&fbclid=abc123"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/page")
    }

    func testStripperLeavesNonURLProseContainingUtmSourceUnchanged() {
        let input = "remember to set utm_source=foo in the campaign doc"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, input)
    }

    func testStripperLeavesSchemelessTextUnchanged() {
        let input = "example.com/page?utm_source=newsletter"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, input)
    }

    func testStripperPreservesSurvivingParamOrder() {
        let input = "https://example.com/?b=2&utm_source=x&a=1"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/?b=2&a=1")
    }

    /// Regression for a `URLComponents` round-trip bug: reassigning
    /// `.queryItems` and reading `.string` back re-encodes surviving values
    /// from their *decoded* form, silently turning `q=c%2B%2B` (a literal
    /// "+", i.e. "C++") into `q=c++` — which a server reads as a space, a
    /// semantic corruption of the search term. The percent-encoded value
    /// must survive byte-identical while the tracking param next to it is
    /// still stripped.
    func testStripperPreservesPercentEncodedSurvivingValueByteIdentical() {
        let input = "https://example.com/search?q=c%2B%2B&utm_source=x"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/search?q=c%2B%2B")
    }

    /// Regression for the same round-trip bug on the host side: assigning
    /// back through `URLComponents` can silently punycode a raw-Unicode IDN
    /// host. The host must stay exactly as typed when stripping fires.
    func testStripperLeavesUnicodeHostRawWhenStrippingFires() {
        let input = "https://münchen.example/?utm_source=x&id=1"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://münchen.example/?id=1")
    }

    /// A bare query key with no "=" is its own "name" per the spec (match
    /// the whole pair) and, since it isn't on the tracking list, must
    /// survive untouched.
    func testStripperPreservesBareQueryKeyWithNoEquals() {
        let input = "https://example.com/?flag&utm_source=x"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/?flag")
    }

    /// Documented, conservative consequence of matching names literally
    /// (never percent-decoding them before comparison): a percent-encoded
    /// tracking-param name is not recognized as tracking, so it survives.
    func testStripperDoesNotStripPercentEncodedTrackingParamName() {
        let input = "https://example.com/?%75tm_source=x&id=1"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, input)
    }

    /// Regression: per RFC 3986, everything from the first "#" onward is
    /// fragment content — a "?" inside it (as in a hash-routed SPA link) is
    /// not a query delimiter. The naive `firstIndex(of: "?")` found this
    /// one anyway and treated "utm_source=x" as a stripped query, silently
    /// corrupting the fragment. There is no real query here, so the whole
    /// string must come back byte-identical.
    func testStripperLeavesHashRoutedFragmentQuestionMarkUnchanged() {
        let input = "https://example.com/#/search?utm_source=x"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, input)
    }

    /// Both "?" orders in one string: a real query before the fragment (its
    /// utm_source must be stripped, its non-tracking sibling kept) and a
    /// "?" inside the fragment itself (must survive byte-identical along
    /// with the rest of the fragment).
    func testStripperStripsOnlyRealQueryAndLeavesFragmentQuestionMarkIntact() {
        let input = "https://example.com/path?utm_source=x&id=1#/route?keep=this"
        let result = PasteTransformations.strippingTrackingParams(from: input)
        XCTAssertEqual(result, "https://example.com/path?id=1#/route?keep=this")
    }

    // MARK: - apply() composition

    func testApplyComposesTrimThenStrip() {
        let input = "  https://example.com/page?utm_source=newsletter&id=42  \n"
        let result = PasteTransformations.apply(input, trim: true, stripTracking: true)
        XCTAssertEqual(result, "https://example.com/page?id=42")
    }

    func testApplyWithBothOffIsIdentity() {
        let input = "  https://example.com/page?utm_source=newsletter  "
        let result = PasteTransformations.apply(input, trim: false, stripTracking: false)
        XCTAssertEqual(result, input)
    }
}
