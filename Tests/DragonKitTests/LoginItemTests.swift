import ServiceManagement
import Testing
@testable import DragonKit

/// A login-item service over a fixed status that records what was asked of it, so no test
/// registers a real login item with `SMAppService`.
private final class FakeLoginItemService: LoginItemService {
    var status: LoginItem.Status
    var calls: [String] = []

    init(_ status: LoginItem.Status) { self.status = status }

    func register() throws { calls.append("register") }
    func unregister() throws { calls.append("unregister") }
}

private struct ServiceFailure: Error {}

/// A service whose every call throws, to pin that failures are logged and never escape.
private final class FailingLoginItemService: LoginItemService {
    let status: LoginItem.Status
    init(_ status: LoginItem.Status) { self.status = status }
    func register() throws { throw ServiceFailure() }
    func unregister() throws { throw ServiceFailure() }
}

@Suite("LoginItem")
struct LoginItemTests {
    // #124: a registration still waiting for approval in System Settings › Login Items is a
    // registration all the same. Left in place, the user's later approval launches the app at
    // login although its own toggle says off.
    @Test("setEnabled(false) unregisters an enabled or pending registration",
          arguments: [LoginItem.Status.enabled, .requiresApproval])
    func disableUnregistersLiveRegistration(_ status: LoginItem.Status) {
        let service = FakeLoginItemService(status)
        LoginItem.setEnabled(false, service: service)
        #expect(service.calls == ["unregister"])
    }

    @Test("setEnabled(false) leaves an absent registration alone",
          arguments: [LoginItem.Status.notRegistered, .notFound])
    func disableIgnoresAbsentRegistration(_ status: LoginItem.Status) {
        let service = FakeLoginItemService(status)
        LoginItem.setEnabled(false, service: service)
        #expect(service.calls.isEmpty)
    }

    @Test("setEnabled(true) registers unless already enabled",
          arguments: [
              (LoginItem.Status.enabled, [String]()),
              (.requiresApproval, ["register"]),
              (.notRegistered, ["register"]),
              (.notFound, ["register"]),
          ])
    func enableRegistersUnlessEnabled(_ status: LoginItem.Status, _ expected: [String]) {
        let service = FakeLoginItemService(status)
        LoginItem.setEnabled(true, service: service)
        #expect(service.calls == expected)
    }

    @Test("a failing service does not throw out of setEnabled",
          arguments: [true, false])
    func failuresDoNotEscape(_ enabled: Bool) {
        // Compiles only because setEnabled is non-throwing; reaching the end is the assertion.
        LoginItem.setEnabled(enabled, service: FailingLoginItemService(.requiresApproval))
    }

    @Test("Status maps every SMAppService status",
          arguments: [
              (SMAppService.Status.enabled, LoginItem.Status.enabled),
              (.requiresApproval, .requiresApproval),
              (.notRegistered, .notRegistered),
              (.notFound, .notFound),
          ])
    func statusMapsServiceStatus(_ raw: SMAppService.Status, _ expected: LoginItem.Status) {
        #expect(LoginItem.Status(raw) == expected)
    }

    @Test("isEnabled is true only for enabled",
          arguments: [
              (LoginItem.Status.enabled, true),
              (.requiresApproval, false),
              (.notRegistered, false),
              (.notFound, false),
          ])
    func isEnabledOnlyForEnabled(_ status: LoginItem.Status, _ expected: Bool) {
        #expect(LoginItem.isEnabled(service: FakeLoginItemService(status)) == expected)
    }
}
