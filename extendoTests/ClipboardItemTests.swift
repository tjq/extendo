import XCTest
import AppKit
@testable import extendo

final class ClipboardItemTests: XCTestCase {

    // MARK: - Snapshot from pasteboard

    func testSnapshotCapturesPlainText() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-text-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("hello", forType: .string)

        let item = ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil)

        XCTAssertNotNil(item)
        XCTAssertEqual(item?.kind, .text)
        XCTAssertEqual(item?.displayText, "hello")
    }

    func testSnapshotReturnsNilForEmptyPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-empty-\(UUID().uuidString)"))
        // Don't put anything on it.
        XCTAssertNil(ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil))
    }

    func testSnapshotRoundTripsWriteBack() {
        let source = NSPasteboard(name: NSPasteboard.Name("extendo-test-src-\(UUID().uuidString)"))
        source.declareTypes([.string], owner: nil)
        source.setString("ping", forType: .string)

        let item = ClipboardItem.snapshot(from: source, blobDirectory: nil)!

        let dest = NSPasteboard(name: NSPasteboard.Name("extendo-test-dst-\(UUID().uuidString)"))
        item.write(to: dest, blobDirectory: nil)

        XCTAssertEqual(dest.string(forType: .string), "ping")
    }

    // MARK: - External payload (blob persistence)

    func testLargePayloadIsStoredExternally() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-blob-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-large-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string], owner: nil)
        // Force above the inline threshold.
        let big = String(repeating: "x", count: 100 * 1024)
        pasteboard.setString(big, forType: .string)

        let item = ClipboardItem.snapshot(
            from: pasteboard,
            inlineThreshold: 64 * 1024,
            blobDirectory: tempDir
        )!

        // The pasteboard may expose the string under more than one captured
        // type (e.g. public.utf8-plain-text plus the legacy NSStringPboardType)
        // depending on the macOS version — what matters is that every
        // oversized payload landed on disk, not inline.
        XCTAssertFalse(item.representations.isEmpty)
        for representation in item.representations {
            if case .external = representation.payload {
                // good
            } else {
                XCTFail("Expected external payload for oversized data in \(representation.type)")
            }
        }
    }

    // MARK: - Codable round trip

    func testItemRoundTripCodable() throws {
        let rep = ClipboardItem.Representation(
            type: NSPasteboard.PasteboardType.string.rawValue,
            payload: .inline(Data("hi".utf8))
        )
        let original = ClipboardItem(isPinned: true, representations: [rep])

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ClipboardItem.self, from: data)

        XCTAssertEqual(decoded.id, original.id)
        XCTAssertTrue(decoded.isPinned)
        XCTAssertEqual(decoded.representations.first?.type, NSPasteboard.PasteboardType.string.rawValue)
    }

    // MARK: - Sensitive-data detection

    func testIgnoresPasteboardWithConcealedType() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-concealed-\(UUID().uuidString)"))
        pasteboard.declareTypes([
            .string,
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        ], owner: nil)
        pasteboard.setString("hunter2", forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))

        let shouldIgnore = ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: [],
            sourceBundleIdentifier: nil
        )

        XCTAssertTrue(shouldIgnore)
    }

    func testIgnoresPasteboardWithTransientType() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-transient-\(UUID().uuidString)"))
        pasteboard.declareTypes([
            .string,
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        ], owner: nil)
        pasteboard.setString("transient", forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))

        XCTAssertTrue(ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: [],
            sourceBundleIdentifier: nil
        ))
    }

    func testIgnoresPasteboardWithOnePasswordMarker() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-1p-\(UUID().uuidString)"))
        pasteboard.declareTypes([
            .string,
            NSPasteboard.PasteboardType("com.agilebits.onepassword")
        ], owner: nil)
        pasteboard.setString("secret", forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("com.agilebits.onepassword"))

        XCTAssertTrue(ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: [],
            sourceBundleIdentifier: nil
        ))
    }

    func testIgnoresPasteboardFromIgnoredBundle() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-bundle-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("from-1password", forType: .string)

        XCTAssertTrue(ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: ["com.agilebits.onepassword7"],
            sourceBundleIdentifier: "com.agilebits.onepassword7"
        ))
    }

    func testNonIgnoredPasteboardPassesThrough() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("extendo-test-pass-\(UUID().uuidString)"))
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("normal", forType: .string)

        XCTAssertFalse(ClipboardItem.pasteboardShouldBeIgnored(
            pasteboard,
            ignoredBundleIdentifiers: ["com.agilebits.onepassword7"],
            sourceBundleIdentifier: "com.apple.Safari"
        ))
    }

    // MARK: - Kind detection

    func testTextKindForStringPayload() {
        let rep = ClipboardItem.Representation(
            type: NSPasteboard.PasteboardType.string.rawValue,
            payload: .inline(Data("hi".utf8))
        )
        let item = ClipboardItem(representations: [rep])
        XCTAssertEqual(item.kind, .text)
    }

    func testFileKindForFileURLPayload() {
        let rep = ClipboardItem.Representation(
            type: NSPasteboard.PasteboardType.fileURL.rawValue,
            payload: .inline(Data("file:///tmp/example.txt".utf8))
        )
        let item = ClipboardItem(representations: [rep])
        XCTAssertEqual(item.kind, .file)
        XCTAssertTrue(item.displayText.contains("example.txt"))
    }

    func testRichTextKindForHTMLPayload() {
        let rep = ClipboardItem.Representation(
            type: NSPasteboard.PasteboardType.html.rawValue,
            payload: .inline(Data("<p>hi</p>".utf8))
        )
        let item = ClipboardItem(representations: [rep])
        XCTAssertEqual(item.kind, .richText)
    }

    func testSearchableTextForTextItem() {
        let rep = ClipboardItem.Representation(
            type: NSPasteboard.PasteboardType.string.rawValue,
            payload: .inline(Data("github.com".utf8))
        )
        let item = ClipboardItem(representations: [rep])
        XCTAssertEqual(item.searchableText, "github.com")
    }
}
