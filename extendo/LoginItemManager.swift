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

/// Login-item state. SMAppService is the source of truth (the user can flip
/// it in System Settings behind our back), so there is no UserDefaults key —
/// we re-read status on every launch and revert the toggle if a call fails.
final class LoginItemManager: ObservableObject {
    static let shared = LoginItemManager(service: SMAppServiceLoginItem())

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
