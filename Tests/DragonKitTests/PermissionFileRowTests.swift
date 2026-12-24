import SwiftUI
import Testing
// Plain, not `@testable`: the rows are tested the way a host app uses them.
import DragonKit

/// File rows in the Permissions pane, read the way VoiceOver reads them.
@MainActor
@Suite(.serialized) struct PermissionFileRowTests {
    /// The app's side: it owns the state and every action.
    @MainActor private final class Host {
        var isAllowed = false
        var savedCopy: String?
        var allowCalls = 0
        var putBackCalls = 0

        var rows: [PermissionFileRow] {
            [PermissionFileRow(
                id: "switches",
                title: "Menu bar switches",
                detail: "Lets the app hide icons.",
                isAllowed: isAllowed,
                button: isAllowed ? nil : DragonAction(title: "Allow…") { [self] in
                    allowCalls += 1
                    isAllowed = true
                },
                extraLine: savedCopy.map { saved in
                    PermissionFileRow.ExtraLine(
                        title: "Order before the app changed it",
                        detail: saved,
                        button: DragonAction(title: "Put Back…") { [self] in
                            putBackCalls += 1
                            savedCopy = nil
                        }
                    )
                }
            )]
        }
    }

    private func permission() -> DragonPermission {
        DragonPermission(id: "p", title: "A system permission", details: ["Its detail"], check: { true })
    }

    private func tree(_ host: Host) -> AccessibilityTree {
        // No system permission, so the only state on the pane is the row's.
        AccessibilityTree(PermissionsSettingsPane(permissions: [], fileRows: { host.rows }).paneBody)
    }

    /// `texts` in tree order is the whole pane, so equal lists mean nothing was added, lost or moved.
    @Test func aPaneWithoutFileRowsShowsExactlyWhatItDid() {
        let before = AccessibilityTree(PermissionsSettingsPane(permissions: [permission()]).paneBody)
        let empty = AccessibilityTree(
            PermissionsSettingsPane(permissions: [permission()], fileRows: { [] }).paneBody
        )

        #expect(before.says("A system permission"), "the tree must be readable for this to mean anything")
        #expect(before.buttons.count == 2, "Open System Settings and Refresh, nothing else")
        #expect(empty.texts == before.texts)
    }

    @Test func aRowShowsItsTextsAndWhetherTheFileIsAllowed() {
        let host = Host()
        let notAllowed = tree(host)
        #expect(notAllowed.says("Menu bar switches"))
        #expect(notAllowed.says("Lets the app hide icons."))
        #expect(notAllowed.says(L("DragonKit.permissions.notGranted")))

        host.isAllowed = true
        let allowed = tree(host)
        #expect(allowed.says(L("DragonKit.permissions.granted")))
        #expect(!allowed.says(L("DragonKit.permissions.notGranted")))
    }

    @Test func theRowsButtonCallsTheAppAndTheRowThenShowsTheNewState() async throws {
        let host = Host()
        let tree = tree(host)
        #expect(host.allowCalls == 0, "showing a row must never start its action")

        try #require(tree.buttons(titled: "Allow…").first).press()
        await tree.wait { tree.says(L("DragonKit.permissions.granted")) }

        #expect(host.allowCalls == 1)
        #expect(tree.says(L("DragonKit.permissions.granted")))
        #expect(tree.buttons(titled: "Allow…").isEmpty, "the app's new row has no button")
    }

    @Test func theExtraLineHasItsOwnTextAndButton() async throws {
        let host = Host()
        host.savedCopy = "Saved 25 December"
        let tree = tree(host)
        #expect(tree.says("Order before the app changed it"))
        #expect(tree.says("Saved 25 December"))

        try #require(tree.buttons(titled: "Put Back…").first).press()
        await tree.wait { !tree.says("Saved 25 December") }

        #expect(host.putBackCalls == 1)
        #expect(host.allowCalls == 0, "the two buttons are separate")
        #expect(!tree.says("Saved 25 December"))
    }

    /// Two rows can both have an "Allow…". VoiceOver has to say which file each one is for.
    @Test func everyRowButtonNamesItsRowForVoiceOver() throws {
        let host = Host()
        host.savedCopy = "Saved 25 December"
        let tree = tree(host)

        #expect(try #require(tree.buttons(titled: "Allow…").first).texts.contains("Menu bar switches"))
        #expect(
            try #require(tree.buttons(titled: "Put Back…").first).texts.contains("Order before the app changed it")
        )
    }

    /// Access can be lost or given outside the pane; Refresh asks the app again.
    @Test func refreshAsksTheAppForItsRowsAgain() async throws {
        let host = Host()
        let tree = tree(host)
        #expect(tree.says(L("DragonKit.permissions.notGranted")))
        host.isAllowed = true

        try #require(tree.buttons(titled: L("DragonKit.permissions.refresh")).first).press()
        await tree.wait { tree.says(L("DragonKit.permissions.granted")) }

        #expect(tree.says(L("DragonKit.permissions.granted")))
    }
}
