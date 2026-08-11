#if os(macOS)
import Combine
import Foundation

/// The one network call extendo makes outside iCloud sync, wrapped so tests
/// can answer it with canned bytes. `URLSession` conforms below; the tests use
/// a stub, so no test in this repo ever reaches the real GitHub API.
protocol UpdateCheckSession {
    func fetch(_ url: URL, completion: @escaping (Data?, URLResponse?, Error?) -> Void)
}

extension URLSession: UpdateCheckSession {
    func fetch(_ url: URL, completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        // GitHub's API answers 403 to requests without a User-Agent.
        request.setValue("extendo/\(UpdateChecker.bundleVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        dataTask(with: request, completionHandler: completion).resume()
    }
}

/// What the newest published release means for *this* build.
enum UpdateStatus: Equatable {
    case upToDate
    case available(version: String, url: URL)
}

enum UpdateCheckError: Error {
    /// The request never completed — offline, DNS, timeout.
    case transport(Error)
    /// Reached GitHub but got a non-2xx answer. 404 is the ordinary "this
    /// repo has published no releases yet" case, not an exceptional one.
    case badStatus(Int)
    /// 2xx, but the body wasn't a release object we could read.
    case malformedPayload
}

/// Live state of the update check, as the Settings > Updates row shows it.
/// Flat rather than nesting `UpdateStatus`, because the row renders five
/// distinct things and a `switch` over one enum is what it wants.
enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, url: URL)
    case failed
}

/// Compares this build's version against the newest GitHub release.
///
/// Only for builds distributed outside the Mac App Store (Homebrew, the
/// notarized DMG). App Store and TestFlight installs update through the
/// store, so `isMASBuild` hides the whole Updates section for them — a
/// runtime check, deliberately, so one binary can serve both non-MAS
/// channels without a separate build configuration.
///
/// Deliberately unobtrusive: opt-in (default off), at most one automatic
/// check a day, and the result never interrupts — it appears only in the
/// settings row. No alerts, no notifications, no downloading or installing;
/// "Version X is available" is a link to the release page and nothing more.
final class UpdateChecker: ObservableObject {

    /// Shared instance the Settings row observes and the launch check drives.
    static let shared = UpdateChecker()

    /// GitHub's "latest release" endpoint for this repo. Resolved once, at
    /// implementation time, from `git remote get-url origin`
    /// (https://github.com/tjq/extendo.git) and hardcoded here — the shipped
    /// app must never shell out to `git`.
    static let releasesEndpoint = URL(string: "https://api.github.com/repos/tjq/extendo/releases/latest")!

    /// Floor between automatic checks. Manual "Check Now" ignores it.
    static let automaticCheckInterval: TimeInterval = 24 * 60 * 60

    /// Plain `UserDefaults` date, not a `SettingsManager` property: it's
    /// bookkeeping, nothing renders it, and it must not ride along in a
    /// settings export.
    static let lastAutomaticCheckKey = "lastUpdateCheck"

    /// This build's `CFBundleShortVersionString`, e.g. "1.4.0". Falls back to
    /// "0" so a bundle with no version string reads as older than any
    /// release rather than crashing.
    static var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// True when this copy was installed from the Mac App Store or
    /// TestFlight. Heuristic: those installs carry a receipt file at
    /// `Bundle.main.appStoreReceiptURL`, which locally built, Homebrew and
    /// DMG copies do not. It can only over-report on a machine where someone
    /// hand-placed a receipt inside the bundle, whose only consequence is a
    /// hidden Updates section — strictly safer than showing a self-update
    /// path to an App Store user, which App Review rejects.
    ///
    /// `appStoreReceiptURL` is deprecated in macOS 15 in favour of StoreKit's
    /// `AppTransaction`, and that deprecation warning is accepted knowingly:
    /// the replacement is an async, network-capable purchase-verification API,
    /// which is a wildly disproportionate dependency for "should this settings
    /// section be visible", and it's the wrong direction for a check whose
    /// failure mode must be *hiding* the section. Hand-building the receipt
    /// path instead would drop the warning but make the check silently wrong
    /// if the bundle layout ever moves — the worse trade.
    static var isMASBuild: Bool {
        guard let receiptURL = Bundle.main.appStoreReceiptURL else { return false }
        return FileManager.default.fileExists(atPath: receiptURL.path)
    }

    @Published private(set) var status: UpdateCheckState = .idle

    private let session: UpdateCheckSession
    private let currentVersion: String
    private let endpoint: URL

    init(session: UpdateCheckSession = URLSession.shared,
         currentVersion: String = UpdateChecker.bundleVersion,
         endpoint: URL = UpdateChecker.releasesEndpoint) {
        self.session = session
        self.currentVersion = currentVersion
        self.endpoint = endpoint
    }

    // MARK: - Version comparison

    /// Numeric dot-segment comparison, tolerant of a leading `v` (GitHub tags
    /// carry one; `CFBundleShortVersionString` doesn't) and of unequal
    /// segment counts (a missing trailing segment reads as 0, so "1.4" and
    /// "1.4.0" are the same version). Non-numeric junk in a segment reads as
    /// its leading digits, or 0 — so a "1.5.0-beta" tag still outranks
    /// "1.4.0", while an unparseable tag can never claim to be newer.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let lhs = segments(candidate)
        let rhs = segments(current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func segments(_ version: String) -> [Int] {
        var trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first == "v" || trimmed.first == "V" { trimmed.removeFirst() }
        return trimmed.split(separator: ".").map { segment in
            Int(segment.prefix { $0.isNumber }) ?? 0
        }
    }

    /// Strips the tag's `v` for display, so the settings row says
    /// "Version 1.5.0 is available" rather than "Version v1.5.0".
    private static func displayVersion(from tag: String) -> String {
        var trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.first == "v" || trimmed.first == "V" { trimmed.removeFirst() }
        return trimmed
    }

    // MARK: - The check itself

    /// Fetches the newest release and compares it to this build. The
    /// completion always lands on the main queue.
    func checkForUpdate(completion: @escaping (Result<UpdateStatus, Error>) -> Void) {
        let currentVersion = self.currentVersion
        session.fetch(endpoint) { data, response, error in
            let outcome: Result<UpdateStatus, Error>

            if let error {
                outcome = .failure(UpdateCheckError.transport(error))
            } else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                outcome = .failure(UpdateCheckError.badStatus(http.statusCode))
            } else if let data,
                      let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let tag = root["tag_name"] as? String,
                      let pageURL = (root["html_url"] as? String).flatMap(URL.init(string:)) {
                outcome = UpdateChecker.isNewer(tag, than: currentVersion)
                    ? .success(.available(version: UpdateChecker.displayVersion(from: tag), url: pageURL))
                    : .success(.upToDate)
            } else {
                outcome = .failure(UpdateCheckError.malformedPayload)
            }

            DispatchQueue.main.async { completion(outcome) }
        }
    }

    /// Drives `status` for the Settings row. Re-entrant calls while a check is
    /// already in flight are dropped rather than queued.
    func check() {
        guard status != .checking else { return }
        status = .checking
        checkForUpdate { [weak self] result in
            switch result {
            case .success(.upToDate):
                self?.status = .upToDate
            case .success(.available(let version, let url)):
                self?.status = .available(version: version, url: url)
            case .failure:
                // The row says "couldn't check" and stops there — a failed
                // update check is not worth an alert or a log dump.
                self?.status = .failed
            }
        }
    }

    // MARK: - Launch throttle

    /// Pure half of the throttle. A `lastCheck` in the future — a clock
    /// change, or a restored backup — counts as due rather than wedging the
    /// check off until the clock catches up.
    static func isAutomaticCheckDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        if lastCheck > now { return true }
        return now.timeIntervalSince(lastCheck) >= automaticCheckInterval
    }

    /// The launch entry point, and the *only* caller that should skip the
    /// check wholesale under XCTest.
    ///
    /// The test target is app-hosted, so `applicationDidFinishLaunching` — and
    /// therefore this — runs on every `xcodebuild test`. Without the guard the
    /// suite's behavior would depend on the developer's own
    /// `checkForUpdatesAutomatically` setting: on a machine where it's on, a
    /// test run would make a real api.github.com request and stamp
    /// `lastUpdateCheck` in the live app's defaults. Same idiom as
    /// `LoginItemManager.shared`, which neuters its service under XCTest for
    /// exactly this reason.
    ///
    /// The guard lives here rather than at the AppDelegate call site so a
    /// future second caller of the launch path can't quietly lose it, and
    /// deliberately *not* inside `runAutomaticCheckIfDue` — that one stays
    /// fully injectable so its real behavior (including the stamp-before-fire
    /// ordering) is testable, exactly as `LoginItemManagerTests` still covers
    /// real register/unregister through `init(service:)`.
    static func runLaunchCheck() {
        guard NSClassFromString("XCTestCase") == nil else { return }
        runAutomaticCheckIfDue()
    }

    /// Does nothing unless the user opted in, this isn't a store build, and a
    /// day has passed. The timestamp is stamped before the request goes out,
    /// so a failing check can't turn every launch into another attempt.
    ///
    /// Every collaborator is injectable so tests can drive the enabled path
    /// with a canned session — see `runLaunchCheck` for why the XCTest guard
    /// isn't in here.
    static func runAutomaticCheckIfDue(checker: UpdateChecker = .shared,
                                       defaults: UserDefaults = .standard,
                                       now: Date = Date()) {
        guard SettingsManager.shared.checkForUpdatesAutomatically else { return }
        guard !isMASBuild else { return }
        guard isAutomaticCheckDue(lastCheck: defaults.object(forKey: lastAutomaticCheckKey) as? Date, now: now) else {
            return
        }
        defaults.set(now, forKey: lastAutomaticCheckKey)
        checker.check()
    }
}
#endif // os(macOS)
