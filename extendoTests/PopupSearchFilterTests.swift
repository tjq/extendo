import XCTest
@testable import extendo

final class PopupSearchFilterTests: XCTestCase {

    // MARK: - Exact mode (today's behavior, reproduced verbatim)

    func testExactModeSubstringHit() {
        XCTAssertTrue(PopupSearchFilter.matches(query: "history", candidate: "Maximum history count", fuzzy: false))
    }

    func testExactModeCaseInsensitive() {
        XCTAssertTrue(PopupSearchFilter.matches(query: "HISTORY", candidate: "Maximum history count", fuzzy: false))
    }

    func testExactModeSubsequenceMiss() {
        // "clh" is a subsequence of "Clear history" but not a substring —
        // exact mode must not match it.
        XCTAssertFalse(PopupSearchFilter.matches(query: "clh", candidate: "Clear history", fuzzy: false))
    }

    // MARK: - Fuzzy mode

    func testFuzzyModeSubsequenceHit() {
        XCTAssertTrue(PopupSearchFilter.matches(query: "clh", candidate: "Clear history", fuzzy: true))
    }

    func testFuzzyModeNonSubsequenceMiss() {
        XCTAssertFalse(PopupSearchFilter.matches(query: "zebra", candidate: "Clear history", fuzzy: true))
    }

    // MARK: - Empty query matches everything (preserves current show-all)

    func testEmptyQueryMatchesEverythingExactMode() {
        XCTAssertTrue(PopupSearchFilter.matches(query: "", candidate: "anything at all", fuzzy: false))
    }

    func testEmptyQueryMatchesEverythingFuzzyMode() {
        XCTAssertTrue(PopupSearchFilter.matches(query: "", candidate: "anything at all", fuzzy: true))
    }
}
