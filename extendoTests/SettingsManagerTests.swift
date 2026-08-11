import XCTest
@testable import extendo

final class SettingsManagerTests: XCTestCase {

    var sut: SettingsManager!

    override func setUp() {
        super.setUp()
        sut = SettingsManager.shared
        sut.resetToDefaults()
    }

    override func tearDown() {
        sut.resetToDefaults()
        sut = nil
        super.tearDown()
    }

    // MARK: - Default Shortcuts Tests

    func testDefaultShortcutsCount() {
        XCTAssertEqual(sut.shortcuts.count, 10, "Should have 10 default shortcuts (digits 1-9 and 0)")
    }

    func testDefaultShortcutKeyCodes() {
        let expectedKeyCodes: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

        for (index, expectedKeyCode) in expectedKeyCodes.enumerated() {
            XCTAssertEqual(sut.shortcuts[index].keyCode, expectedKeyCode,
                          "Shortcut \(index) should have keyCode \(expectedKeyCode)")
        }
    }

    func testDefaultShortcutKeyNames() {
        let expectedKeyNames = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

        for (index, expectedKeyName) in expectedKeyNames.enumerated() {
            XCTAssertEqual(sut.shortcuts[index].keyName, expectedKeyName,
                          "Shortcut \(index) should have keyName '\(expectedKeyName)'")
        }
    }

    // MARK: - Update Shortcut Tests

    func testUpdateShortcut() {
        sut.updateShortcut(at: 0, keyCode: 0, keyName: "A")

        XCTAssertEqual(sut.shortcuts[0].keyCode, 0)
        XCTAssertEqual(sut.shortcuts[0].keyName, "A")
    }

    func testUpdateShortcutAtInvalidIndexDoesNothing() {
        let originalShortcuts = sut.shortcuts

        sut.updateShortcut(at: -1, keyCode: 99, keyName: "Invalid")
        sut.updateShortcut(at: 100, keyCode: 99, keyName: "Invalid")

        XCTAssertEqual(sut.shortcuts, originalShortcuts, "Shortcuts should remain unchanged for invalid indices")
    }

    func testUpdateShortcutAtBoundary() {
        sut.updateShortcut(at: 9, keyCode: 44, keyName: "J")

        XCTAssertEqual(sut.shortcuts[9].keyCode, 44)
        XCTAssertEqual(sut.shortcuts[9].keyName, "J")
    }

    func testUpdateShortcutReturnsTrueOnSuccess() {
        let accepted = sut.updateShortcut(at: 0, keyCode: 0, keyName: "A")

        XCTAssertTrue(accepted)
    }

    /// The slot-side guard symmetric to `updatePopupShortcut`'s and
    /// `updatePlainTextPasteShortcut`'s: a numeric slot must not be
    /// assignable to a keyCode the popup shortcut already owns, or the two
    /// would silently fight over the same Carbon registration.
    func testUpdateShortcutRejectsKeyCodeTakenByPopupShortcut() {
        let popupKeyCode = sut.popupShortcut!.keyCode
        let originalShortcut = sut.shortcuts[0]

        let accepted = sut.updateShortcut(at: 0, keyCode: popupKeyCode, keyName: "V")

        XCTAssertFalse(accepted)
        XCTAssertEqual(sut.shortcuts[0], originalShortcut)
    }

    func testUpdateShortcutRejectsKeyCodeTakenByPlainTextPasteShortcut() {
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        let originalShortcut = sut.shortcuts[0]

        let accepted = sut.updateShortcut(at: 0, keyCode: 15, keyName: "R")

        XCTAssertFalse(accepted)
        XCTAssertEqual(sut.shortcuts[0], originalShortcut)
    }

    // MARK: - Reset to Defaults Tests

    func testResetToDefaults() {
        sut.updateShortcut(at: 0, keyCode: 0, keyName: "A")
        sut.updateShortcut(at: 1, keyCode: 1, keyName: "S")

        sut.resetToDefaults()

        XCTAssertEqual(sut.shortcuts, KeyboardShortcut.defaultShortcuts)
    }

    // MARK: - Get Index for KeyCode Tests

    func testGetIndexForExistingKeyCode() {
        let index = sut.getIndexForKeyCode(18) // "1" key
        XCTAssertEqual(index, 0)
    }

    func testGetIndexForNonExistingKeyCode() {
        let index = sut.getIndexForKeyCode(999)
        XCTAssertNil(index)
    }

    func testGetIndexForAllDefaultKeyCodes() {
        let keyCodes: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

        for (expectedIndex, keyCode) in keyCodes.enumerated() {
            let actualIndex = sut.getIndexForKeyCode(keyCode)
            XCTAssertEqual(actualIndex, expectedIndex, "KeyCode \(keyCode) should be at index \(expectedIndex)")
        }
    }

    func testGetIndexAfterUpdate() {
        sut.updateShortcut(at: 2, keyCode: 99, keyName: "Custom")

        let index = sut.getIndexForKeyCode(99)
        XCTAssertEqual(index, 2)

        let oldIndex = sut.getIndexForKeyCode(20)
        XCTAssertNil(oldIndex)
    }

    /// Mirrors the existing popup-shortcut exclusion just above: a keyCode
    /// claimed by the plain-text-paste hotkey must never resolve to a slot
    /// index either, or a numeric slot could fire alongside it.
    func testGetIndexForKeyCodeExcludesPlainTextPasteShortcut() {
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")

        XCTAssertNil(sut.getIndexForKeyCode(15))
    }

    // MARK: - Notification Tests

    func testShortcutsChangeNotificationPosted() {
        let expectation = XCTestExpectation(description: "Notification posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .shortcutsDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.updateShortcut(at: 0, keyCode: 0, keyName: "A")

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Max History Count Tests

    func testDefaultMaxHistoryCount() {
        XCTAssertEqual(sut.maxHistoryCount, SettingsManager.defaultMaxHistoryCount)
    }

    func testMaxHistoryCountClampsBelowMinimum() {
        sut.maxHistoryCount = 1
        XCTAssertEqual(sut.maxHistoryCount, SettingsManager.minHistoryCount)
    }

    func testMaxHistoryCountClampsAboveMaximum() {
        sut.maxHistoryCount = 999_999
        XCTAssertEqual(sut.maxHistoryCount, SettingsManager.maxAllowedHistoryCount)
    }

    func testMaxHistoryCountAcceptsValidValue() {
        sut.maxHistoryCount = 50
        XCTAssertEqual(sut.maxHistoryCount, 50)
    }

    func testHistoryCapChangeNotificationPosted() {
        let expectation = XCTestExpectation(description: "Cap change notification posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .historyCapDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.maxHistoryCount = 75

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Capture Settings Tests

    func testCaptureContentTypesDefaultToOn() {
        XCTAssertTrue(sut.captureImages)
        XCTAssertTrue(sut.captureFiles)
        XCTAssertTrue(sut.captureRichText)
    }

    func testDefaultMaxItemBytes() {
        XCTAssertEqual(sut.maxItemBytes, SettingsManager.defaultMaxItemBytes)
    }

    func testMaxItemBytesClampsBelowMinimum() {
        sut.maxItemBytes = 1
        XCTAssertEqual(sut.maxItemBytes, SettingsManager.minItemBytes)
    }

    func testMaxItemBytesClampsAboveMaximum() {
        sut.maxItemBytes = 10_000_000_000
        XCTAssertEqual(sut.maxItemBytes, SettingsManager.maxAllowedItemBytes)
    }

    func testMaxItemBytesAcceptsValidValue() {
        sut.maxItemBytes = 20_000_000
        XCTAssertEqual(sut.maxItemBytes, 20_000_000)
    }

    // MARK: - Ignored Bundle Identifiers Tests

    func testDefaultIgnoredBundlesIncludeOnePassword() {
        XCTAssertTrue(sut.ignoredBundleIdentifiers.contains("com.agilebits.onepassword7"))
    }

    func testDefaultIgnoredBundlesIncludeBitwarden() {
        XCTAssertTrue(sut.ignoredBundleIdentifiers.contains("com.bitwarden.desktop"))
    }

    func testAddIgnoredBundleIdentifier() {
        sut.addIgnoredBundleIdentifier("com.example.test")
        XCTAssertTrue(sut.ignoredBundleIdentifiers.contains("com.example.test"))
    }

    func testAddIgnoredBundleIdentifierIgnoresEmpty() {
        let before = sut.ignoredBundleIdentifiers
        sut.addIgnoredBundleIdentifier("   ")
        XCTAssertEqual(sut.ignoredBundleIdentifiers, before)
    }

    func testRemoveIgnoredBundleIdentifier() {
        sut.addIgnoredBundleIdentifier("com.example.test")
        sut.removeIgnoredBundleIdentifier("com.example.test")
        XCTAssertFalse(sut.ignoredBundleIdentifiers.contains("com.example.test"))
    }

    func testResetRestoresDefaultIgnoredBundles() {
        sut.ignoredBundleIdentifiers = []
        sut.resetToDefaults()
        XCTAssertEqual(sut.ignoredBundleIdentifiers, ClipboardItem.defaultIgnoredBundleIdentifiers)
    }

    // MARK: - Monitoring toggle

    func testMonitoringEnabledByDefault() {
        XCTAssertTrue(sut.isMonitoringEnabled)
    }

    func testToggleMonitoringPostsNotification() {
        let expectation = XCTestExpectation(description: "monitoring change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .monitoringStateDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.isMonitoringEnabled = false

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    func testResetRestoresMonitoring() {
        sut.isMonitoringEnabled = false
        sut.resetToDefaults()
        XCTAssertTrue(sut.isMonitoringEnabled)
    }

    // MARK: - Clipboard check interval

    func testDefaultClipboardCheckInterval() {
        XCTAssertEqual(sut.clipboardCheckInterval, SettingsManager.defaultClipboardCheckInterval, accuracy: 0.0001)
    }

    func testClipboardCheckIntervalClampsBelowMin() {
        sut.clipboardCheckInterval = 0.0
        XCTAssertEqual(sut.clipboardCheckInterval, SettingsManager.minClipboardCheckInterval, accuracy: 0.0001)
    }

    func testClipboardCheckIntervalClampsAboveMax() {
        sut.clipboardCheckInterval = 60.0
        XCTAssertEqual(sut.clipboardCheckInterval, SettingsManager.maxClipboardCheckInterval, accuracy: 0.0001)
    }

    func testClipboardCheckIntervalAcceptsValidValue() {
        sut.clipboardCheckInterval = 1.0
        XCTAssertEqual(sut.clipboardCheckInterval, 1.0, accuracy: 0.0001)
    }

    func testPollIntervalChangePostsNotification() {
        let expectation = XCTestExpectation(description: "poll interval change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .pollIntervalDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.clipboardCheckInterval = 0.75

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    // MARK: - Popup appearance toggles

    func testSourceIconsShownByDefault() {
        XCTAssertTrue(sut.popupShowsSourceIcons)
    }

    func testSourceIconsTogglePersists() {
        sut.popupShowsSourceIcons = false
        XCTAssertFalse(sut.popupShowsSourceIcons)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "popupShowsSourceIcons"))
    }

    func testResetRestoresSourceIcons() {
        sut.popupShowsSourceIcons = false
        sut.resetToDefaults()
        XCTAssertTrue(sut.popupShowsSourceIcons)
    }

    // MARK: - History retention

    func testDefaultHistoryRetentionIsForever() {
        XCTAssertEqual(sut.historyRetentionPeriod, .forever)
    }

    func testForeverRetentionHasNoMaxAge() {
        XCTAssertNil(HistoryRetentionPeriod.forever.maxAge)
    }

    func testRetentionMaxAgesAreDayWeekMonth() {
        XCTAssertEqual(HistoryRetentionPeriod.day.maxAge, 86_400)
        XCTAssertEqual(HistoryRetentionPeriod.week.maxAge, 604_800)
        XCTAssertEqual(HistoryRetentionPeriod.month.maxAge, 2_592_000)
    }

    func testHistoryRetentionPersistsAndRoundTrips() {
        sut.historyRetentionPeriod = .week

        XCTAssertEqual(UserDefaults.standard.string(forKey: "historyRetentionPeriod"), "week")
        XCTAssertEqual(SettingsManager.loadHistoryRetentionPeriod(), .week)
    }

    func testHistoryRetentionCorruptRawValueFallsBackToForever() {
        UserDefaults.standard.set("last-tuesday", forKey: "historyRetentionPeriod")

        XCTAssertEqual(SettingsManager.loadHistoryRetentionPeriod(), .forever)
    }

    func testHistoryRetentionChangePostsNotification() {
        let expectation = XCTestExpectation(description: "retention change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .historyRetentionDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.historyRetentionPeriod = .month

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    func testResetRestoresForeverRetention() {
        sut.historyRetentionPeriod = .day
        sut.resetToDefaults()
        XCTAssertEqual(sut.historyRetentionPeriod, .forever)
    }

    // MARK: - Sensitive-item lifetime

    func testDefaultSensitiveItemLifetimeIsOff() {
        XCTAssertEqual(sut.sensitiveItemLifetime, .off)
    }

    func testOffSensitiveLifetimeHasNoMaxAge() {
        XCTAssertNil(SensitiveItemLifetime.off.maxAge)
    }

    func testSensitiveLifetimeMaxAgesAreMinutesScale() {
        XCTAssertEqual(SensitiveItemLifetime.oneMinute.maxAge, 60)
        XCTAssertEqual(SensitiveItemLifetime.fiveMinutes.maxAge, 300)
        XCTAssertEqual(SensitiveItemLifetime.fifteenMinutes.maxAge, 900)
        XCTAssertEqual(SensitiveItemLifetime.oneHour.maxAge, 3_600)
    }

    func testSensitiveItemLifetimePersistsAndRoundTrips() {
        sut.sensitiveItemLifetime = .fifteenMinutes

        XCTAssertEqual(UserDefaults.standard.string(forKey: "sensitiveItemLifetime"), "fifteenMinutes")
        XCTAssertEqual(SettingsManager.loadSensitiveItemLifetime(), .fifteenMinutes)
    }

    func testSensitiveItemLifetimeCorruptRawValueFallsBackToOff() {
        UserDefaults.standard.set("until-i-say-so", forKey: "sensitiveItemLifetime")

        XCTAssertEqual(SettingsManager.loadSensitiveItemLifetime(), .off)
    }

    func testSensitiveItemLifetimeChangePostsNotification() {
        let expectation = XCTestExpectation(description: "sensitive lifetime change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .sensitiveLifetimeDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.sensitiveItemLifetime = .oneHour

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    func testResetRestoresOffSensitiveItemLifetime() {
        sut.sensitiveItemLifetime = .oneMinute
        sut.resetToDefaults()
        XCTAssertEqual(sut.sensitiveItemLifetime, .off)
    }

    // MARK: - Never capture sensitive content

    func testNeverCaptureSensitiveDefaultsToFalse() {
        XCTAssertFalse(sut.neverCaptureSensitive)
    }

    func testNeverCaptureSensitivePersists() {
        sut.neverCaptureSensitive = true

        XCTAssertTrue(sut.neverCaptureSensitive)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "neverCaptureSensitive"))
    }

    func testResetRestoresNeverCaptureSensitive() {
        sut.neverCaptureSensitive = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.neverCaptureSensitive)
    }

    // MARK: - Clear history on quit

    func testClearHistoryOnQuitDefaultsToFalse() {
        XCTAssertFalse(sut.clearHistoryOnQuit)
    }

    func testClearHistoryOnQuitPersists() {
        sut.clearHistoryOnQuit = true

        XCTAssertTrue(sut.clearHistoryOnQuit)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "clearHistoryOnQuit"))
    }

    func testResetRestoresClearHistoryOnQuit() {
        sut.clearHistoryOnQuit = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.clearHistoryOnQuit)
    }

    // MARK: - Menu bar icon style

    func testDefaultMenuBarIconStyleIsClipboard() {
        XCTAssertEqual(sut.menuBarIconStyle, .clipboard)
    }

    func testMenuBarIconStylePersistsAndRoundTrips() {
        sut.menuBarIconStyle = .paperclip

        XCTAssertEqual(UserDefaults.standard.string(forKey: "menuBarIconStyle"), "paperclip")
        XCTAssertEqual(SettingsManager.loadMenuBarIconStyle(), .paperclip)
    }

    func testMenuBarIconStyleCorruptRawValueFallsBackToClipboard() {
        UserDefaults.standard.set("not-a-real-style", forKey: "menuBarIconStyle")

        XCTAssertEqual(SettingsManager.loadMenuBarIconStyle(), .clipboard)
    }

    func testMenuBarIconStyleChangePostsNotification() {
        let expectation = XCTestExpectation(description: "menu bar icon change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .menuBarIconDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.menuBarIconStyle = .listClipboard

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    func testResetRestoresClipboardIconStyle() {
        sut.menuBarIconStyle = .docOnClipboard
        sut.resetToDefaults()
        XCTAssertEqual(sut.menuBarIconStyle, .clipboard)
    }

    func testMenuBarIconSymbolNames() {
        XCTAssertEqual(MenuBarIconStyle.paperclip.symbolName, "paperclip")
        XCTAssertEqual(MenuBarIconStyle.docOnClipboard.symbolName, "doc.on.clipboard")
        XCTAssertEqual(MenuBarIconStyle.listClipboard.symbolName, "list.clipboard")
    }

    // MARK: - Hide menu bar icon

    func testHideMenuBarIconDefaultsToFalse() {
        XCTAssertFalse(sut.hideMenuBarIcon)
    }

    func testHideMenuBarIconPersists() {
        sut.hideMenuBarIcon = true

        XCTAssertTrue(sut.hideMenuBarIcon)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "hideMenuBarIcon"))
    }

    func testHideMenuBarIconChangePostsNotification() {
        let expectation = XCTestExpectation(description: "hide icon change posted")

        let observer = NotificationCenter.default.addObserver(
            forName: .menuBarIconDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        sut.hideMenuBarIcon = true

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)
    }

    func testResetRestoresHideMenuBarIcon() {
        sut.hideMenuBarIcon = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.hideMenuBarIcon)
    }

    // MARK: - Auto-paste setting

    func testAutoPasteDefaultsToFalse() {
        XCTAssertFalse(sut.autoPasteEnabled)
    }

    func testAutoPastePersists() {
        sut.autoPasteEnabled = true

        XCTAssertTrue(sut.autoPasteEnabled)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "autoPasteEnabled"))
    }

    func testResetRestoresAutoPasteOff() {
        sut.autoPasteEnabled = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.autoPasteEnabled)
    }

    // MARK: - Close popup after pasting

    /// Defaults to *true*: the popup has always dismissed itself on paste, so
    /// a key that was never written has to keep meaning "close", which
    /// `UserDefaults.bool(forKey:)` alone would get backwards.
    func testClosePopupAfterPasteDefaultsToTrue() {
        XCTAssertTrue(sut.closePopupAfterPaste)
    }

    func testClosePopupAfterPastePersists() {
        sut.closePopupAfterPaste = false

        XCTAssertFalse(sut.closePopupAfterPaste)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "closePopupAfterPaste") as? Bool, false)
    }

    func testClosePopupAfterPasteUnwrittenKeyLoadsAsTrue() {
        UserDefaults.standard.removeObject(forKey: "closePopupAfterPaste")

        XCTAssertTrue(SettingsManager.loadClosePopupAfterPaste())
    }

    func testResetRestoresClosePopupAfterPaste() {
        sut.closePopupAfterPaste = false
        sut.resetToDefaults()
        XCTAssertTrue(sut.closePopupAfterPaste)
    }

    // MARK: - Popup target display

    func testDefaultPopupTargetDisplayIsMouseDisplay() {
        XCTAssertEqual(sut.popupTargetDisplay, .mouseDisplay)
    }

    func testPopupTargetDisplayPersistsAndRoundTrips() {
        sut.popupTargetDisplay = .activeAppDisplay

        XCTAssertEqual(UserDefaults.standard.string(forKey: "popupTargetDisplay"), "activeAppDisplay")
        XCTAssertEqual(SettingsManager.loadPopupTargetDisplay(), .activeAppDisplay)
    }

    func testPopupTargetDisplayCorruptRawValueFallsBackToMouseDisplay() {
        UserDefaults.standard.set("not-a-real-display", forKey: "popupTargetDisplay")

        XCTAssertEqual(SettingsManager.loadPopupTargetDisplay(), .mouseDisplay)
    }

    func testResetRestoresMouseTargetDisplay() {
        sut.popupTargetDisplay = .activeAppDisplay
        sut.resetToDefaults()
        XCTAssertEqual(sut.popupTargetDisplay, .mouseDisplay)
    }

    // MARK: - Popup content knobs (title lines, timestamps, hint chips)

    func testPopupTitleLineLimitDefaultsToOne() {
        XCTAssertEqual(sut.popupTitleLineLimit, 1)
    }

    func testPopupTitleLineLimitPersists() {
        sut.popupTitleLineLimit = 3

        XCTAssertEqual(sut.popupTitleLineLimit, 3)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "popupTitleLineLimit") as? Int, 3)
    }

    func testPopupTitleLineLimitClampsOutOfRangeWrites() {
        sut.popupTitleLineLimit = 99
        XCTAssertEqual(sut.popupTitleLineLimit, SettingsManager.maxPopupTitleLineLimit)

        sut.popupTitleLineLimit = 0
        XCTAssertEqual(sut.popupTitleLineLimit, SettingsManager.minPopupTitleLineLimit)
    }

    /// A corrupt or hand-edited defaults value must not be able to make rows
    /// arbitrarily tall (or zero-height).
    func testPopupTitleLineLimitClampsOnLoad() {
        UserDefaults.standard.set(42, forKey: "popupTitleLineLimit")
        XCTAssertEqual(SettingsManager.loadPopupTitleLineLimit(), SettingsManager.maxPopupTitleLineLimit)

        UserDefaults.standard.set(-1, forKey: "popupTitleLineLimit")
        XCTAssertEqual(SettingsManager.loadPopupTitleLineLimit(), SettingsManager.minPopupTitleLineLimit)

        UserDefaults.standard.removeObject(forKey: "popupTitleLineLimit")
        XCTAssertEqual(SettingsManager.loadPopupTitleLineLimit(), SettingsManager.defaultPopupTitleLineLimit)
    }

    func testResetRestoresPopupTitleLineLimit() {
        sut.popupTitleLineLimit = 3
        sut.resetToDefaults()
        XCTAssertEqual(sut.popupTitleLineLimit, SettingsManager.defaultPopupTitleLineLimit)
    }

    func testPopupShowsTimestampsDefaultsToTrue() {
        XCTAssertTrue(sut.popupShowsTimestamps)
    }

    func testPopupShowsTimestampsPersists() {
        sut.popupShowsTimestamps = false

        XCTAssertFalse(sut.popupShowsTimestamps)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "popupShowsTimestamps") as? Bool, false)
    }

    /// Defaults to *on*, so an unwritten key can't be read with
    /// `UserDefaults.bool(forKey:)` — that would silently strip timestamps
    /// from every existing install on first launch.
    func testPopupShowsTimestampsUnwrittenKeyLoadsAsTrue() {
        UserDefaults.standard.removeObject(forKey: "popupShowsTimestamps")

        XCTAssertTrue(SettingsManager.loadPopupShowsTimestamps())
    }

    func testResetRestoresPopupShowsTimestamps() {
        sut.popupShowsTimestamps = false
        sut.resetToDefaults()
        XCTAssertTrue(sut.popupShowsTimestamps)
    }

    func testPopupShowsHintChipsDefaultsToTrue() {
        XCTAssertTrue(sut.popupShowsHintChips)
    }

    func testPopupShowsHintChipsPersists() {
        sut.popupShowsHintChips = false

        XCTAssertFalse(sut.popupShowsHintChips)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "popupShowsHintChips") as? Bool, false)
    }

    func testPopupShowsHintChipsUnwrittenKeyLoadsAsTrue() {
        UserDefaults.standard.removeObject(forKey: "popupShowsHintChips")

        XCTAssertTrue(SettingsManager.loadPopupShowsHintChips())
    }

    func testResetRestoresPopupShowsHintChips() {
        sut.popupShowsHintChips = false
        sut.resetToDefaults()
        XCTAssertTrue(sut.popupShowsHintChips)
    }

    // MARK: - Plain-text-by-default setting

    func testPlainTextByDefaultDefaultsToFalse() {
        XCTAssertFalse(sut.pasteAsPlainTextByDefault)
    }

    func testPlainTextByDefaultPersists() {
        sut.pasteAsPlainTextByDefault = true

        XCTAssertTrue(sut.pasteAsPlainTextByDefault)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "pasteAsPlainTextByDefault"))
    }

    func testResetRestoresPlainTextByDefaultOff() {
        sut.pasteAsPlainTextByDefault = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.pasteAsPlainTextByDefault)
    }

    // MARK: - Ignored content patterns

    func testIgnoredContentPatternsDefaultsToEmpty() {
        XCTAssertTrue(sut.ignoredContentPatterns.isEmpty)
    }

    func testAddIgnoredContentPatternAcceptsValidRegex() {
        let result = sut.addIgnoredContentPattern("ghp_[A-Za-z0-9]{20,}")

        XCTAssertEqual(result, .added)
        XCTAssertEqual(sut.ignoredContentPatterns, ["ghp_[A-Za-z0-9]{20,}"])
    }

    func testAddIgnoredContentPatternPersists() {
        sut.addIgnoredContentPattern("ghp_[A-Za-z0-9]{20,}")

        let stored = UserDefaults.standard.array(forKey: "ignoredContentPatterns") as? [String]
        XCTAssertEqual(stored, ["ghp_[A-Za-z0-9]{20,}"])
    }

    func testAddIgnoredContentPatternTrimsWhitespace() {
        let result = sut.addIgnoredContentPattern("  secret  ")

        XCTAssertEqual(result, .added)
        XCTAssertEqual(sut.ignoredContentPatterns, ["secret"])
    }

    /// The defensive contract this whole feature hangs on: an unparseable
    /// regex must never be written to disk, or every later capture would
    /// crash (or silently no-op) trying to compile it.
    func testAddIgnoredContentPatternRejectsInvalidRegex() {
        let result = sut.addIgnoredContentPattern("[")

        XCTAssertEqual(result, .invalid)
        XCTAssertTrue(sut.ignoredContentPatterns.isEmpty)
        XCTAssertEqual(UserDefaults.standard.array(forKey: "ignoredContentPatterns") as? [String], [])
    }

    func testAddIgnoredContentPatternRejectsEmpty() {
        XCTAssertEqual(sut.addIgnoredContentPattern(""), .empty)
        XCTAssertEqual(sut.addIgnoredContentPattern("   "), .empty)
        XCTAssertTrue(sut.ignoredContentPatterns.isEmpty)
    }

    /// The bug this guards against: a `Bool` return can't distinguish "this
    /// pattern doesn't compile" from "you already added this pattern", so a
    /// user re-adding a perfectly valid pattern would be told it's invalid.
    func testAddIgnoredContentPatternRejectsDuplicate() {
        XCTAssertEqual(sut.addIgnoredContentPattern("secret"), .added)
        XCTAssertEqual(sut.addIgnoredContentPattern("secret"), .duplicate)
        XCTAssertEqual(sut.ignoredContentPatterns, ["secret"])
    }

    /// `contentPatternErrorMessage` (`SettingsView.swift`) is the pure
    /// function `BlocklistPane` uses to pick the message it shows below the
    /// add row; asserted here at the enum level per the same reasoning as
    /// every other settings test in this file — `BlocklistPane` itself is a
    /// private SwiftUI view, not something XCTest can drive directly, but
    /// the message-selection logic was deliberately extracted to a
    /// non-private free function so this mapping is still directly
    /// testable without rendering the view.
    func testContentPatternErrorMessageDistinguishesDuplicateFromInvalid() {
        XCTAssertEqual(contentPatternErrorMessage(for: .duplicate), .contentPatternDuplicate)
        XCTAssertEqual(contentPatternErrorMessage(for: .invalid), .contentPatternInvalid)
        XCTAssertNil(contentPatternErrorMessage(for: .added))
        XCTAssertNil(contentPatternErrorMessage(for: .empty))
    }

    func testRemoveIgnoredContentPattern() {
        sut.addIgnoredContentPattern("secret")
        sut.removeIgnoredContentPattern("secret")

        XCTAssertTrue(sut.ignoredContentPatterns.isEmpty)
        XCTAssertEqual(UserDefaults.standard.array(forKey: "ignoredContentPatterns") as? [String], [])
    }

    func testRemoveIgnoredContentPatternOfUnknownPatternIsNoOp() {
        sut.addIgnoredContentPattern("secret")
        sut.removeIgnoredContentPattern("other")

        XCTAssertEqual(sut.ignoredContentPatterns, ["secret"])
    }

    func testResetRestoresEmptyIgnoredContentPatterns() {
        sut.addIgnoredContentPattern("secret")
        sut.resetToDefaults()

        XCTAssertTrue(sut.ignoredContentPatterns.isEmpty)
    }

    func testAddIgnoredContentPatternPostsNotification() {
        let exp = expectation(forNotification: .ignoredPatternsDidChange, object: nil)
        sut.addIgnoredContentPattern("secret")
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - Plain-text paste hotkey

    func testPlainTextPasteShortcutDefaultsToNil() {
        XCTAssertNil(sut.plainTextPasteShortcut)
    }

    func testUpdatePlainTextPasteShortcutPersistsAndRoundTrips() {
        let accepted = sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")

        XCTAssertTrue(accepted)
        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 15, keyName: "R"))

        let data = UserDefaults.standard.data(forKey: "plainTextPasteShortcut")
        let decoded = data.flatMap { try? JSONDecoder().decode(KeyboardShortcut.self, from: $0) }
        XCTAssertEqual(decoded, KeyboardShortcut(keyCode: 15, keyName: "R"))
    }

    func testClearPlainTextPasteShortcut() {
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        sut.clearPlainTextPasteShortcut()

        XCTAssertNil(sut.plainTextPasteShortcut)
        // The empty-Data convention: a cleared shortcut is written as empty
        // Data, not removed outright, so `loadPlainTextPasteShortcut` can
        // still tell "cleared" apart from a genuinely fresh install.
        XCTAssertEqual(UserDefaults.standard.data(forKey: "plainTextPasteShortcut"), Data())
    }

    func testUpdatePlainTextPasteShortcutRejectsKeyCodeTakenBySlot() {
        let slotKeyCode = sut.shortcuts[2].keyCode // "3"

        let accepted = sut.updatePlainTextPasteShortcut(keyCode: slotKeyCode, keyName: "3")

        XCTAssertFalse(accepted)
        XCTAssertNil(sut.plainTextPasteShortcut)
    }

    func testUpdatePlainTextPasteShortcutRejectsKeyCodeTakenByPopupShortcut() {
        let popupKeyCode = sut.popupShortcut!.keyCode

        let accepted = sut.updatePlainTextPasteShortcut(keyCode: popupKeyCode, keyName: "V")

        XCTAssertFalse(accepted)
        XCTAssertNil(sut.plainTextPasteShortcut)
    }

    /// The reciprocal of the two tests above: re-recording the *popup*
    /// shortcut onto a keyCode already claimed by the plain-text-paste
    /// hotkey must be rejected too, or the plain-text hotkey is silently
    /// orphaned — its setting still shows it bound, but Carbon refuses the
    /// second registration for the same keyCode, so it stops firing with no
    /// feedback anywhere.
    func testUpdatePopupShortcutRejectsKeyCodeTakenByPlainTextPasteShortcut() {
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        let originalPopupShortcut = sut.popupShortcut

        let accepted = sut.updatePopupShortcut(keyCode: 15, keyName: "R")

        XCTAssertFalse(accepted)
        XCTAssertEqual(sut.popupShortcut, originalPopupShortcut)
        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 15, keyName: "R"))
    }

    func testUpdatePopupShortcutStillAcceptsAnUnclaimedKeyCode() {
        let accepted = sut.updatePopupShortcut(keyCode: 96, keyName: "F5")

        XCTAssertTrue(accepted)
        XCTAssertEqual(sut.popupShortcut, KeyboardShortcut(keyCode: 96, keyName: "F5"))
    }

    func testUpdatePlainTextPasteShortcutChangeNotificationPosted() {
        let exp = expectation(forNotification: .shortcutsDidChange, object: nil)
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        wait(for: [exp], timeout: 1.0)
    }

    func testResetRestoresNilPlainTextPasteShortcut() {
        sut.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        sut.resetToDefaults()

        XCTAssertNil(sut.plainTextPasteShortcut)
    }

    // MARK: - Play sound on copy

    func testPlaySoundOnCopyDefaultsToFalse() {
        XCTAssertFalse(sut.playSoundOnCopy)
    }

    func testPlaySoundOnCopyPersists() {
        sut.playSoundOnCopy = true

        XCTAssertTrue(sut.playSoundOnCopy)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "playSoundOnCopy"))
    }

    func testResetRestoresPlaySoundOnCopyOff() {
        sut.playSoundOnCopy = true
        sut.resetToDefaults()
        XCTAssertFalse(sut.playSoundOnCopy)
    }

    // MARK: - Language override

    func testLanguageOverrideDefaultsToNil() {
        XCTAssertNil(sut.languageOverride)
    }

    func testLanguageOverridePersistsAndRoundTrips() {
        sut.languageOverride = "es"

        XCTAssertEqual(sut.languageOverride, "es")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "languageOverride"), "es")
    }

    func testLanguageOverrideClearedRemovesStoredValue() {
        sut.languageOverride = "es"
        sut.languageOverride = nil

        XCTAssertNil(sut.languageOverride)
        XCTAssertNil(UserDefaults.standard.string(forKey: "languageOverride"))
    }

    func testLanguageOverrideChangePostsNotification() {
        let exp = expectation(forNotification: .languageDidChange, object: nil)
        sut.languageOverride = "fr"
        wait(for: [exp], timeout: 1.0)
    }

    func testResetRestoresNilLanguageOverride() {
        sut.languageOverride = "de"
        sut.resetToDefaults()
        XCTAssertNil(sut.languageOverride)
    }

    func testLanguageOverrideSameValueAssignmentDoesNotPostNotification() {
        sut.languageOverride = "fr"

        let exp = expectation(forNotification: .languageDidChange, object: nil)
        exp.isInverted = true
        sut.languageOverride = "fr"
        wait(for: [exp], timeout: 0.3)
    }

    // MARK: - Import / export

    func testExportImportRoundTrip() {
        sut.maxHistoryCount = 321
        sut.historyRetentionPeriod = .week
        sut.popupThemePreset = .custom
        sut.neverCaptureSensitive = true
        sut.popupFontSize = 15
        sut.popupPageSize = 7
        sut.ignoredContentPatterns = ["\\d{16}"]
        sut.languageOverride = "fr"
        sut.checkForUpdatesAutomatically = true
        sut.updatePopupShortcut(keyCode: 96, keyName: "F5")
        sut.updatePlainTextPasteShortcut(keyCode: 97, keyName: "F6")
        sut.updateShortcut(at: 0, keyCode: 0, keyName: "A")

        let data = sut.exportSettings()
        sut.resetToDefaults()

        // Sanity: resetToDefaults actually cleared what we're about to assert
        // got restored, so the test can't pass by accident.
        XCTAssertEqual(sut.maxHistoryCount, SettingsManager.defaultMaxHistoryCount)
        XCTAssertEqual(sut.historyRetentionPeriod, .forever)
        XCTAssertEqual(sut.popupThemePreset, .system)

        XCTAssertTrue(sut.importSettings(from: data))

        XCTAssertEqual(sut.maxHistoryCount, 321)
        XCTAssertEqual(sut.historyRetentionPeriod, .week)
        XCTAssertEqual(sut.popupThemePreset, .custom)
        XCTAssertTrue(sut.neverCaptureSensitive)
        XCTAssertEqual(sut.popupFontSize, 15)
        XCTAssertEqual(sut.popupPageSize, 7)
        XCTAssertEqual(sut.ignoredContentPatterns, ["\\d{16}"])
        XCTAssertEqual(sut.languageOverride, "fr")
        XCTAssertTrue(sut.checkForUpdatesAutomatically)
        XCTAssertEqual(sut.popupShortcut, KeyboardShortcut(keyCode: 96, keyName: "F5"))
        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 97, keyName: "F6"))
        XCTAssertEqual(sut.shortcuts[0], KeyboardShortcut(keyCode: 0, keyName: "A"))
    }

    /// `deviceID`, `e2ee.fingerprint` and `isCloudSyncEnabled` are per-device
    /// state, not preferences, so they must never appear in the exported
    /// payload — even though a fingerprint happens to be set here.
    func testExportExcludesDeviceIdentityAndSyncEnrollment() {
        sut.isCloudSyncEnabled = true
        sut.e2eeKeyFingerprint = "ABCD-1234"

        let data = sut.exportSettings()
        let root = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let settings = root["settings"] as! [String: Any]

        XCTAssertNil(settings["deviceID"])
        XCTAssertNil(settings["e2ee.fingerprint"])
        XCTAssertNil(settings["isCloudSyncEnabled"])

        sut.isCloudSyncEnabled = false
        sut.e2eeKeyFingerprint = nil
    }

    func testImportGarbageReturnsFalseAndChangesNothing() {
        sut.maxHistoryCount = 111
        let before = sut.exportSettings()

        let accepted = sut.importSettings(from: "not json at all".data(using: .utf8)!)

        XCTAssertFalse(accepted)
        XCTAssertEqual(sut.maxHistoryCount, 111)
        XCTAssertEqual(sut.exportSettings(), before)
    }

    func testImportUnknownKeyIsIgnoredSilently() {
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion,
            "settings": [
                "maxHistoryCount": 250,
                "someFutureSettingThisBuildDoesNotKnowAbout": "surprise",
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertTrue(sut.importSettings(from: data))
        XCTAssertEqual(sut.maxHistoryCount, 250)
    }

    func testImportWrongFormatVersionRejected() {
        sut.maxHistoryCount = 111
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion + 1,
            "settings": ["maxHistoryCount": 999],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertFalse(sut.importSettings(from: data))
        XCTAssertEqual(sut.maxHistoryCount, 111)
    }

    /// Even a payload that includes the excluded keys must not let them
    /// through — there is simply no read path for them in `importSettings`.
    func testImportNeverAppliesExcludedKeys() {
        let originalDeviceID = sut.deviceID
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion,
            "settings": [
                "deviceID": "hostile-device-id",
                "e2ee.fingerprint": "hostile-fingerprint",
                "isCloudSyncEnabled": true,
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertTrue(sut.importSettings(from: data))
        XCTAssertEqual(sut.deviceID, originalDeviceID)
        XCTAssertNil(sut.e2eeKeyFingerprint)
        XCTAssertFalse(sut.isCloudSyncEnabled)
    }

    /// A file that only mentions `plainTextPasteShortcut` must leave
    /// `popupShortcut` exactly as it was — an absent key means "don't touch
    /// this field", same convention every other setting follows. Regression
    /// for a bug where importing found *either* optional shortcut present
    /// and cleared *both* before reapplying only the one that was there.
    func testImportPlainTextOnlyLeavesPopupUntouched() {
        sut.updatePopupShortcut(keyCode: 50, keyName: "X")
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion,
            "settings": [
                "plainTextPasteShortcut": ["keyCode": 60, "keyName": "Y"],
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertTrue(sut.importSettings(from: data))

        XCTAssertEqual(sut.popupShortcut, KeyboardShortcut(keyCode: 50, keyName: "X"))
        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 60, keyName: "Y"))
    }

    /// Symmetric to `testImportPlainTextOnlyLeavesPopupUntouched`: a file
    /// that only mentions `popupShortcut` must leave `plainTextPasteShortcut`
    /// untouched.
    func testImportPopupOnlyLeavesPlainTextUntouched() {
        sut.updatePlainTextPasteShortcut(keyCode: 61, keyName: "Z")
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion,
            "settings": [
                "popupShortcut": ["keyCode": 51, "keyName": "W"],
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertTrue(sut.importSettings(from: data))

        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 61, keyName: "Z"))
        XCTAssertEqual(sut.popupShortcut, KeyboardShortcut(keyCode: 51, keyName: "W"))
    }

    /// The order-sensitive case: a file that swaps the two optional
    /// shortcuts' keycodes (the new popup keycode is the *old* plain-text
    /// keycode, and vice versa) must apply both, not have the second
    /// assignment rejected as a false collision against the first.
    func testImportBothShortcutsSwappingKeyCodesAppliesBoth() {
        sut.updatePopupShortcut(keyCode: 70, keyName: "P")
        sut.updatePlainTextPasteShortcut(keyCode: 71, keyName: "T")
        let payload: [String: Any] = [
            "formatVersion": SettingsManager.settingsFormatVersion,
            "settings": [
                "popupShortcut": ["keyCode": 71, "keyName": "T"],
                "plainTextPasteShortcut": ["keyCode": 70, "keyName": "P"],
            ],
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)

        XCTAssertTrue(sut.importSettings(from: data))

        XCTAssertEqual(sut.popupShortcut, KeyboardShortcut(keyCode: 71, keyName: "T"))
        XCTAssertEqual(sut.plainTextPasteShortcut, KeyboardShortcut(keyCode: 70, keyName: "P"))
    }
}
