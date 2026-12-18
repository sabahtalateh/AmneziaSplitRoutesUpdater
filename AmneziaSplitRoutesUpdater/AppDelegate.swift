import AppKit
import os
import Observation

// Owns the updater and the menu bar menu; decides when the settings window should come to the front (the App scene
// opens it in onChange).
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var settingsWindowRequests = 0
    // One updater for the menu and the settings window, so both show the same state and changes.
    @ObservationIgnored let updater = ListUpdater()
    @ObservationIgnored private var statusMenu: StatusMenu?
    @ObservationIgnored private var autoUpdater: AutoUpdater?
    @ObservationIgnored private var widgetPublisher: WidgetPublisher?
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    // The menu bar icon setting last applied. Compared with this, not with NSStatusItem.isVisible: setting isVisible
    // writes its own autosave key to defaults and posts didChangeNotification before the getter changes, so
    // comparing with the getter recursed until the stack ran out (crash when the toggle was switched).
    @ObservationIgnored private var appliedMenuBarIcon: Bool?
    // A click on the widget's Update Now link sends the app a reopen as well as the URL (order not guaranteed), and
    // the reopen alone would open the settings window. A reopen within widgetClickWindow of the URL is ignored;
    // other reopens open the window after that short wait, so a URL arriving just after can still cancel it.
    @ObservationIgnored private var lastWidgetURLAt: Date?
    @ObservationIgnored private var pendingReopen: DispatchWorkItem?
    static let widgetClickWindow: TimeInterval = 1
    @ObservationIgnored private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AmneziaSplitRoutesUpdater",
                                                 category: "app")

    // The widget's link is handled here rather than by SwiftUI, which answered it by opening the settings window.
    // Registered before launch finishes so a launch by the link is caught too.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    // Normal launch opens the window; a login-item launch, or one by the widget's Update link, stays in the background.
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Xcode previews run the app's entry point in their own process; a menu bar icon from there is a second,
        // broken one (its menu crashed AppKit when opened). Previews show MenuBarView directly.
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        statusMenu = StatusMenu(updater: updater)
        showMenuBarIconIfWanted()
        // The menu bar icon can be switched off in Settings (the widget shows the same status).
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: UserDefaults.standard, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showMenuBarIconIfWanted() }
        }
        // Tests run inside this app (TEST_HOST): no schedule there, or a saved schedule would start a real Update
        // that touches the real AmneziaVPN.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            let autoUpdater = AutoUpdater(updater: updater)
            autoUpdater.start()
            self.autoUpdater = autoUpdater
            let widgetPublisher = WidgetPublisher(updater: updater)
            widgetPublisher.start()
            self.widgetPublisher = widgetPublisher
            listenForWidgetButton()
        }
        // Not a default launch: started to open a URL (the widget's Update link).
        let isDefaultLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        if launchedAsLoginItem || !isDefaultLaunch {
            NSApp.setActivationPolicy(.accessory)
        } else {
            settingsWindowRequests += 1
        }
    }

    // amneziasplitroutes://update: the widget's Update Now button when the app was not running (the intent opens the
    // link to launch it); also works on a running app.
    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text),
              url.scheme == WidgetStatus.urlScheme else { return }
        // The widget's gear: open the window (the reopen that may come with the link opens the same window).
        if url.host() == "settings" {
            log.notice("Widget Settings link received")
            settingsWindowRequests += 1
            return
        }
        guard url.host() == "update" else { return }
        log.notice("Widget Update link received")
        lastWidgetURLAt = Date()
        if pendingReopen != nil { log.notice("Reopen from the widget click ignored") }
        pendingReopen?.cancel()
        pendingReopen = nil
        updateFromWidget()
    }

    // The widget's Update Now button while the app runs: the intent in the widget extension posts a Darwin
    // notification, so the Update starts without the app being activated (a link would bring it to the front and
    // take the desktop out of Show Desktop).
    private func listenForWidgetButton() {
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), observer, { _, observer, _, _, _ in
            guard let observer else { return }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    delegate.log.notice("Widget Update button received")
                    delegate.updateFromWidget()
                }
            }
        }, WidgetStatus.updateNotification as CFString, nil, .deliverImmediately)
    }

    // The same Update as the menu's button.
    private func updateFromWidget() {
        guard !updater.isUpdating else { return }
        Task { await updater.update() }
    }

    private func showMenuBarIconIfWanted() {
        let wanted = AppSettings.showsMenuBarIcon(from: .standard)
        guard let statusMenu, appliedMenuBarIcon != wanted else { return }
        appliedMenuBarIcon = wanted
        statusMenu.isVisible = wanted
    }

    // A menu bar app: closing the settings window leaves it running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // Launching the app again from Finder or Spotlight brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let last = lastWidgetURLAt, Date().timeIntervalSince(last) < Self.widgetClickWindow {
            log.notice("Reopen right after the widget Update link ignored")
            return false
        }
        pendingReopen?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingReopen = nil
            settingsWindowRequests += 1
        }
        pendingReopen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.widgetClickWindow / 3, execute: work)
        return false
    }

    // The launch Apple event carries keyAELaunchedAsLogInItem when the system started the app at login.
    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else {
            return false
        }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
