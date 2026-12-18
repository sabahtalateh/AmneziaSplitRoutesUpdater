# 0001. Settings window: SwiftUI `Window` scene instead of a hand-made `NSWindow`

Date: 2026-12-11. Status: accepted.

## Context

The settings window must open on a normal launch but stay closed when the system starts the app at login (the app then lives in the menu bar only). The login launch is recognised by `keyAELaunchedAsLogInItem` in the launch Apple event.

## Options

1. **AppKit `NSWindow` owned by `AppDelegate`** (first version). `applicationDidFinishLaunching` checks the Apple event and creates `NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))`; `applicationShouldHandleReopen` shows it again; the menu item calls `appDelegate.showSettings()`.
   - Pro: the moment the window appears is fully under our control; no SwiftUI launch behaviour involved.
   - Con: ~20 lines of AppKit plumbing, a second window system next to SwiftUI scenes, `@EnvironmentObject` just to reach the delegate from the menu.
2. **SwiftUI `Window` scene with `.defaultLaunchBehavior`** (macOS 15+). The scene is declared next to `MenuBarExtra`; `.defaultLaunchBehavior(.suppressed)` keeps it closed at launch when launched at login, `.presented` opens it otherwise; the menu item uses `openWindow(id:)`.
   - Pro: three lines for the window, standard SwiftUI, no AppKit window code.
   - Con: depends on the scene body being evaluated after the launch Apple event is available (measured, see below); a reported bug on macOS 15.1 where suppressed scenes did not open via `openWindow` (AerialScreensaver/Aerial#131).

## Decision

Option 2, with one adjustment forced by measurement. The app targets macOS 27, so the macOS 15 API is available; the old `NSWindow` code is kept here for reference.

Measured on macOS 27.2 with `log stream` (category `launch`), normal launch via `open`:

1. The `App` scene body is evaluated first, before `applicationWillFinishLaunching`; `NSAppleEventManager.currentAppleEvent` is nil at that point, so a login-item check inside `.defaultLaunchBehavior(...)` always reports a normal launch. Not usable.
2. By `applicationDidFinishLaunching` the windows exist (3 `NSWindow`s in the process), and the launch Apple event is available.
3. A delegate that is an `ObservableObject` with `@Published` does not make the `App` body re-evaluate: `Scene.onChange` never fired. The same delegate as `@Observable` does: `onChange` fired 9 ms after `didFinishLaunching` and the window appeared; closing it and launching the app again (`applicationShouldHandleReopen`) opened it again.

Final shape: `Window(...).defaultLaunchBehavior(.suppressed)` always; `AppDelegate` (`@Observable`) bumps `settingsWindowRequests` in `applicationDidFinishLaunching` (unless launched at login) and in `applicationShouldHandleReopen`; the `App` body's `.onChange` calls `openWindow(id:)` and `NSApp.activate()`.

Not verified: a real login-item launch (needs logout/login). Two reports disagree on whether `SMAppService` launches carry the Apple event at all (sancrisoft/echo#257 says yes, xiufengsun/TokenTracker#1005 says no).

Old `AppDelegate.showSettings()` for the record:

```swift
if settingsWindow == nil {
    let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
    window.title = "Amnezia Split Routes"
    window.styleMask = [.titled, .closable, .miniaturizable]
    window.isReleasedWhenClosed = false
    window.center()
    settingsWindow = window
}
settingsWindow?.makeKeyAndOrderFront(nil)
NSApp.activate()
```

## Addendum: Dock icon while the window is open

`SettingsView` toggles `NSApp.setActivationPolicy` (`.regular` on appear, `.accessory` on disappear). Measured with `lsappinfo front` (System Events' `frontmost` turned out stale after a policy change and is not a usable signal here):

| after `setActivationPolicy(.regular)` | fresh launch | relaunch (reopen) |
| --- | --- | --- |
| `NSApp.activate()` | not front | front |
| `DispatchQueue.main.async { NSApp.activate() }` | not front | front |
| `NSApp.activate(ignoringOtherApps: true)` | front | front |

The cooperative `activate()` (macOS 14+) is refused on a fresh launch of an accessory app; the legacy `activate(ignoringOtherApps:)` is deprecated but works. Two runs each.

Rejected the deprecated call anyway. Further variants, all with `LSUIElement = YES` in Info.plist:

| variant | fresh launch | relaunch |
| --- | --- | --- |
| `.regular` + `activate()` in `applicationDidFinishLaunching` | not front | front |
| `.regular` in `applicationWillFinishLaunching`, no `activate()` | not front | front |

So Launch Services decides at launch time from `LSUIElement` and does not activate the app, whatever the runtime policy. **Final decision:** drop `LSUIElement` from the target. The app launches as a regular app and the system activates it like any other (measured: front after launch and after relaunch, two runs, no `activate()` call at all). `AppDelegate.applicationDidFinishLaunching` switches to `.accessory` when launched as a login item; `SettingsView.onDisappear` switches to `.accessory` when the window closes; `onAppear` switches back to `.regular`.

Cost: on a login-item launch the Dock icon exists until `applicationDidFinishLaunching` runs. Assumption, not measured: roughly 200–300 ms (the earlier log showed about 200 ms between the scene body and `didFinishLaunching`).

## Addendum 2: Settings… from the menu bar (macOS 27.2)

After dropping `LSUIElement` the window still opened behind the app the user was working in (Xcode) when chosen from the menu bar. Variants measured (System Events / screen control click on the status item → Settings…, `lsappinfo front` as the signal):

| Settings… handler / window `onAppear` | front, another app's window active |
| --- | --- |
| `openWindow`; `onAppear`: `.regular` | no |
| `openWindow`; `onAppear`: `.regular` + `activate()` | no |
| `.regular` + `activate()` in the button, then `openWindow` | no |
| `openWindow`; `onAppear`: `.regular`, next turn `activate()` + `makeKeyAndOrderFront` | no |
| `openWindow`; `onAppear`: `activate()` + `makeKeyAndOrderFront`, no policy switch | yes only when the front app had no windows; no under Xcode |
| **`NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, …)`** | **yes**: window front and key, Stage Manager moves the other window aside |

Why: since macOS 14 `NSApp.activate()` is cooperative and the system refuses it while the user works in another app; picking an item in a menu bar extra does not count as working in ours. A launch request through Launch Services is treated as a user launch and the system activates the app itself. That is also how Karabiner-Elements behaves: its menu bar agent launches the separate settings app. We open our own bundle; `applicationShouldHandleReopen` then bumps `settingsWindowRequests` and the `App` opens the window. No deprecated API.

Caveat measured during testing: with two instances of the app running (one from Xcode, one from `dist/`), Launch Services routes the request to whichever instance it registered first, so the other one's window appears. Not an issue with a single installed copy.

## Addendum 3: can the request counter go?

Tried: no `.defaultLaunchBehavior(.suppressed)`, no counter / `onChange` / `openWindow`; the delegate only closes the window and switches to `.accessory` on a login-item launch. Measured on launch via `open`: the process has no window at all. SwiftUI does not present a `Window` scene on its own when a `MenuBarExtra` scene is declared alongside it, so the explicit `openWindow` path, and with it the counter, stays.

**Update 2026-12-16:** `MenuBarExtra` was replaced by an AppKit `NSStatusItem` menu (`StatusMenu.swift`, created by `AppDelegate`). The settings window part of this decision is unchanged; the `Window` scene is now the app's only scene, and `applicationShouldTerminateAfterLastWindowClosed` returns false so closing it does not quit the app.
