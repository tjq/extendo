#if os(macOS)
import Foundation
import Combine
import ServiceManagement

/// Seam over SMAppService so login-item behavior is unit-testable.
protocol LoginItemService {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

struct SMAppServiceLoginItem: LoginItemService {
    var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }
}

/// Inert stand-in used only when the process is under XCTest. Render-smoke
/// tests instantiate the full `SettingsView`/`GeneralPane` tree (they have no
/// seam to inject a mock through `GeneralPane`'s `LoginItemManager.shared`
/// property), so without this, every such render would perform a live XPC
/// round-trip to `smappserviced` via `SMAppService.mainApp.status` — slow,
/// and a flake risk on CI runners. Never registers or unregisters anything.
struct NoopLoginItemService: LoginItemService {
    var isEnabled: Bool { false }
    func setEnabled(_ enabled: Bool) throws {}
}

/// Login-item state. SMAppService is the source of truth (the user can flip
/// it in System Settings behind our back), so there is no UserDefaults key —
/// we re-read status on every launch and revert the toggle if a call fails.
final class LoginItemManager: ObservableObject {
    /// Real `SMAppServiceLoginItem` in production; a no-op under XCTest so
    /// that hosting a view tree containing `GeneralPane` in a render-smoke
    /// test never touches the real login-item registry. Real
    /// register/unregister behavior is still covered — by
    /// `LoginItemManagerTests`, which exercises `LoginItemManager` directly
    /// via the injectable `init(service:)` with `MockLoginService`.
    static let shared = LoginItemManager(
        service: NSClassFromString("XCTestCase") != nil
            ? NoopLoginItemService()
            : SMAppServiceLoginItem()
    )

    private let service: LoginItemService
    private var reverting = false

    @Published var launchAtLogin: Bool {
        didSet {
            guard !reverting, launchAtLogin != oldValue else { return }
            do {
                try service.setEnabled(launchAtLogin)
            } catch {
                reverting = true
                launchAtLogin = oldValue
                reverting = false
            }
        }
    }

    init(service: LoginItemService) {
        self.service = service
        self.launchAtLogin = service.isEnabled
    }

    /// Call on app launch to reconcile with changes made in System Settings.
    func refreshFromSystem() {
        reverting = true
        launchAtLogin = service.isEnabled
        reverting = false
    }
}
#endif
