#if os(macOS)
import Foundation
import Combine

struct SettingsSearchResult: Identifiable {
    let entry: SettingsSearchEntry
    let score: Int
    var id: String { entry.id }
}

/// Ranks the settings index against the live query. Matches the localized
/// title, the English title, and English keywords; best score wins so
/// search works in any UI language.
final class SettingsSearchModel: ObservableObject {
    @Published var query: String = ""

    var results: [SettingsSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        return SettingsSearchIndex.entries
            .compactMap { entry -> SettingsSearchResult? in
                var candidates = [entry.title(), entry.englishTitle]
                candidates.append(contentsOf: entry.keywords)
                let best = candidates
                    .compactMap { FuzzyMatch.score(query: trimmed, candidate: $0) }
                    .max()
                guard let score = best else { return nil }
                return SettingsSearchResult(entry: entry, score: score)
            }
            .sorted { $0.score > $1.score }
    }
}
#endif
