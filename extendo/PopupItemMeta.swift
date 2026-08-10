import Foundation

/// Pure classification/formatting helpers for popup rows (text stats, hex
/// color detection, link detection, relative timestamps, day grouping).
/// UI-framework-free so the behavior stays trivially unit-testable.
enum PopupItemMeta {
    // MARK: - Text stats

    struct TextStats: Equatable {
        let characters: Int
        let words: Int
        let lines: Int
    }

    static func textStats(for text: String) -> TextStats {
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        let lines = text.isEmpty
            ? 0
            : text.split(separator: "\n", omittingEmptySubsequences: false).count
        return TextStats(characters: text.count, words: words, lines: lines)
    }

    /// Compact "286c 42w 14L" label. The line count only appears for
    /// multi-line content so single-line snippets stay short.
    static func statsLabel(for text: String) -> String {
        let stats = textStats(for: text)
        var parts = ["\(stats.characters)c", "\(stats.words)w"]
        if stats.lines > 1 {
            parts.append("\(stats.lines)L")
        }
        return parts.joined(separator: "  ")
    }

    // MARK: - Content classification

    /// Normalized "#RRGGBB" when the text is a bare CSS-style hex color
    /// (#RGB, #RRGGBB or #RRGGBBAA); nil otherwise.
    static func colorHex(from text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("#") else { return nil }
        t.removeFirst()
        guard t.allSatisfy({ $0.isHexDigit }) else { return nil }
        switch t.count {
        case 3:
            let expanded = t.map { "\($0)\($0)" }.joined()
            return "#" + expanded.uppercased()
        case 6, 8:
            return "#" + t.prefix(6).uppercased()
        default:
            return nil
        }
    }

    /// URL when the text is a single web link (http/https, no surrounding
    /// prose); nil otherwise.
    static func linkURL(from text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty,
              !t.contains(where: { $0.isWhitespace || $0.isNewline }),
              let url = URL(string: t),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    // MARK: - Timestamps

    /// "now" under a minute, then an abbreviated relative offset ("6 min ago").
    static func relativeTimeLabel(from date: Date, to now: Date = Date()) -> String {
        if now.timeIntervalSince(date) < 60 {
            return "now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }

    // MARK: - Meta line assembly

    /// Joins a row's meta components, dropping blanks so a suppressed part
    /// (e.g. the timestamp, with "Show timestamps" off) can't leave a double
    /// separator behind. An empty result means the row has no meta line to
    /// show and should collapse it rather than render an empty one.
    static func metaLine(_ parts: [String]) -> String {
        parts
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "  ")
    }

    // MARK: - Day grouping

    /// Grouping key for date section headers: midnight of the item's day.
    static func dayKey(for date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    /// Localized section title for a day ("Today" / "Yesterday" / "Jul 14, 2026").
    static func sectionTitle(for day: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: day)
    }

    // MARK: - Byte sizes

    /// "37.9 KB" / "7.5 MB" style label.
    static func byteCountLabel(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    /// Total payload size of an item across all representations. External
    /// payloads are stat'ed on disk; unreadable ones count as zero.
    static func byteSize(of item: ClipboardItem, blobDirectory: URL?) -> Int {
        var total = 0
        for rep in item.representations {
            switch rep.payload {
            case .inline(let data):
                total += data.count
            case .external(let relative):
                guard let blobDirectory else { continue }
                let url = blobDirectory.appendingPathComponent(relative)
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                total += (attributes?[.size] as? Int) ?? 0
            }
        }
        return total
    }
}
