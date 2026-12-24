import AppKit

/// Something an app must do before it uninstalls itself, while it still can: hand back a system
/// setting it changed, for instance.
///
/// It runs after the user confirmed and before the first thing is deleted. While it fails nothing
/// is deleted, and the user decides how to go on. Everything shown is the app's own text, already
/// localized.
public struct UninstallStep {
    /// The line for this step in the list of what uninstalling does, e.g. "Turn the switches back
    /// on". It is listed first, because the step runs first. `nil` lists nothing.
    public let checklistItem: String?
    /// Does the work. Returns `nil` when it succeeded, or what to tell the user when it didn't.
    /// It can run more than once, so it should pick up where the last attempt stopped.
    public let run: @MainActor () async -> UninstallStepFailure?

    /// Puts back what ``run`` changed, because the app stays after all. Called once when the
    /// uninstall stops after ``run``: the user cancelled, or the app can no longer be uninstalled.
    /// Never called when the uninstall goes on. ``run`` may have done all, part or none of its work.
    public let onStopped: (@MainActor () async -> Void)?

    public init(
        checklistItem: String? = nil,
        run: @escaping @MainActor () async -> UninstallStepFailure?,
        onStopped: (@MainActor () async -> Void)? = nil
    ) {
        self.checklistItem = checklistItem
        self.run = run
        self.onStopped = onStopped
    }
}

/// Why an ``UninstallStep`` could not finish, and the ways on the user gets.
public struct UninstallStepFailure {
    public let title: String
    /// Say what is wrong, and that nothing was deleted.
    public let message: String
    /// A way to fix the cause, e.g. "Allow…". Its action runs, then the step runs again.
    public let tryAgain: DragonAction?
    /// Goes on without the step, e.g. "Uninstall Anyway". Its action runs just before everything
    /// is deleted, so the app can delete what it kept only for a step that might still succeed.
    public let uninstallAnyway: DragonAction?
    /// The title of the button that stops the uninstall and leaves everything as it is.
    public let cancelTitle: String

    public init(
        title: String,
        message: String,
        tryAgain: DragonAction? = nil,
        uninstallAnyway: DragonAction? = nil,
        cancelTitle: String
    ) {
        self.title = title
        self.message = message
        self.tryAgain = tryAgain
        self.uninstallAnyway = uninstallAnyway
        self.cancelTitle = cancelTitle
    }
}

/// What the user chose when an ``UninstallStep`` failed.
enum UninstallStepChoice {
    case tryAgain
    case uninstallAnyway
    case cancel
}

/// Which uninstalls are busy with their ``UninstallStep``, by bundle id. A second click must not
/// start a second one, and the pane turns its buttons off meanwhile.
@MainActor @Observable
final class UninstallActivity {
    static let shared = UninstallActivity()
    var bundleIDs: Set<String> = []
}

extension DragonUninstaller {
    /// Runs `step` until it succeeds or the user stops trying.
    ///
    /// Returns whether to go on, and with it the app's action to run first when the user goes on
    /// without the step.
    static func complete(
        _ step: UninstallStep,
        askAboutFailure: @MainActor (UninstallStepFailure) async -> UninstallStepChoice
    ) async -> (goOn: Bool, first: DragonAction?) {
        while let failure = await step.run() {
            switch await askAboutFailure(failure) {
            case .tryAgain: await failure.tryAgain?.perform()
            case .uninstallAnyway: return (true, failure.uninstallAnyway)
            case .cancel: return (false, nil)
            }
        }
        return (true, nil)
    }

    /// Shows the app's message and waits for the user's choice.
    static func askAboutStepFailure(_ failure: UninstallStepFailure) async -> UninstallStepChoice {
        await askAboutStepFailure(failure) { alert in
            // The step takes time, so the user may be in another app by now, and a menu-bar app's
            // alert would open behind it.
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal()
        }
    }

    /// ``askAboutStepFailure(_:)`` with the window passed in, so a test can stand in for it.
    static func askAboutStepFailure(
        _ failure: UninstallStepFailure,
        runModal: @escaping @MainActor (NSAlert) -> NSApplication.ModalResponse
    ) async -> UninstallStepChoice {
        let (alert, choices) = stepFailureAlert(failure)
        // Opened from the run loop and not from this task: until a modal window closes, the task
        // that opened it keeps every other main-actor task waiting.
        let open: @MainActor () -> NSApplication.ModalResponse = { runModal(alert) }
        let response = await withCheckedContinuation { continuation in
            RunLoop.main.perform {
                continuation.resume(returning: MainActor.assumeIsolated { open() })
            }
        }
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        // Anything that isn't one of the buttons must not delete anything.
        return choices.indices.contains(index) ? choices[index] : .cancel
    }

    /// The message, and what each of its buttons means, in the order of the buttons. Apart from
    /// ``askAboutStepFailure(_:)`` so a test can look at it without showing it.
    static func stepFailureAlert(_ failure: UninstallStepFailure) -> (alert: NSAlert, choices: [UninstallStepChoice]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failure.title
        alert.informativeText = failure.message
        if let icon = NSApp?.applicationIconImage { alert.icon = icon }

        // Every key is set by hand. AppKit gives Return to the first button whatever it does, and
        // Esc only to one titled "Cancel" in a language it knows. No key may delete anything.
        var choices: [UninstallStepChoice] = []
        func add(_ title: String, _ choice: UninstallStepChoice, key: String) {
            let button = alert.addButton(withTitle: title)
            button.keyEquivalent = key
            button.hasDestructiveAction = choice == .uninstallAnyway
            choices.append(choice)
        }
        if let tryAgain = failure.tryAgain { add(tryAgain.title, .tryAgain, key: "\r") }
        if let anyway = failure.uninstallAnyway { add(anyway.title, .uninstallAnyway, key: "") }
        add(failure.cancelTitle, .cancel, key: "\u{1b}")
        return (alert, choices)
    }
}
