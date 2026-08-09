import XCTest
@testable import extendo

private final class MockLoginService: LoginItemService {
    var isEnabled = false
    var setCalls: [Bool] = []
    var nextError: Error?
    func setEnabled(_ enabled: Bool) throws {
        setCalls.append(enabled)
        if let e = nextError { throw e }
        isEnabled = enabled
    }
}

final class LoginItemManagerTests: XCTestCase {

    func testInitReadsServiceState() {
        let service = MockLoginService()
        service.isEnabled = true
        XCTAssertTrue(LoginItemManager(service: service).launchAtLogin)
        service.isEnabled = false
        XCTAssertFalse(LoginItemManager(service: service).launchAtLogin)
    }

    func testTogglingCallsService() {
        let service = MockLoginService()
        let sut = LoginItemManager(service: service)
        sut.launchAtLogin = true
        XCTAssertEqual(service.setCalls, [true])
        sut.launchAtLogin = false
        XCTAssertEqual(service.setCalls, [true, false])
    }

    func testServiceFailureRevertsPublishedValue() {
        let service = MockLoginService()
        service.nextError = NSError(domain: "test", code: 1)
        let sut = LoginItemManager(service: service)
        sut.launchAtLogin = true
        XCTAssertFalse(sut.launchAtLogin, "failed registration must not report enabled")
    }
}
