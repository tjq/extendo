import XCTest
@testable import extendo

final class SettingsSearchModelTests: XCTestCase {

    private func results(for query: String) -> [SettingsSearchResult] {
        let model = SettingsSearchModel()
        model.query = query
        return model.results
    }

    func testEmptyQueryReturnsNoResults() {
        XCTAssertTrue(results(for: "").isEmpty)
        XCTAssertTrue(results(for: "   ").isEmpty)
    }

    func testFindsByTitle() {
        XCTAssertTrue(results(for: "history").contains { $0.id == "general.maxHistory" })
    }

    func testFindsByKeywordOnly() {
        // "password" appears only in keywords (sync.sensitive, blocklist.apps).
        let ids = results(for: "password").map(\.id)
        XCTAssertTrue(ids.contains("sync.sensitive"))
        XCTAssertTrue(ids.contains("blocklist.apps"))
    }

    func testRankedBestFirst() {
        let r = results(for: "icon")
        XCTAssertFalse(r.isEmpty)
        XCTAssertEqual(r.map(\.score), r.map(\.score).sorted(by: >))
    }

    func testNoMatchReturnsEmpty() {
        XCTAssertTrue(results(for: "xyzzyplugh").isEmpty)
    }
}
