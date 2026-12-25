import SwiftUI
import Testing
@testable import DragonKit

/// The kit's two convenience permissions must supply localization **keys**, not English prose.
/// They shipped as literals until it was noticed that neither could ever localize:
/// `PermissionsPane` rendered `details` with `Text(String)` (verbatim, no table lookup), and
/// re-wrapped `title` as a `LocalizedStringKey`, which resolves against the *host app's* bundle
/// rather than the kit's. These tests are the guard against regressing to literals — a literal
/// silently "works" (`L()` falls back to the key), so nothing else would catch it.
@MainActor
@Suite struct PermissionLocalizationTests {
    @Test func accessibilityFactorySuppliesResolvableKeys() {
        let permission = DragonPermission.accessibility()
        #expect(L(permission.title) != permission.title, "title is not a DragonKit localization key")
        #expect(!permission.details.isEmpty)
        for detail in permission.details {
            #expect(L(detail) != detail, "detail is not a DragonKit localization key: \(detail)")
        }
    }

    @Test func screenRecordingFactorySuppliesResolvableKeys() {
        let permission = DragonPermission.screenRecording()
        #expect(L(permission.title) != permission.title, "title is not a DragonKit localization key")
        #expect(!permission.details.isEmpty)
        for detail in permission.details {
            #expect(L(detail) != detail, "detail is not a DragonKit localization key: \(detail)")
        }
    }

    /// Apps pass their own permissions with plain literal copy. `L()` falls back to the key
    /// itself, so a literal renders unchanged — which is why the factories could be switched to
    /// keys without a signature change or an app-side edit.
    @Test func appSuppliedLiteralsRoundTripUnchanged() {
        let permission = DragonPermission(
            id: "fullDisk",
            title: "Full Disk Access",
            details: ["Read files the app is otherwise denied."],
            check: { false }
        )
        #expect(L(permission.title) == "Full Disk Access")
        #expect(permission.details.map { L($0) } == ["Read files the app is otherwise denied."])
    }

    /// The pane now reads status through this helper on a poll instead of calling `isGranted`
    /// from `body` once per permission per second. It must report exactly what `check()` says,
    /// for every permission, at the moment it is called.
    @Test func currentStatusesReportsEachPermissionsCheck() {
        var accessibilityGranted = false
        let a = DragonPermission(id: "a", title: "A", check: { accessibilityGranted })
        let b = DragonPermission(id: "b", title: "B", check: { true })

        #expect(PermissionsPane.currentStatuses(of: [a, b]) == ["a": false, "b": true])

        accessibilityGranted = true
        #expect(PermissionsPane.currentStatuses(of: [a, b]) == ["a": true, "b": true])
    }

    // MARK: macOS 27.3: System & App Protection Override

    private func pane(isProtectionOverride: Bool) -> AccessibilityTree {
        let permission = DragonPermission.accessibility(isRequired: true, isProtectionOverride: isProtectionOverride)
        // The Mac's own answer must not decide what the test sees.
        return AccessibilityTree(PermissionsPane(permissions: [DragonPermission(
            id: permission.id, title: permission.title, details: permission.details, steps: permission.steps,
            isRequired: true, settingsURLs: [], check: { false }, request: {}
        )]))
    }

    @Test func theOverrideHasOneButtonAndTheSteps() {
        let tree = pane(isProtectionOverride: true)
        #expect(tree.says(L("DragonKit.permission.protectionOverride.title")))
        #expect(tree.buttons(titled: L("DragonKit.permissions.openSettings")).count == 1)
        #expect(tree.buttons(titled: L("DragonKit.permissions.request")).isEmpty)
        #expect(tree.says(L("DragonKit.permission.protectionOverride.step1")))
        #expect(tree.says(L("DragonKit.permission.protectionOverride.step3")))
        #expect(!tree.texts.contains { $0.contains("%@") })
    }

    @Test func olderSystemsKeepRequestAndNoSteps() {
        let tree = pane(isProtectionOverride: false)
        #expect(tree.says(L("DragonKit.permission.accessibility.title")))
        #expect(!tree.buttons(titled: L("DragonKit.permissions.request")).isEmpty)
        #expect(!tree.says(L("DragonKit.permission.protectionOverride.step1")))
    }

    @Test func theStepsGoOnceTheOverrideIsGiven() {
        let tree = AccessibilityTree(PermissionsPane(permissions: [DragonPermission(
            id: "a", title: "A", details: [], steps: ["DragonKit.permission.protectionOverride.step1"],
            isRequired: true, settingsURLs: [], check: { true }, request: {}
        )]))
        #expect(tree.says(L("DragonKit.permissions.granted")))
        #expect(!tree.says(L("DragonKit.permission.protectionOverride.step1")))
    }

    /// Someone who allowed only some apps has to be asked again, for all of them.
    @Test func theRequestIsForAllAppsWhereMacOSTellsThemApart() {
        let check = DragonPermission.allAppsOptions() as! [String: Any]
        let request = DragonPermission.allAppsOptions(asksUser: true) as! [String: Any]
        #expect(check["AXTrustedCheckOptionPrompt"] == nil, "a check never asks the user")
        #expect(request["AXTrustedCheckOptionPrompt"] as? Bool == true)
        if #available(macOS 27.3, *) {
            #expect(check.count == 1 && request.count == 2)
        }
    }
}
