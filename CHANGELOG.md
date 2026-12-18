# Changelog

## 2026-12-11

Asked: make the project a menu bar app with one Update button, UI only.

- Replaced the window with a menu bar icon and menu: [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift), [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift).
- Menu has Update (no action yet) and Quit (⌘Q).
- Target is macOS-only, Dock icon hidden (`LSUIElement`): [project.xcproj](AmneziaSplitRoutesUpdater.xcodeproj/project.xcproj).
- Added [README.md](README.md) and [ARCHITECTURE.md](ARCHITECTURE.md).

Asked: find where `amnezia-ip.json` comes from, describe the planned user flow in the README, add a file for LLM agents.

- Source found: release assets of [lib4u/amnezia-tunneling-ru](https://github.com/lib4u/amnezia-tunneling-ru) (matched by the GitHub repository id in the downloaded file's origin URL).
- [README.md](README.md): planned flow, open questions, list format.
- Added [CLAUDE.md](CLAUDE.md) with build commands and conventions; [ARCHITECTURE.md](ARCHITECTURE.md): planned data flow.
- The four docs are listed in [project.xcproj](AmneziaSplitRoutesUpdater.xcodeproj/project.xcproj) without target membership, so they show in Xcode's navigator but are not bundled.

Asked: make Update download the list into the app container.

- New [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): downloads `amnezia-ip.json`, saves it under Application Support, reports state and errors.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): Update runs the download, status line above it, button disabled while running.
- [project.xcproj](AmneziaSplitRoutesUpdater.xcodeproj/project.xcproj): outgoing network connections allowed in the sandbox.
- Built from the command line; the download itself was not exercised (the user tests it in Xcode).

Asked: cover the download logic with code tests (no UI tests).

- New test target `AmneziaSplitRoutesTests` added with `xcrun xcodeproj`; [ListUpdaterTests.swift](AmneziaSplitRoutesUpdaterTests/ListUpdaterTests.swift): success writes the file, second update replaces it, HTTP 404 fails without writing, real download from GitHub returns a hostname list.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `URLSession` and target directory are injectable.
- All 4 tests pass via `xcodebuild test`.

Asked: a settings window at launch with the source URL, and a Launch at Login option that starts the app in the menu bar only.

- New [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): List URL field with validation and Reset to Default; Launch at Login toggle via `SMAppService`.
- New [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift): settings window opens on a normal launch and on reopen; skipped when the launch event says the system started the app at login.
- New [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift); [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift) reads the URL from settings and fails clearly on an invalid one.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): Settings… item (⌘,).
- Tests: default URL used when unset, configured URL used, three invalid URLs rejected without a request; all 7 tests pass. The login-item launch path is not verified (needs a real logout/login).

Asked: icons on the menu items.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): SF Symbols on Update (`arrow.clockwise`), Settings… (`gearshape`), Quit (`power`).

Asked: replace the hand-made `NSWindow` with the modern SwiftUI way and keep a record of the old one.

- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `Window` scene with `.defaultLaunchBehavior(.suppressed)`, opened via `openWindow` in `.onChange` of the delegate's request counter.
- [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift): now `@Observable`, no window code; only decides when the window should open (normal launch, reopen).
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): Settings… uses `openWindow` instead of the delegate.
- [docs/decisions/0001-settings-window.md](docs/decisions/0001-settings-window.md): old approach, options, launch-order measurements (scene body runs before the launch Apple event; `ObservableObject` delegate does not re-evaluate the `App` body, `@Observable` does).
- Measured via `open` + `log stream` + System Events: window opens at launch, closes, reopens on relaunch. Login-item launch still unverified. 7 tests pass.

Asked: drop the diagnostic logger from `AppDelegate`.

- [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift): launch-order logging removed; the measurements stay in the ADR.

Asked: rename `ContentView` to something that says what it is.

- `ContentView.swift` → [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift) (type and all references, docs included).

Asked: show a Dock icon while the settings window is open so it can be found.

- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): activation policy `.regular` while the window content is on screen, `.accessory` after it closes.
- Measured with System Events: background-only false after launch, true after closing the window, false again after relaunch.

Asked: make sure the window comes to the front, not behind other apps.

- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `NSApp.activate(ignoringOtherApps: true)` right after switching to `.regular`; the single activation point, duplicates in `onChange` and the menu item removed.
- Measured with `lsappinfo front`, two runs: front after launch and after relaunch. Table of the variants that failed in [docs/decisions/0001-settings-window.md](docs/decisions/0001-settings-window.md).

Asked: no deprecated API for bringing the window to the front.

- `INFOPLIST_KEY_LSUIElement` removed from the target (`xcrun xcodeproj setting unset`): the app launches as a regular app and the system activates it; no `activate()` call left.
- [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift): login-item launch switches to `.accessory` instead of requesting the window.
- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `onAppear`/`onDisappear` only toggle the activation policy.
- Measured with `lsappinfo front`, two runs: front after launch and relaunch, background-only after closing the window. Variants that failed: [docs/decisions/0001-settings-window.md](docs/decisions/0001-settings-window.md). Login-item launch still unverified.

Asked: a placeholder icon and a build that can be put into Applications.

- [Assets.xcassets/AppIcon.appiconset](AmneziaSplitRoutesUpdater/Assets.xcassets/AppIcon.appiconset): icon drawn with an AppKit script (rounded square, blue-to-teal gradient, white `arrow.triangle.branch`), sizes 16–1024 px; `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` set via `xcrun xcodeproj`.
- `dist/AmneziaSplitRoutes.app`: Release build, signed with the Apple Development certificate (team RNWDXP8LK9), 1.0 MB. Not notarized.
- Install steps in [README.md](README.md).

Asked: Settings… from the menu bar must bring the window to the front (it opened behind Xcode).

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): Settings… calls `NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, …)` instead of `openWindow`; the reopen path in `AppDelegate` opens the window and the system activates the app. Same mechanism as Karabiner-Elements (menu bar agent launches the settings app).
- Five `activate()`-based variants measured and rejected; table and reasoning in [docs/decisions/0001-settings-window.md](docs/decisions/0001-settings-window.md). No deprecated API.
- Verified with screen control: Finder window in front → Settings… → window front and key, Stage Manager moved the Finder window aside; the user confirmed the same under Xcode.
- `dist/AmneziaSplitRoutes.app` rebuilt.

Asked: can `settingsWindowRequests` be removed; unused `settingsWindow` helper removed.

- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): dead `settingsWindow` computed property removed.
- Tried a variant without the counter: no window at launch (SwiftUI does not auto-present a `Window` next to `MenuBarExtra`). Reverted; note in [docs/decisions/0001-settings-window.md](docs/decisions/0001-settings-window.md).

Asked: extra source URLs in settings next to the default one (plus button to add more, default stays editable with Reset to Default under it); window resizable in width; no field labels.

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `extraSourceURLs` key, shared `parseURL`, `sourceURLs(from:)` (primary + extras, error names the bad address).
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): downloads every source, decodes `{hostname, ip}` entries, merges in order without duplicates, atomic write; status now reports the host count; any failing source keeps the old file.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Sources section with label-less primary field, Reset to Default, extra rows with a minus button, Add URL; window default 560×520, min 480×360, form scrolls instead of growing the window ([MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `.windowResizability(.contentMinSize)` + `.defaultSize`).
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): "Updated <time>, <N> hosts".
- Tests: 11 pass (merge order and dedupe, failing extra source keeps the old file, non-list payload, invalid extra URL without a request).
- Measured via accessibility: window resizes 480→900 wide and refuses narrower than 480×392; 8 added rows leave the window size unchanged and show a scroll bar; labels gone, fields span the row.
- `dist/AmneziaSplitRoutes.app` rebuilt.

Asked: the menu status should only say that the update failed; details are for a later tool.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status "Update failed" without the reason; the reason stays in the system log (`os.Logger`, category `update`).
- A log file + Show Log menu item was built and then removed on request before shipping; not in the code.

## 2026-12-13

Asked: design the next steps (getting the list into AmneziaVPN, own hosts and IPs, scheduled updates, list variant, errors in the UI, stage order) and write the plan; no code changes.

- New [PLAN.md](PLAN.md): export to `~/Downloads` + manual Replace import in AmneziaVPN, List picker (Full / Lite / Domains / Custom), My Entries, Automatic Update with change notification, per-source error details in settings, stages 0–5.
- Facts about AmneziaVPN's JSON import taken from its source (`IpSplitTunnelingController`, `SecureQSettings`); unchecked points are marked as assumptions for Stage 0.

## 2026-12-16

Asked: a saved list of your own IPs and hosts in the app, added to the list file (for example the iCloud hostnames, so iCloud keeps working with the VPN on).

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `customEntries` key; `normalizeEntry(_:)` with AmneziaVPN's import rules (strip scheme and path, keep an IPv4 subnet, require a dot or an IPv4 address/subnet), read from `amnezia-client` (`IpSplitTunnelingController`, `NetworkUtilities`).
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): Update saves the raw merge as `downloaded.json` and writes `amnezia-ip.json` with Additional Entries appended, duplicates dropped; `rebuildWithCustomEntries()` applies an edit without downloading (skipped while there is no `downloaded.json`, so a list from an older version is never cut down to Additional Entries alone).
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): **Additional Entries** section with rows, minus and Add Entry, invalid rows flagged in red; edits rebuild the saved list after a 0.5 s pause. This is stage 4 of [PLAN.md](PLAN.md) with rows instead of one multi-line field.
- Tests: 16 pass (27 cases): line cleaning (6 valid, 6 rejected), Additional Entries order and dedupe, `downloaded.json` content, rebuild without a request, rebuild before the first download leaves the old list. Run with ad-hoc signing (`CODE_SIGN_IDENTITY=-`), since the development certificate was not reachable from the agent's shell.
- `dist/AmneziaSplitRoutes.app` not rebuilt in this change (signing certificate not reachable from the agent's shell); the UI was not run.

Asked: call the section Additional Entries, not My Entries.

- Section title, help text and docs renamed; the `UserDefaults` key stays `customEntries`.

Asked: put the Startup section (Launch at Login) at the top of the settings window.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): section order is now Startup, Sources, Additional Entries.

Asked: a backup setting in the settings window.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): **Backup** section at the bottom: Backup Folder path, Choose… (folder picker), Clear.
- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `backupFolderBookmark` key; the folder is kept as a security-scoped bookmark, which the sandbox needs to let the app back into it after a relaunch; a stale bookmark is refreshed.
- [project.xcproj](AmneziaSplitRoutesUpdater.xcodeproj/project.xcproj): `ENABLE_USER_SELECTED_FILES` `readonly` → `readwrite` (`xcrun xcodeproj setting set`), so files can later be written into the chosen folder.
- Only the setting: nothing writes backups yet. Tests: 17 pass (new: the folder is stored, resolved and cleared). The folder dialog itself was not run.

Asked: an instruction under the backup folder on how to restore from a backup, styled like the other hints.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): footnote under Backup Folder: quit AmneziaVPN, `defaults import org.amneziavpn.AmneziaVPN "<backup file>"` in Terminal (selectable, monospaced), reopen AmneziaVPN; warns that it replaces all AmneziaVPN settings, servers included. Assumes backups are copies of AmneziaVPN's settings plist, since backups are not written yet. `defaults import` goes through the preferences daemon, so no stale cached copy survives the restore. 17 tests pass; the window was not opened.

Asked: show what changed compared with the previous Update (normalize, sort, then added and removed hosts).

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `Changes` (date, added, removed); Update compares the previous saved list with the new one and writes `changes.json`; `lastChanges` is loaded at launch. First Update: no comparison; failed Update: previous comparison kept.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status "Updated <time>, <N> hosts (+A −R)".
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): **Changes in Last Update** section (before Backup): summary line, Added / Removed lists (first 500 entries, selectable).
- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): one `ListUpdater` shared by the menu and the settings window (was one per view), so both show the same state.
- Tests: 20 pass (new: normalize + sort of the comparison, second Update records changes that survive a relaunch, failed Update keeps them). The window was not opened.

Asked: a default backup folder such as Documents/AmneziaVPN/Preference Backup.

- Not built: the App Sandbox has no entitlement for `~/Documents` (only Downloads, Pictures, Music, Movies), so the app cannot create or write that folder until the user picks it once, or a temporary-exception entitlement for that path is added. The user chose the temporary exception (below).

Asked: Additional Entries go before all other entries, with deduplication across the whole list, Additional Entries included.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): the saved list is Additional Entries, then the downloaded entries. Duplicates are found by normalized, lowercased hostname (was: exact `{hostname, ip}` match), across the whole list, the first occurrence kept. The change comparison uses the same key.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): the Additional Entries hint says so.
- Tests: 21 pass (order updated; new: `Example.com` / `example.com` and `https://mine.ru/page` / `mine.ru` count as one, the Additional Entries spelling kept). The window was not opened.

Asked: add the sandbox exception so the default backup folder lives in Documents without picking it.

- New [AmneziaSplitRoutes.entitlements](AmneziaSplitRoutes.entitlements): `com.apple.security.temporary-exception.files.home-relative-path.read-write` = `/Documents/AmneziaVPN/`; `CODE_SIGN_ENTITLEMENTS` set with `xcrun xcodeproj`. The sandbox stays on. Checked in the signed Debug build: the exception is merged with the generated entitlements.
- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `defaultBackupFolder` = `~/Documents/AmneziaVPN/Preference Backup` in the real home; `backupFolder(from:)` returns the chosen folder or the default; the bookmark lookup is now `chosenBackupFolder(from:)`.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): the default path shows with "(default)"; Clear → Use Default.
- Nothing creates the folder or writes into it yet. Not checked live: whether macOS asks for Documents access (TCC) on the first write; most likely it asks once.
- Tests: 22 pass (new: default when nothing chosen, back to default after Use Default, default is in the real home and not the container).

Asked: keep the default backup folder inside the app's own sandbox instead of Documents.

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `defaultBackupFolder` = `URL.applicationSupportDirectory/Preference Backup` (the app's container, next to `amnezia-ip.json`); Choose… / Use Default unchanged.
- Documents exception removed: `CODE_SIGN_ENTITLEMENTS` unset (`xcrun xcodeproj setting unset`), `AmneziaSplitRoutes.entitlements` deleted. Checked in the signed Debug build: no `home-relative-path` exception left. The Documents access prompt question no longer applies.
- Tests: 22 pass (the default-folder test now checks it is in the container).

Asked: drop "(default)" next to the backup folder path, and give every reset-to-default button the same label, just "Reset".

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): the Backup Folder path shows without "(default)"; Sources "Reset to Default" and Backup "Use Default" are both "Reset".
- Both Reset buttons carry the SF Symbol `arrow.counterclockwise` (the menu's Update uses `arrow.clockwise`, so the two read as opposite actions), shown like the `plus` on Add URL / Add Entry.

Asked: rename the app to Amnezia Split Routes Updater (spoken; spelling inferred from the project).

- Display name only: `INFOPLIST_KEY_CFBundleDisplayName = Amnezia Split Routes Updater` (`xcrun xcodeproj setting set`); [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): menu bar item and settings window titled "Amnezia Split Routes Updater".
- Kept: folder, project, target, scheme, `PRODUCT_NAME` (so the module for `@testable import`, the executable and `AmneziaSplitRoutes.app` file name), `CFBundleName`, and the bundle identifier `com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutes`. A new bundle identifier would move the sandbox container (saved list, `downloaded.json`, `changes.json`), lose the `UserDefaults` settings and drop the login item.
- Built Info.plist checked: `CFBundleDisplayName` = Amnezia Split Routes Updater, `CFBundleName` and identifier unchanged. 22 tests pass. Not checked live: what the app menu, Dock and Finder show (macOS may still show `AmneziaSplitRoutes` in places that read the bundle name or the file name).

Asked: rename the project and its folder too (Xcode was closed first; checked that it was not running).

- Folder `~/Desktop/Code/AmneziaSplitRoutes` → `~/Desktop/Code/AmneziaSplitRoutesUpdater`; `AmneziaSplitRoutes.xcodeproj` → `AmneziaSplitRoutesUpdater.xcodeproj`. The project file has no reference to its own name and there are no shared schemes, so nothing inside it changed.
- Kept: target and scheme `AmneziaSplitRoutes` (the build commands use `-scheme AmneziaSplitRoutes`), source folders `AmneziaSplitRoutes/` and `AmneziaSplitRoutesTests/`, module, executable, `.app` name, bundle identifier.
- Paths updated in [CLAUDE.md](CLAUDE.md), [README.md](README.md), [ARCHITECTURE.md](ARCHITECTURE.md) and the project-file links in this changelog.
- Xcode's Recent Projects still points at the old path; open the new `.xcodeproj` once.

Asked: rename everything, the bundle identifier too; losing the saved settings is fine.

- Target `AmneziaSplitRoutes` → `AmneziaSplitRoutesUpdater`, test target → `AmneziaSplitRoutesUpdaterTests`, so the scheme, module (`@testable import AmneziaSplitRoutesUpdater`), executable and `AmneziaSplitRoutesUpdater.app` follow; folders `AmneziaSplitRoutes/` → `AmneziaSplitRoutesUpdater/`, `AmneziaSplitRoutesTests/` → `AmneziaSplitRoutesUpdaterTests/`; `TEST_HOST` updated.
- Bundle identifier `com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutes` → `com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater`. The app now has a new sandbox container and new `UserDefaults`: source URLs, Additional Entries, backup folder, the saved list, `downloaded.json` and `changes.json` start empty; Launch at Login has to be turned on again. The old container and the old login item were left as they are, not deleted.
- `project.xcproj` edited by text replacement (`xcrun xcodeproj` has no rename command); a copy of the project before the change was kept outside the repo. Logger fallback subsystem renamed.
- Built Info.plist checked: identifier, `CFBundleName` and executable are the new name, display name Amnezia Split Routes Updater. 22 tests pass. Not checked live: the app was not launched, opened in Xcode, or registered as a login item. `dist/` still holds the old `AmneziaSplitRoutes.app`.

Asked: move the Changes in Last Update section to the very bottom and rename it, something like "Diff Since Last Update" (spoken; wording approximate).

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): section renamed **Diff Since Last Update** and moved below Backup. Order: Startup, Sources, Additional Entries, Backup, Diff Since Last Update.

Asked: keep the diff hidden by default with only the added / removed counts showing; the details under a disclosure or in a separate diff file in the sandbox (spoken; both were done).

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): each Update that has a previous list writes `changes.diff` next to `changes.json`, a unified diff (`--- previous` / `+++ current`, zero context, hunks with line numbers) of the normalized, sorted lists. New `unifiedDiff(from:to:date:)`, `diffFileName`, `diffDestination`.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): the section shows the date and counts; Added and Removed are inside one collapsed **Details** group; **Open** and **Show in Finder** buttons for the diff file when it exists.
- Tests: `unifiedDiffHasHunksWithLineNumbers`; `secondUpdateRecordsChangesAndTheyPersist` also checks the diff file. 23 tests pass. Not checked live: the window, the buttons, and which app opens `.diff` files.

Asked: in the section, a link to the diff between updates, a Terminal command to view it and a note to open a diff viewer (the most popular one named) for a nicer view; diffs named by dates, from and to (spoken).

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `changes.diff` replaced by one file per Update in `Diffs/`, named `<from>_to_<to>.diff` (local time, `yyyy-MM-dd_HH-mm-ss`); the from date is when the previous saved list was written. Old files are kept. The diff header lines carry both dates. `Changes` gained optional `previousDate` and `diffFileName`.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): summary "From <date> to <date>: N added, M removed."; link to the latest diff file, **Show in Finder**, the command `less "<path>"` with **Copy**, and a note naming Visual Studio Code as a diff viewer for a colored view.
- Tests: `diffFileIsNamedByBothDates`; the diff tests check the dated header and the file in `Diffs/`. 24 tests pass. Not checked live: the window, the link, the Copy button and the command in Terminal.

Asked: no from/to dates; the diff file name should just carry the date of the Update.

- Diff files are now `Diffs/<date of the Update>.diff`, e.g. `2026-12-16_15-00-00.diff` (local time). `Changes.previousDate` removed; the summary shows the Update's date only, as before; diff headers are `--- before` / `+++ after`. Link, Terminal command and viewer note unchanged.
- Test `diffFileIsNamedByUpdateDate`. 24 tests pass. Not checked live: the window, the link, Copy, the command in Terminal.

Asked: add an Open Backup Folder button to the backup folder setting.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): **Open Backup Folder** (folder icon) on the Backup Folder row, after Choose… and Reset. It opens the chosen folder, or the default one, in Finder; the folder is created first if it does not exist yet (nothing writes backups yet). Errors show under the section in red.
- ARCHITECTURE's SettingsView line also brought up to date with the section order and the diff controls.

Asked: implement the backup itself (until now only the folder setting existed). Background from earlier: on Update the old AmneziaVPN settings are saved into the backup folder, the file name carrying the date it was written.

- New [AmneziaBackup.swift](AmneziaSplitRoutesUpdater/AmneziaBackup.swift): reads all of `org.amneziavpn.AmneziaVPN` through `CFPreferences` (read only) and writes `AmneziaVPN_<date>.plist` (binary plist) into the backup folder; nothing is written when the settings equal the newest backup.
- New [AmneziaSplitRoutesUpdater.entitlements](AmneziaSplitRoutesUpdater.entitlements): `com.apple.security.temporary-exception.shared-preference.read-only` = `org.amneziavpn.AmneziaVPN`, the only way for the sandboxed app to read another app's settings; `CODE_SIGN_ENTITLEMENTS` set with `xcrun xcodeproj`. Read-only, one domain; the rest of the sandbox is unchanged.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `backUpAmnezia()` at the start of every Update and from the new **Back Up Now** button; outcome in `lastBackup`. A failed backup does not stop the list update, since the app does not change AmneziaVPN's settings yet.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Backup section shows the last backup's result and has **Back Up Now**; note on what is written and when.
- Tests: `backupIsWrittenWithDateAndSkippedWhenUnchanged`, `updateBacksUpIntoChosenFolder`; all updater tests inject `readAmneziaSettings: { nil }`. `realAmneziaSettingsAreReadable` runs only with `TEST_RUNNER_CHECK_AMNEZIA=1`: on this Mac it read 12 keys through the sandbox, the same number of top-level keys as the plist file (values not printed). 27 tests pass. Signed Debug build checked: the exception is in its entitlements.
- Not checked live: a backup written by the running app into the real default folder, Back Up Now, the status line, and a restore with `defaults import`.

Asked: fix the crash "Fatal error: Index out of range" when removing a just-added Additional Entries row whose field has the cursor.

- Cause: [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift) built the rows with `ForEach(array.indices)` and bound each field to `$array[index]`. Removing the focused row ends editing, and the field writes its text once more through the old index, now past the end of the array. The extra URL rows in Sources had the same binding and the same crash.
- Fix: new [EditableLine.swift](AmneziaSplitRoutesUpdater/EditableLine.swift): rows carry a stable id; fields are bound by id and a write to a removed row is ignored; Remove deletes by id. Both lists use it. Saved settings stay plain string arrays.
- Tests: `lateEditOfRemovedRowIsIgnored` (the crash sequence on the model), `editsGoToTheRightRowAfterAnEarlierRowIsRemoved`. 29 tests pass. Not checked live: clicking Remove on a focused row in the running app.

Asked: remove the two warnings Xcode shows (main actor-isolated `normalizeEntry` and `readSettings()` called from a nonisolated context).

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `customEntries(from:)` calls `normalizeEntry` in a closure instead of passing the function as a value (the bare function reference was treated as a nonisolated call).
- [AmneziaBackup.swift](AmneziaSplitRoutesUpdater/AmneziaBackup.swift): `readSettings()` and `domain` are `nonisolated`; they touch no app state, and `ListUpdater.init` uses `readSettings` as a default argument, which Swift evaluates outside the main actor.
- Clean build (fresh derived data): no Swift warnings left; the only remaining lines are `appintentsmetadataprocessor` notes that the app does not use App Intents (not compiler warnings). 29 tests pass.

Asked: the Update logic itself, as agreed: on Update back up AmneziaVPN's settings (stop if that fails), quit AmneziaVPN, replace only Conf.ExceptSites with the new list, open AmneziaVPN again; with two new sandbox permissions (writing AmneziaVPN's settings, sending it Quit). Tested on fake settings only; the user does the first live run. Later in the same request: log each step of the Update to a file in the sandbox, without settings values.

- New [AmneziaVPN.swift](AmneziaSplitRoutesUpdater/AmneziaVPN.swift): `AmneziaVPNControl` and `LiveAmneziaVPN` (CFPreferences write of `Conf.ExceptSites` only, `NSRunningApplication.terminate()` with a 20 s wait, `NSWorkspace.openApplication`). AmneziaVPN's app identifier is `com.yourcompany.AmneziaVPN`, not its settings domain `org.amneziavpn.AmneziaVPN` (found in /Applications/AmneziaVPN.app).
- [AmneziaSplitRoutesUpdater.entitlements](AmneziaSplitRoutesUpdater.entitlements): shared-preference exception is now read-write (same single domain); new `temporary-exception.apple-events` = `com.yourcompany.AmneziaVPN` and `automation.apple-events`; `INFOPLIST_KEY_NSAppleEventsUsageDescription` set (text of the one-time macOS prompt). Checked in the signed build.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): after the list is saved, `apply`: refuses an empty list; backup must be written or unchanged, else stop; skips the restart when `Conf.ExceptSites` already has exactly the new keys; quits AmneziaVPN only if running and opens it again only then; replaces `Conf.ExceptSites` (address → `[]`), reads the count back; opens AmneziaVPN again even after a failed write. The backup no longer runs before the download; a failed download never touches AmneziaVPN. Outcome in `lastApply`; `readAmneziaSettings:` replaced by `amnezia:`.
- New [UpdateLog.swift](AmneziaSplitRoutesUpdater/UpdateLog.swift): `update.log` in the container, one timestamped line per step (downloads, saved list, changes, backup file name, quit, counts before/after, read-back, reopen, finish or error); rotates to `update.log.1` past 1 MB. Menu: **Show Update Log**.
- Tests with `FakeAmneziaVPN` (never the real app): full run order quit → write → launch with other keys untouched, the backup holding the old list, log steps present and no settings values in the log; failed backup, unchanged list, AmneziaVPN not running, AmneziaVPN not quitting, failed write, failed download, no settings.
- Not checked live: quitting, writing and reopening the real AmneziaVPN, the Automation prompt, whether AmneziaVPN quits on the Quit event while connected, and whether it picks up the new list on start. The real AmneziaVPN and its settings were not touched (still running; settings file last changed 14:01, before this work).

Asked (during the same work): clicking Update must not close the menu, and the Update button must show the current step (downloading, quitting AmneziaVPN, opening AmneziaVPN, …).

- [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `.menuBarExtraStyle(.window)`: a panel that stays open, instead of a menu that closes on every click.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): panel layout; the Update button shows a spinner and the step title while updating; a line with what the last Update did to AmneziaVPN.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `State.updating(Step)`: downloading (n of m), saving list, backing up, quitting AmneziaVPN, writing the list, opening AmneziaVPN.
- Tests: `updateButtonShowsEachStep` (step shown at download, quit, write, launch on the fake), `stepTitlesCountSources`. 38 tests pass, no warnings. Not checked live: the panel's look and that it stays open.

Asked: no separate log file; use what the system already provides and make no extra files.

- `UpdateLog.swift` and `update.log` removed; the menu's **Show Update Log** removed. The same step messages now go to the macOS system log through `Logger` (`notice`, failures as `error`, `privacy: .public` since they hold no settings values), subsystem = bundle identifier, category `update`. README gives the `/usr/bin/log show` command (zsh has its own `log` builtin).
- No real `update.log` had been written: the new build was never run as the app, and tests wrote only into temporary folders they delete.
- Tests read the messages through `onLogMessage` instead of the file; checks unchanged (steps present, no settings values). 38 tests pass, no warnings. The steps of the fake-AmneziaVPN test run were found in `log show` under the subsystem.


Asked: the menu bar panel must close when Settings… is clicked (Update still keeps it open).

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): Settings… first closes the panel (the key window, an `NSPanel`, while its button is clicked), then opens the settings window as before. Update and Quit unchanged.
- 38 tests pass, no warnings. Not checked live: that the panel closes and opens again on the next click of the menu bar icon.

Asked: in the status line show how long ago the update was (minutes ago, hours ago); no days, past 24 hours just say more than 24 hours ago.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `timeAgo(_:now:)`: "just now", "1 minute ago", "N minutes ago", "1 hour ago", "N hours ago", "more than 24 hours ago". Used in "Updated <time ago>, N hosts (+A −R)" and "Last update <time ago>"; a `TimelineView` refreshes it every 30 s while the panel is open.
- Test `statusShowsTimeSinceUpdate` (boundaries at 1 min, 60 min, 24 h). 39 tests pass, no warnings. Not checked live.

Asked: Settings… and Quit in the menu bar panel should highlight under the pointer like items of a regular menu.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): new `MenuItemButtonStyle`: full-width row, rounded accent-colored highlight with white text while hovered or pressed, text aligned with the status line. Settings… and Quit use it; Update keeps its prominent button style.
- 39 tests pass, no warnings. Not checked live: the highlight itself (hover cannot be driven from the tests).


Asked: say "Updated …" instead of "Last update …", shorter.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): before any Update in this run the status line reads "Updated <time ago>" (from the saved list's date) instead of "Last update <time ago>".

Asked: the hover highlight of Settings… and Quit should be gray like the rows of the Wi-Fi panel in the menu bar, not blue.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `MenuItemButtonStyle` highlight is now the text color at 10 % opacity (15 % while pressed), so light gray on a dark panel and dark gray on a light one; the text keeps its normal color.

Asked: the hover highlight still looks off; make it like the Wi-Fi panel (its own paddings); add a divider between Settings… and Quit; on Update first download everything, merge it into the final list, and only then stop AmneziaVPN, write, and start it again.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): panel laid out like the system menu bar panels: rows span the panel inset 6 pt from its edges and highlight across that whole width (rounded, translucent gray, at least 22 pt tall); text starts 14 pt from the edge, the same for the status, the Update button and the dividers; icons sit in a fixed column. A divider now also separates Settings… from Quit. (The blue highlight the user saw was the build from before the gray change.)
- Update order checked: the code already downloads all sources and saves the merged list before the backup and before AmneziaVPN is stopped. New test `amneziaIsStoppedOnlyAfterAllListsAreDownloadedAndMerged` (two sources; at the moment of quit both were requested and the merged list was on disk). 40 tests pass, no warnings.
- Not checked live: how the panel looks next to the Wi-Fi panel.

Asked: while updating, the spinner on the Update button is dark while the text is white; make it the text's color.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the system `ProgressView` (which keeps its own dark color) replaced by the SF Symbol `progress.indicator` with a repeating variable-color effect; as a symbol it takes the button's white text color.

Asked: a way to save the final merged JSON by hand into a folder of one's choice, to import it later, e.g. into AmneziaVPN on a phone.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): new **Export** section with **Save As…**: a save panel (default name `amnezia-ip.json`), then the saved list is copied there; the path or the error is shown below. Disabled until a list has been saved.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `exportList(to:)` copies `amnezia-ip.json` unchanged (Additional Entries first, no duplicates, the format AmneziaVPN imports); throws `ExportError.noList` before the first Update.
- Test `mergedListIsExportedAsSaved`. 41 tests pass, no warnings. Not checked live: the save panel and importing the file on a phone.

Asked (correction of the previous): choose a path where the merged JSON is saved; if a path is chosen, save there, if not, don't; plus a Don't Save button that turns this off.

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): export folder stored as a security-scoped bookmark (`exportFolderBookmarkKey`, `setExportFolder`, `exportFolder`); no default. The bookmark code is shared with the backup folder.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `exportList()` copies `amnezia-ip.json` unchanged into the chosen folder (nil when none); `exportQuietly()` runs after every Update and every Additional Entries rebuild; a failed copy is logged and shown (`exportError`) but does not stop the Update or the AmneziaVPN step.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Export section replaced: "Save Merged List To" with the folder or "Not saved", **Choose…**, **Don't Save**; choosing a folder saves the current list at once. The one-off Save As… is gone.
- Test `mergedListIsCopiedToExportFolderOnlyWhenChosen` (no copy without a folder; copy after Update and after an Additional Entries edit; none after Don't Save, the old file stays). 41 tests pass, no warnings. Not checked live: the folder panel and importing on a phone.

Asked: "Updated 2 minutes ago, N hosts (+a −b)" does not always fit and the counts get cut off; put "Updated 2 minutes ago" as a title and the host count and added/removed below it in smaller gray text.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status split into a headline ("Updated <time ago>", "Updating…", "Update failed", "List not downloaded yet") and a gray callout line `detail(count:changes:)`: "13133 hosts, +3 −1", "…, no changes", or "Details in the system log" after a failure; both may wrap instead of being cut.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `savedCount`, read from the saved list at launch and kept current by every write, so the count shows before the first Update of a run and follows Additional Entries edits.
- The "AmneziaVPN: already up to date" line is unchanged (the user only asked what it is for).
- Tests `statusDetailLineShowsCountsAndChanges`, `savedCountFollowsTheSavedList`. 43 tests pass, no warnings. Not checked live: the panel's look.

Asked: the status should read "Updated …" and under it the host count with the added/removed in parentheses; the "AmneziaVPN already up to date" line is not needed.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): gray line now "13133 hosts (+3 −1)" ("(+0 −0)" when nothing changed); the AmneziaVPN line ("already up to date" / "N entries written, reopened") removed from the panel. `lastApply` stays in `ListUpdater` and the same outcome still goes to the system log; the Update logic is unchanged.
- 43 tests pass, no warnings. Not checked live.

Asked: the hosts/counts line in a monospaced font, "+0; −0" with a semicolon, and text in Title Case everywhere.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): gray line `.callout.monospaced()`, "13133 Hosts (+3; −1)"; status titles in Title Case ("Updated 5 Minutes Ago", "Just Now", "More Than 24 Hours Ago", "Update Failed", "List Not Downloaded Yet", "Details in the System Log").
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): Update button step titles in Title Case ("Downloading List 2 of 3…", "Saving List…", "Backing Up AmneziaVPN Settings…", "Writing List to AmneziaVPN…").
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): "Not Saved". Headings, buttons and labels were already Title Case.
- Left in sentence case on purpose: footnotes and explanations, error messages, the Diff summary sentence ("… 3 added, 1 removed."), backup status sentences, system log messages.
- 43 tests pass, no warnings. Not checked live.

Asked: Title Case means every word capitalized except prepositions and other short words (matches the previous change). And on Update the "Updated …" title must not change; it changes only once the Update is done.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `Snapshot` / `beforeUpdate`: the state, list date, host count and changes as they were when the Update started.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): while updating, title and gray line come from that snapshot ("Updating…" title removed); afterwards from the live values. `title(_:now:)` and `detail(_:)` are static for tests.
- Test `statusStaysAsBeforeWhileUpdating` (checks the status at the quit, write and launch steps). 44 tests pass, no warnings. Not checked live.

Asked: while updating, a white glint should run across the "Updated …" title and the hosts line, like an update indicator.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `Shimmer` modifier on both status lines while `isUpdating`: a white band sweeps left to right every 1.6 s, drawn only on the letters; with Reduce Motion on, the text dims instead. Gone when the Update ends.
- 44 tests pass, no warnings. Not checked live: how the glint looks (animation is not covered by tests).

Asked: (1) gray line only the number and the changes, "13133 (+3; −1)", no "Hosts"; (2) the glint runs, then stops somewhere and disappears: it must always start from the beginning of the text and not freeze; (3) an Update lasts at least about 500 ms so the glint is seen.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `detail` gives "13133 (+3; −1)" or "13133". `Shimmer` counts each sweep from the moment it switches on (it used to follow the wall clock, so it began anywhere in the text); sweep 1.2 s.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): the freeze came from merging and comparing ~13,000 entries on the main thread (measured ~0.3 s in a Debug build: normalize, changes, diff), which stops the animation. That work is now `merge(downloaded:custom:previous:date:)`, run off the main thread; the files are still written in the same order. `minimumDuration` = 500 ms before the Update reports updated or failed.
- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `normalizeEntry` `nonisolated` so the merge can use it off the main thread.
- Tests `updateLastsAtLeastHalfASecond`, `mergeMatchesTheSavedListAndChanges`; detail expectations updated. 46 tests pass, no warnings; the suite now takes ~25 s because every Update in it lasts 0.5 s. Not checked live: the glint itself, and whether the AmneziaVPN steps (settings read, backup, write) still stall it briefly.

Asked: the glint must also run across the small gray line.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the glint was one band over both lines, sized to the wider title and white; on the gray line in Light Mode (this Mac's appearance) white on gray over the light panel barely shows. Now each line has its own `Shimmer`, sized to that line; the gray line's band is `.primary` (black in Light Mode, white in Dark), so its letters show in full contrast as it passes. The title's band stays white, now at full strength.
- 46 tests pass, no warnings. Not checked live: how both glints look.

Asked: every step on the Update button (Downloading…, Saving List…, Backing Up…, Quitting…, Writing…, Opening…) stays at least ~350 ms so nothing flashes. Then: the glint must be the same on the title and the gray line, no separate dark variant, and noticeable on both.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `minimumStepDuration` = 350 ms; every step is set through `show(_:)`, which first waits until the current one has been up that long (also before the final state). The first title already counts the sources, so "Downloading List…" does not switch to "Downloading List 1 of 1…". An AmneziaVPN step's action is not delayed, only the switch to the next title.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the gray line uses the same white glint as the title (the `.primary` variant removed); each line keeps its own band, sized to that line.
- Tests: `fast(…)` helper turns both minimums off for tests that do not measure time (suite back to ~9 s); new `everyStepStaysOnTheButtonAtLeast350ms`. 47 tests pass, no warnings. Not checked live: the button steps and how the glint looks on the gray line.

Asked: in Dark Mode the glint does not show on white text; the glint must be the same on the title and the gray line and noticeable in both Light and Dark Mode.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): still one white glint for both lines. In Dark Mode the text dims to 45% while an Update runs and the glint lights the letters as it passes; in Light Mode the letters turn white under it as before. The glint's mask now uses the letters at full strength (the gray line's `.secondary` moved after the modifier), so on the gray line it is as strong as on the title. `phase` parameter to stop the glint at a set place, for tests.
- New [ShimmerRenderTests.swift](AmneziaSplitRoutesUpdaterTests/ShimmerRenderTests.swift): renders both lines with the glint halfway in Light and Dark Mode, checks that pixels change on each line, attaches the images to the test results. Looked at them: the glint is visible on both lines in both modes. 48 tests pass, no warnings. Not checked live in the real panel (its translucent background differs from the flat test background).

Asked: remove both glints altogether. And the Update button's step titles must be short, one word with an ellipsis (Downloading…, Saving…, Exporting…, Backup…), no long lines that do not fit the button.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `Shimmer` and its Dark Mode dimming removed; the status lines are plain again (they still keep the pre-Update text until the Update ends). `ShimmerRenderTests.swift` removed.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): step titles Downloading…, Saving…, Exporting…, Backup…, Quitting…, Writing…, Opening… (no "2 of 3", no "AmneziaVPN"; the system log keeps the details). New step `exporting`, shown only when an export folder is chosen. 350 ms per step and 500 ms per Update unchanged. The work moved off the main thread stays there.
- Tests updated (`stepTitlesAreShort`; the 350 ms test now also covers Exporting…). 47 tests pass, no warnings. Not checked live.

Asked: is there a text while AmneziaVPN restarts? It should say Restarting. The glint as rendered by the test looks fine; keep it. The button text should change with an animation (a transition), not jump; minimum step time 500 ms.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `Shimmer` back exactly as rendered (same white glint on both lines, Dark Mode dimming), and [ShimmerRenderTests.swift](AmneziaSplitRoutesUpdaterTests/ShimmerRenderTests.swift) back. The Update button title slides in from below (`.push(from: .bottom)`, 0.25 s) when it changes; the icon switches with it.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): one step `restartingAmnezia` ("Restarting…") covers quit, write and open when AmneziaVPN was running; "Writing…" only when it was not. Quitting…/Opening… removed. `minimumStepDuration` 500 ms.
- Tests: `buttonSaysWritingWhenAmneziaIsNotRunning`; step sequence and the 500 ms test updated. 49 tests pass, no warnings. Not checked live: the text animation and the glint in the real panel.


Asked: the "Saving…" step is not saving, it is merging.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): step `savingList` renamed `merging`, title "Merging…" (the downloaded lists and Additional Entries are merged, then written). Tests and docs updated. Not checked live.

Asked: the (+N; −N) counter always showed +0; −0, even after Conf.ExceptSites was deleted from AmneziaVPN's settings: compare with the current list.

- Cause confirmed: the counts were taken against the app's own previous `amnezia-ip.json`, not AmneziaVPN's list, so a list removed from AmneziaVPN went unnoticed when the downloads were the same.
- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `previousForComparison()` reads AmneziaVPN's Conf.ExceptSites before merging; a missing key is an empty list (everything added). The counts, Diff Since Last Update and the diff file use it. Without AmneziaVPN (amnezia nil) the old comparison with the previous saved list stays. `merge` takes `[Entry]?`.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Diff section notes say what is compared.
- Tests `changesAreCountedAgainstTheListInAmnezia`, `listRemovedFromAmneziaCountsEverythingAsAdded`. 51 tests pass, no warnings. Not checked live against the real AmneziaVPN.


Asked (voice): Details under Diff Since Last Update shows a very long list; show the first ~15 and an ellipsis for the rest.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Added and Removed each show the first 15 entries (was 500), then "…and N more"; the diff file still has every entry. Not checked live.

Asked (voice): dim the text in Light Mode too, so both appearances behave the same; one modifier for both.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `Shimmer` dims the text to 45% while active in Light and Dark Mode alike (the `colorScheme` check removed); Reduce Motion still only dims (60%). Render test images looked at: the glint shows on both lines in both modes; in Light Mode it is fainter on the gray line. 51 tests pass, no warnings. Not checked live.

Asked (voice): does the dimming animate? If not, make it animate.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): it switched at once. Now the dimming and the glint fade in when an Update starts and out when it ends (0.25 s ease-in-out); the status text that changes at the end crossfades with it. 51 tests pass, no warnings. Not checked live.

Asked (voice): the panel's insets were tuned by hand (6 and 8 pt); use a standard system style instead, but the menu must not close on Update. Save the current version somewhere, e.g. a txt.

- Saved the window version of the panel (MyApp.swift and MenuBarView.swift) in `Menu Bar Panel (Window Version).txt` in the project folder.
- New [StatusMenu.swift](AmneziaSplitRoutesUpdater/StatusMenu.swift): the icon is an `NSStatusItem` with a real `NSMenu`. Settings… (⌘,) and Quit (⌘Q) are ordinary menu items, so macOS draws their insets, height and highlight. The status and Update block is the first item as a custom view; clicks in it do not close the menu.
- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): only the status and Update block now; `MenuItemButtonStyle`, `MenuItemLabelStyle`, `rowInset`, `textInset` and the dividers removed. Its text inset (14 pt) is still chosen to line up with the menu item titles: AppKit has no API that gives that offset.
- [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift) owns the `ListUpdater` and creates the menu; closing the settings window does not quit the app. [MyApp.swift](AmneziaSplitRoutesUpdater/MyApp.swift): `MenuBarExtra` removed, only the settings `Window`.
- 51 tests pass, no warnings. Not checked live: the menu's look, that Update keeps it open, that the glint and animations run while the menu is open, and that closing the settings window keeps the app running.

Asked (voice): remove the hard-coded 14 pt inset, to see how it looks without it.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `horizontalInset` and the horizontal padding removed; the block now spans the menu's full width (vertical 6 pt kept). To bring it back, see the previous entry. Not checked live.

Asked (voice): a preview of the menu, to see right away how it looks.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `#Preview`s Updated, Updating (glint, "Merging…" on the button), Failed, First Launch, for Xcode's canvas. [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): DEBUG-only `ListUpdater.preview(…)` (temporary folder, no AmneziaVPN, no network, state set directly). Settings… and Quit are real menu items drawn by macOS and cannot appear in a preview. Builds, 51 tests pass; the previews were not opened in Xcode.

Asked (voice): the block sticks to the menu's edges; try the standard system padding.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `.padding(.horizontal)` with no value, so SwiftUI picks the default. Not checked live whether it lines up with Settings… and Quit.

Reported: a crash report (EXC_BREAKPOINT in AppKit while opening the status item's menu).

- The crashed process was the Xcode preview host (PreviewsInjection, `__debug_blank_executor`), not the app: previews run the app's entry point, so `AppDelegate` put a second menu bar icon in from the preview process, and opening its menu crashed inside AppKit's menu window setup. [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift): no menu bar icon and no settings window request when `XCODE_RUNNING_FOR_PREVIEWS` is 1. Not checked live in Xcode.

Asked (voice): Settings… and Quit used to have icons (gearshape, power); bring them back.

- [StatusMenu.swift](AmneziaSplitRoutesUpdater/StatusMenu.swift): the images were set but macOS 27 hides menu item images by default; both items now set `preferredImageVisibility = .visible` (macOS 27+). Not checked live.


Asked (voice): the backup step on the Update button should read "Backing Up…".

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): "Backup…" → "Backing Up…"; tests and docs updated.

Asked (voice): drop the word "Updated" and show a clock icon in its place.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the title reads "🕒 5 Minutes Ago" (SF Symbol `clock`, then the time ago); "Update Failed" and "List Not Downloaded Yet" have no clock. `showsClock(_:)`. Tests updated. Not checked live.

Asked: the Update button in the Liquid Glass style, `glassProminent`.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `.buttonStyle(.borderedProminent)` → `.buttonStyle(.glassProminent)`. Not checked live.

Asked (voice): the Update button turns white while disabled during an Update; make that change smooth.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `.animation(.easeInOut(duration: 0.25), value: updater.isUpdating)` after `.disabled`, so the button fades between its colored and disabled look. Not checked live.


Asked (voice): the plain clock doesn't read as "last updated"; use `clock.arrow.circlepath` instead.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status title symbol `clock` → `clock.arrow.circlepath`. Not checked live.

Asked (voice): bolder text on the Update button.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): button title `.font(.title3)`, the next text style up from body (semibold tried first, dropped at the user's request). Not checked live.

Asked (voice): the status title in title3 too; the line under it stays as it is.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status title `.headline` → `.title3`. Not checked live.

Asked (voice): back to body size everywhere; only the Update button text bold.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): status title back to `.headline` (body size, bold, as before); button title back to the default size with `.fontWeight(.semibold)`. Both title3 changes above are undone.

Asked (voice): an overall time limit on downloading, about 15 seconds.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): the whole download stage (every source) is limited to `downloadTimeout`, 15 s; past it the request is cancelled and the Update fails with "Download took longer than 15 seconds" (in the menu and the system log), nothing written, AmneziaVPN untouched. Before this only URLSession's defaults applied (60 s without data; 7 days per file). Test `downloadThatTakesTooLongFailsAndWritesNothing` (a source that never answers, limit 300 ms).

Reported (voice): with the settings window closed, the Update button is white, as if disabled.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the menu's window is not key while the app has no window of its own, so SwiftUI drew the button in its inactive look; the block now sets `controlActiveState` to `.key`. Disabled during an Update still turns it white. Not checked live.

Asked (voice): during an Update keep the button blue, just less bright.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): no `.disabled` (it drew the button white); while updating the button is at 60% opacity (faded in and out, 0.25 s), ignores clicks (`allowsHitTesting(false)` and a guard in the action). Not checked live.

Asked (voice): dim it with a system level like secondary rather than a percentage.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): 60% opacity replaced by `.tint(Color.accentColor.secondary)` while updating (accent color otherwise); text and symbol stay white. Not checked live.

Asked (voice): dim the button's text too.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): during an Update the button's text and symbol use `.secondary` (`.primary` otherwise). Not checked live.

Asked: automatic Update on a schedule (Off, every hour, every 2 hours, every 6 hours, daily at a chosen time), a timer inside the app with catch-up after sleep.

- New [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): `AutoUpdateSchedule` with `nextRun(…)` and `AutoUpdater` (a once-a-minute timer on the main run loop, a check on every settings change, 60 s pause after wake). Started by [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift), except in Xcode previews and in the test host.
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Automatic Update section after Startup: Update picker, At time for Daily, footnote (runs only in the menu bar, catches up, restarts AmneziaVPN if the list changed).
- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): keys `autoUpdate`, `autoUpdateTime` (default 9:00), `lastUpdateStart`. [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift) records `lastUpdateStart` when any Update starts, failed ones included, so a broken source is not retried every minute.
- Tests: `scheduleGivesTheNextRun`, `scheduleSettingsHaveDefaults`, `autoUpdaterRunsOnlyWhenDue`, `manualUpdateRecordsItsStart`. Not checked live (a real scheduled run, wake from sleep).

Asked (voice): schedule options every 1, 2, 3, 4, 6 hours and once a day, on clock hours that divide the day (every 2 hours: 0, 2, 4…).

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): added Every 3 Hours and Every 4 Hours; every N hours now runs at the first whole hour after the last Update whose clock hour is a multiple of N, instead of last Update + N hours; with no Update yet, the next such hour (not at once). Daily unchanged. Settings footnote and tests updated.

Asked (voice): the intervals are 1, 2, 3, 4, 6, 8 and 12 hours.

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): added Every 8 Hours (0:00, 8:00, 16:00) and Every 12 Hours (0:00, 12:00); tests updated.

Asked (voice): add Every 24 Hours, once a day at 0:00, and keep Daily at a chosen time.

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): `every24Hours` (whole hours that are a multiple of 24: 0:00 only), listed before Daily; tests updated.

Asked (voice): under the picker, say at which times of day the chosen option updates.

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift) `runTimes(timeOfDay:)`; [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift) shows it under the picker (callout, monospaced digits): "At 00:00, 02:00, …, 22:00." for every N hours, "At the start of every hour.", "Every day at 09:00.", "Updates only when you click Update." when off. The general footnote no longer explains clock hours. Test `scheduleSaysWhenItRuns`.

Asked (voice): Every 24 Hours by default.

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift) `defaultAutoUpdate = .every24Hours` (also for an unknown stored value); the settings picker starts there. With no Update recorded yet, the first automatic one runs at the next 0:00. Tests updated.

Asked (voice): automatic Update only while AmneziaVPN is on.

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): a due Update also needs AmneziaVPN open (`isRunning`, the app; whether the VPN is connected is not visible from the sandbox). While it is closed the Update waits and runs at the first check after it opens. The Update button is not affected. Settings footnote, README, test (`autoUpdaterRunsOnlyWhenDue`) updated.

Changed (voice): no waiting for AmneziaVPN after all. The automatic Update updates the routes in any case; it restarts AmneziaVPN only if it is running (the Update already worked so: Restarting… or Writing…).

- [AutoUpdater.swift](AmneziaSplitRoutesUpdater/AutoUpdater.swift): the AmneziaVPN-open condition from the previous entry removed. Settings footnote, README, ARCHITECTURE and the test back to match.

Asked (voice): show in the menu's gray line how long until the next automatic Update, short enough to fit.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the gray line ends with " · in 2h 15m" ("in 45m", "in 3h"; minutes rounded up), from the schedule and `lastUpdateStart`; nothing when Off or while an Update runs. Both lines now sit in the 30 s `TimelineView`. `timeLeft(until:now:)`, `detail(_:next:now:)`; test `menuCountsDownToTheNextAutomaticUpdate`. Not checked live.

Asked (voice): an icon instead of the word, maybe a schedule one.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): "in 2h 15m" → the `calendar.badge.clock` symbol + "2h 15m", inline in the gray line (`Text` with an `Image`). Test checks the symbol exists. Not checked live.

Asked (voice): a symbol before the numbers too, the split arrows that stand for split-route hosts.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the counts in the gray line start with `arrow.triangle.branch` (the menu bar icon); "Details in the System Log" after a failure has none. Not checked live.

Asked (voice): don't write +0 and −0; with no changes at all, no brackets either.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift) `detail(count:changes:)`: zero sides left out, "13133 (+3)", "13133 (−1)"; none changed, "13133". Tests updated.

Asked (voice): move the time to the next Update onto the button.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the countdown (`calendar.badge.clock` + "2h 15m", secondary, monospaced digits) left the gray line and sits on the Update button after its title, in its own 30 s `TimelineView`; none when Off or while an Update runs. Not checked live.

Changed (voice): take the countdown off the button and put it back where it was; the button just says "Update Now".

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): countdown back at the end of the gray line (" · 🗓 2h 15m"); idle button title "Update" → "Update Now". Not checked live.

Asked (voice): keep the calendar countdown during Update Now.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the countdown stays in the gray line while an Update runs (counted from that Update's start); hidden only when Off.

Asked (voice): the heading and the gray line must not change while an Update runs (no "Just Now" → "2 Minutes Ago"), it looks odd under the dimming and glint.

- [ListUpdater.swift](AmneziaSplitRoutesUpdater/ListUpdater.swift): `Snapshot` also keeps `takenAt` and the schedule's previous `lastUpdateStart`. [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): while updating, the time ago and the countdown are computed at `takenAt` from that previous start, so nothing moves until the Update ends. Test `snapshotKeepsTheClockOfTheUpdateStart`. Not checked live.

Asked (voice): add "in" before the time ("in 35m").

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): countdown reads "🗓 in 2h 15m".

Reported (voice): changing the schedule in Settings does not change the countdown in the menu.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the view read the schedule straight from UserDefaults, which SwiftUI does not observe, so it redrew only on its own; it now reads `autoUpdate` and `autoUpdateTime` through `@AppStorage`, which redraws on every change. Not checked live.

Asked (voice): the run times under the schedule picker jump when the value changes; animate it.

- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): the picker's binding is animated (0.25 s), the At row fades in and out, and the run times text crossfades (`.contentTransition(.opacity)`), also when the Daily time changes. Not checked live.

Asked (voice): Spotlight shows six copies of the app; keep only the one in /Applications.

- Moved to the Trash (folder "Amnezia copies <time>"): the Desktop export `~/Desktop/AmneziaSplitRoutesUpdater`, `dist/AmneziaSplitRoutesUpdater.app`, the old `dist/AmneziaSplitRoutes.app`, and the Debug builds in DerivedData for this project and the old AmneziaSplitRoutes one. Xcode puts a Debug build back on the next Run.

Reported (voice): with the menu open, "in 6h 26m" does not count down (and the time ago stands still).

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `TimelineView(.periodic(by: 30))` → `TimelineView(.animation(minimumInterval: 30))`. The periodic schedule waits on a timer that does not fire while the menu tracks events; the frame-driven schedule (the one moving the glint) does, limited to once every 30 s. Not checked live.

Asked (voice): refresh every 5 s instead of 30.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `.animation(minimumInterval: 5)`.

Asked: the status title, the counts and the countdown should change with a fade too.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): both status lines crossfade (`.contentTransition(.opacity)`, 0.25 s) when their text changes; the gray line is watched through `detailKey(now:)`. Not checked live.

Asked (voice): the gray line's monospaced font looks like a terminal; use monospaced digits instead.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): `.callout.monospaced()` → `.callout.monospacedDigit()` (the system font, only the digits equal width, so numbers don't shift as they change).

Asked (voice): more space between the host count and the calendar countdown, around the dot.

- [MenuBarView.swift](AmneziaSplitRoutesUpdater/MenuBarView.swift): the dot between them has en spaces (U+2002) on both sides instead of plain spaces. Not checked live.

Asked (voice): a checkbox by every list URL and every Additional Entry; unchecked ones take no part in the merge; checked by default.

- [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): keys `sourceURLEnabled`, `extraSourceURLsEnabled`, `customEntriesEnabled` (missing = checked); `sourceURLs` and `customEntries` keep only checked rows; an unchecked invalid URL no longer fails the Update; with every list unchecked the Update downloads nothing and saves only the entries.
- [EditableLine.swift](AmneziaSplitRoutesUpdater/EditableLine.swift): `enabled` per row. [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): a checkbox before each URL (primary included) and each entry, unchecked text in gray, no error note for unchecked rows; footnotes say what unchecking does. Unchecking an entry rebuilds the saved list right away (like an edit); unchecking a list applies at the next Update.
- Tests: `uncheckedListsAreNotDownloaded`, `uncheckedEntriesAreLeftOut`, `editableLinesKeepTheirCheckboxes`. Not checked live.


Asked (voice): initialize a git repository for the Xcode project.

- `git init` (branch `main`) and [.gitignore](.gitignore): `.DS_Store`, `xcuserdata/`, DerivedData, archives, `.xcresult`, `dist/*` (kept by `dist/.gitkeep`), `.claude/settings.local.json`. Not committed yet.

Asked (voice): initialize a git repository for the Xcode project.

- `git init` (branch `main`) and [.gitignore](.gitignore): `.DS_Store`, `xcuserdata/`, DerivedData, archives, `.xcresult`, `dist/*` (kept by `dist/.gitkeep`), `.claude/settings.local.json`. No commit yet: the author name and email are not set on this Mac.

## 2026-12-18

Asked (voice): a desktop widget with the status and an Update button, the background schedule kept; a Settings switch to hide the menu bar icon and a section explaining how to add the widget.

- New widget extension target `AmneziaSplitRoutesWidget` ([AmneziaSplitRoutesWidget.swift](AmneziaSplitRoutesWidget/AmneziaSplitRoutesWidget.swift)) and shared code in [Shared/](Shared/): [WidgetStatus.swift](Shared/WidgetStatus.swift), [StatusWidgetView.swift](Shared/StatusWidgetView.swift). The app writes the status into the App Group container through [WidgetPublisher.swift](AmneziaSplitRoutesUpdater/WidgetPublisher.swift); the widget's Update Now is the link `amneziasplitroutes://update`, handled in [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift) (a launch by the link stays in the background).
- [SettingsView.swift](AmneziaSplitRoutesUpdater/SettingsView.swift): Widget section (steps to add the widget, Show in Menu Bar). [StatusMenu.swift](AmneziaSplitRoutesUpdater/StatusMenu.swift): `isVisible`. [AppSettings.swift](AmneziaSplitRoutesUpdater/AppSettings.swift): `showsMenuBarIcon`.
- [project.xcproj](AmneziaSplitRoutesUpdater.xcodeproj/project.xcproj) edited by hand (`xcrun xcodeproj` is not installed on this Mac), on the pattern of a working widget project: new target, `Shared` folder in both targets, embed phase, `INFOPLIST_FILE` with the URL scheme, App Group entitlements.
- Tests: [WidgetStatusTests.swift](AmneziaSplitRoutesUpdaterTests/WidgetStatusTests.swift) (count text, redraw dates, status from the updater state, encoding; renders the widget's four states in Light and Dark Mode into the .xcresult). All 67 tests pass. Built and launched from DerivedData: the extension registers with WidgetKit. Not yet checked: the widget on the desktop and its Update link.

Asked: switching Show in Menu Bar crashed the app; the widget's Update opened the settings instead of updating; make the button Liquid Glass.

- Crash: infinite recursion, `NSStatusItem.isVisible` posts a defaults change before its getter changes. [AppDelegate.swift](AmneziaSplitRoutesUpdater/AppDelegate.swift) now compares with the last applied value. Toggled off and on in the running app: no crash.
- Update: the link reached SwiftUI, which opened the settings window. The button is now an App Intent ([UpdateListIntent.swift](Shared/UpdateListIntent.swift)): a Darwin notification to the running app, or the link when it is not running; the link is handled by a `kAEGetURL` handler in AppDelegate. `.glassProminent` capsule button in [StatusWidgetView.swift](Shared/StatusWidgetView.swift). Not yet checked on the desktop.
- First desktop test: the button only flashed; the log said "There is no metadata for UpdateListIntent" because the intent was compiled into the app as well. Moved it to the extension only; the shared view takes the intent button from the widget.
- Still "no metadata" with the intent in the extension only, after re-registering and restarting linkd and chronod. Went back to a link (`amneziasplitroutes://update`), now handled by the app's own Apple Event handler: opening the link ran an Update in the background (checked from Terminal with `open`). A `.glassEffect` on the link was not drawn on the desktop; the link now uses `.buttonStyle(.glassProminent)`. The intent file and the Darwin notification were removed.
- The widget click had launched the old copy in /Applications (same bundle id, no URL handling), which opened its settings. Release build installed: old `/Applications/Amnezia Split Routes Updater.app` moved to the Trash, the new one copied there and to `dist/`, the Debug build unregistered from Launch Services. `open amneziasplitroutes://update` then ran an Update in the installed app.
- A link button activated the app (Dock icon, desktop widgets dimmed, Stage Manager brought its window back). Back to the App Intent button: its "no metadata" error came from stale registrations of builds with the same bundle id; after unregistering them and restarting linkd and chronod the press ran the intent ("Successfully ran action") and an Update, with no window. A reopen that comes with the URL (app launched by the intent) no longer opens the settings window.
- In the desktop's dimmed one-color look the Update button was a gray capsule with an invisible title; there it is now an outlined capsule with the title in the text color.
- Asked (voice): the Update button big, about a quarter of the widget, round, with the refresh symbol. It is now a round glass button in the bottom right corner; the counts and the next Update sit to its left, and the title reads "Updating…" while one runs (the button has no text now). Asked whether Xcode has a preview of the widget: added `#Preview(as: .systemSmall)` with four states.
- Asked (voice): the widget said "Next at 16:00" where the menu says "🗓 in 24m"; make it the same. The widget now shows "🗓 in <time left>" with the menu's formatter (moved to `WidgetStatus.timeLeft`), and its timeline has an entry for each whole minute before the next Update (3 hours ahead at most, then a new timeline).
- On the desktop the active round button was larger than the dimmed one (the glass style's own inset): both now have one fixed outer size, 64 pt. Count and countdown lines stay on one line (scaled down if needed).
- Asked (voice): the layout looks poor (small text left of the button); make several variants, put them in a preview and send them. Four variants (A corner, B button beside the title, C larger title with a smaller button, D centered) in `StatusWidgetView.Layout`, an Xcode preview with all of them, render tests, and a sheet at `docs/widget-variants/variants.png`. The widget still uses A until one is chosen.
- Asked (voice): no button; a click on the widget updates, Settings from a right click, a hint at the bottom. A right-click menu item cannot be added (WidgetKit has no API for it; the system menu only), so the variants E–H make the whole widget the Update button, put a gear for Settings in the top right corner and "Click to Update" at the bottom; sheet `docs/widget-variants/variants-2.png`. Not on the widget yet.
- Dragging the widget ran an Update when the whole widget was the button (WidgetKit does not tell a drag from a click). Asked (voice): a click on the widget opens Settings, the Update button goes back, top right where the gear was, a bit bigger; then: everything looks crooked, is there a grid, too much text, drop "Click for Settings", no empty middle. Sketches 1–3, 3a, 3b (`docs/widget-variants/designs.png`, `designs-3.png`); chosen 3a with the "Split Routes" label back: label and a 32 pt round Update button on top, three rows with symbols in one column spread over the height (time ago, hosts with +/− or "No Changes", "in 2h 15m"), 16 pt margins, 4/8 pt spacing. A click elsewhere opens Settings through `amneziasplitroutes://settings`. The layout variants and their preview were removed from the code.
- Asked (voice): the time line on one line. Every row is now one line; a long time ("More Than 24 Hours Ago") is scaled down instead of wrapping.
- Asked (voice): while updating, the widget should say what the menu's Update button says. `WidgetStatus.step` carries `ListUpdater.Step.title` (Downloading…, Merging…, …), shown in place of "Updating…". The system may skip some steps: it throttles widget reloads.
- Xcode warnings fixed: `Text + Text` (deprecated in macOS 26) in the widget's host line replaced by interpolation; a weak `self` captured in a `Task` in `WidgetPublisher` (Swift 6 warning) is unwrapped before the task. A clean build shows no warnings.
- Asked (voice): run the app from Xcode and have the desktop widget follow. The installed copy in /Applications went to the Trash, so only the Debug build Xcode runs is registered. After a rebuild the desktop kept the old widget (its process outlived the build) until the Update button was pressed; asked (voice) to redraw it at the app's launch. A shared scheme was added whose Build post-action, Debug only, quits the widget process and `chronod`; the app already asks for a redraw at launch.
- Asked (voice): drop the gray "No Changes"; show "+3 −1" only when the hosts changed.
- Asked (voice): hosts and the next Update in one column, the Update button beside them instead of on the top row.
- The two-row column squeezed the rows together, and an overlay in the corner could cover text; asked (voice): the Update button at the right end of the schedule row, in the row itself. Rows stay spread evenly by Spacers.
- Asked (voice): the README was huge and read like notes for agents. The detailed text moved to `docs/USAGE.md` (stale "planned" sections dropped); the README is now a short overview with the widget picture, features and how to build.
- Removed `Menu Bar Panel (Window Version).txt` (the old window version of the panel, unused; still in the first commit).
- Asked (voice): Spotlight showed many copies of the app; remove them all and ship a DMG through GitHub Releases. Moved to the Trash: `dist/AmneziaSplitRoutesUpdater.app`, both DerivedData folders, the 2026-12-16 archive; scratch Release builds deleted; all unregistered from Launch Services. Release 1.0: `dist/AmneziaSplitRoutesUpdater-1.0.dmg` (Release build + `/Applications` link, signed with the Apple Development certificate, not notarized). README has Install steps with Open Anyway.
- The scheme's post-build step never quit the widget process: `pkill -x` compares 16-character process names. It now matches the executable path from `ps`.
