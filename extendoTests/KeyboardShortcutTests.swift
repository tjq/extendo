import XCTest
@testable import extendo

final class KeyboardShortcutTests: XCTestCase {

    // MARK: - Initialization Tests

    func testKeyboardShortcutInitialization() {
        let shortcut = KeyboardShortcut(keyCode: 18, keyName: "1")

        XCTAssertEqual(shortcut.keyCode, 18)
        XCTAssertEqual(shortcut.keyName, "1")
    }

    // MARK: - Equatable Tests

    func testKeyboardShortcutEquality() {
        let shortcut1 = KeyboardShortcut(keyCode: 18, keyName: "1")
        let shortcut2 = KeyboardShortcut(keyCode: 18, keyName: "1")

        XCTAssertEqual(shortcut1, shortcut2)
    }

    func testKeyboardShortcutInequalityKeyCode() {
        let shortcut1 = KeyboardShortcut(keyCode: 18, keyName: "1")
        let shortcut2 = KeyboardShortcut(keyCode: 19, keyName: "1")

        XCTAssertNotEqual(shortcut1, shortcut2)
    }

    func testKeyboardShortcutInequalityKeyName() {
        let shortcut1 = KeyboardShortcut(keyCode: 18, keyName: "1")
        let shortcut2 = KeyboardShortcut(keyCode: 18, keyName: "A")

        XCTAssertNotEqual(shortcut1, shortcut2)
    }

    // MARK: - Codable Tests

    func testKeyboardShortcutEncoding() throws {
        let shortcut = KeyboardShortcut(keyCode: 18, keyName: "1")
        let encoder = JSONEncoder()

        let data = try encoder.encode(shortcut)
        let json = String(data: data, encoding: .utf8)

        XCTAssertNotNil(json)
        XCTAssertTrue(json!.contains("18"))
        XCTAssertTrue(json!.contains("\"1\""))
    }

    func testKeyboardShortcutDecoding() throws {
        let json = """
        {"keyCode": 18, "keyName": "1"}
        """
        let data = json.data(using: .utf8)!
        let decoder = JSONDecoder()

        let shortcut = try decoder.decode(KeyboardShortcut.self, from: data)

        XCTAssertEqual(shortcut.keyCode, 18)
        XCTAssertEqual(shortcut.keyName, "1")
    }

    func testKeyboardShortcutRoundTrip() throws {
        let original = KeyboardShortcut(keyCode: 42, keyName: "CustomKey")
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(original)
        let decoded = try decoder.decode(KeyboardShortcut.self, from: data)

        XCTAssertEqual(original, decoded)
    }

    func testKeyboardShortcutArrayEncoding() throws {
        let shortcuts = KeyboardShortcut.defaultShortcuts
        let encoder = JSONEncoder()

        let data = try encoder.encode(shortcuts)
        let json = String(data: data, encoding: .utf8)

        XCTAssertNotNil(json)
    }

    func testKeyboardShortcutArrayDecoding() throws {
        let shortcuts = KeyboardShortcut.defaultShortcuts
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(shortcuts)
        let decoded = try decoder.decode([KeyboardShortcut].self, from: data)

        XCTAssertEqual(shortcuts, decoded)
    }

    // MARK: - Default Shortcuts Tests

    func testDefaultShortcutsCount() {
        XCTAssertEqual(KeyboardShortcut.defaultShortcuts.count, 10)
    }

    func testDefaultShortcutsValues() {
        let defaults = KeyboardShortcut.defaultShortcuts

        XCTAssertEqual(defaults[0], KeyboardShortcut(keyCode: 18, keyName: "1"))
        XCTAssertEqual(defaults[1], KeyboardShortcut(keyCode: 19, keyName: "2"))
        XCTAssertEqual(defaults[2], KeyboardShortcut(keyCode: 20, keyName: "3"))
        XCTAssertEqual(defaults[3], KeyboardShortcut(keyCode: 21, keyName: "4"))
        XCTAssertEqual(defaults[4], KeyboardShortcut(keyCode: 23, keyName: "5"))
        XCTAssertEqual(defaults[5], KeyboardShortcut(keyCode: 22, keyName: "6"))
        XCTAssertEqual(defaults[6], KeyboardShortcut(keyCode: 26, keyName: "7"))
        XCTAssertEqual(defaults[7], KeyboardShortcut(keyCode: 28, keyName: "8"))
        XCTAssertEqual(defaults[8], KeyboardShortcut(keyCode: 25, keyName: "9"))
        XCTAssertEqual(defaults[9], KeyboardShortcut(keyCode: 29, keyName: "0"))
    }
}
