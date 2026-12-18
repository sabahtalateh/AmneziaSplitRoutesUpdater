import CoreFoundation
import Foundation

// Copies AmneziaVPN's settings into the backup folder, one plist per backup named by its date.
// AmneziaVPN's settings are only read (through cfprefsd, the same path `defaults import` restores through),
// never changed. The sandbox allows the read through the shared-preference read-only exception in the entitlements.
enum AmneziaBackup {
    nonisolated static let domain = "org.amneziavpn.AmneziaVPN"
    static let filePrefix = "AmneziaVPN_"

    enum Result: Equatable {
        case written(URL, Date)
        // Same settings as the newest backup in the folder, so no new file.
        case unchanged(URL, Date)
        // AmneziaVPN has no settings for this user (not installed or never opened).
        case nothingToBackUp(Date)
        case failed(String, Date)

        var date: Date {
            switch self {
            case .written(_, let date), .unchanged(_, let date), .nothingToBackUp(let date), .failed(_, let date): date
            }
        }
    }

    // All of AmneziaVPN's keys for the current user, or nil when it has none. Nonisolated: it touches no app state,
    // and ListUpdater's init uses it as a default argument, which is evaluated outside the main actor.
    nonisolated static func readSettings() -> [String: Any]? {
        let domain = Self.domain as CFString
        guard let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String],
              !keys.isEmpty else { return nil }
        return CFPreferencesCopyMultiple(keys as CFArray, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any]
    }

    // "AmneziaVPN_2026-12-16_15-00-00.plist" in local time: sorts by date, no spaces or colons.
    static func fileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "\(filePrefix)\(formatter.string(from: date)).plist"
    }

    // Newest backup in the folder by file name, if any.
    static func newestBackup(in folder: URL) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names
            .filter { $0.hasPrefix(filePrefix) && $0.hasSuffix(".plist") }
            .max()
            .map { folder.appending(path: $0) }
    }

    // Writes the settings as a binary plist, unless the newest backup already holds the same settings.
    // Returns the new file, or nil when nothing was written. The caller holds the folder's security scope.
    static func write(_ settings: [String: Any], to folder: URL, date: Date) throws -> URL? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let newest = newestBackup(in: folder),
           let existing = NSDictionary(contentsOf: newest),
           existing.isEqual(to: settings) {
            return nil
        }
        let data = try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
        let file = folder.appending(path: fileName(for: date))
        try data.write(to: file, options: .withoutOverwriting)
        return file
    }
}
