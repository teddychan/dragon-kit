/// A button an app hands to a shared pane or alert: its title and what it does.
///
/// The title is shown as-is, so localize it in the app. The kit runs `perform` and waits for it to
/// return, so an action that opens a file window should return once the user is done with it.
public struct DragonAction {
    public let title: String
    public let perform: @MainActor () async -> Void

    public init(title: String, perform: @escaping @MainActor () async -> Void) {
        self.title = title
        self.perform = perform
    }
}
