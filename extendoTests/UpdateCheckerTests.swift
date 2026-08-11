#if os(macOS)
import XCTest
@testable import extendo

/// Canned stand-in for `URLSession`. Every test in this file goes through it:
/// the update check must never touch the real network from a test run.
final class CannedUpdateSession: UpdateCheckSession {
    var data: Data?
    var response: URLResponse?
    var error: Error?
    private(set) var requestedURLs: [URL] = []
    /// Runs at the moment the request goes out, *before* the completion
    /// resolves — the hook the stamp-before-fire ordering test observes.
    var onFetch: (() -> Void)?

    init(data: Data? = nil, response: URLResponse? = nil, error: Error? = nil) {
        self.data = data
        self.response = response
        self.error = error
    }

    func fetch(_ url: URL, completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        requestedURLs.append(url)
        onFetch?()
        completion(data, response, error)
    }
}

final class UpdateCheckerTests: XCTestCase {

    private let endpoint = URL(string: "https://example.invalid/releases/latest")!

    private func httpResponse(_ code: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: endpoint, statusCode: code, httpVersion: nil, headerFields: nil)!
    }

    private func releaseJSON(tag: String, url: String = "https://example.invalid/releases/tag/x") -> Data {
        let payload: [String: Any] = ["tag_name": tag, "html_url": url]
        return try! JSONSerialization.data(withJSONObject: payload)
    }

    private func makeChecker(_ session: CannedUpdateSession, currentVersion: String = "1.4.0") -> UpdateChecker {
        UpdateChecker(session: session, currentVersion: currentVersion, endpoint: endpoint)
    }

    /// Drives `checkForUpdate` and returns its result. Completion is delivered
    /// on the main queue, so this spins the runloop rather than assuming a
    /// synchronous callback.
    private func result(from checker: UpdateChecker) -> Result<UpdateStatus, Error> {
        var captured: Result<UpdateStatus, Error>?
        let done = expectation(description: "update check finished")
        checker.checkForUpdate { result in
            captured = result
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        return captured!
    }

    // MARK: - isNewer (pure version compare)

    func testIsNewerAcrossSegments() {
        // (candidate, current, expected)
        let cases: [(String, String, Bool)] = [
            ("1.4.0", "1.3.9", true),      // minor beats a higher patch
            ("1.3.9", "1.4.0", false),
            ("2.0.0", "1.99.99", true),
            ("1.3.10", "1.3.9", true),     // numeric, not lexicographic
            ("1.3.9", "1.3.10", false),
            ("1.4.0", "1.4.0", false),     // equal is not newer
        ]
        for (candidate, current, expected) in cases {
            XCTAssertEqual(UpdateChecker.isNewer(candidate, than: current), expected,
                           "isNewer(\(candidate), than: \(current)) should be \(expected)")
        }
    }

    func testIsNewerToleratesVPrefix() {
        XCTAssertTrue(UpdateChecker.isNewer("v1.4.0", than: "1.3.0"))
        XCTAssertTrue(UpdateChecker.isNewer("v1.4.0", than: "v1.3.0"))
        XCTAssertFalse(UpdateChecker.isNewer("v1.3.0", than: "v1.3.0"))
        XCTAssertFalse(UpdateChecker.isNewer("V1.3.0", than: "1.3.0"))
    }

    func testIsNewerHandlesUnequalSegmentCounts() {
        // Missing trailing segments read as zero.
        XCTAssertFalse(UpdateChecker.isNewer("1.4", than: "1.4.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.4.0", than: "1.4"))
        XCTAssertTrue(UpdateChecker.isNewer("1.4.1", than: "1.4"))
        XCTAssertTrue(UpdateChecker.isNewer("2", than: "1.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer("1.4.0.0", than: "1.4.0"))
    }

    func testIsNewerHandlesJunkSegments() {
        // Never crashes and never reports "newer" on unparseable input.
        XCTAssertFalse(UpdateChecker.isNewer("", than: "1.4.0"))
        XCTAssertFalse(UpdateChecker.isNewer("banana", than: "1.4.0"))
        XCTAssertTrue(UpdateChecker.isNewer("1.5.0-beta", than: "1.4.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.4.0-beta", than: "1.4.0"))
    }

    // MARK: - checkForUpdate (canned responses only)

    func testNewerReleaseReportsAvailable() {
        let session = CannedUpdateSession(
            data: releaseJSON(tag: "v1.5.0", url: "https://example.invalid/releases/tag/v1.5.0"),
            response: httpResponse(200)
        )
        let checker = makeChecker(session, currentVersion: "1.4.0")

        guard case .success(.available(let version, let url)) = result(from: checker) else {
            return XCTFail("expected .available")
        }
        XCTAssertEqual(version, "1.5.0", "the v prefix is stripped for display")
        XCTAssertEqual(url, URL(string: "https://example.invalid/releases/tag/v1.5.0"))
        XCTAssertEqual(session.requestedURLs, [endpoint], "must hit only the injected endpoint")
    }

    func testSameVersionReportsUpToDate() {
        let session = CannedUpdateSession(data: releaseJSON(tag: "v1.4.0"), response: httpResponse(200))
        guard case .success(.upToDate) = result(from: makeChecker(session, currentVersion: "1.4.0")) else {
            return XCTFail("expected .upToDate")
        }
    }

    func testOlderReleaseReportsUpToDate() {
        // A local build ahead of the newest published release isn't "behind".
        let session = CannedUpdateSession(data: releaseJSON(tag: "v1.3.0"), response: httpResponse(200))
        guard case .success(.upToDate) = result(from: makeChecker(session, currentVersion: "1.4.0")) else {
            return XCTFail("expected .upToDate")
        }
    }

    func testNotFoundReportsBadStatus() {
        // A repo with no published releases at all answers 404.
        let session = CannedUpdateSession(data: Data(), response: httpResponse(404))
        guard case .failure(let error) = result(from: makeChecker(session)),
              case UpdateCheckError.badStatus(let code) = error else {
            return XCTFail("expected .badStatus")
        }
        XCTAssertEqual(code, 404)
    }

    func testGarbageBodyReportsMalformedPayload() {
        let session = CannedUpdateSession(data: Data("<html>nope</html>".utf8), response: httpResponse(200))
        guard case .failure(let error) = result(from: makeChecker(session)),
              case UpdateCheckError.malformedPayload = error else {
            return XCTFail("expected .malformedPayload")
        }
    }

    func testValidJSONMissingFieldsReportsMalformedPayload() {
        let body = try! JSONSerialization.data(withJSONObject: ["draft": true])
        let session = CannedUpdateSession(data: body, response: httpResponse(200))
        guard case .failure(let error) = result(from: makeChecker(session)),
              case UpdateCheckError.malformedPayload = error else {
            return XCTFail("expected .malformedPayload")
        }
    }

    func testTransportErrorIsReported() {
        let session = CannedUpdateSession(error: URLError(.notConnectedToInternet))
        guard case .failure(let error) = result(from: makeChecker(session)),
              case UpdateCheckError.transport = error else {
            return XCTFail("expected .transport")
        }
    }

    // MARK: - Launch throttle

    func testAutomaticCheckIsDueWhenNeverRun() {
        XCTAssertTrue(UpdateChecker.isAutomaticCheckDue(lastCheck: nil, now: Date()))
    }

    func testAutomaticCheckIsNotDueWithinTheDay() {
        let now = Date()
        let anHourAgo = now.addingTimeInterval(-3600)
        XCTAssertFalse(UpdateChecker.isAutomaticCheckDue(lastCheck: anHourAgo, now: now))
    }

    func testAutomaticCheckIsDueAfterADay() {
        let now = Date()
        let yesterday = now.addingTimeInterval(-UpdateChecker.automaticCheckInterval - 1)
        XCTAssertTrue(UpdateChecker.isAutomaticCheckDue(lastCheck: yesterday, now: now))
    }

    func testAutomaticCheckIsDueWhenTheClockWentBackwards() {
        // A timestamp in the future (clock change, restored backup) would
        // otherwise wedge the check off forever.
        let now = Date()
        XCTAssertTrue(UpdateChecker.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(86_400), now: now))
    }

    /// Scratch defaults domain, so the throttle tests never read or write the
    /// live app's `lastUpdateCheck`.
    private func scratchDefaults(_ name: String) -> UserDefaults {
        let suite = "UpdateCheckerTests.\(name)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return defaults
    }

    /// Turns the opt-in on for the duration of one test, restoring it after.
    private func withAutomaticChecksEnabled() {
        let wasEnabled = SettingsManager.shared.checkForUpdatesAutomatically
        SettingsManager.shared.checkForUpdatesAutomatically = true
        addTeardownBlock { SettingsManager.shared.checkForUpdatesAutomatically = wasEnabled }
    }

    func testRunAutomaticCheckIfDueRespectsTheOptOut() {
        let defaults = scratchDefaults("optOut")
        let session = CannedUpdateSession(data: releaseJSON(tag: "v9.0.0"), response: httpResponse(200))
        let wasEnabled = SettingsManager.shared.checkForUpdatesAutomatically
        SettingsManager.shared.checkForUpdatesAutomatically = false
        defer { SettingsManager.shared.checkForUpdatesAutomatically = wasEnabled }

        // A canned checker rather than `.shared`, so even a regression in the
        // opt-out guard can't reach the network from a test run.
        UpdateChecker.runAutomaticCheckIfDue(checker: makeChecker(session), defaults: defaults)

        XCTAssertTrue(session.requestedURLs.isEmpty, "an opted-out launch must not fetch")
        XCTAssertNil(defaults.object(forKey: UpdateChecker.lastAutomaticCheckKey),
                     "an opted-out launch must not even stamp the throttle")
    }

    /// The headline launch behavior: one fetch, and the throttle stamped
    /// *before* the response comes back — so a check that hangs or fails can't
    /// turn every subsequent launch into another attempt.
    func testDueLaunchFetchesOnceAndStampsBeforeTheResponse() {
        let defaults = scratchDefaults("dueLaunch")
        withAutomaticChecksEnabled()
        let session = CannedUpdateSession(data: releaseJSON(tag: "v9.0.0"), response: httpResponse(200))

        var stampSeenAtFetchTime: Date?
        session.onFetch = {
            stampSeenAtFetchTime = defaults.object(forKey: UpdateChecker.lastAutomaticCheckKey) as? Date
        }

        let now = Date()
        UpdateChecker.runAutomaticCheckIfDue(checker: makeChecker(session), defaults: defaults, now: now)

        XCTAssertEqual(session.requestedURLs, [endpoint], "expected exactly one fetch, to the injected endpoint")
        XCTAssertEqual(stampSeenAtFetchTime, now, "the throttle must be stamped before the request goes out")
        XCTAssertEqual(defaults.object(forKey: UpdateChecker.lastAutomaticCheckKey) as? Date, now)
    }

    func testLaunchWithAFreshStampDoesNotFetch() {
        let defaults = scratchDefaults("notDue")
        withAutomaticChecksEnabled()
        let session = CannedUpdateSession(data: releaseJSON(tag: "v9.0.0"), response: httpResponse(200))

        let now = Date()
        let anHourAgo = now.addingTimeInterval(-3600)
        defaults.set(anHourAgo, forKey: UpdateChecker.lastAutomaticCheckKey)

        UpdateChecker.runAutomaticCheckIfDue(checker: makeChecker(session), defaults: defaults, now: now)

        XCTAssertTrue(session.requestedURLs.isEmpty, "a check inside the throttle window must not fetch")
        XCTAssertEqual(defaults.object(forKey: UpdateChecker.lastAutomaticCheckKey) as? Date, anHourAgo,
                       "a throttled launch must leave the existing stamp alone")
    }

    func testFailingLaunchCheckStillLeavesTheStamp() {
        let defaults = scratchDefaults("failingLaunch")
        withAutomaticChecksEnabled()
        let session = CannedUpdateSession(error: URLError(.notConnectedToInternet))

        let now = Date()
        UpdateChecker.runAutomaticCheckIfDue(checker: makeChecker(session), defaults: defaults, now: now)

        XCTAssertEqual(session.requestedURLs.count, 1)
        XCTAssertEqual(defaults.object(forKey: UpdateChecker.lastAutomaticCheckKey) as? Date, now,
                       "a failed check must not burn its retry budget on the next launch")
    }

    /// Guards Finding 1 from regressing, without making a request itself.
    ///
    /// The test target is app-hosted, so `applicationDidFinishLaunching` — and
    /// its `UpdateChecker.runLaunchCheck()` — already ran before this test
    /// body. If that guard were removed, a launch on a developer machine with
    /// the opt-in turned on would have moved `shared.status` off `.idle`
    /// (and fired a real request). Both halves are asserted: the runtime
    /// lookup the guard is built on, and its observable consequence.
    ///
    /// Coupling worth knowing about: this holds only because nothing else in
    /// the suite calls `UpdateChecker.shared.check()` — every other test
    /// drives its own injected instance. Keep it that way.
    func testLaunchCheckIsInertUnderXCTest() {
        XCTAssertNotNil(NSClassFromString("XCTestCase"),
                        "the launch guard is built on this lookup succeeding in the test host")
        XCTAssertEqual(UpdateChecker.shared.status, .idle,
                       "app-hosted launch must not have started an update check during the test run")

        // Turn the opt-in on so the assertion doesn't quietly depend on this
        // developer's own setting being off: with it on, the *only* thing
        // still standing between `runLaunchCheck()` and a real request is the
        // XCTest guard. Calling it directly is safe precisely because of it.
        withAutomaticChecksEnabled()
        UpdateChecker.runLaunchCheck()
        XCTAssertEqual(UpdateChecker.shared.status, .idle,
                       "runLaunchCheck must be inert under XCTest even with the opt-in on")
    }

    // MARK: - Mac App Store detection

    func testMASBuildDetectionIsFalseForALocalTestRun() {
        // Locally built / test-hosted bundles carry no _MASReceipt, so the
        // Updates section stays visible here — the same predicate that hides
        // it on a real App Store install.
        XCTAssertFalse(UpdateChecker.isMASBuild)
    }
}
#endif // os(macOS)
