#if os(macOS)
import XCTest
@testable import extendo

final class SettingsSearchIndexTests: XCTestCase {

    func testIDsAreUnique() {
        let ids = SettingsSearchIndex.entries.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "duplicate settings-search IDs")
    }

    func testEveryPaneIsRepresented() {
        let panes = Set(SettingsSearchIndex.entries.map(\.pane))
        XCTAssertEqual(panes, Set(SettingsPane.allCases))
    }

    func testTitlesResolveToRealStrings() {
        for entry in SettingsSearchIndex.entries {
            let title = entry.title()
            XCTAssertFalse(title.isEmpty, "\(entry.id) has empty title")
            // L() returns the raw case name for unregistered keys — catch that.
            XCTAssertFalse(title.allSatisfy { $0.isLowercase || $0.isNumber },
                           "\(entry.id) title looks like a raw LocalizedString case: \(title)")
        }
    }

    func testCoversKnownSettingsSurface() {
        // Completeness guard: bump this floor whenever a setting is added.
        // (Raised from the brief's 22 to 24: 23 table rows + sync.wipeHistory,
        // a user-visible row found in SettingsView.swift but missing from the
        // brief's table — see task-2-report.md. Raised 24->25 for
        // general.launchAtLogin — see task-1-report.md. Raised 25->28 for
        // general.retention / clearOnQuit / clearHistory — see task-2-report.md.
        // Raised 28->32 for the four Capture rows — see task-3-report.md.
        // Raised 32->34 for appearance.menuBarIcon / appearance.hideMenuBarIcon
        // — see task-4-report.md. Raised 34->36 for general.autoPaste /
        // general.plainTextDefault — see task-5-report.md. Raised 36->38 for
        // general.sensitiveLifetime / general.neverCaptureSensitive — see
        // Tier 2 task-1-report.md. Raised 38->39 for blocklist.contentPatterns
        // — see Tier 2 task-2-report.md. Raised 39->41 for
        // general.trimWhitespace / general.stripTracking — see Tier 2
        // task-3-report.md.)
        // Raised 41->42 for general.fuzzySearch — see Tier 2 task-4-report.md.
        // Raised 42->43 for general.plainTextHotkey — see Tier 2 task-5-report.md.
        // Raised 43->45 for general.closeAfterPaste / general.targetDisplay —
        // see Tier 3 task-1-report.md.
        // Raised 45->48 for appearance.titleLines / appearance.timestamps /
        // appearance.hintChips — see Tier 3 task-2-report.md.
        // Raised 48->50 for general.soundOnCopy / general.language — see
        // Tier 3 task-3-report.md.
        // Raised 50->51 for general.importExport — see Tier 3 task-4-report.md.
        // Raised 51->52 for general.updates — see Tier 3 task-5-report.md.
        XCTAssertGreaterThanOrEqual(SettingsSearchIndex.entries.count, 52)
    }
}
#endif // os(macOS)
