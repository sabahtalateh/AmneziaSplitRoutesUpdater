import Foundation

// Keys and defaults for user-editable settings stored in UserDefaults.
enum AppSettings {
    static let sourceURLKey = "sourceURL"
    static let extraSourceURLsKey = "extraSourceURLs"
    // Checkboxes: the primary list's, and one per row of extraSourceURLs / customEntries in the same order.
    // A missing value means checked; unchecked rows take no part in the merge.
    static let sourceURLEnabledKey = "sourceURLEnabled"
    static let extraSourceURLsEnabledKey = "extraSourceURLsEnabled"
    static let customEntriesEnabledKey = "customEntriesEnabled"

    static func sourceURLEnabled(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: sourceURLEnabledKey) as? Bool ?? true
    }

    // One flag per row, true where nothing is stored.
    static func enabledFlags(forKey key: String, count: Int, in defaults: UserDefaults) -> [Bool] {
        let stored = defaults.array(forKey: key) as? [Bool] ?? []
        return (0..<count).map { $0 < stored.count ? stored[$0] : true }
    }

    // The rows of a list whose checkbox is on.
    private static func checkedLines(_ lines: [String], flagsKey: String, in defaults: UserDefaults) -> [String] {
        zip(lines, enabledFlags(forKey: flagsKey, count: lines.count, in: defaults)).filter(\.1).map(\.0)
    }
    static let defaultSourceURL = URL(string: "https://github.com/lib4u/amnezia-tunneling-ru/releases/download/latest/amnezia-ip.json")!

    // Parses one user-entered address; nil when it is not an http(s) URL with a host.
    static func parseURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else {
            return nil
        }
        return url
    }

    // Returns the configured primary URL, the default when unset, nil when the stored string is not an http(s) URL.
    static func sourceURL(from defaults: UserDefaults) -> URL? {
        guard let raw = defaults.string(forKey: sourceURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return defaultSourceURL
        }
        return parseURL(raw)
    }

    // Checked extra addresses as typed, blank rows dropped.
    static func extraSourceStrings(from defaults: UserDefaults) -> [String] {
        checkedLines(defaults.stringArray(forKey: extraSourceURLsKey) ?? [], flagsKey: extraSourceURLsEnabledKey, in: defaults)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    // Checked primary plus checked extra URLs in order (possibly none); throws naming the first checked address
    // that does not parse.
    static func sourceURLs(from defaults: UserDefaults) throws -> [URL] {
        var primaries: [URL] = []
        if sourceURLEnabled(from: defaults) {
            guard let primary = sourceURL(from: defaults) else {
                throw SourceURLError.invalid(defaults.string(forKey: sourceURLKey) ?? "")
            }
            primaries = [primary]
        }
        let extras = try extraSourceStrings(from: defaults).map { raw in
            guard let url = parseURL(raw) else { throw SourceURLError.invalid(raw) }
            return url
        }
        return primaries + extras
    }

    // MARK: Automatic Update

    static let autoUpdateKey = "autoUpdate"
    static let defaultAutoUpdate = AutoUpdateSchedule.every24Hours
    // Time of day for the daily Update, in minutes after midnight.
    static let autoUpdateTimeKey = "autoUpdateTime"
    static let defaultAutoUpdateTime = 9 * 60
    // Start of the last Update, manual or automatic; the schedule counts from it.
    static let lastUpdateStartKey = "lastUpdateStart"

    // Menu bar icon on or off (Settings › Widget); on until switched off.
    static let showsMenuBarIconKey = "showsMenuBarIcon"

    static func showsMenuBarIcon(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: showsMenuBarIconKey) as? Bool ?? true
    }

    static func autoUpdateSchedule(from defaults: UserDefaults) -> AutoUpdateSchedule {
        defaults.string(forKey: autoUpdateKey).flatMap(AutoUpdateSchedule.init(rawValue:)) ?? defaultAutoUpdate
    }

    static func autoUpdateTime(from defaults: UserDefaults) -> Int {
        defaults.object(forKey: autoUpdateTimeKey) as? Int ?? defaultAutoUpdateTime
    }

    static func lastUpdateStart(from defaults: UserDefaults) -> Date? {
        defaults.object(forKey: lastUpdateStartKey) as? Date
    }

    // MARK: Additional Entries

    static let customEntriesKey = "customEntries"

    // An IPv4 address with an optional /0–32 prefix: the same pattern AmneziaVPN uses (NetworkUtilities::ipAddressWithSubnetRegExp).
    nonisolated(unsafe) private static let ipv4WithSubnet = /(?:(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9][0-9]|[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9][0-9]|[0-9])(?:\/(?:[0-9]|[1-2][0-9]|3[0-2]))?/

    // Cleans one typed line the way AmneziaVPN's import does (normalizeHostname + validateHostname):
    // strips the scheme and any path, keeps an IPv4 subnet as is. Nil when AmneziaVPN would reject the line.
    nonisolated static func normalizeEntry(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["https://", "http://", "ftp://"] {
            text = text.replacingOccurrences(of: scheme, with: "", options: .caseInsensitive)
        }
        if text.wholeMatch(of: ipv4WithSubnet) != nil { return text }
        guard let host = text.split(separator: "/").first.map(String.init), !host.isEmpty,
              host.contains("."), !host.contains(where: \.isWhitespace) else {
            return nil
        }
        return host
    }

    // Lines as typed, blank ones included (they are rows the user has not filled in yet).
    static func customEntryLines(from defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: customEntriesKey) ?? []
    }

    // Checked, valid entries in the order typed, cleaned; unchecked, invalid and blank lines are left out.
    static func customEntries(from defaults: UserDefaults) -> [String] {
        // A closure, not the bare function: passing the main-actor function as a value makes it a nonisolated call.
        checkedLines(customEntryLines(from: defaults), flagsKey: customEntriesEnabledKey, in: defaults)
            .compactMap { normalizeEntry($0) }
    }

    // MARK: Backup Folder

    // A security-scoped bookmark: the sandbox only lets the app back into a folder the user picked if it keeps one.
    static let backupFolderBookmarkKey = "backupFolderBookmark"

    // Stores the picked folder, or forgets it when nil (back to the default). The URL must come from a file dialog (user-selected).
    static func setBackupFolder(_ url: URL?, in defaults: UserDefaults) throws {
        try setFolder(url, key: backupFolderBookmarkKey, in: defaults)
    }

    // Stores a picked folder as a security-scoped bookmark under key, or removes it when nil.
    private static func setFolder(_ url: URL?, key: String, in defaults: UserDefaults) throws {
        guard let url else {
            defaults.removeObject(forKey: key)
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: key)
    }

    // The folder stored under key, nil when none is set or the bookmark no longer resolves (folder deleted).
    // A stale bookmark (folder moved or renamed) is refreshed in place.
    private static func chosenFolder(key: String, from defaults: UserDefaults) -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        if isStale {
            try? setFolder(url, key: key, in: defaults)
        }
        return url
    }

    // Used until the user picks another folder: inside the app's own sandbox container, next to the list,
    // so it needs no permission. Nothing creates the folder yet.
    static let defaultBackupFolderName = "Preference Backup"

    static var defaultBackupFolder: URL {
        URL.applicationSupportDirectory.appending(path: defaultBackupFolderName, directoryHint: .isDirectory)
    }

    // The folder to back up into: the one the user picked, otherwise the default.
    static func backupFolder(from defaults: UserDefaults) -> URL {
        chosenBackupFolder(from: defaults) ?? defaultBackupFolder
    }

    // The folder the user picked, nil when none is set or the bookmark no longer resolves (folder deleted).
    // A stale bookmark (folder moved or renamed) is refreshed in place. Callers wrap file access in
    // startAccessingSecurityScopedResource / stopAccessingSecurityScopedResource.
    static func chosenBackupFolder(from defaults: UserDefaults) -> URL? {
        chosenFolder(key: backupFolderBookmarkKey, from: defaults)
    }

    // MARK: Export Folder

    // Where a copy of the merged list is saved after every change, for importing elsewhere (AmneziaVPN on a phone).
    // No folder: no copy. There is no default.
    static let exportFolderBookmarkKey = "exportFolderBookmark"

    static func setExportFolder(_ url: URL?, in defaults: UserDefaults) throws {
        try setFolder(url, key: exportFolderBookmarkKey, in: defaults)
    }

    static func exportFolder(from defaults: UserDefaults) -> URL? {
        chosenFolder(key: exportFolderBookmarkKey, from: defaults)
    }

    enum SourceURLError: LocalizedError {
        case invalid(String)

        var errorDescription: String? {
            switch self {
            case .invalid(let raw): "Source URL is not a valid http(s) address: \(raw)"
            }
        }
    }
}
