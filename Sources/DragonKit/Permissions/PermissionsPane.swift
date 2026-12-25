import AppKit
import Combine
import SwiftUI

/// Renders an app-supplied list of ``DragonPermission``s: per-permission status, a Request
/// and/or "Open System Settings" button, any ``PermissionFileRow``s, and a manual Refresh.
/// Status re-checks about once a second *while the app is active*, plus immediately on becoming
/// active, so it updates after the user grants access in System Settings. Generalized from
/// ice-2's hardcoded permissions pane.
public struct PermissionsPane: View {
    private let permissions: [DragonPermission]
    private let fileRows: @MainActor () -> [PermissionFileRow]

    /// - Parameter fileRows: Rows for files the app needs access to, shown below the permissions.
    ///   A closure rather than an array because the app's answer changes: it is asked again after
    ///   a row's action returns, on Refresh, on becoming active, and about once a second while the
    ///   app is active. So answer from state the app already holds; don't open the file here.
    public init(
        permissions: [DragonPermission],
        fileRows: @escaping @MainActor () -> [PermissionFileRow] = { [] }
    ) {
        self.permissions = permissions
        self.fileRows = fileRows
    }

    public var body: some View {
        PermissionsPaneView(permissions: permissions, fileRows: fileRows)
    }

    /// Every permission's current status, keyed by ``DragonPermission/id``. Each entry is a
    /// TCC round trip (`AXIsProcessTrusted()` and friends), which is why the pane calls this
    /// on a deliberate cadence instead of reading `isGranted` from `body`. Factored out so
    /// the read step is testable without rendering SwiftUI.
    @MainActor
    static func currentStatuses(of permissions: [DragonPermission]) -> [String: Bool] {
        permissions.reduce(into: [:]) { $0[$1.id] = $1.isGranted }
    }
}

private struct PermissionsPaneView: View {
    let permissions: [DragonPermission]
    let fileRows: @MainActor () -> [PermissionFileRow]

    /// Cached status per ``DragonPermission/id``; only ``refreshStatuses()`` writes it.
    ///
    /// This used to be a counter bumped once a second and applied as `.id(refreshToken)`,
    /// which changed the whole form's explicit identity every tick: SwiftUI discarded and
    /// rebuilt the entire subtree, and the rebuilt `body` re-read `permission.isGranted` —
    /// one TCC IPC round trip per permission per second, on the main actor, for the life of
    /// a resident menu-bar app. Nothing obviously stopped it either, since
    /// ``DragonSettingsWindowController`` sets `isReleasedWhenClosed = false`, so closing the
    /// settings window keeps the hosting controller (and this view) alive.
    @State private var statuses: [String: Bool]

    /// What the file rows said when last asked. ``refreshStatuses()`` compares against it, so the
    /// pane redraws when an answer changed and at no other time. The rows drawn come from
    /// `fileRows` itself: a kept row would keep an old action too.
    @State private var fileRowTexts: [[String?]]

    @MainActor
    init(permissions: [DragonPermission], fileRows: @escaping @MainActor () -> [PermissionFileRow]) {
        self.permissions = permissions
        self.fileRows = fileRows
        _fileRowTexts = State(initialValue: fileRows().map(\.shownContent))
        // Seed from live values: `.task` only runs after the first render, so without this
        // the pane would flash a red "Not granted" for an already-granted permission.
        _statuses = State(initialValue: PermissionsPane.currentStatuses(of: permissions))
    }

    var body: some View {
        DragonForm {
            ForEach(permissions) { permission in
                DragonSection(LocalizedStringKey(L(permission.title))) {
                    statusRow(permission)
                    if !permission.steps.isEmpty, statuses[permission.id] != true { stepsRow(permission) }
                    actionRow(permission)
                }
            }
            // Read, or SwiftUI would not redraw the rows when it changes.
            let _ = fileRowTexts
            ForEach(fileRows()) { row in
                DragonSection {
                    Text(verbatim: row.title)
                } content: {
                    fileStatusRow(row)
                    if let button = row.button { appButton(button, about: row.title) }
                    if let line = row.extraLine { extraLineRow(line) }
                }
            }
            DragonSection {
                Button(L("DragonKit.permissions.refresh")) { refreshStatuses() }
                    .dragonAnnotation(LocalizedStringKey(L("DragonKit.permissions.refreshHint")))
            }
        }
        .task { await pollForChanges() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // The grant happens in System Settings, i.e. while we are in the background and
            // not polling. Re-read the moment the user switches back, so the row flips
            // instantly rather than up to a poll interval later.
            refreshStatuses()
        }
    }

    @ViewBuilder
    private func statusRow(_ permission: DragonPermission) -> some View {
        statusLabel(granted: statuses[permission.id] ?? false)
            .dragonAnnotation {
                VStack(alignment: .leading, spacing: 2) {
                    // `Text(String)` is verbatim — it does no table lookup — so the kit's own
                    // detail lines rendered in English in all seven languages until `L()` was
                    // put back in front of them.
                    ForEach(permission.details, id: \.self) { Text(L($0)) }
                }
            }
    }

    private func statusLabel(granted: Bool) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.red)
            Text(granted ? L("DragonKit.permissions.granted") : L("DragonKit.permissions.notGranted"))
            Spacer()
        }
    }

    private func fileStatusRow(_ row: PermissionFileRow) -> some View {
        statusLabel(granted: row.isAllowed)
            .dragonAnnotation { Text(verbatim: row.detail) }
    }

    private func extraLineRow(_ line: PermissionFileRow.ExtraLine) -> some View {
        HStack {
            Text(verbatim: line.title)
                .dragonAnnotation { Text(verbatim: line.detail) }
            appButton(line.button, about: line.title)
        }
    }

    /// `subject` is the hint, because several rows can each have an "Allow…" and VoiceOver reads a
    /// button without the row it stands in.
    private func appButton(_ button: DragonAction, about subject: String) -> some View {
        Button {
            Task {
                await button.perform()
                refreshStatuses()
            }
        } label: {
            Text(verbatim: button.title)
        }
        .accessibilityHint(Text(verbatim: subject))
    }

    private func stepsRow(_ permission: DragonPermission) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(permission.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(index + 1).")
                        .monospacedDigit()
                    Text(verbatim: String(format: L(step), Self.appName))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The name the user looks for in System Settings.
    private static var appName: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String
            ?? ProcessInfo.processInfo.processName
    }

    @ViewBuilder
    private func actionRow(_ permission: DragonPermission) -> some View {
        if !permission.steps.isEmpty {
            // The request too: macOS then offers the app by name behind the + button for a while.
            Button(L("DragonKit.permissions.openSettings")) {
                if statuses[permission.id] == true { permission.openSettings() } else { permission.performRequest() }
                refreshStatuses()
            }
        } else {
            requestAndSettings(permission)
        }
    }

    private func requestAndSettings(_ permission: DragonPermission) -> some View {
        HStack {
            if permission.canRequest {
                Button(L("DragonKit.permissions.request")) {
                    permission.performRequest()
                    refreshStatuses()
                }
            }
            Button(L("DragonKit.permissions.openSettings")) { permission.openSettings() }
        }
    }

    /// Re-check on a ~1s cadence, but only while the app is frontmost. A status can change
    /// while we are in the background — that is exactly where the user grants it — but nobody
    /// is looking at this window then, and `didBecomeActiveNotification` re-reads on the way
    /// back, so background ticks would be pure TCC traffic for an unseen redraw.
    private func pollForChanges() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard NSApp.isActive else { continue }
            refreshStatuses()
        }
    }

    /// Write only on an actual change: assigning an equal value to `@State` still invalidates
    /// the view, and a steady state — which is the normal case, forever — must cost nothing.
    private func refreshStatuses() {
        let latest = PermissionsPane.currentStatuses(of: permissions)
        if latest != statuses { statuses = latest }
        let latestTexts = fileRows().map(\.shownContent)
        if latestTexts != fileRowTexts { fileRowTexts = latestTexts }
    }
}

/// Drop-in Permissions pane for the settings shell. The app supplies the permission list
/// (e.g. `[.accessibility()]`).
public struct PermissionsSettingsPane: SettingsPane {
    public let id = "permissions"
    public let title = "DragonKit.pane.permissions"
    public let systemImage = "lock.shield"
    private let permissions: [DragonPermission]
    private let fileRows: @MainActor () -> [PermissionFileRow]

    /// - Parameter fileRows: Rows for files the app needs access to, shown below the permissions.
    ///   See ``PermissionsPane/init(permissions:fileRows:)``.
    public init(
        permissions: [DragonPermission],
        fileRows: @escaping @MainActor () -> [PermissionFileRow] = { [] }
    ) {
        self.permissions = permissions
        self.fileRows = fileRows
    }

    public var paneBody: some View { PermissionsPane(permissions: permissions, fileRows: fileRows) }
}
