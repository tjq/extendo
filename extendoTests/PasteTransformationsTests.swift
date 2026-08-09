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
