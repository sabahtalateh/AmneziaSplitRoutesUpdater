import AppKit
import CoreFoundation

// What Update needs from AmneziaVPN. LiveAmneziaVPN acts on the real app and its settings; tests use a fake.
protocol AmneziaVPNControl: AnyObject {
    // All settings keys of org.amneziavpn.AmneziaVPN, nil when there are none.
    func readSettings() -> [String: Any]?
    // Replaces Conf.ExceptSites only; every other key stays as it is.
    func writeExceptSites(_ sites: [String: [String]]) throws
    var isRunning: Bool { get }
    // Asks AmneziaVPN to quit and waits until it has.
    func quit() async throws
    func launch() async throws
}

enum AmneziaVPNError: LocalizedError {
    case notInstalled
    case quitRefused
    case quitTimedOut(Int)
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "AmneziaVPN is not installed (no app with bundle identifier \(LiveAmneziaVPN.appBundleID))."
        case .quitRefused:
            "macOS did not let this app quit AmneziaVPN. Allow it in System Settings › Privacy & Security › Automation."
        case .quitTimedOut(let seconds):
            "AmneziaVPN did not quit within \(seconds) seconds."
        case .writeFailed:
            "Could not save AmneziaVPN's settings."
        }
    }
}

final class LiveAmneziaVPN: AmneziaVPNControl {
    // The app's own identifier differs from its settings domain (org.amneziavpn.AmneziaVPN, see AmneziaBackup.domain).
    nonisolated static let appBundleID = "com.yourcompany.AmneziaVPN"
    nonisolated static let exceptSitesKey = "Conf.ExceptSites"
    static let quitTimeout = 20

    // Nonisolated so it can be ListUpdater.init's default argument.
    nonisolated init() {}

    func readSettings() -> [String: Any]? {
        AmneziaBackup.readSettings()
    }

    // Through cfprefsd, the same way AmneziaVPN (Qt's QSettings) reads its settings. Allowed by the shared-preference
    // read-write exception for this one domain.
    func writeExceptSites(_ sites: [String: [String]]) throws {
        let domain = AmneziaBackup.domain as CFString
        CFPreferencesSetValue(Self.exceptSitesKey as CFString, sites as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw AmneziaVPNError.writeFailed
        }
    }

    private var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.appBundleID).filter { !$0.isTerminated }
    }

    var isRunning: Bool { !running.isEmpty }

    // terminate() sends the Quit Apple Event; the sandbox allows it through the apple-events exception for
    // AmneziaVPN, and macOS asks the user once (Automation). AmneziaVPN's background service is a separate process
    // and is not touched.
    func quit() async throws {
        let apps = running
        for app in apps {
            guard app.terminate() else { throw AmneziaVPNError.quitRefused }
        }
        let deadline = Date().addingTimeInterval(TimeInterval(Self.quitTimeout))
        while apps.contains(where: { !$0.isTerminated }) {
            guard Date() < deadline else { throw AmneziaVPNError.quitTimedOut(Self.quitTimeout) }
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    func launch() async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.appBundleID) else {
            throw AmneziaVPNError.notInstalled
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
