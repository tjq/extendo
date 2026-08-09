import XCTest
@testable import extendo

final class FuzzyMatchTests: XCTestCase {

    func testExactSubstringMatches() {
        XCTAssertNotNil(FuzzyMatch.score(query: "history", candidate: "Maximum history count"))
    }

    func testSubsequenceMatches() {
        // "clh" hits C-l-ear H-istory as a scattered subsequence.
        XCTAssertNotNil(FuzzyMatch.score(query: "clh", candidate: "Clear history"))
    }

    func testNonSubsequenceReturnsNil() {
        XCTAssertNil(FuzzyMatch.score(query: "zebra", candidate: "Clear history"))
    }

    func testCaseAndDiacriticInsensitive() {
        XCTAssertNotNil(FuzzyMatch.score(query: "APAGADO", candidate: "apagádo"))
    }

    func testEmptyQueryMatchesWithZeroScore() {
        XCTAssertEqual(FuzzyMatch.score(query: "", candidate: "anything"), 0)
    }

    func testConsecutiveRunOutscoresScattered() {
        let tight = FuzzyMatch.score(query: "hist", candidate: "History")!
        let scattered = FuzzyMatch.score(query: "hist", candidate: "Highlight sort")!
        XCTAssertGreaterThan(tight, scattered)
    }

    func testWordStartOutscoresMidWord() {
        let wordStart = FuzzyMatch.score(query: "sync", candidate: "Enable sync")!
        let midWord = FuzzyMatch.score(query: "sync", candidate: "resyncing")!
        XCTAssertGreaterThan(wordStart, midWord)
    }
}
