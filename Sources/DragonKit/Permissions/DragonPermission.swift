import AppKit
import ApplicationServices
import CoreGraphics

/// A single system permission the app can check, request, and deep-link into System
/// Settings. Generalized from ice-2's `Permission`: the app supplies the check/request
/// closures (or uses a convenience factory), so the pane is not hardcoded to a fixed set.
@MainActor
public final class DragonPermission: Identifiable {
    public let id: String
    /// Section heading for this permission: a localization **key** resolved through ``L(_:)``
    /// when ``PermissionsPane`` renders it, or a plain string, which falls back to itself — so
    /// an app-supplied literal keeps working. Mirrors ``SettingsPane/title``.
    public let title: String
    /// Supporting lines shown under the status; each is a localization **key** resolved through
    /// ``L(_:)``, or a plain string, which falls back to itself.
    ///
    /// The kit's own factories below pass keys because they used to pass English literals and
    /// neither could ever localize: ``PermissionsPane`` rendered `details` with `Text(String)`,
    /// which is verbatim and does no lookup at all, so they shipped in English in all seven
    /// languages; and re-wrapping `title` as a `LocalizedStringKey` at the pane resolves against
    /// the *host app's* bundle, while ``L(_:)`` resolves the module's. Kit-owned copy has to be
    /// a kit key, or every app would have to duplicate the string in its own `.lproj` files.
    public let details: [String]
    public let isRequired: Bool
    public let mayRequireRelaunch: Bool
    /// What the user does in System Settings, for a permission macOS doesn't list the app under by
    /// itself: localization keys, each with an optional `%@` for the app's name. The pane shows them
    /// while the permission is missing, with one button in place of two.
    let steps: [String]
    private let settingsURLs: [URL]
    private let check: () -> Bool
    private let request: (() -> Void)?

    public convenience init(
        id: String,
        title: String,
        details: [String] = [],
        isRequired: Bool = false,
        mayRequireRelaunch: Bool = false,
        settingsURLs: [URL] = [],
        check: @escaping () -> Bool,
        request: (() -> Void)? = nil
    ) {
        self.init(
            id: id, title: title, details: details, steps: [], isRequired: isRequired,
            mayRequireRelaunch: mayRequireRelaunch, settingsURLs: settingsURLs, check: check, request: request
        )
    }

    init(
        id: String,
        title: String,
        details: [String],
        steps: [String],
        isRequired: Bool,
        mayRequireRelaunch: Bool = false,
        settingsURLs: [URL],
        check: @escaping () -> Bool,
        request: (() -> Void)?
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.steps = steps
        self.isRequired = isRequired
        self.mayRequireRelaunch = mayRequireRelaunch
        self.settingsURLs = settingsURLs
        self.check = check
        self.request = request
    }

    /// Whether the app currently holds this permission.
    public var isGranted: Bool { check() }

    /// Whether this permission can be actively requested (vs only opened in Settings).
    public var canRequest: Bool { request != nil }

    /// Trigger the system request prompt (if any), then open the relevant Settings pane.
    public func performRequest() {
        request?()
        openSettings()
    }

    /// Open the first System Settings pane that accepts the URL.
    public func openSettings() {
        for url in settingsURLs where NSWorkspace.shared.open(url) { return }
    }
}

public extension DragonPermission {
    /// Accessibility (AX) — required to observe and control other apps' interface elements.
    /// Title and detail are kit-owned localization keys (see ``DragonPermission/details``).
    ///
    /// From macOS 27.3 on System Settings calls it System & App Protection Override. The user adds
    /// the app there with the + button, and can allow it all apps or only some. ``isGranted`` is
    /// true only for all of them.
    static func accessibility(isRequired: Bool = true) -> DragonPermission {
        if #available(macOS 27.3, *) {
            return accessibility(isRequired: isRequired, isProtectionOverride: true)
        }
        return accessibility(isRequired: isRequired, isProtectionOverride: false)
    }

    internal static func accessibility(isRequired: Bool, isProtectionOverride: Bool) -> DragonPermission {
        DragonPermission(
            id: "accessibility",
            title: isProtectionOverride
                ? "DragonKit.permission.protectionOverride.title" : "DragonKit.permission.accessibility.title",
            details: ["DragonKit.permission.accessibility.detail"],
            steps: isProtectionOverride
                ? (1...4).map { "DragonKit.permission.protectionOverride.step\($0)" } : [],
            isRequired: isRequired,
            settingsURLs: [
                URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"),
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
            ].compactMap { $0 },
            check: { isProtectionOverride ? AXIsProcessTrustedWithOptions(allAppsOptions()) : AXIsProcessTrusted() },
            request: {
                if isProtectionOverride {
                    // For all apps: someone who allowed only some counts as trusted otherwise, and
                    // macOS wouldn't ask again.
                    _ = AXIsProcessTrustedWithOptions(allAppsOptions(asksUser: true))
                    return
                }
                // The CFString value of `kAXTrustedCheckOptionPrompt` (using the literal
                // avoids referencing the non-Sendable global under strict concurrency).
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
        )
    }

    /// The options that ask about every app. On macOS 27.3 `AXIsProcessTrusted()` is also true when
    /// only some apps were allowed.
    ///
    /// The two constants are looked up by name, because an older SDK, which CI builds with, doesn't
    /// declare them. On a system without them the answer is that of `AXIsProcessTrusted()`.
    internal static func allAppsOptions(asksUser: Bool = false) -> CFDictionary {
        func constant(_ name: String) -> String? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)?
                .assumingMemoryBound(to: CFString?.self).pointee as String?
        }
        var options: [String: Any] = asksUser ? ["AXTrustedCheckOptionPrompt": true] : [:]
        if let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier"),
           let allApps = constant("kAXTrustedCheckTargetAllApplications") {
            options[target] = allApps
        }
        return options as CFDictionary
    }

    /// Screen Recording — required to capture the contents of the screen.
    /// Title and detail are kit-owned localization keys (see ``DragonPermission/details``).
    static func screenRecording(isRequired: Bool = false) -> DragonPermission {
        DragonPermission(
            id: "screenRecording",
            title: "DragonKit.permission.screenRecording.title",
            details: ["DragonKit.permission.screenRecording.detail"],
            isRequired: isRequired,
            mayRequireRelaunch: true,
            settingsURLs: [
                URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"),
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"),
            ].compactMap { $0 },
            check: { CGPreflightScreenCaptureAccess() },
            request: { _ = CGRequestScreenCaptureAccess() }
        )
    }
}
