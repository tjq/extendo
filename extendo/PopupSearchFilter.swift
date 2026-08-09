import Foundation

/// Filter predicate for the clipboard popup's search box. Exact mode
/// reproduces the popup's original substring behavior verbatim; fuzzy mode
/// widens it to a scattered-letters subsequence match via `FuzzyMatch`.
enum PopupSearchFilter {
    static func matches(query: String, candidate: String, fuzzy: Bool) -> Bool {
        guard !query.isEmpty else { return true }
        if fuzzy {
            return FuzzyMatch.score(query: query, candidate: candidate) != nil
        }
        return candidate.lowercased().contains(query.lowercased())
    }
}
