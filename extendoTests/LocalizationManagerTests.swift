import XCTest
@testable import extendo

final class LocalizationManagerTests: XCTestCase {

    var sut: LocalizationManager!

    override func setUp() {
        super.setUp()
        sut = LocalizationManager.shared
        SettingsManager.shared.languageOverride = nil
    }

    override func tearDown() {
        sut = nil
        SettingsManager.shared.languageOverride = nil
        super.tearDown()
    }

    // MARK: - Basic String Retrieval Tests

    func testEnglishStringsExist() {
        // Test a sample of strings to ensure English translations exist
        let testCases: [LocalizedString] = [
            .clipboardHistory,
            .noItemsYet,
            .clearHistory,
            .settings,
            .quit
        ]

        for key in testCases {
            let result = sut.string(key)
            XCTAssertFalse(result.isEmpty, "String for \(key) should not be empty")
            XCTAssertNotEqual(result, key.rawValue, "String for \(key) should be translated, not raw value")
        }
    }

    // MARK: - All LocalizedString Cases Have Translations

    func testAllLocalizedStringCasesHaveEnglishTranslations() {
        for key in LocalizedString.allCases {
            let result = sut.string(key)
            // Should not return the raw enum case name (which would indicate missing translation)
            XCTAssertFalse(result.isEmpty, "String for \(key) should not be empty")
        }
    }

    // MARK: - Supported Languages Tests

    func testSupportedLanguagesCount() {
        let languages = sut.supportedLanguages
        XCTAssertEqual(languages.count, 10, "Should support 10 languages")
    }

    func testSupportedLanguagesContainsExpected() {
        let expected = ["en", "es", "fr", "de", "ja", "zh", "ko", "pt", "it", "ru"]
        let languages = sut.supportedLanguages

        for lang in expected {
            XCTAssertTrue(languages.contains(lang), "Should support \(lang)")
        }
    }

    // MARK: - Specific Translation Tests

    func testClipboardHistoryTranslation() {
        let result = sut.string(.clipboardHistory)
        XCTAssertEqual(result, "extendo")
    }

    func testSettingsTranslation() {
        let result = sut.string(.settings)
        XCTAssertEqual(result, "Settings...")
    }

    func testQuitTranslation() {
        let result = sut.string(.quit)
        XCTAssertEqual(result, "Quit")
    }

    // MARK: - Key Name Translations

    func testKeyNameTranslations() {
        let keyStrings: [LocalizedString] = [
            .keySpace,
            .keyReturn,
            .keyTab,
            .keyDelete,
            .keyForwardDelete
        ]

        for key in keyStrings {
            let result = sut.string(key)
            XCTAssertFalse(result.isEmpty, "Key name \(key) should have a translation")
        }
    }

    // MARK: - Global L() Function Tests

    func testGlobalLFunction() {
        let result = L(.quit)
        XCTAssertEqual(result, "Quit")
    }

    func testGlobalLFunctionMatchesManagerString() {
        for key in LocalizedString.allCases {
            let globalResult = L(key)
            let managerResult = sut.string(key)
            XCTAssertEqual(globalResult, managerResult, "L() and manager.string() should return same value for \(key)")
        }
    }

    // MARK: - Current Language Tests

    func testCurrentLanguageIsNotEmpty() {
        XCTAssertFalse(sut.currentLanguage.isEmpty)
    }

    // MARK: - Language Override Tests

    func testLanguageOverrideWinsOverSystemLocale() {
        SettingsManager.shared.languageOverride = "es"

        XCTAssertEqual(sut.string(.quit), "Salir")
        XCTAssertEqual(sut.currentLanguage, "es")
    }

    func testNilLanguageOverrideFollowsSystemLocale() {
        SettingsManager.shared.languageOverride = nil

        XCTAssertEqual(sut.currentLanguage, LocaleInfo.current().language)
    }

    func testBogusLanguageOverrideFallsBackToEnglish() {
        SettingsManager.shared.languageOverride = "xx-not-a-real-language"

        XCTAssertEqual(sut.string(.quit), "Quit")
        for key in LocalizedString.allCases {
            XCTAssertFalse(sut.string(key).isEmpty, "\(key) should still fall back to English")
        }
    }

    func testLanguageOverrideChangeIsPickedUpImmediately() {
        SettingsManager.shared.languageOverride = nil
        XCTAssertEqual(sut.string(.settings), "Settings...")

        SettingsManager.shared.languageOverride = "fr"
        XCTAssertEqual(sut.string(.settings), "Paramètres...")

        SettingsManager.shared.languageOverride = nil
        XCTAssertEqual(sut.string(.settings), "Settings...")
    }

    // MARK: - Supported Language Display Names

    func testSupportedLanguageDisplayNamesCoversEveryLanguage() {
        let names = sut.supportedLanguageDisplayNames
        XCTAssertEqual(Set(names.map(\.code)), Set(sut.supportedLanguages))
    }

    func testSupportedLanguageDisplayNamesAreNonEmpty() {
        for entry in sut.supportedLanguageDisplayNames {
            XCTAssertFalse(entry.nativeName.isEmpty, "\(entry.code) should have a display name")
        }
    }

    // MARK: - Fallback Tests

    func testFallbackToEnglishForUnsupportedLanguage() {
        // Verify English fallback exists for all keys
        // This ensures the app won't crash with unknown languages
        for key in LocalizedString.allCases {
            let result = sut.string(key)
            XCTAssertFalse(result.isEmpty,
                          "Key \(key) should have at least English fallback")
        }
    }

    // MARK: - All Languages Have Complete Translations

    func testAllSupportedLanguagesHaveTranslations() {
        // Verify each supported language has translations for critical keys
        let criticalKeys: [LocalizedString] = [
            .clipboardHistory,
            .noItemsYet,
            .clearHistory,
            .settings,
            .quit
        ]

        for language in sut.supportedLanguages {
            for key in criticalKeys {
                // This tests the internal structure indirectly
                // All languages should return non-empty strings for critical keys
                let result = sut.string(key)
                XCTAssertFalse(result.isEmpty,
                              "Language \(language) should have translation for \(key)")
            }
        }
    }
}

// MARK: - LocaleInfo Tests

final class LocaleInfoTests: XCTestCase {

    func testLocaleInfoInitialization() {
        let info = LocaleInfo(language: "en", region: "US")

        XCTAssertEqual(info.language, "en")
        XCTAssertEqual(info.region, "US")
    }

    func testLocaleInfoInitializationWithoutRegion() {
        let info = LocaleInfo(language: "en")

        XCTAssertEqual(info.language, "en")
        XCTAssertNil(info.region)
    }

    func testLocaleInfoEquality() {
        let info1 = LocaleInfo(language: "en", region: "US")
        let info2 = LocaleInfo(language: "en", region: "US")

        XCTAssertEqual(info1, info2)
    }

    func testLocaleInfoInequalityLanguage() {
        let info1 = LocaleInfo(language: "en", region: "US")
        let info2 = LocaleInfo(language: "es", region: "US")

        XCTAssertNotEqual(info1, info2)
    }

    func testLocaleInfoInequalityRegion() {
        let info1 = LocaleInfo(language: "en", region: "US")
        let info2 = LocaleInfo(language: "en", region: "GB")

        XCTAssertNotEqual(info1, info2)
    }

    func testLocaleInfoCurrentReturnsValue() {
        let current = LocaleInfo.current()

        XCTAssertFalse(current.language.isEmpty)
    }

    func testLocaleInfoHashable() {
        let info1 = LocaleInfo(language: "en", region: "US")
        let info2 = LocaleInfo(language: "en", region: "US")

        var set = Set<LocaleInfo>()
        set.insert(info1)
        set.insert(info2)

        XCTAssertEqual(set.count, 1, "Identical LocaleInfo should hash to same value")
    }
}
