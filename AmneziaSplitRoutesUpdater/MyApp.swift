import SwiftUI

@main struct MyApp: App {
    static let settingsWindowID = "settings"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    // The menu bar icon and menu are AppKit (StatusMenu, made by AppDelegate): a system menu with the status and
    // Update block as its first item. This scene is only the settings window.
    var body: some Scene {
        Window("Amnezia Split Routes Updater", id: Self.settingsWindowID) {
            SettingsView()
                .environment(appDelegate.updater)
                // Dock icon only while the window is open.
                .onAppear { NSApp.setActivationPolicy(.regular) }
                .onDisappear { NSApp.setActivationPolicy(.accessory) }
        }
        .windowResizability(.contentMinSize)
        // Default size fits the form with a couple of extra rows; more rows scroll inside.
        .defaultSize(width: 560, height: 520)
        // Never auto-open at launch; AppDelegate asks for the window unless the app was launched at login.
        .defaultLaunchBehavior(.suppressed)
        // The widget's amneziasplitroutes://update link goes to AppDelegate only; it must not open this window.
        .handlesExternalEvents(matching: [])
        .onChange(of: appDelegate.settingsWindowRequests) {
            openWindow(id: Self.settingsWindowID)
        }
    }
}
