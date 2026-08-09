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
    ///
    /// **Byte-preserving by construction.** `URLComponents` is used only as
    /// a gate ("is this whole string a URL with a scheme and host?") — never
    /// to reconstruct the result. Reassigning `.queryItems` and reading
    /// `.string` back re-encodes every surviving value from its *decoded*
    /// form, which silently corrupts anything with meaningful percent-
    /// encoding (`q=c%2B%2B` — a literal "+", i.e. "C++" — round-trips as
    /// `q=c++`, which a server reads as a *space*) and can punycode a raw-
    /// Unicode IDN host. So the actual edit is string surgery on `trimmed`:
    /// locate the fragment FIRST (`"#"` to end of string, or none), then
    /// find the query delimiter (`"?"`) only *before* that point — per RFC
    /// 3986, everything from the first "#" onward is fragment, so a later
    /// "?" (as in a hash-routed SPA link like
    /// `https://example.com/#/search?utm_source=x`) is fragment content,
    /// not a query delimiter, and must never be parsed as one. If no "?"
    /// exists before the fragment (or at all, when there's no fragment),
    /// the string is returned unchanged. Otherwise the query span (between
    /// that "?" and the fragment) is split on "&"; pairs whose name — the
    /// literal byte-run before the first "=", unmodified and NOT percent-
    /// decoded, or the whole pair if there's no "=" — matches the tracking
    /// list are dropped, survivors are rejoined in their original order,
    /// and the result is spliced back. Everything outside the dropped pairs
    /// — host, path, fragment (including any "?" inside it), surviving
    /// values, their percent-encoding — is untouched, copied byte-for-byte
    /// from `trimmed`. One accepted consequence of matching names
    /// literally: a percent-encoded tracking-param name (`%75tm_source`) is
    /// *not* recognized as tracking and survives — conservative by design,
    /// since decoding the name to match it would reopen the same
    /// corruption risk this rewrite exists to close.
    static func strippingTrackingParams(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme != nil,
              components.host != nil else {
            return text
        }

        // Fragment first: everything from the first "#" onward is fragment
        // content per RFC 3986, so a "?" inside it (hash-routed SPA links)
        // must not be mistaken for the query delimiter.
        let fragmentStart = trimmed.firstIndex(of: "#") ?? trimmed.endIndex
        guard let queryStart = trimmed[trimmed.startIndex..<fragmentStart].firstIndex(of: "?") else {
            return text
        }
        let afterQuery = trimmed.index(after: queryStart)
        let querySpan = trimmed[afterQuery..<fragmentStart]
        guard !querySpan.isEmpty else {
            return text
        }

        let pairs = querySpan.split(separator: "&", omittingEmptySubsequences: false)
        let survivors = pairs.filter { pair in
            let name = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? pair
            return !isTrackingParam(String(name))
        }
        guard survivors.count != pairs.count else {
            // Nothing to strip: return the original, unparsed text so
            // formatting quirks aren't introduced unnecessarily.
            return text
        }

        let prefix = trimmed[trimmed.startIndex..<queryStart]
        let suffix = trimmed[fragmentStart...] // "#..." or empty — untouched
        guard !survivors.isEmpty else {
            return String(prefix) + String(suffix)
        }
        return String(prefix) + "?" + survivors.joined(separator: "&") + String(suffix)
    }
}
