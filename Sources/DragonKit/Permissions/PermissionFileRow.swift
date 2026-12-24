/// A file the app needs the user's permission for, shown in the Permissions pane below the system
/// permissions.
///
/// Not a ``DragonPermission``, because nothing about it is the system's: there is no request
/// prompt and no System Settings pane to open. The kit draws the row and nothing more. It opens
/// no file window, keeps no bookmark and knows no path; the app does that in its action.
///
/// A row is a snapshot of how things stand now. ``PermissionsSettingsPane`` asks the app for its
/// rows again whenever they may have changed, so an app never edits a row it already handed over.
/// All texts are shown as-is, so localize them in the app.
public struct PermissionFileRow: Identifiable {
    public let id: String
    public let title: String
    /// What the access is for, e.g. "Lets the app hide icons."
    public let detail: String
    /// Whether the app can open the file now. There are only two states: access the app has some
    /// other way counts as allowed, and an optional file says so in `detail`.
    public let isAllowed: Bool
    /// The row's button, e.g. "Allow…". Leave it out when there is nothing to do.
    public let button: DragonAction?
    /// A second line below the row, e.g. a saved copy the user can put back.
    public let extraLine: ExtraLine?

    /// A line about the same file with a button of its own, but no state.
    public struct ExtraLine {
        public let title: String
        public let detail: String
        public let button: DragonAction

        public init(title: String, detail: String, button: DragonAction) {
            self.title = title
            self.detail = detail
            self.button = button
        }
    }

    public init(
        id: String,
        title: String,
        detail: String,
        isAllowed: Bool,
        button: DragonAction? = nil,
        extraLine: ExtraLine? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isAllowed = isAllowed
        self.button = button
        self.extraLine = extraLine
    }

    /// Everything the pane draws for this row, for telling two answers apart. The actions can't be
    /// compared and don't need to be: the pane always runs the one from the app's latest answer.
    var shownContent: [String?] {
        [id, title, detail, String(isAllowed), button?.title, extraLine?.title, extraLine?.detail,
         extraLine?.button.title]
    }
}
