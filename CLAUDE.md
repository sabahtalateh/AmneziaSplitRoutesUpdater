# CLAUDE.md

Agent instructions for AmneziaSplitRoutesUpdater. Short overview for people: [README.md](README.md); what the app does in detail: [docs/USAGE.md](docs/USAGE.md).

@ARCHITECTURE.md

## Commands

- Build: `xcodebuild -project AmneziaSplitRoutesUpdater.xcodeproj -scheme AmneziaSplitRoutesUpdater -configuration Debug -destination 'platform=macOS' build`
- Release DMG for `dist/`: `xcodebuild … -configuration Release -derivedDataPath <dd> build`; copy the app into an empty folder as `Amnezia Split Routes Updater.app` beside an `Applications` symlink; `hdiutil create -volname "Amnezia Split Routes Updater" -srcfolder <folder> -format UDZO dist/AmneziaSplitRoutesUpdater-<version>.dmg`; sign it (`codesign -s <Apple Development identity>`); `lsregister -u` the build and delete `<dd>` so no extra copy stays on disk. Uploaded to GitHub Releases by hand (no `gh` on this Mac).
- App icon: `AmneziaSplitRoutesUpdater/Assets.xcassets/AppIcon.appiconset` (placeholder PNGs 16–1024 px, `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`).
- Run: open the built `AmneziaSplitRoutesUpdater.app`; the settings window opens with a Dock icon, closing it leaves only the menu bar icon (unless Show in Menu Bar is off). The desktop widget comes from the embedded `AmneziaSplitRoutesWidget.appex`; after a rebuild, `killall chronod` makes WidgetKit pick up the new extension. Keep one registered copy of the app: a second build with the same bundle id (Debug in DerivedData, an old copy) breaks the widget's Update button ("no metadata for UpdateListIntent") and can launch instead of the installed app; unregister extras with `lsregister -u <path>`, then `killall linkd chronod`. Since 2026-12-18 the user installs the app from the release DMG into /Applications; a Run from Xcode registers the Debug build as a second copy, so after Xcode work `lsregister -u` the Debug build and `killall linkd chronod`. The shared scheme's Build post-action (`xcshareddata/xcschemes/AmneziaSplitRoutesUpdater.xcscheme`) quits the running widget process and `chronod` after each Debug build, so Run shows the new widget; the app's launch publish asks for the redraw.
- Project file edits: `xcrun xcodeproj` is not installed on this Mac; hand edits of `project.xcproj` follow the existing JSON shape.
- Test: `xcodebuild test -project AmneziaSplitRoutesUpdater.xcodeproj -scheme AmneziaSplitRoutesUpdater -destination 'platform=macOS'` (Swift Testing; one test hits the real GitHub URL, tagged `.network`).
- Real AmneziaVPN settings read check (this Mac only, read-only, prints the key count): prefix the test command with `TEST_RUNNER_CHECK_AMNEZIA=1`.
- Tests must never quit, open or write the real AmneziaVPN: construct `ListUpdater` with `amnezia: nil` or a `FakeAmneziaVPN`.

## Conventions

- SwiftUI and AppKit, macOS only (the menu bar menu is `NSStatusItem` + `NSMenu`). Keep the target macOS-only.
- App Sandbox is on: write app data only under `URL.applicationSupportDirectory`; network access needs the outgoing-connections entitlement.
- Project file is Xcode 27's JSON-like `project.xcproj` (not `project.pbxproj`); the `AmneziaSplitRoutesUpdater/` folder is synced, so new Swift files there are picked up without editing the project file.
- Default source list URL: `https://github.com/lib4u/amnezia-tunneling-ru/releases/download/latest/amnezia-ip.json` (`AppSettings.defaultSourceURL`); the user can override it in settings (`UserDefaults` key `sourceURL`) and add more lists (`extraSourceURLs`, merged into one file).
- The settings window is a SwiftUI `Window` scene with `.defaultLaunchBehavior(.suppressed)`; `AppDelegate` must stay `@Observable` (not `ObservableObject`), otherwise the `App` body does not react and the window never opens. Settings… must keep opening the window through `NSWorkspace.openApplication(at: Bundle.main.bundleURL)`: a plain `openWindow` + `NSApp.activate()` from a menu bar item is refused by the system while the user works in another app, and the window opens behind it (measured). Do not add `LSUIElement` back: with it the system never activates the app at launch and only the deprecated `activate(ignoringOtherApps:)` brings the window to the front. Details and measurements: `docs/decisions/0001-settings-window.md`.
- Tests do not check the UI; they cover `ListUpdater` with a mocked `URLProtocol` and a temp directory.
- Update `docs/USAGE.md`, `ARCHITECTURE.md` and `CHANGELOG.md` in the same change as the code; `README.md` only when a headline feature changes (keep it short).
