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

    // MARK: - Capture options (content-type filters + size cap)

    private func makeTestPasteboard(_ label: String) -> NSPasteboard {
        return NSPasteboard(name: NSPasteboard.Name("extendo-test-\(label)-\(UUID().uuidString)"))
    }

    private func pngData() -> Data {
        let image = NSImage(size: NSSize(width: 8, height: 8))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        let tiff = image.tiffRepresentation!
        return NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
    }

    private func rtfData(_ text: String) -> Data {
        let attributed = NSAttributedString(string: text)
        return try! attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }

    func testDefaultCaptureOptionsCaptureEveryContentType() {
        let pasteboard = makeTestPasteboard("opts-default")
        pasteboard.declareTypes([.string, .rtf, .png], owner: nil)
        pasteboard.setString("hello", forType: .string)
        pasteboard.setData(rtfData("hello"), forType: .rtf)
        pasteboard.setData(pngData(), forType: .png)

        let item = ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil)

        let types = Set(item?.representations.map(\.type) ?? [])
        XCTAssertTrue(types.contains(NSPasteboard.PasteboardType.string.rawValue))
        XCTAssertTrue(types.contains(NSPasteboard.PasteboardType.rtf.rawValue))
        XCTAssertTrue(types.contains(NSPasteboard.PasteboardType.png.rawValue))
    }

    func testExcludingImagesSkipsAnImageOnlyPasteboard() {
        let pasteboard = makeTestPasteboard("opts-no-images")
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngData(), forType: .png)

        var options = ClipboardItem.CaptureOptions()
        options.includeImages = false

        XCTAssertNil(ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options))
    }

    func testExcludingRichTextKeepsThePlainTextRepresentation() {
        let pasteboard = makeTestPasteboard("opts-no-rtf")
        pasteboard.declareTypes([.string, .rtf], owner: nil)
        pasteboard.setString("formatted", forType: .string)
        pasteboard.setData(rtfData("formatted"), forType: .rtf)

        var options = ClipboardItem.CaptureOptions()
        options.includeRichText = false

        let item = ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options)

        XCTAssertNotNil(item)
        XCTAssertEqual(item?.kind, .text)
        XCTAssertEqual(item?.displayText, "formatted")
        let types = Set(item?.representations.map(\.type) ?? [])
        XCTAssertFalse(types.contains(NSPasteboard.PasteboardType.rtf.rawValue))
    }

    func testExcludingFilesSkipsAFileURLOnlyPasteboard() {
        let pasteboard = makeTestPasteboard("opts-no-files")
        let url = URL(fileURLWithPath: "/tmp/extendo-test-\(UUID().uuidString).txt")
        pasteboard.declareTypes([.fileURL], owner: nil)
        pasteboard.setString(url.absoluteString, forType: .fileURL)

        var options = ClipboardItem.CaptureOptions()
        options.includeFiles = false

        XCTAssertNil(ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options))
    }

    /// Copying an *image file* in Finder is the case where the two switches
    /// collide: `NSImage(pasteboard:)` resolves file URLs off disk, so with
    /// files off and images on the fallback would happily read screenshot.png
    /// back in and record its contents as an image item.
    func testExcludingFilesSkipsACopiedImageFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-imagefile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("screenshot.png")
        try pngData().write(to: url)

        let pasteboard = makeTestPasteboard("opts-no-files-image")
        pasteboard.declareTypes([.fileURL], owner: nil)
        pasteboard.setString(url.absoluteString, forType: .fileURL)
        // Guard against a vacuous pass: if the sandbox blocked the read, the
        // fallback couldn't have captured anything even without the fix.
        XCTAssertNotNil(NSImage(pasteboard: pasteboard),
                        "NSImage couldn't read the test image file — this test would prove nothing")

        var options = ClipboardItem.CaptureOptions()
        options.includeFiles = false
        options.includeImages = true

        XCTAssertNil(
            ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options),
            "an image file copied in Finder must not sneak in through the image fallback"
        )
    }

    func testCopiedImageFileIsStillCapturedWhenFilesAreOn() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-imagefile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("screenshot.png")
        try pngData().write(to: url)

        let pasteboard = makeTestPasteboard("opts-files-on-image")
        pasteboard.declareTypes([.fileURL], owner: nil)
        pasteboard.setString(url.absoluteString, forType: .fileURL)

        let item = ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil)

        XCTAssertNotNil(item)
        let types = Set(item?.representations.map(\.type) ?? [])
        XCTAssertTrue(types.contains(NSPasteboard.PasteboardType.fileURL.rawValue))
        // The image fallback still enriches the item with a rendered copy of
        // the file (long-standing behaviour, which is why `kind` is .image
        // rather than .file for a copied image file).
        XCTAssertTrue(types.contains(NSPasteboard.PasteboardType.png.rawValue))
    }

    func testPayloadLargerThanMaxItemBytesIsRejected() {
        let pasteboard = makeTestPasteboard("opts-too-big")
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(String(repeating: "x", count: 4096), forType: .string)

        var options = ClipboardItem.CaptureOptions()
        options.maxItemBytes = 1024

        XCTAssertNil(ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options))
    }

    func testPayloadAtOrBelowMaxItemBytesIsCaptured() {
        let pasteboard = makeTestPasteboard("opts-small-enough")
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("tiny", forType: .string)

        var options = ClipboardItem.CaptureOptions()
        options.maxItemBytes = 1024

        XCTAssertNotNil(ClipboardItem.snapshot(from: pasteboard, blobDirectory: nil, options: options))
    }

    func testOversizedPayloadLeavesNoBlobsOnDisk() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("extendo-blob-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pasteboard = makeTestPasteboard("opts-too-big-blob")
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(String(repeating: "x", count: 200 * 1024), forType: .string)

        var options = ClipboardItem.CaptureOptions()
        options.maxItemBytes = 1024

        let item = ClipboardItem.snapshot(
            from: pasteboard,
            inlineThreshold: 1024,
            blobDirectory: tempDir,
            options: options
        )

        XCTAssertNil(item)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(leftovers, [], "rejected item must not leave blobs behind")
    }
}
