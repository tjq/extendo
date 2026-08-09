import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Cross-platform UTI catalogues
//
// The macOS pasteboard constants (NSPasteboard.PasteboardType.string, etc.)
// resolve to these stable UTI strings; using the literals lets the struct
// compile on iOS without an AppKit import.

private let plainTextTypesStatic: [String] = [
    "public.utf8-plain-text",
    "public.plain-text",
    "public.text",
    "NSStringPboardType",
]

private let richTextTypesStatic: [String] = [
    "public.rtf",
    "public.html",
    "Apple HTML pasteboard type",
]

private let imageTypesStatic: [String] = [
    "public.tiff",
    "public.png",
    "public.jpeg",
]

private let fileTypesStatic: [String] = [
    "public.file-url",
]

/// A single entry in the clipboard history.
///
/// An item stores the full set of pasteboard representations that were on the
/// pasteboard when it was captured (text, RTF, image, file URLs, etc.) so the
/// item can be restored exactly when re-pasted.
public struct ClipboardItem: Identifiable, Codable, Equatable {
    public let id: UUID
    public var createdAt: Date
    public var isPinned: Bool
    public var sourceBundleIdentifier: String?
    public var representations: [Representation]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        isPinned: Bool = false,
        sourceBundleIdentifier: String? = nil,
        representations: [Representation]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.representations = representations
    }

    /// Which pasteboard contents a capture is allowed to record, and how big a
    /// single copy may get. Pure Foundation so the iOS target compiles it too;
    /// only the macOS `snapshot(from:)` path currently consults it.
    ///
    /// `includeRichText` is about *capture* — dropping it means the formatted
    /// representations are never recorded. The separate `popupShowsRichText`
    /// appearance flag only changes how already-captured items render.
    struct CaptureOptions {
        var includeImages = true
        var includeFiles = true
        var includeRichText = true
        var maxItemBytes = Int.max

        static let all = CaptureOptions()
    }

    /// A single pasteboard type+payload pair.
    ///
    /// Small payloads are stored inline (base64-encoded in JSON); larger
    /// payloads are stored as external files referenced by relative path.
    public struct Representation: Codable, Equatable {
        public let type: String
        public var payload: Payload

        public init(type: String, payload: Payload) {
            self.type = type
            self.payload = payload
        }
    }

    public enum Payload: Codable, Equatable {
        case inline(Data)
        case external(String) // relative path within the blob directory

        enum CodingKeys: String, CodingKey {
            case kind
            case data
            case path
        }

        private enum Kind: String, Codable {
            case inline
            case external
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try container.decode(Kind.self, forKey: .kind)
            switch kind {
            case .inline:
                let data = try container.decode(Data.self, forKey: .data)
                self = .inline(data)
            case .external:
                let path = try container.decode(String.self, forKey: .path)
                self = .external(path)
            }
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .inline(let data):
                try container.encode(Kind.inline, forKey: .kind)
                try container.encode(data, forKey: .data)
            case .external(let path):
                try container.encode(Kind.external, forKey: .kind)
                try container.encode(path, forKey: .path)
            }
        }
    }
}

// MARK: - Item kind / preview

extension ClipboardItem {
    public enum Kind: Equatable {
        case text
        case richText      // RTF or HTML
        case image
        case file          // one or more file URLs
        case other
    }

    /// What this item is, for display purposes. Resolved from the representations.
    public var kind: Kind {
        if hasType(matching: imageTypes) { return .image }
        if hasType(matching: fileTypes) { return .file }
        if hasType(matching: richTextTypes) { return .richText }
        if hasType(matching: plainTextTypes) { return .text }
        return .other
    }

    /// A short, human-readable label for the item — used by menu bar entries and
    /// the popup. Always returns *something* useful even for non-text items.
    public var displayText: String {
        switch kind {
        case .text, .richText:
            return loadPlainText() ?? "(empty)"
        case .image:
            if let size = imagePixelSize {
                return "Image \(Int(size.width))×\(Int(size.height))"
            }
            return "Image"
        case .file:
            let names = fileURLs.map { $0.lastPathComponent }
            if names.isEmpty { return "File" }
            if names.count == 1 { return names[0] }
            return "\(names[0]) +\(names.count - 1) more"
        case .other:
            return "Clipboard item"
        }
    }

    /// What we feed into search. For text items this is the actual text; for
    /// file/image items, the filename or kind label.
    public var searchableText: String {
        switch kind {
        case .text, .richText:
            return loadPlainText() ?? ""
        case .file:
            return fileURLs.map { $0.lastPathComponent }.joined(separator: " ")
        case .image:
            return "image"
        case .other:
            return ""
        }
    }

    /// Raw image data for the first image representation, if any. Cross-platform
    /// — callers wrap it in `NSImage(data:)` or `UIImage(data:)` as needed.
    public func loadImageData(from blobDirectory: URL?) -> Data? {
        for type in imageTypes {
            if let data = data(for: type, from: blobDirectory) {
                return data
            }
        }
        return nil
    }

    #if canImport(AppKit)
    /// Decoded NSImage if this item has an image representation. Returns nil
    /// for non-image items or if decoding fails.
    func loadImage(from blobDirectory: URL?) -> NSImage? {
        guard let data = loadImageData(from: blobDirectory) else { return nil }
        return NSImage(data: data)
    }
    #endif

    #if canImport(UIKit)
    public func loadUIImage(from blobDirectory: URL?) -> UIImage? {
        guard let data = loadImageData(from: blobDirectory) else { return nil }
        return UIImage(data: data)
    }
    #endif

    /// File URLs decoded from any file-url representations.
    public var fileURLs: [URL] {
        var result: [URL] = []
        for rep in representations where fileTypes.contains(rep.type) {
            if case .inline(let data) = rep.payload,
               let s = String(data: data, encoding: .utf8),
               let url = URL(string: s) {
                result.append(url)
            }
        }
        return result
    }

    /// Image pixel dimensions, if known cheaply.
    public var imagePixelSize: CGSize? {
        #if canImport(AppKit)
        for type in imageTypes {
            if let rep = representations.first(where: { $0.type == type }),
               case .inline(let data) = rep.payload,
               let image = NSImage(data: data) {
                return image.size
            }
        }
        return nil
        #elseif canImport(UIKit)
        for type in imageTypes {
            if let rep = representations.first(where: { $0.type == type }),
               case .inline(let data) = rep.payload,
               let image = UIImage(data: data) {
                return image.size
            }
        }
        return nil
        #else
        return nil
        #endif
    }

    private func loadPlainText() -> String? {
        for type in plainTextTypes {
            if let data = data(for: type, from: nil),
               let s = String(data: data, encoding: .utf8) {
                return s
            }
        }
        return nil
    }

    /// Decode RTF/HTML into an AttributedString suitable for SwiftUI `Text`.
    /// Returns nil for items without rich-text representations or decode failures.
    public func loadAttributedPreview(from blobDirectory: URL? = nil) -> AttributedString? {
        let rtfTypes = ["public.rtf"]
        let htmlTypes = ["public.html", "Apple HTML pasteboard type"]

        for type in rtfTypes {
            if let data = data(for: type, from: blobDirectory),
               let ns = try? NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil
               ) {
                return AttributedString(ns)
            }
        }
        for type in htmlTypes {
            if let data = data(for: type, from: blobDirectory),
               let ns = try? NSAttributedString(
                    data: data,
                    options: [
                        .documentType: NSAttributedString.DocumentType.html,
                        .characterEncoding: String.Encoding.utf8.rawValue
                    ],
                    documentAttributes: nil
               ) {
                return AttributedString(ns)
            }
        }
        return nil
    }

    private func data(for type: String, from blobDirectory: URL?) -> Data? {
        guard let rep = representations.first(where: { $0.type == type }) else { return nil }
        switch rep.payload {
        case .inline(let data):
            return data
        case .external(let relative):
            guard let blobDirectory = blobDirectory else { return nil }
            let url = blobDirectory.appendingPathComponent(relative)
            return try? Data(contentsOf: url)
        }
    }

    private func hasType(matching candidates: [String]) -> Bool {
        return representations.contains { rep in candidates.contains(rep.type) }
    }

    // MARK: - Type catalogues

    private var plainTextTypes: [String] { plainTextTypesStatic }
    private var richTextTypes: [String] { richTextTypesStatic }
    private var imageTypes: [String] { imageTypesStatic }
    private var fileTypes: [String] { fileTypesStatic }
}

// MARK: - macOS pasteboard interop

#if canImport(AppKit)
extension ClipboardItem {
    /// Build a ClipboardItem snapshot from the current contents of an NSPasteboard.
    ///
    /// `inlineThreshold` is the size in bytes above which a representation's
    /// payload will be stored externally (caller is responsible for writing it
    /// to disk under the blob directory). Returns nil if the pasteboard had
    /// no representable types.
    ///
    /// `options` narrows what counts as representable and caps the total size
    /// of a single capture. Payloads are collected in memory and measured
    /// *before* anything is written, so a rejected copy never touches disk.
    static func snapshot(
        from pasteboard: NSPasteboard,
        sourceBundleIdentifier: String? = nil,
        inlineThreshold: Int = 64 * 1024,
        blobDirectory: URL? = nil,
        options: CaptureOptions = .all
    ) -> ClipboardItem? {
        guard let types = pasteboard.types, !types.isEmpty else { return nil }

        let id = UUID()
        var representations: [Representation] = []

        // We only capture types we know how to render or restore meaningfully,
        // minus whatever the user has switched off in Settings → Capture.
        var interesting = plainTextTypesStatic
        if options.includeRichText { interesting += richTextTypesStatic }
        if options.includeImages { interesting += imageTypesStatic }
        if options.includeFiles { interesting += fileTypesStatic }
        let interestingTypes = Set(interesting)

        func store(_ data: Data, as typeID: String) {
            let payload: Payload
            if data.count <= inlineThreshold || blobDirectory == nil {
                payload = .inline(data)
            } else {
                let filename = "\(id.uuidString)/\(representations.count).bin"
                let target = blobDirectory!.appendingPathComponent(filename)
                do {
                    try FileManager.default.createDirectory(
                        at: target.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try data.write(to: target)
                    payload = .external(filename)
                } catch {
                    payload = .inline(data)
                }
            }
            representations.append(Representation(type: typeID, payload: payload))
        }

        // Collect first, store second: the size cap has to be decided on the
        // raw payloads so an oversized copy is rejected before `store` can
        // externalize any of it to the blob directory.
        var collected: [(type: String, data: Data)] = []

        for type in types {
            guard interestingTypes.contains(type.rawValue) else { continue }
            guard let data = pasteboard.data(forType: type), !data.isEmpty else { continue }
            collected.append((type.rawValue, data))
        }

        // Image fallback: some apps put images on the pasteboard using legacy
        // type identifiers (NSImage Pasteboard types, "Apple PNG pasteboard
        // type", etc.) that we don't enumerate above. NSImage(pasteboard:)
        // bypasses this — it returns whatever image is present regardless of
        // exact type. If we didn't capture any image-typed representation yet
        // but there is an image, grab a canonical PNG/TIFF copy.
        //
        // The fallback also resolves *file URLs* off disk, so it has to respect
        // `includeFiles` too: with files switched off, a screenshot.png copied
        // in Finder would otherwise come back in through this door as image
        // data, even though its only interesting type was filtered out above.
        let hasImageRep = collected.contains { imageTypesStatic.contains($0.type) }
        let offersFileURLs = types.contains { fileTypesStatic.contains($0.rawValue) }
        let fallbackAllowed = options.includeImages && (options.includeFiles || !offersFileURLs)
        if fallbackAllowed, !hasImageRep, let image = NSImage(pasteboard: pasteboard) {
            // Prefer PNG (smaller, lossless) over TIFF when both are derivable.
            if let tiff = image.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                collected.append((NSPasteboard.PasteboardType.png.rawValue, png))
            } else if let tiff = image.tiffRepresentation {
                collected.append((NSPasteboard.PasteboardType.tiff.rawValue, tiff))
            }
        }

        let totalBytes = collected.reduce(0) { $0 + $1.data.count }
        guard totalBytes <= options.maxItemBytes else { return nil }

        for entry in collected {
            store(entry.data, as: entry.type)
        }

        #if DEBUG
        NSLog("[extendo capture] types=%@ captured=%@",
              types.map { $0.rawValue }.joined(separator: ","),
              representations.map { $0.type }.joined(separator: ","))
        #endif

        guard !representations.isEmpty else { return nil }

        return ClipboardItem(
            id: id,
            sourceBundleIdentifier: sourceBundleIdentifier,
            representations: representations
        )
    }

    /// Write this item's representations to the given pasteboard, ready to be
    /// pasted (e.g., by the user pressing Cmd+V).
    func write(to pasteboard: NSPasteboard, blobDirectory: URL?) {
        pasteboard.clearContents()
        let nsTypes = representations.map { NSPasteboard.PasteboardType($0.type) }
        pasteboard.declareTypes(nsTypes, owner: nil)
        for rep in representations {
            let data: Data?
            switch rep.payload {
            case .inline(let d):
                data = d
            case .external(let relative):
                guard let blobDirectory = blobDirectory else { continue }
                data = try? Data(contentsOf: blobDirectory.appendingPathComponent(relative))
            }
            if let data = data {
                pasteboard.setData(data, forType: NSPasteboard.PasteboardType(rep.type))
            }
        }
    }
}
#endif

// MARK: - iOS pasteboard interop

#if canImport(UIKit) && !targetEnvironment(macCatalyst)
extension ClipboardItem {
    /// Copy this item's plain or rich text onto the system pasteboard. Images
    /// are copied as the image data; files/other kinds are no-ops on iOS.
    public func writeToUIPasteboard(_ pasteboard: UIPasteboard = .general, blobDirectory: URL? = nil) {
        var items: [[String: Any]] = [[:]]
        var didSet = false

        for rep in representations {
            let data: Data?
            switch rep.payload {
            case .inline(let d): data = d
            case .external(let relative):
                guard let blobDirectory = blobDirectory else { continue }
                data = try? Data(contentsOf: blobDirectory.appendingPathComponent(relative))
            }
            guard let data = data else { continue }

            switch rep.type {
            case "public.utf8-plain-text", "public.plain-text", "public.text":
                if let s = String(data: data, encoding: .utf8) {
                    items[0]["public.utf8-plain-text"] = s
                    didSet = true
                }
            case "public.rtf":
                items[0]["public.rtf"] = data
                didSet = true
            case "public.html", "Apple HTML pasteboard type":
                if let s = String(data: data, encoding: .utf8) {
                    items[0]["public.html"] = s
                    didSet = true
                }
            case "public.png":
                items[0]["public.png"] = data
                didSet = true
            case "public.jpeg":
                items[0]["public.jpeg"] = data
                didSet = true
            case "public.tiff":
                items[0]["public.tiff"] = data
                didSet = true
            default:
                continue
            }
        }

        if didSet {
            pasteboard.items = items
        }
    }
}
#endif

// MARK: - Sensitive-data detection

extension ClipboardItem {
    /// Well-known pasteboard types that should never be captured into history.
    /// These are set by password managers, screenshot tools, and clipboard
    /// utilities to mark content as transient or sensitive.
    ///
    /// Reference: https://nspasteboard.org/
    public static let sensitivePasteboardTypes: Set<String> = [
        // nspasteboard.org community markers
        "org.nspasteboard.TransientType",
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.AutoGeneratedType",
        "de.petermaurer.TransientPasteboardType",
        // Apple-private markers (Keychain autofill, Apple Pay surfaces)
        "com.apple.is-sensitive",
        "com.apple.iokit.hid.transient",
        // 1Password's own concealed marker
        "com.agilebits.onepassword",
        // TextExpander / similar — content is templated rather than user-copy
        "com.typeit4me.clipping",
        "Pasteboard generator type",
    ]

    /// Default bundle identifiers for apps whose clipboard activity should be
    /// ignored by default (password managers, secrets vaults, crypto wallets).
    public static let defaultIgnoredBundleIdentifiers: Set<String> = [
        // 1Password
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx",
        "com.agilebits.onepassword7-helper",
        "com.1password.1password",
        "com.1password.1password-launcher",
        // Bitwarden
        "com.bitwarden.desktop",
        // LastPass
        "com.lastpass.LastPass",
        "com.lastpass.LastPassMacDesktop",
        // Dashlane
        "com.dashlane.Dashlane",
        "com.dashlane.dashlanephonefinal",
        // Keeper
        "com.callpod.keeperdesktop",
        // KeePass family
        "org.keepassxc.keepassxc",
        "com.kpx.macpass",
        "com.kyladey.KeePassium",
        "net.antelle.keeweb",
        // Apple's own password / keychain surfaces
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        // 2FA / one-time-code apps
        "com.authy.authy-mac",
        "com.app77.osx.OTPManager",
        "io.tildesoft.RaivoOTP-Mac",
        // Crypto wallets — clipboard is a frequent attack surface here
        "com.metamask.macos",
        "com.electrum.electrum",
        // Misc utilities that copy non-user content
        "com.macpaw.site.theunarchiver",
        "com.macpaw.HiddenMe",
    ]

    #if canImport(AppKit)
    /// Returns true if the pasteboard's current contents look sensitive and
    /// should be skipped (set by a password manager, marked concealed, etc.).
    static func pasteboardShouldBeIgnored(
        _ pasteboard: NSPasteboard,
        ignoredBundleIdentifiers: Set<String>,
        sourceBundleIdentifier: String?
    ) -> Bool {
        if let source = sourceBundleIdentifier,
           ignoredBundleIdentifiers.contains(source) {
            return true
        }
        guard let types = pasteboard.types else { return false }
        for type in types {
            if sensitivePasteboardTypes.contains(type.rawValue) {
                return true
            }
        }
        return false
    }
    #endif
}

#if DEBUG
extension ClipboardItem {
    /// Build a plain-text preview item, useful for SwiftUI #Preview blocks.
    public static func previewText(_ string: String, pinned: Bool = false) -> ClipboardItem {
        let rep = Representation(
            type: "public.utf8-plain-text",
            payload: .inline(Data(string.utf8))
        )
        return ClipboardItem(isPinned: pinned, representations: [rep])
    }

    /// Build a file-URL item from one or more paths — the `.file`-kind
    /// counterpart to `previewText(_:)`, for previews and for tests that need
    /// an item whose `searchableText` is filenames rather than content.
    public static func previewFile(_ paths: [String], pinned: Bool = false) -> ClipboardItem {
        let reps = paths.map { path in
            Representation(
                type: "public.file-url",
                payload: .inline(Data(URL(fileURLWithPath: path).absoluteString.utf8))
            )
        }
        return ClipboardItem(isPinned: pinned, representations: reps)
    }
}
#endif
