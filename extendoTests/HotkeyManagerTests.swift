import XCTest
@testable import extendo

/// tests for the HotkeyManager's logic.
///
/// note: The HotkeyManager uses CGEvent taps which require Accessibility permissions
/// and are difficult to unit test directly. These tests focus on the testable logic
/// and document expected behaviors.
final class HotkeyManagerTests: XCTestCase {

    // MARK: - Modifier Key Logic Tests

    /// tests that validate the expected modifier key behavior.
    /// the app requires Cmd+Option without Shift or Control.

    func testRequiredModifiersAreCommandAndOption() {
        // document the expected modifier combination
        // hotkeyManager checks: hasRequiredModifiers = flags.contains(.maskCommand) && flags.contains(.maskAlternate)
        // hasExtraModifiers = flags.contains(.maskShift) || flags.contains(.maskControl)

        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        // 10 default shortcuts (digits 1-9 and 0)
        XCTAssertEqual(settingsManager.shortcuts.count, 10)

        for (index, shortcut) in settingsManager.shortcuts.enumerated() {
            let foundIndex = settingsManager.getIndexForKeyCode(shortcut.keyCode)
            XCTAssertEqual(foundIndex, index, "Shortcut keyCode should resolve to correct index")
        }
    }

    // MARK: - Key Code to Index Mapping Tests

    func testDefaultKeyCodesMapToCorrectIndices() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        let expectedMappings: [(keyCode: Int64, expectedIndex: Int)] = [
            (18, 0), // '1'
            (19, 1), // '2'
            (20, 2), // '3'
            (21, 3), // '4'
            (23, 4), // '5'
            (22, 5), // '6'
            (26, 6), // '7'
            (28, 7), // '8'
            (25, 8), // '9'
            (29, 9), // '0'
        ]

        for (keyCode, expectedIndex) in expectedMappings {
            let actualIndex = settingsManager.getIndexForKeyCode(keyCode)
            XCTAssertEqual(actualIndex, expectedIndex,
                          "KeyCode \(keyCode) should map to index \(expectedIndex)")
        }
    }

    func testCustomKeyCodeMappingAfterUpdate() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        settingsManager.updateShortcut(at: 0, keyCode: 0, keyName: "A")

        XCTAssertEqual(settingsManager.getIndexForKeyCode(0), 0)
        XCTAssertNil(settingsManager.getIndexForKeyCode(18))

        settingsManager.resetToDefaults()
    }

    func testUnmappedKeyCodeReturnsNil() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        let unmappedKeyCodes: [Int64] = [1, 2, 100, 999]

        for keyCode in unmappedKeyCodes {
            XCTAssertNil(settingsManager.getIndexForKeyCode(keyCode),
                        "KeyCode \(keyCode) should not be mapped")
        }
    }

    // MARK: - Integration tests

    func testShortcutUpdateTriggersNotification() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        let expectation = XCTestExpectation(description: "Notification posted on shortcut update")

        let observer = NotificationCenter.default.addObserver(
            forName: .shortcutsDidChange,
            object: nil,
            queue: .main
        ) { _ in
            expectation.fulfill()
        }

        settingsManager.updateShortcut(at: 0, keyCode: 99, keyName: "Test")

        wait(for: [expectation], timeout: 1.0)
        NotificationCenter.default.removeObserver(observer)

        settingsManager.resetToDefaults()
    }

    // MARK: - Plain-text paste hotkey collision guard
    //
    // `HotkeyManager.registerAllHotkeys()` skips registering the plain-text
    // hotkey's Carbon chord if it collides with the popup or a quick-paste
    // slot's chord — but that path needs `RegisterEventHotKey` and a live
    // WindowServer connection, so it isn't seam-testable here (same caveat
    // as the rest of this file). What *is* testable, and what registration
    // actually leans on, is that `SettingsManager` never lets a colliding
    // keyCode become `plainTextPasteShortcut` in the first place.

    func testPlainTextPasteShortcutRejectsSlotCollision() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        let slotKeyCode = settingsManager.shortcuts[2].keyCode
        XCTAssertFalse(settingsManager.updatePlainTextPasteShortcut(keyCode: slotKeyCode, keyName: "3"))
        XCTAssertNil(settingsManager.plainTextPasteShortcut)

        settingsManager.resetToDefaults()
    }

    func testPlainTextPasteShortcutRejectsPopupShortcutCollision() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        let popupKeyCode = settingsManager.popupShortcut!.keyCode
        XCTAssertFalse(settingsManager.updatePlainTextPasteShortcut(keyCode: popupKeyCode, keyName: "V"))
        XCTAssertNil(settingsManager.plainTextPasteShortcut)

        settingsManager.resetToDefaults()
    }

    func testPlainTextPasteShortcutAcceptsAnUnclaimedKeyCode() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        XCTAssertTrue(settingsManager.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R"))
        XCTAssertEqual(settingsManager.plainTextPasteShortcut, KeyboardShortcut(keyCode: 15, keyName: "R"))

        settingsManager.resetToDefaults()
    }

    /// The guard has to run both directions: re-recording the *popup*
    /// shortcut onto the plain-text hotkey's keyCode must be refused too.
    /// Without this, the popup registers first in `registerAllHotkeys()`'s
    /// priority order, Carbon silently refuses the plain-text hotkey's now-
    /// colliding registration, and Settings is left still showing the
    /// plain-text hotkey bound while it's actually dead.
    func testPopupShortcutRejectsPlainTextPasteShortcutCollision() {
        let settingsManager = SettingsManager.shared
        settingsManager.resetToDefaults()

        settingsManager.updatePlainTextPasteShortcut(keyCode: 15, keyName: "R")
        let originalPopupShortcut = settingsManager.popupShortcut

        XCTAssertFalse(settingsManager.updatePopupShortcut(keyCode: 15, keyName: "R"))
        XCTAssertEqual(settingsManager.popupShortcut, originalPopupShortcut)

        settingsManager.resetToDefaults()
    }
}
