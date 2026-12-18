import AppIntents
import AppKit

// The widget's Update Now button. Runs in the widget extension, which cannot update the list itself (its sandbox
// has no access to AmneziaVPN), so it asks the app: a running app gets a Darwin notification and updates in the
// background, without coming to the front or opening a window; an app that is not running is launched with the
// amneziasplitroutes://update link, which starts it in the background and runs the Update.
struct UpdateListIntent: AppIntent {
    static let title: LocalizedStringResource = "Update Split Routes"
    static let description = IntentDescription("Downloads the route lists and writes them to AmneziaVPN.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        if NSRunningApplication.runningApplications(withBundleIdentifier: WidgetStatus.appBundleID).isEmpty {
            NSWorkspace.shared.open(WidgetStatus.updateURL)
        } else {
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFNotificationName(WidgetStatus.updateNotification as CFString),
                                                 nil, nil, true)
        }
        return .result()
    }
}
