import Foundation
import Combine
import Testing
@testable import DragonKit

/// Pins ``LocalizationManager/withLanguage(_:_:)``, the seam an app's tests use to make ``L(_:)``
/// resolve a known language. Before it existed the only public switch was `setLanguage(_:)`,
/// which writes standard `UserDefaults`, so display-control-macos #57's English-asserting
/// tests either failed on a Mac set to another shipped language or changed the runner's saved
/// language (dragon-kit #125).
@MainActor
@Suite struct LanguageOverrideTests {
    private static let languageKey = "DragonKit.language"

    @Test func pinsEnglishForLThroughTheSharedManagerWithoutTouchingStandardDefaults() {
        let before = UserDefaults.standard.object(forKey: Self.languageKey) as? String
        let previous = LocalizationManager.shared.language

        let (resolved, savedDuringOverride) = LocalizationManager.shared.withLanguage(.en) {
            (L("DragonKit.cancel"), UserDefaults.standard.object(forKey: Self.languageKey) as? String)
        }

        #expect(resolved == "Cancel")
        #expect(savedDuringOverride == before)
        #expect(LocalizationManager.shared.language == previous)
        #expect(UserDefaults.standard.object(forKey: Self.languageKey) as? String == before)
    }

    @Test(arguments: [String?](arrayLiteral: nil, "fr"))
    func leavesTheSavedSelectionExactlyAsItWas(_ saved: String?) throws {
        let suite = "DragonKit.LanguageOverrideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        if let saved { defaults.set(saved, forKey: Self.languageKey) }
        let manager = LocalizationManager(defaults: defaults)
        let previous = manager.language

        // Checked inside the scope too: a write of the override that the restore later undid
        // would pass the check after it, yet a crash mid-body would leave it saved.
        let (cancel, savedDuringOverride) = manager.withLanguage(.ja) {
            (manager.localizedBundle(for: .module)
                .localizedString(forKey: "DragonKit.cancel", value: nil, table: "DragonKit"),
             defaults.object(forKey: Self.languageKey) as? String)
        }

        #expect(cancel == "キャンセル")
        #expect(savedDuringOverride == saved)
        #expect(manager.language == previous)
        #expect(defaults.object(forKey: Self.languageKey) as? String == saved)
    }

    @Test func restoresThePreviousSelectionWhenTheBodyThrows() throws {
        struct Boom: Error {}
        let suite = "DragonKit.LanguageOverrideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = LocalizationManager(defaults: defaults)
        manager.setLanguage(.fr)

        #expect(throws: Boom.self) {
            try manager.withLanguage(.en) { throw Boom() }
        }

        #expect(manager.language == .fr)
        #expect(defaults.string(forKey: Self.languageKey) == "fr")
    }

    @Test func nestedOverridesUnwindToEachPreviousSelection() throws {
        let suite = "DragonKit.LanguageOverrideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = LocalizationManager(defaults: defaults)

        manager.withLanguage(.en) {
            manager.withLanguage(.ko) { #expect(manager.language == .ko) }
            #expect(manager.language == .en)
        }

        #expect(manager.language == .system)
        #expect(defaults.object(forKey: Self.languageKey) == nil)
    }

    /// Observers have to see the override, or an AppKit menu rebuilt on the notification would
    /// keep the old language while `L(_:)` returned the new one — and see the restore, or it
    /// would keep the override after the body returned.
    @Test func notifiesObserversOnOverrideAndRestore() throws {
        let suite = "DragonKit.LanguageOverrideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = LocalizationManager(defaults: defaults)
        manager.setLanguage(.fr)
        var published: [DragonLanguage] = []
        var notifications: [DragonLanguage] = []
        let publishedSubscription = manager.$language.dropFirst().sink { published.append($0) }
        let notificationSubscription = NotificationCenter.default.publisher(for: .dragonLanguageChanged)
            .sink { notification in
                if let language = notification.object as? DragonLanguage { notifications.append(language) }
            }
        defer {
            publishedSubscription.cancel()
            notificationSubscription.cancel()
        }

        manager.withLanguage(.en) {}

        #expect(published == [.en, .fr])
        #expect(notifications == [.en, .fr])
    }

    @Test func setLanguageStillPersists() throws {
        let suite = "DragonKit.LanguageOverrideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        LocalizationManager(defaults: defaults).setLanguage(.ru)

        #expect(defaults.string(forKey: Self.languageKey) == "ru")
        #expect(LocalizationManager(defaults: defaults).language == .ru)
    }

    /// The concurrency rule: the body is synchronous and main-actor isolated, so no other
    /// main-actor work — another test's override included — can run while it does. Many tests
    /// interleaving at suspension points each still see only their own language.
    @Test func concurrentOverridesOnTheSharedManagerDoNotSeeEachOther() async {
        let expected: [DragonLanguage: String] = [.en: "Cancel", .fr: "Annuler", .ja: "キャンセル"]
        let previous = LocalizationManager.shared.language

        let languages: [DragonLanguage] = [.en, .fr, .ja]
        let tasks = (0..<60).map { index in
            let language = languages[index % languages.count]
            return Task { @MainActor in
                var misses = 0
                for _ in 0..<5 {
                    let value = LocalizationManager.shared.withLanguage(language) { L("DragonKit.cancel") }
                    if value != expected[language] { misses += 1 }
                    await Task.yield()
                }
                return misses
            }
        }
        var mismatches = 0
        for task in tasks { mismatches += await task.value }

        #expect(mismatches == 0)
        #expect(LocalizationManager.shared.language == previous)
    }
}
