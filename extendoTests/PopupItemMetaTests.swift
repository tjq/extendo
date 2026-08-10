import XCTest
@testable import extendo

final class PopupItemMetaTests: XCTestCase {

    // MARK: - Text stats

    func testTextStatsCountsCharsWordsLines() {
        let stats = PopupItemMeta.textStats(for: "hello world\nsecond line")
        XCTAssertEqual(stats.characters, 23)
        XCTAssertEqual(stats.words, 4)
        XCTAssertEqual(stats.lines, 2)
    }

    func testTextStatsEmptyString() {
        let stats = PopupItemMeta.textStats(for: "")
        XCTAssertEqual(stats.characters, 0)
        XCTAssertEqual(stats.words, 0)
        XCTAssertEqual(stats.lines, 0)
    }

    func testStatsLabelOmitsLineCountForSingleLine() {
        XCTAssertEqual(PopupItemMeta.statsLabel(for: "one two"), "7c  2w")
    }

    func testStatsLabelIncludesLineCountForMultiline() {
        XCTAssertEqual(PopupItemMeta.statsLabel(for: "a\nb\nc"), "5c  3w  3L")
    }

    // MARK: - Color detection

    func testColorHexExpandsShorthand() {
        XCTAssertEqual(PopupItemMeta.colorHex(from: "#06c"), "#0066CC")
    }

    func testColorHexNormalizesSixDigit() {
        XCTAssertEqual(PopupItemMeta.colorHex(from: " #ff8000 "), "#FF8000")
    }

    func testColorHexDropsAlphaFromEightDigit() {
        XCTAssertEqual(PopupItemMeta.colorHex(from: "#FF800080"), "#FF8000")
    }

    func testColorHexRejectsNonColors() {
        XCTAssertNil(PopupItemMeta.colorHex(from: "#12345"))
        XCTAssertNil(PopupItemMeta.colorHex(from: "#GGGGGG"))
        XCTAssertNil(PopupItemMeta.colorHex(from: "06c"))
        XCTAssertNil(PopupItemMeta.colorHex(from: "not a color"))
        XCTAssertNil(PopupItemMeta.colorHex(from: "#06c is my favorite"))
    }

    // MARK: - Link detection

    func testLinkURLAcceptsBareWebLink() {
        XCTAssertEqual(
            PopupItemMeta.linkURL(from: "https://example.com/path?q=1")?.host,
            "example.com"
        )
        XCTAssertNotNil(PopupItemMeta.linkURL(from: "  http://example.com  "))
    }

    func testLinkURLRejectsProseAndOtherSchemes() {
        XCTAssertNil(PopupItemMeta.linkURL(from: "see https://example.com for details"))
        XCTAssertNil(PopupItemMeta.linkURL(from: "ftp://example.com"))
        XCTAssertNil(PopupItemMeta.linkURL(from: "file:///tmp/x"))
        XCTAssertNil(PopupItemMeta.linkURL(from: "https://"))
        XCTAssertNil(PopupItemMeta.linkURL(from: ""))
    }

    // MARK: - Relative time

    func testRelativeTimeLabelUnderAMinuteIsNow() {
        let now = Date()
        XCTAssertEqual(PopupItemMeta.relativeTimeLabel(from: now.addingTimeInterval(-30), to: now), "now")
    }

    func testRelativeTimeLabelBeyondAMinuteIsRelative() {
        let now = Date()
        let label = PopupItemMeta.relativeTimeLabel(from: now.addingTimeInterval(-6 * 60), to: now)
        XCTAssertNotEqual(label, "now")
        XCTAssertFalse(label.isEmpty)
    }

    // MARK: - Meta line assembly

    func testMetaLineJoinsPartsWithDoubleSpace() {
        XCTAssertEqual(PopupItemMeta.metaLine(["Safari", "12 words", "2m ago"]), "Safari  12 words  2m ago")
    }

    /// Dropping the timestamp (or any other part) must not leave a dangling
    /// separator behind.
    func testMetaLineDropsBlankParts() {
        XCTAssertEqual(PopupItemMeta.metaLine(["Safari", "", "  ", "12 words"]), "Safari  12 words")
    }

    /// Empty means "collapse the meta line" for the row that calls this.
    func testMetaLineIsEmptyWhenNothingSurvives() {
        XCTAssertTrue(PopupItemMeta.metaLine([]).isEmpty)
        XCTAssertTrue(PopupItemMeta.metaLine(["", "   "]).isEmpty)
    }

    // MARK: - Day grouping

    func testDayKeyGroupsSameDayTogether() {
        let calendar = Calendar.current
        let morning = calendar.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 8))!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 22))!
        let nextDay = calendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 1))!

        XCTAssertEqual(
            PopupItemMeta.dayKey(for: morning, calendar: calendar),
            PopupItemMeta.dayKey(for: evening, calendar: calendar)
        )
        XCTAssertNotEqual(
            PopupItemMeta.dayKey(for: morning, calendar: calendar),
            PopupItemMeta.dayKey(for: nextDay, calendar: calendar)
        )
    }

    func testSectionTitleIsRelativeForToday() {
        let today = PopupItemMeta.dayKey(for: Date())
        let title = PopupItemMeta.sectionTitle(for: today, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(title, "Today")
    }

    // MARK: - Byte sizes

    func testByteSizeSumsInlineRepresentations() {
        let item = ClipboardItem(representations: [
            .init(type: "public.utf8-plain-text", payload: .inline(Data(count: 10))),
            .init(type: "public.png", payload: .inline(Data(count: 90))),
        ])
        XCTAssertEqual(PopupItemMeta.byteSize(of: item, blobDirectory: nil), 100)
    }

    func testByteSizeStatsExternalPayloads() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-meta-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try Data(count: 256).write(to: dir.appendingPathComponent("blob.bin"))
        let item = ClipboardItem(representations: [
            .init(type: "public.png", payload: .external("blob.bin")),
        ])
        XCTAssertEqual(PopupItemMeta.byteSize(of: item, blobDirectory: dir), 256)
        // Missing blob directory: external payloads count as zero rather than crash.
        XCTAssertEqual(PopupItemMeta.byteSize(of: item, blobDirectory: nil), 0)
    }
}
