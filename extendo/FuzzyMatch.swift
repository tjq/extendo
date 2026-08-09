import Foundation

/// Subsequence fuzzy matcher for settings search. Deliberately tiny:
/// no gap penalties or backtracking — candidates are short setting titles.
enum FuzzyMatch {
    /// nil = query is not a subsequence of candidate. Higher = better.
    /// Scoring: each matched char is worth 1, +2 per char of the current
    /// consecutive run, +8 when the match lands on a word start.
    static func score(query: String, candidate: String) -> Int? {
        let q = Array(query.searchFolded())
        let c = Array(candidate.searchFolded())
        guard !q.isEmpty else { return 0 }

        var score = 0
        var run = 0
        var qi = 0
        for ci in c.indices {
            guard qi < q.count else { break }
            if c[ci] == q[qi] {
                run += 1
                score += 1 + 2 * run
                let atWordStart = ci == 0 || c[ci - 1] == " " || c[ci - 1] == "-"
                if atWordStart { score += 8 }
                qi += 1
            } else {
                run = 0
            }
        }
        return qi == q.count ? score : nil
    }
}

extension String {
    /// Case- and diacritic-folded form used for all search comparisons.
    func searchFolded() -> String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
