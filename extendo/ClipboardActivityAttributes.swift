import Foundation
// `ActivityKit` is importable on macOS too (for iPhone Mirroring scenarios)
// but the `ActivityAttributes` protocol itself is iOS-only. Gate on the OS
// to keep the macOS build green; the iOS target and widget extension still
// pick this file up via the shared `extendo/` folder.
#if os(iOS)
import ActivityKit

/// State shared between the main app (which starts/updates the activity) and
/// the widget extension (which renders it on lock screen + Dynamic Island).
struct ClipboardActivityAttributes: ActivityAttributes {
    public typealias ContentState = State

    public struct State: Codable, Hashable {
        /// UUID of the item currently shown. The widget uses this in the
        /// Copy intent to look the item back up from the shared snapshot.
        var itemID: UUID
        /// Short preview text (≤ 120 chars). Truncated by the app before
        /// pushing — Live Activity payloads have tight size limits.
        var previewText: String
        /// One of "text", "richText", "image", "file" — drives the SF Symbol
        /// the activity renders next to the preview.
        var kind: String
        /// Source app bundle ID, if known, displayed as a footer chip.
        var sourceLabel: String?
        /// When the item was originally captured. Used for the relative
        /// timestamp shown in the lock-screen view.
        var capturedAt: Date
    }

    /// Static activity-level info. Currently empty — every interesting field
    /// is in ContentState. Kept as a placeholder so future versions can ship
    /// activity-level config without breaking existing live activities.
    var sessionStart: Date
}
#endif
