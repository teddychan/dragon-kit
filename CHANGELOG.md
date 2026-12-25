# Changelog

DragonKit is the shared toolkit behind the five Dragon apps — ClipMenu 2, Ice 2, Spectacle 2,
Yahoo! KeyKey 2 and Dragon Sample App. It isn't an app you install. It's the common parts those
five apps are built from: their Settings window, their About screen, their menu, their
translations. Changing something here changes it in all five at once.

Each entry says plainly what changed and whether anyone using the apps would notice.

Versions follow `major.minor.patch`. The middle number going up means things were added and
nothing that already worked was taken away.

---

## 4.7.0 (2026-12-25)

On macOS 27.3 and later, the Permissions page of an app that asks for Accessibility uses the name
System Settings now has for it: System & App Protection Override. macOS no longer lists the app
there by itself, so the page shows the four steps to add it and one button that opens System
Settings. Granted now means access to all apps. Someone who allowed only some apps sees Not granted
and the steps. On older macOS versions the page is the same as before.

A test build has no update address, and its Updates page now says so: "Test builds don't update."

Apps can use three new things. None of them changes an app that doesn't use it.

- `PermissionFileRow` adds a row to the Permissions page for a file or folder the user has to
  choose, with its state, a button and an optional second line. Pass the rows as `fileRows:`. The
  app opens the file window itself.
- `UninstallStep` runs an app's own work after the user confirms the uninstall and before anything
  is deleted, for example to hand back a system setting. If it fails, nothing is deleted and the
  user can try again, uninstall anyway or cancel. If the uninstall stops after the step, `onStopped:`
  lets the app put things back. Pass the step as `stepBeforeUninstalling:`.
- `DragonAction` is the button both of them take: a title and what it does.

Upgrading: nothing has to change in an app. An app that checks `AXIsProcessTrusted()` itself should
ask `DragonPermission.accessibility().isGranted` instead, because on macOS 27.3 the old check is
also true when only some apps were allowed. Ice 2 3.4.0 is the first app to use all of this.

## 4.6.0 (2026-12-12)

Turning off "launch at login" now also cancels a request that is still waiting for approval in
System Settings › Login Items. Before, approving that request later started the app at login
even though its own setting was off. Apps can also now see whether launch at login is on,
waiting for approval, or off, so they can tell the user when approval is needed.

Upgrading: an app that copies `LoginItem.isEnabled` into its toggle and calls `setEnabled` when
the toggle changes will now cancel a pending request just by showing that toggle, because
`isEnabled` is false while approval is pending. Set the toggle from `LoginItem.status` instead
and count `.requiresApproval` as on. ClipMenu 2's General pane copies it today and changes with its
bump to 4.6.0 ([clipmenu-2-macos#152](https://github.com/teddychan/clipmenu-2-macos/issues/152)).

Apps' tests can now check translated text in a chosen language without changing the language
saved on the Mac running them: `LocalizationManager.shared.withLanguage(.en) { … }` switches for
the duration of the block and then switches back. Nobody using the apps will notice this one, and
nothing already in use changed.

## 4.5.1 (2026-11-08)

Settings backups keep each app's files separate when several apps use the same folder.
Saving twice in one second preserves both backups, and failed deletions now report the error.
Older backups remain available for manual restore without being removed by automatic cleanup.
Restored language choices take effect immediately in apps that keep running.

The conformance checker now rejects missing sidebar and version information and applies
exceptions only to the violations they cover. The Debug starter installs one canonical app
so builds from different worktrees do not compete for the same identity.

## 4.5.0 (2026-11-08)

Apps can now use the shared Backup & Restore pane with their existing backup files and data.
The pane keeps the same folder picker, backup list, restore controls, and Reveal in Finder button.
Apps can supply their own snapshot operations, descriptions, and additional controls without
rebuilding the pane. Existing settings-only integrations continue to work as before.

## 4.4.0 — 2026-11-07

**Would anyone using the apps notice? In Uninstall, and in Backup & Restore for apps that use the
new list.** Uninstall now removes an app's settings even when the app didn't ask it to. Backup &
Restore can now say what a backup holds.

### Added

- **Backup & Restore can list what a backup holds.** Pass `contents:` to `BackupConfig`, one
  already-localized line per setting, and the pane shows them first under "A backup saves".
  Without it the pane looks the same as before.
  ([#110](https://github.com/teddychan/dragon-kit/issues/110))
- **`DragonSettingsSuite.standardName(for:)`** names the settings suite every Dragon app uses,
  `<bundle id>.settings`.

### Changed

- **Uninstall always removes the app's settings suite.** It removed `<bundle id>.settings` only
  when the app listed it in `suiteNames`, so an app that forgot left its settings behind for the
  next install to find. It is now removed either way.
  ([#112](https://github.com/teddychan/dragon-kit/issues/112))

### For the apps that use DragonKit

- **Move to this version.** Listing `<bundle id>.settings` in `suiteNames` still works, and the
  line can now be deleted.
- To show what a backup holds, pass `contents:` to `BackupConfig`. Ice 2 3.0.0 is the first app
  to do so.
- The automatic conformance check fails any app on an older DragonKit, so every app still on
  4.3.0 fails it until it moves.

### Internal

- The Uninstall examples in `docs/STARTING-A-NEW-APP.md` no longer list the settings suite.
- Every app's About screen now reads `Built with · DragonKit v4.4.0`.

## 4.3.0 — 2026-11-03

**Would anyone using the apps notice? Yes, on macOS 27: the menu icons come back.** On macOS 27
the About, Check for Updates, Settings and Quit items in each app's menu showed no icon. They show
it again once the app moves to this version. Older macOS looks the same as before.

### Fixed

- **Menu icons are visible again on macOS 27.** macOS 27 hides a menu item's icon unless the item
  asks to keep it. None of DragonKit's menu items asked, so About, Check for Updates, Settings and
  Quit lost their icons in every app. They all ask now.
  ([#104](https://github.com/teddychan/dragon-kit/issues/104))

### Added

- **`keepImageVisible()` on any menu item.** An app's own menu items with an icon, such as
  Spectacle 2's window actions or ClipMenu 2's folders, lose their icons on macOS 27 the same way.
  Call `item.keepImageVisible()` after giving the item its image. It does nothing on older macOS,
  and it builds with the macOS 26 SDK the apps release with.

### For the apps that use DragonKit

- **Move to this version, then call `keepImageVisible()` on each of the app's own menu items that
  has an icon.** The move alone fixes the DragonKit items. An app that already has its own method
  with this name, as Spectacle 2 does, still builds after the move and can then delete its copy.
- The automatic conformance check fails any app on a DragonKit version older than the newest one,
  so every app still on 4.2.0 fails it until it moves.

### Internal

- The release guide for the apps (`docs/MAC-APP-RELEASE-LIFECYCLE.md`) now describes the four
  stages a version goes through: the Debug build, release, publish, and the marketing site update.
  Release ends at a GitHub Release whose notes are the changelog entry. Publishing to the App
  Store, Sparkle and Homebrew is a separate stage.
- The project rules for contributors and coding agents (`CLAUDE.md`) gained two notes. An app's
  licences page lists DragonKit even though About never does. A local conformance pass can be
  wrong when the DragonKit copy it ran from is out of date or has no git history.
- The code review instructions for coding agents moved out of this repository, so it carries no
  agent configuration.
- Every app's About screen now reads `Built with · DragonKit v4.3.0`.

## 4.2.0 — 2026-10-08

**Would anyone using the apps notice? Yes: Russian is now one of the languages.** The language
menu in Settings lists **Русский**, and the shared screens (Settings, About, What's New, Updates,
Backup & Restore, Uninstall) are translated. Nothing else changed.

### Added

- **Russian.** The full translation was contributed by
  [@shendrykau](https://github.com/shendrykau) in
  [teddychan/ice-2#132](https://github.com/teddychan/ice-2/issues/132). It uses the terms Apple's
  own Russian macOS uses, so a setting reads the same here as in System Settings.

### For the apps that use DragonKit

- **Every app showing the standard language menu now needs its own Russian translation.** The
  menu lists every language DragonKit has. An app that offered Русский without translating its own
  text would switch the shared screens and leave the rest in English, which is the mismatch the
  automatic language check exists to block. That check reads DragonKit's current language list, so
  from this release on it fails such an app, whichever DragonKit version the app is on. Add the
  app's Russian translation and move it to this version in the same change.

### Internal

- The tests that check every language has the same text and the same `%@`-style placeholders now
  read the list of languages from DragonKit itself. A new language is covered automatically
  instead of depending on someone remembering three hand-written lists.
- Every app's About screen now reads `Built with · DragonKit v4.2.0`.

## 4.1.2 — 2026-09-28

**Would anyone using the apps notice? Only someone uninstalling an app they could not remove.**
Nothing was redesigned and nothing was added. One safety problem was fixed.

### Fixed

- **Uninstall now stops before removing anything when it could not finish the job.** "Uninstall"
  first clears your settings, your login item and the app's support files, and only then moves
  the app to the Trash. When the app sits somewhere you cannot move it from yourself, that last
  step fails — and by then everything else was already gone. You lost your settings and were told
  "Uninstall Incomplete" with the app still installed.

  That happens whenever the app, or the folder it is in, belongs to the system: Yahoo! KeyKey 2
  installed for all users in `/Library/Input Methods` (new in its 2.16.0), and also an app a
  Mac App Store or installer-package install put in `/Applications`. macOS does not ask for a
  password when an app tries to move itself to the Trash; it simply refuses.

  Uninstall now checks first. If it cannot move the app, it stops before touching anything, says
  plainly that nothing was removed, shows where the app is, and tells you to drag it to the Trash
  in Finder — which asks for an administrator password when one is needed. For an app installed
  with Homebrew it also gives the `brew uninstall` command.

  For an app you can move yourself, which is nearly every copy downloaded directly, nothing
  changes.

### Internal

- Every app's About screen now reads `Built with · DragonKit v4.1.2`.

## 4.1.1 — 2026-08-20

**Would anyone using the apps notice? Only if something was already wrong.** Nothing was
redesigned and nothing was added. Two safety problems were fixed — one that could have deleted
the wrong app's settings, and one that showed a developer error message to anyone who opened
Settings in a local test build.

### Fixed

- **Uninstall now refuses to run when there is more than one copy of the app on your Mac.**
  "Uninstall" moves the copy you are running to the Trash, which was always safe. But the rest
  of it — your settings, your login item, the app's support files, and the Homebrew record —
  is stored under the app's *identity*, not its location, and two copies of the same app share
  every bit of that. There is no way to tell whose settings are whose.

  So uninstalling a spare copy could wipe the settings belonging to the one you actually use,
  and where Homebrew was involved it could delete that installed copy outright. This was
  reachable in practice: building an app yourself leaves a second copy behind, and nothing
  warned anybody.

  Uninstall now checks first. If it finds another copy, it stops before removing anything, says
  plainly that nothing was removed, and lists where the copies are so you can move the ones you
  do not want to the Trash and try again. Quitting the other copy is not enough — the copies
  are files on disk, not running programs. It also stops if the app cannot confirm its own
  identity, rather than guessing.

  For anyone with one copy of an app, which is nearly everyone, nothing changes.

- **Local test builds no longer reach the real update checker.** A test build is deliberately
  cut off from updates, and the "Check for Updates" menu item was correctly hidden. The button
  in Settings ▸ Updates was not: pressing it produced a raw developer error, the kind of text
  that is never meant to reach a person. Two of the apps had tried to fix this on their own side
  and could not, because that screen belongs to this shared toolkit rather than to them. It is
  fixed here, so all five get it: in a test build the whole Updates form is switched off.

  Released apps are unaffected — they update exactly as before.

### Internal

- Every app's About screen now reads `Built with · DragonKit v4.1.1`.

## 4.1.0 — 2026-08-16

**Would anyone using the apps notice? Almost nothing.** No screen was redesigned and no feature
was added or removed. This release is mostly about the automatic checks that keep the five apps
consistent with each other — catching mistakes before they reach anyone, rather than changing what
people see. The one visible thing is that every app's About screen will now say
`Built with · DragonKit v4.1.0`.

### New automatic checks

These run by themselves whenever anyone proposes a change to one of the five apps, and block the
change if it fails.

- **The website link in About must point at that app's own page.** Every app's About screen has a
  "Website" row. Nothing used to verify it went to the right place — and a wrong link still opens
  a real page in a browser, so nobody would spot it. It's now checked against the app's own
  support link, which has to agree.
- **An app's language menu can only offer languages it has actually been translated into.** One
  app was offering five languages it had no translations for. Picking one of them translated a few
  shared screens and left everything else in English. That can't happen again.
- **The order of the Settings sidebar has to be written the same way everywhere.** That order is
  described in eight different documents. Two of them had drifted into disagreeing. They're now
  compared automatically, so a change to one that misses the others is caught immediately.

### Fixed

- **A website link on a completely different site used to pass the check.** Only the last part of
  the address was compared, so a link to the right *page name* on the wrong *website* looked
  correct. Both halves are compared now.
- **Disabled code used to count as working code.** Several checks read the app's source as plain
  text, so a line someone had commented out — switched off, but left in place — still counted as
  though the app were doing the right thing. They read the actual working code now.
- **Some checks quietly passed apps by having nothing to look at.** If an app's configuration file
  left out a setting, the check that depended on it switched itself off in silence and reported
  success. A missing setting is now a failure, because a check that goes quiet is worse than no
  check at all.
- **A version check could read the wrong version number.** In one app's project file it was
  picking up a different component's version entirely and comparing that, reporting everything was
  up to date when it wasn't.
- **"Debug" appeared inside example version numbers** in the release documentation, in the two
  tables most likely to be copied — while the same document says twice that it must never go
  there. A debug build is identified by its name and a separate marker, never by its version
  number.

### Documentation

- **The rules and the reasons behind them are now separate.** The rules document had grown to the
  point where the story behind each rule sat between a reader and the rule itself. Every rule kept
  its reasoning — it just moved to its own document, linked both ways. Nothing was discarded.
- **Every shared fact now has one owner.** Facts repeated across up to eight documents had quietly
  started disagreeing. Each is now stated once, and the others point at it.
- **The original 2026 build plan is now a decision record.** It was 1,412 lines of step-by-step
  build instructions for software that has since been built. The decisions it made are kept; the
  instructions are in version history.

### For developers

- Added `DragonAbout.isDragonAppSite(_:)`.
- `AboutContent.websiteMatchesSupportRepo` now compares hosts on the label boundary, so `www.` is
  the same site and `notgithub.com` is not.
- New rules §R13 and §R15; the About-copyright rule renumbered to §R14.
- No public symbol was removed, renamed, or had its signature changed. Bumping the pin from 4.0.0
  requires no source changes in any app.

---

Releases before 4.1.0 predate this file. See the
[tag list](https://github.com/teddychan/dragon-kit/tags) and each pull request for the detail.
