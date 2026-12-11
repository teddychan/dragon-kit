import OSLog
import ServiceManagement

/// "Launch at login" via `SMAppService.mainApp` (macOS 13+): registers or unregisters the
/// running app as a login item. Ported from ice-2; app-agnostic. Failures are logged, not
/// thrown, so a settings toggle never crashes the app.
public enum LoginItem {
    private static let logger = Logger(subsystem: "com.dragonapp.DragonKit", category: "LoginItem")

    /// Where the app's login-item registration stands.
    ///
    /// `isEnabled` alone could not tell an app that its registration is waiting for the user's
    /// approval in System Settings › Login Items: that read the same as never registered (#124).
    /// A DragonKit enum rather than `SMAppService.Status` so an app can switch over it without
    /// importing ServiceManagement.
    public enum Status: Sendable, Equatable {
        /// Registered and approved: the app launches at login.
        case enabled
        /// Registered, but waiting for the user to approve it in System Settings › Login Items.
        case requiresApproval
        /// Not registered.
        case notRegistered
        /// The system could not find the app's login-item service.
        case notFound
    }

    /// Where the app's login-item registration stands.
    public static var status: Status { SystemLoginItemService().status }

    /// Whether the app is currently registered to launch at login. True only for
    /// ``Status/enabled``; a registration awaiting approval is not enabled yet.
    public static var isEnabled: Bool { isEnabled(service: SystemLoginItemService()) }

    /// Register (`true`) or unregister (`false`) the app as a login item.
    ///
    /// Turning it off also withdraws a registration that is still waiting for approval:
    /// leaving it would let the user's later approval launch the app at login although its
    /// own toggle says off (#124).
    public static func setEnabled(_ enabled: Bool) {
        setEnabled(enabled, service: SystemLoginItemService())
    }

    static func isEnabled(service: some LoginItemService) -> Bool {
        service.status == .enabled
    }

    static func setEnabled(_ enabled: Bool, service: some LoginItemService) {
        do {
            switch (enabled, service.status) {
            case (true, .enabled), (false, .notRegistered), (false, .notFound):
                return
            case (true, _):
                try service.register()
            case (false, _):
                try service.unregister()
            }
        } catch {
            logger.error("Login item toggle failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension LoginItem.Status {
    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        case .notRegistered: self = .notRegistered
        case .notFound: self = .notFound
        // A status a later macOS adds is one this code cannot vouch for: reporting it as not
        // found keeps `setEnabled(false)` from acting on it, as it never did before #124.
        @unknown default: self = .notFound
        }
    }
}

/// The login-item service `LoginItem` drives, so tests can put it in each status without
/// registering a real login item.
protocol LoginItemService {
    var status: LoginItem.Status { get }
    func register() throws
    func unregister() throws
}

/// The real service: the running app's own `SMAppService.mainApp`.
struct SystemLoginItemService: LoginItemService {
    var status: LoginItem.Status { LoginItem.Status(SMAppService.mainApp.status) }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}
