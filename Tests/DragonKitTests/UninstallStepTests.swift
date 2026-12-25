import AppKit
import SwiftUI
import Testing
@testable import DragonKit

/// The app's step before uninstalling: when it runs, and what each way on does when it fails.
///
/// Driven through the internal `run` overload, like `UninstallSequencingTests`: nothing is moved
/// to the Trash, no shell is started and no alert is shown. The one real deletion is a temporary
/// file of the test's own, because "nothing was deleted" has to be about a real file.
@MainActor
@Suite struct UninstallStepTests {
    /// One uninstall with every effect recorded in order.
    @MainActor private final class Run {
        var events: [String] = []
        /// What the step answers, one per run. It succeeds once they are used up.
        var failures: [UninstallStepFailure] = []
        /// What the user clicks, one per failure shown.
        var choices: [UninstallStepChoice] = []
        var shownMessages: [String] = []
        var preflights: [UninstallPreflight] = []
        let file = FileManager.default.temporaryDirectory.appending(path: "dk-step-\(UUID().uuidString)")
        let bundleID = "com.dragonapp.dragonkit.tests.step.\(UUID().uuidString)"

        init() throws { try Data("kept".utf8).write(to: file) }
        deinit { try? FileManager.default.removeItem(at: file) }

        var fileExists: Bool { FileManager.default.fileExists(atPath: file.path) }

        var step: UninstallStep {
            UninstallStep { [self] in
                events.append(fileExists ? "step" : "step after deletion")
                await Task.yield()
                return failures.isEmpty ? nil : failures.removeFirst()
            }
        }

        /// ``step``, with what the app does when the uninstall stops after it.
        var stoppableStep: UninstallStep {
            UninstallStep(run: step.run, onStopped: { [self] in
                await Task.yield()
                // Still busy, or a second click could run the step while this undoes it.
                let isBusy = UninstallActivity.shared.bundleIDs.contains(bundleID)
                events.append(isBusy ? "stopped" : "stopped too late")
            })
        }

        func start(step: UninstallStep?) {
            DragonUninstaller.run(
                config: UninstallConfig(
                    appName: "Step", bundleID: bundleID, checklistItems: ["x"],
                    extraCleanupPaths: [file], stepBeforeUninstalling: step
                ),
                deleteOptionalData: false,
                onComplete: { self.events.append("complete") },
                recycle: { _, report in
                    self.events.append(self.fileExists ? "recycle, file kept" : "recycle")
                    report(nil)
                },
                scheduleCleanup: { _, _ in self.events.append("cleanup") },
                reportFailure: { _, _ in self.events.append("failure") },
                preflight: { self.preflights.isEmpty ? .proceed : self.preflights.removeFirst() },
                reportBlocked: { _ in self.events.append("blocked") },
                setLoginItemEnabled: { _ in self.events.append("login item off") },
                askAboutFailure: { failure in
                    self.events.append("ask")
                    self.shownMessages.append(failure.message)
                    return self.choices.removeFirst()
                }
            )
        }

        func failure(_ message: String = "Nothing was deleted.") -> UninstallStepFailure {
            UninstallStepFailure(
                title: "Couldn't turn these back on",
                message: message,
                tryAgain: DragonAction(title: "Allow…") { self.events.append("allow") },
                uninstallAnyway: DragonAction(title: "Uninstall Anyway") {
                    self.events.append(self.fileExists ? "delete the record" : "record after deletion")
                },
                cancelTitle: "Cancel"
            )
        }

        /// Until the app would have quit, or the step phase is over without that.
        func settle() async {
            for _ in 0..<200 {
                await Task.yield()
                if events.contains("complete") { return }
            }
        }
    }

    private static let uninstalled = ["login item off", "recycle", "cleanup", "complete"]

    /// Not just the same result: the same run, finished with its deletions before `run` returns.
    @Test func withoutAStepTheUninstallRunsAtOnceAsBefore() async throws {
        let run = try Run()
        run.start(step: nil)
        #expect(run.events == ["login item off", "recycle"])
        await run.settle()
        #expect(run.events == Self.uninstalled)
    }

    @Test func theStepRunsBeforeTheFirstDeletionAndSuccessGoesOnAsBefore() async throws {
        let run = try Run()
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step"] + Self.uninstalled)
        #expect(!run.fileExists)
    }

    @Test func aFailedStepShowsTheAppsMessageAndCancelLeavesEverything() async throws {
        let run = try Run()
        run.failures = [run.failure("Allow the file, or turn them on yourself.")]
        run.choices = [.cancel]
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step", "ask"])
        #expect(run.shownMessages == ["Allow the file, or turn them on yourself."])
        #expect(run.fileExists)
    }

    @Test func tryingAgainRunsTheAppsActionAndThenTheStep() async throws {
        let run = try Run()
        run.failures = [run.failure("first"), run.failure("second")]
        run.choices = [.tryAgain, .tryAgain]
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step", "ask", "allow", "step", "ask", "allow", "step"] + Self.uninstalled)
        #expect(run.shownMessages == ["first", "second"], "each attempt shows its own message")
    }

    @Test func goingOnAnywayRunsTheAppsHookAndDeletesEverything() async throws {
        let run = try Run()
        run.failures = [run.failure()]
        run.choices = [.uninstallAnyway]
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step", "ask", "delete the record"] + Self.uninstalled)
        #expect(!run.fileExists)
    }

    /// An uninstall that can't happen must not turn anything back on either.
    @Test func aBlockedUninstallNeverStartsTheStep() async throws {
        let run = try Run()
        run.preflights = [.identityUnverified]
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["blocked"])
    }

    /// The step and its message can take minutes, long enough for a second copy to appear.
    @Test func theUninstallIsCheckedAgainAfterTheStep() async throws {
        let run = try Run()
        run.failures = [run.failure()]
        run.choices = [.uninstallAnyway]
        run.preflights = [.proceed, .identityUnverified]
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step", "ask", "blocked"])
        #expect(run.fileExists)
    }

    @Test func cancellingTellsTheAppOnceThatTheUninstallStopped() async throws {
        let run = try Run()
        run.failures = [run.failure(), run.failure()]
        run.choices = [.tryAgain, .cancel]
        run.start(step: run.stoppableStep)
        await run.settle()
        #expect(run.events == ["step", "ask", "allow", "step", "ask", "stopped"])
        #expect(run.fileExists)
    }

    /// Whether the step succeeded or the user went on without it. The app hears it before the
    /// message, which stays open until someone closes it.
    @Test(arguments: [false, true])
    func aBlockAfterTheStepTellsTheAppOnceThatTheUninstallStopped(stepFails: Bool) async throws {
        let run = try Run()
        run.failures = stepFails ? [run.failure()] : []
        run.choices = [.uninstallAnyway]
        run.preflights = [.proceed, .identityUnverified]
        run.start(step: run.stoppableStep)
        await run.settle()
        #expect(run.events == (stepFails ? ["step", "ask"] : ["step"]) + ["stopped", "blocked"])
        #expect(run.fileExists)
    }

    @Test func anUninstallThatGoesOnNeverTellsTheAppItStopped() async throws {
        let succeeds = try Run()
        succeeds.start(step: succeeds.stoppableStep)
        await succeeds.settle()
        #expect(succeeds.events == ["step"] + Self.uninstalled)

        let triesAgain = try Run()
        triesAgain.failures = [triesAgain.failure()]
        triesAgain.choices = [.tryAgain]
        triesAgain.start(step: triesAgain.stoppableStep)
        await triesAgain.settle()
        #expect(triesAgain.events == ["step", "ask", "allow", "step"] + Self.uninstalled)

        let goesOnAnyway = try Run()
        goesOnAnyway.failures = [goesOnAnyway.failure()]
        goesOnAnyway.choices = [.uninstallAnyway]
        goesOnAnyway.start(step: goesOnAnyway.stoppableStep)
        await goesOnAnyway.settle()
        #expect(goesOnAnyway.events == ["step", "ask", "delete the record"] + Self.uninstalled)
    }

    /// Nothing ran, so there is nothing to put back.
    @Test func aBlockBeforeTheStepTellsTheAppNothing() async throws {
        let run = try Run()
        run.preflights = [.identityUnverified]
        run.start(step: run.stoppableStep)
        await run.settle()
        #expect(run.events == ["blocked"])
    }

    @Test func aSecondClickWhileTheStepRunsStartsNothing() async throws {
        let run = try Run()
        run.start(step: run.step)
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step"] + Self.uninstalled)
    }

    /// Cancelling has to leave the way open for another try.
    @Test func theUninstallCanBeStartedAgainAfterCancel() async throws {
        let run = try Run()
        run.failures = [run.failure()]
        run.choices = [.cancel]
        run.start(step: run.step)
        await run.settle()
        run.start(step: run.step)
        await run.settle()
        #expect(run.events == ["step", "ask", "step"] + Self.uninstalled)
    }
}

/// The message itself: built but never shown, since `runModal()` does not return in a test.
@MainActor
@Suite struct UninstallStepAlertTests {
    private func failure(tryAgain: Bool = true, uninstallAnyway: Bool = true) -> UninstallStepFailure {
        UninstallStepFailure(
            title: "Couldn't turn these back on: Example",
            message: "Nothing was deleted.",
            tryAgain: tryAgain ? DragonAction(title: "Erlauben …") {} : nil,
            uninstallAnyway: uninstallAnyway ? DragonAction(title: "Trotzdem deinstallieren") {} : nil,
            cancelTitle: "Abbrechen"
        )
    }

    /// Titles no kit string has, so every text on the alert is shown to come from the app.
    @Test func everyTextComesFromTheApp() {
        let alert = DragonUninstaller.stepFailureAlert(failure()).alert
        #expect(alert.messageText == "Couldn't turn these back on: Example")
        #expect(alert.informativeText == "Nothing was deleted.")
        #expect(alert.buttons.map(\.title) == ["Erlauben …", "Trotzdem deinstallieren", "Abbrechen"])
    }

    @Test func returnFixesTheCauseEscCancelsAndNoKeyDeletes() {
        let alert = DragonUninstaller.stepFailureAlert(failure()).alert
        #expect(alert.buttons.map(\.keyEquivalent) == ["\r", "", "\u{1b}"])
        #expect(alert.buttons.map(\.hasDestructiveAction) == [false, true, false])
    }

    /// AppKit gives the first button Return, whatever it does.
    @Test func withoutATryAgainReturnStillDeletesNothing() {
        let alert = DragonUninstaller.stepFailureAlert(failure(tryAgain: false)).alert
        #expect(alert.buttons.map(\.title) == ["Trotzdem deinstallieren", "Abbrechen"])
        #expect(alert.buttons.map(\.keyEquivalent) == ["", "\u{1b}"])
    }

    @Test func eachButtonIsTheChoiceItNames() {
        #expect(DragonUninstaller.stepFailureAlert(failure()).choices == [.tryAgain, .uninstallAnyway, .cancel])
        #expect(DragonUninstaller.stepFailureAlert(failure(tryAgain: false)).choices == [.uninstallAnyway, .cancel])
        #expect(DragonUninstaller.stepFailureAlert(failure(uninstallAnyway: false)).choices == [.tryAgain, .cancel])
    }

    @Test func theUsersClickIsTheChoiceAndAnythingElseCancels() async {
        func choice(_ response: NSApplication.ModalResponse) async -> UninstallStepChoice {
            await DragonUninstaller.askAboutStepFailure(failure()) { _ in response }
        }
        #expect(await choice(.alertFirstButtonReturn) == .tryAgain)
        #expect(await choice(.alertSecondButtonReturn) == .uninstallAnyway)
        #expect(await choice(.alertThirdButtonReturn) == .cancel)
        #expect(await choice(.abort) == .cancel)
    }

    /// The message can stay open for minutes, and the app has to keep working behind it. Stands in
    /// for the window with a run loop of its own, which is what `runModal()` is.
    ///
    /// Counts turns of the run loop and not seconds, so a busy Mac only makes it slower. Tests share
    /// the main run loop, so the window can open inside another test's wait, which holds back all
    /// main-actor work itself. That says nothing about this window, so it is opened again.
    @Test func otherMainActorWorkRunsWhileTheMessageIsOpen() async {
        var openedInsideAnotherTest = false
        var otherWorkRan = false
        var ranWhileOpen = false
        repeat {
            _ = await DragonUninstaller.askAboutStepFailure(failure()) { _ in
                openedInsideAnotherTest = AccessibilityTree.isWaiting
                if openedInsideAnotherTest { return .cancel }
                Task { @MainActor in otherWorkRan = true }
                for _ in 0..<500 where !otherWorkRan {
                    RunLoop.main.run(mode: .default, before: Date.now.addingTimeInterval(0.01))
                }
                ranWhileOpen = otherWorkRan
                return .cancel
            }
        } while openedInsideAnotherTest
        #expect(ranWhileOpen)
    }
}

/// The step's line in the Uninstall pane.
@MainActor
@Suite(.serialized) struct UninstallStepChecklistTests {
    private func config(step: UninstallStep?, bundleID: String = "com.example.checklist") -> UninstallConfig {
        UninstallConfig(
            appName: "Acme", bundleID: bundleID, checklistItems: ["The app", "Its settings"],
            stepBeforeUninstalling: step
        )
    }

    private func texts(_ step: UninstallStep?) -> [String] {
        AccessibilityTree(UninstallSettingsPane(config: config(step: step)).paneBody).texts
    }

    @Test func theStepsLineIsListedFirst() throws {
        let shown = texts(UninstallStep(checklistItem: "Turn the switches back on") { nil })
        let line = try #require(shown.firstIndex(of: "Turn the switches back on"))
        #expect(line < (try #require(shown.firstIndex(of: "The app"))))
    }

    @Test func withoutALineThePaneIsUnchanged() {
        let before = texts(nil)
        #expect(before.contains("The app"), "the tree must be readable for this to mean anything")
        #expect(texts(UninstallStep { nil }) == before)
    }

    /// Cancel in the pane only leaves it, so it must not look like a way to stop a running step.
    @Test func thePanesButtonsAreOffWhileTheStepRuns() async throws {
        let id = "com.dragonapp.dragonkit.tests.busy.\(UUID().uuidString)"
        let tree = AccessibilityTree(
            UninstallSettingsPane(config: config(step: nil, bundleID: id), onCancel: {}).paneBody
        )
        func enabled() -> [Bool] { tree.buttons.map(\.isEnabled) }
        #expect(enabled() == [true, true])
        UninstallActivity.shared.bundleIDs.insert(id)
        await tree.wait { enabled() == [false, false] }
        #expect(enabled() == [false, false])
        UninstallActivity.shared.bundleIDs.remove(id)
        await tree.wait { enabled() == [true, true] }
        #expect(enabled() == [true, true])
    }
}
