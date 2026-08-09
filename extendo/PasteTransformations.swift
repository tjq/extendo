import Foundation

/// Pure string transforms applied at paste time — trim whitespace and strip
/// tracking query parameters from links. No platform guard: this needs to
/// compile as part of `ExtendoCore` for the iOS companion too (see
/// `Package.swift`), and everything here is plain `Foundation`
/// (`CharacterSet`, `URLComponents`).
enum PasteTransformations {

    /// Known tracking query-parameter names stripped by
    /// `strippingTrackingParams(from:)`. `utm_` is a prefix match (covers
    /// `utm_source`, `utm_campaign`, `utm_medium`, etc.); the rest are exact
    /// names used by specific ad/analytics platforms.
    private static let exactTrackingParams: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_eid", "igshid", "twclid", "vero_id",
    ]

    private static func isTrackingParam(_ name: String) -> Bool {
        name.hasPrefix("utm_") || exactTrackingParams.contains(name)
    }

    /// Pure string transforms applied at paste time. Order: trim first, then
    /// tracking-param stripping (the stripper requires a parseable bare URL,
    /// so leading/trailing whitespace has to be gone first for it to see one).
    static func apply(_ text: String, trim: Bool, stripTracking: Bool) -> String {
        var result = text
        if trim {
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if stripTracking {
            result = strippingTrackingParams(from: result)
        }
        return result
    }

    /// Removes known tracking query parameters (`utm_*` prefix, `fbclid`,
    /// `gclid`, `dclid`, `msclkid`, `mc_eid`, `igshid`, `twclid`, `vero_id`)
    /// from `text` ONLY when the whole trimmed string parses as a URL with a
    /// scheme and host via `URLComponents`. Non-URL text — including prose
    /// that happens to contain "utm_source" — returns unchanged, as does a
    /// schemeless string like "example.com/page?utm_source=x" (no scheme to
    /// parse). Empty query after stripping drops the "?" entirely. Fragment
    /// and the relative order of surviving params are preserved.
    static func strippingTrackingParams(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              components.scheme != nil,
              components.host != nil else {
            return text
        }

        guard let items = components.queryItems, !items.isEmpty else {
            return text
        }

        let surviving = items.filter { !isTrackingParam($0.name) }
        guard surviving.count != items.count else {
            // Nothing to strip: return the original, unparsed text so
            // formatting quirks URLComponents doesn't preserve (e.g. a
            // trailing "?" with no query) aren't introduced unnecessarily.
            return text
        }

        components.queryItems = surviving.isEmpty ? nil : surviving
        // Dropping `queryItems` to nil is what removes the "?" entirely;
        // an empty array would round-trip through URLComponents as "?".
        return components.string ?? text
    }
}
