import Foundation
import os

// Downloads every configured split-tunneling list, merges them with Additional Entries in front and stores the result in Application Support.
@Observable
final class ListUpdater {
    static let fileName = "amnezia-ip.json"
    // The merged download without Additional Entries, kept so an edit of Additional Entries can rebuild the list without a new download.
    static let downloadedFileName = "downloaded.json"
    // What the last Update added to and removed from the saved list, kept so it survives a relaunch.
    static let changesFileName = "changes.json"
    // One unified diff per Update that had a previous list, named by the date of that Update; all are kept.
    static let diffsFolderName = "Diffs"

    // One line of the list: AmneziaVPN's format, {"hostname": "...", "ip": "..."}.
    nonisolated struct Entry: Codable, Hashable, Sendable {
        let hostname: String
        let ip: String
    }

    // Difference between the saved list before and after one Update; entries normalized and sorted.
    nonisolated struct Changes: Codable, Equatable, Sendable {
        let date: Date
        let added: [String]
        let removed: [String]
        // The diff file written for this comparison (in Diffs); optional so older changes.json still loads.
        var diffFileName: String? = nil

        var isEmpty: Bool { added.isEmpty && removed.isEmpty }
    }

    // The step an Update is on, shown on the Update button.
    enum Step: Equatable {
        case downloading(Int, of: Int)
        case merging
        case exporting
        case backingUp
        // Quit, write and open again, when AmneziaVPN was running.
        case restartingAmnezia
        // Write only, when AmneziaVPN was not running.
        case writingAmnezia

        // One short word, so it fits on the button; the system log has the details.
        var title: String {
            switch self {
            case .downloading: "Downloading…"
            case .merging: "Merging…"
            case .exporting: "Exporting…"
            case .backingUp: "Backing Up…"
            case .restartingAmnezia: "Restarting…"
            case .writingAmnezia: "Writing…"
            }
        }
    }

    enum State {
        case idle
        case updating(Step)
        case updated(Date, Int)
        case failed(String)
    }

    enum UpdateError: LocalizedError {
        case badStatus(Int, URL)
        case badFormat(URL)
        case downloadTimedOut(seconds: Int64)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code, let url): "Server returned HTTP \(code) for \(url.absoluteString)"
            case .badFormat(let url): "Not a hostname list: \(url.absoluteString)"
            case .downloadTimedOut(let seconds): "Download took longer than \(seconds) seconds"
            }
        }
    }

    private(set) var state: State = .idle
    // Nil until an Update has had a previous list to compare with.
    private(set) var lastChanges: Changes?
    // Entries in the saved list (Additional Entries included); nil before the first Update.
    private(set) var savedCount: Int?
    // Outcome of the last backup of AmneziaVPN's settings in this run of the app; nil before the first.
    private(set) var lastBackup: AmneziaBackup.Result?
    // What the last Update did to AmneziaVPN; nil when it did not get that far.
    private(set) var lastApply: ApplyResult?
    // Nil: never touch AmneziaVPN (tests that are not about it).
    private let amnezia: AmneziaVPNControl?
    private let session: URLSession
    private let directory: URL
    private let defaults: UserDefaults
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AmneziaSplitRoutesUpdater", category: "update")

    // Session, directory and defaults are injectable so tests can avoid the network, the real container and the real settings.
    // Tests pass a fake AmneziaVPN, or nil, so they never read, change, quit or open the real one.
    init(session: URLSession = .shared, directory: URL = .applicationSupportDirectory, defaults: UserDefaults = .standard,
         amnezia: AmneziaVPNControl? = LiveAmneziaVPN()) {
        self.session = session
        self.directory = directory
        self.defaults = defaults
        self.amnezia = amnezia
        lastChanges = (try? Data(contentsOf: directory.appending(path: Self.changesFileName)))
            .flatMap { try? Self.decoder.decode(Changes.self, from: $0) }
        savedCount = (try? Data(contentsOf: directory.appending(path: Self.fileName)))
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }?.count
    }

    var destination: URL { directory.appending(path: Self.fileName) }
    var downloadedDestination: URL { directory.appending(path: Self.downloadedFileName) }
    var changesDestination: URL { directory.appending(path: Self.changesFileName) }
    var diffsFolder: URL { directory.appending(path: Self.diffsFolderName, directoryHint: .isDirectory) }
    // The diff of the last comparison, if it was written.
    var lastDiffFile: URL? { lastChanges?.diffFileName.map { diffsFolder.appending(path: $0) } }

    var isUpdating: Bool {
        if case .updating = state { return true }
        return false
    }

    // Modification date of the file already on disk, if any.
    var lastUpdate: Date? {
        try? destination.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    enum ApplyResult: Equatable {
        // Conf.ExceptSites replaced with this many entries; whether AmneziaVPN was quit and opened again.
        case applied(Int, restarted: Bool)
        // Conf.ExceptSites already held exactly these entries: AmneziaVPN was not quit.
        case unchanged(Int)
    }

    enum ApplyError: LocalizedError {
        case emptyList
        case noSettings
        case backupFailed(String)
        case notReadBack(expected: Int, found: Int)

        var errorDescription: String? {
            switch self {
            case .emptyList: "The new list is empty; AmneziaVPN was not changed."
            case .noSettings: "AmneziaVPN has no settings yet (open it once); it was not changed."
            case .backupFailed(let message): "Backup failed, so AmneziaVPN was not changed: \(message)"
            case .notReadBack(let expected, let found): "Wrote \(expected) entries to AmneziaVPN but read back \(found)."
            }
        }
    }

    // 1. Downloads all sources and writes the list with Additional Entries added; a failure here leaves files and
    //    AmneziaVPN untouched.
    // 2. Puts the list into AmneziaVPN: backup of its settings (stop if it fails), quit AmneziaVPN, replace
    //    Conf.ExceptSites only, open AmneziaVPN again. Every step goes to update.log.
    // What the panel's status showed when the running Update started. The panel keeps showing it until the Update
    // ends, so the title and counts change only once it is done; progress is on the Update button.
    struct Snapshot {
        let state: State
        let lastUpdate: Date?
        let savedCount: Int?
        let changes: Changes?
        // When it was taken and the schedule's last start then: while an Update runs the menu counts time from
        // these, so "Just Now" and the countdown stay as they were until it ends.
        var takenAt = Date()
        var lastUpdateStart: Date? = nil
    }

    private(set) var beforeUpdate: Snapshot?

    // An Update shows as running for at least this long, so the status glint is seen to sweep even when
    // nothing needed to change.
    var minimumDuration: Duration = .milliseconds(500)
    // Each step stays on the Update button at least this long, so a quick step does not flash by.
    var minimumStepDuration: Duration = .milliseconds(500)
    // Longest the whole download stage (every source) may take; past it the Update fails and nothing is written.
    var downloadTimeout: Duration = .seconds(15)
    private var stepShownAt: ContinuousClock.Instant?

    // Shows step on the Update button once the current one has been up for minimumStepDuration.
    private func show(_ step: Step) async {
        if case .updating(let current) = state, current == step { return }
        await holdCurrentStep()
        state = .updating(step)
        stepShownAt = ContinuousClock.now
    }

    private func holdCurrentStep() async {
        guard let shownAt = stepShownAt else { return }
        let remaining = minimumStepDuration - (ContinuousClock.now - shownAt)
        if remaining > .zero { try? await Task.sleep(for: remaining) }
    }

    func update() async {
        beforeUpdate = Snapshot(state: state, lastUpdate: lastUpdate, savedCount: savedCount, changes: lastChanges,
                                takenAt: Date(), lastUpdateStart: AppSettings.lastUpdateStart(from: defaults))
        stepShownAt = nil
        // The automatic schedule counts from here, failed Updates included (no retry every minute).
        defaults.set(Date(), forKey: AppSettings.lastUpdateStartKey)
        let sourceCount = (try? AppSettings.sourceURLs(from: defaults))?.count ?? 1
        await show(.downloading(1, of: max(1, sourceCount)))
        let clock = ContinuousClock(), started = clock.now
        lastApply = nil
        note("Update started")
        do {
            let urls = try AppSettings.sourceURLs(from: defaults)
            let downloaded = try await withTimeout(downloadTimeout) { [self] in
                var downloaded: [Entry] = []
                for (index, url) in urls.enumerated() {
                    await show(.downloading(index + 1, of: urls.count))
                    let entries = try await fetch(url)
                    note("Downloaded \(entries.count) entries from \(url.absoluteString)")
                    downloaded.append(contentsOf: entries)
                }
                return downloaded
            }
            await show(.merging)
            // Whole seconds: changes.json stores ISO 8601 without fractions, and the menu matches the two dates.
            let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
            let custom = AppSettings.customEntries(from: defaults)
            let previous = previousForComparison()
            // Merging and comparing ~13,000 entries takes a noticeable fraction of a second: done off the main
            // thread so the panel (the status glint) keeps moving.
            let merged = try await Task.detached(priority: .userInitiated) {
                try Self.merge(downloaded: downloaded, custom: custom, previous: previous, date: now)
            }.value
            let list = merged.list
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try merged.downloadedData.write(to: downloadedDestination, options: .atomic)
            try merged.listData.write(to: destination, options: .atomic)
            savedCount = list.count
            // The first Update has nothing to compare with; a previous comparison is kept as it was.
            if var changes = merged.changes, let diff = merged.diff {
                let diffName = Self.diffFileName(for: now)
                try FileManager.default.createDirectory(at: diffsFolder, withIntermediateDirectories: true)
                try Data(diff.utf8).write(to: diffsFolder.appending(path: diffName), options: .atomic)
                changes.diffFileName = diffName
                try Self.encoder.encode(changes).write(to: changesDestination, options: .atomic)
                lastChanges = changes
                note("Changes against the list in AmneziaVPN: +\(changes.added.count) -\(changes.removed.count), diff \(diffName)")
            }
            note("Saved list: \(list.count) entries (\(urls.count) sources plus Additional Entries)")
            if AppSettings.exportFolder(from: defaults) != nil {
                await show(.exporting)
            }
            exportQuietly()
            if let amnezia {
                lastApply = try await apply(list, to: amnezia)
            }
            note("Update finished")
            await holdCurrentStep()
            await waitForMinimumDuration(since: started, clock: clock)
            state = .updated(now, list.count)
        } catch {
            note("Update failed: \(error.localizedDescription)", isError: true)
            await holdCurrentStep()
            await waitForMinimumDuration(since: started, clock: clock)
            state = .failed(error.localizedDescription)
        }
    }

    private func apply(_ list: [Entry], to amnezia: AmneziaVPNControl) async throws -> ApplyResult {
        // An empty list would switch every exception off; that is never what an Update means.
        guard !list.isEmpty else { throw ApplyError.emptyList }
        var sites: [String: [String]] = [:]
        for entry in list where sites[entry.hostname] == nil {
            sites[entry.hostname] = []
        }

        await show(.backingUp)
        switch backUpAmnezia() {
        case .written(let file, _): note("Backup of AmneziaVPN settings written: \(file.lastPathComponent)")
        case .unchanged(let file, _): note("Backup not needed: AmneziaVPN settings unchanged since \(file.lastPathComponent)")
        case .nothingToBackUp: throw ApplyError.noSettings
        case .failed(let message, _): throw ApplyError.backupFailed(message)
        }

        let current = amnezia.readSettings()?[LiveAmneziaVPN.exceptSitesKey] as? [String: Any]
        if let current, Set(current.keys) == Set(sites.keys) {
            note("AmneziaVPN already has these \(sites.count) entries; not restarted")
            return .unchanged(sites.count)
        }

        let wasRunning = amnezia.isRunning
        if wasRunning {
            await show(.restartingAmnezia)
            note("Quitting AmneziaVPN")
            try await amnezia.quit()
            note("AmneziaVPN quit")
        } else {
            note("AmneziaVPN is not running; it will not be opened afterwards")
        }

        if !wasRunning { await show(.writingAmnezia) }
        do {
            try amnezia.writeExceptSites(sites)
            note("Replaced Conf.ExceptSites: \(current?.count ?? 0) entries before, \(sites.count) now")
            let found = (amnezia.readSettings()?[LiveAmneziaVPN.exceptSitesKey] as? [String: Any])?.count ?? 0
            guard found == sites.count else { throw ApplyError.notReadBack(expected: sites.count, found: found) }
            note("Read back \(found) entries")
        } catch {
            // Bring AmneziaVPN back even when the write failed: the user had it running.
            if wasRunning {
                try? await amnezia.launch()
            }
            throw error
        }

        if wasRunning {
            try await amnezia.launch()
            note("AmneziaVPN opened again")
        }
        return .applied(sites.count, restarted: wasRunning)
    }

    // Tests read the step messages here; the app only uses the system log.
    var onLogMessage: ((String) -> Void)?

    // One step of an Update into the macOS log (subsystem = bundle identifier, category "update"). Notice level so
    // the system keeps it on disk; public because the messages are step names, counts, file names and errors,
    // never values from AmneziaVPN's settings.
    private func note(_ message: String, isError: Bool = false) {
        if isError {
            log.error("\(message, privacy: .public)")
        } else {
            log.notice("\(message, privacy: .public)")
        }
        onLogMessage?(message)
    }

    // Copies AmneziaVPN's settings into the backup folder (the chosen one, else the default in the container).
    @discardableResult
    func backUpAmnezia() -> AmneziaBackup.Result {
        let result = makeBackup()
        lastBackup = result
        return result
    }

    private func makeBackup() -> AmneziaBackup.Result {
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        guard let settings = amnezia?.readSettings() else {
            log.info("Backup skipped: AmneziaVPN has no settings")
            return .nothingToBackUp(now)
        }
        let folder = AppSettings.backupFolder(from: defaults)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            if let file = try AmneziaBackup.write(settings, to: folder, date: now) {
                log.info("Backed up AmneziaVPN settings to \(file.path)")
                return .written(file, now)
            } else if let newest = AmneziaBackup.newestBackup(in: folder) {
                return .unchanged(newest, now)
            }
            return .failed("The backup folder could not be read back.", now)
        } catch {
            log.error("Backup failed: \(error.localizedDescription)")
            return .failed(error.localizedDescription, now)
        }
    }

    // Copies the saved list (Additional Entries + downloads, merged) unchanged into the export folder, if one is
    // chosen, as amnezia-ip.json: the same [{"hostname", "ip"}] JSON the sources use, which AmneziaVPN imports.
    // Returns the file written, nil when no folder is chosen or there is no list yet.
    // Set when the last copy into the export folder failed; cleared by the next one that works.
    private(set) var exportError: String?

    // A copy that cannot be written (folder gone, disk unplugged) is reported but does not stop the Update.
    func exportQuietly() {
        do {
            if let file = try exportList() {
                note("Copied the list to \(file.path)")
            }
            exportError = nil
        } catch {
            note("Could not copy the list to the export folder: \(error.localizedDescription)", isError: true)
            exportError = error.localizedDescription
        }
    }

    @discardableResult
    func exportList() throws -> URL? {
        guard let folder = AppSettings.exportFolder(from: defaults),
              let data = try? Data(contentsOf: destination) else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let file = folder.appending(path: Self.fileName)
        try data.write(to: file, options: .atomic)
        return file
    }

    // Applies an edit of Additional Entries to the saved list without downloading: Additional Entries + last download.
    // Before the first download with this version there is no downloaded.json; the list is then left as it is
    // and Additional Entries are added by the next Update.
    func rebuildWithCustomEntries() {
        guard let data = try? Data(contentsOf: downloadedDestination) else { return }
        do {
            let downloaded = try JSONDecoder().decode([Entry].self, from: data)
            let count = try writeList(downloaded: downloaded).count
            exportQuietly()
            log.info("Rebuilt \(self.destination.path) with Additional Entries: \(count) entries")
        } catch {
            log.error("Rebuild with Additional Entries failed: \(error.localizedDescription)")
            state = .failed(error.localizedDescription)
        }
    }

    private func waitForMinimumDuration(since start: ContinuousClock.Instant, clock: ContinuousClock) async {
        let remaining = minimumDuration - (clock.now - start)
        if remaining > .zero { try? await Task.sleep(for: remaining) }
    }

    // What the new list is compared with (the +/− counts, Diff Since Last Update, the diff file): the list AmneziaVPN
    // holds right now (Conf.ExceptSites), since that is what the Update replaces; no such key counts as an empty
    // list, so everything is added. Without AmneziaVPN (amnezia nil, as in most tests) the list this app saved last
    // time; nil before the first Update, when there is nothing to compare with.
    private func previousForComparison() -> [Entry]? {
        if let amnezia {
            let sites = amnezia.readSettings()?[LiveAmneziaVPN.exceptSitesKey] as? [String: Any] ?? [:]
            return sites.keys.map { Entry(hostname: $0, ip: "") }
        }
        return (try? Data(contentsOf: destination)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }
    }

    // Everything the saving step computes, made off the main thread by merge(…).
    nonisolated struct Merged: Sendable {
        let list: [Entry]
        let listData: Data
        let downloadedData: Data
        // nil on the first Update (no previous list).
        let changes: Changes?
        let diff: String?
    }

    // Pure: downloads deduplicated, Additional Entries in front, the whole list deduplicated again, both encoded,
    // and the comparison with the previous saved list when there is one.
    nonisolated static func merge(downloaded: [Entry], custom: [String], previous: [Entry]?, date: Date) throws -> Merged {
        let downloaded = deduplicated(downloaded)
        let list = deduplicated(custom.map { Entry(hostname: $0, ip: "") } + downloaded)
        let old = previous
        return Merged(
            list: list,
            listData: try encode(list),
            downloadedData: try encode(downloaded),
            changes: old.map { changes(from: $0, to: list, date: date) },
            diff: old.map { unifiedDiff(from: $0, to: list, date: date) }
        )
    }

    // Additional Entries first, then the downloaded ones; duplicates dropped across the whole list, the first one kept.
    private func writeList(downloaded: [Entry]) throws -> [Entry] {
        let custom = AppSettings.customEntries(from: defaults).map { Entry(hostname: $0, ip: "") }
        let list = Self.deduplicated(custom + downloaded)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encode(list).write(to: destination, options: .atomic)
        savedCount = list.count
        return list
    }

    // Added and removed entries between two lists. Each hostname is normalized the way AmneziaVPN reads it
    // (scheme and path stripped) and lowercased, so "Example.com/" and "example.com" count as one; results are sorted.
    nonisolated static func changes(from old: [Entry], to new: [Entry], date: Date) -> Changes {
        func keys(_ entries: [Entry]) -> Set<String> {
            Set(entries.map { key(for: $0.hostname) })
        }
        let before = keys(old), after = keys(new)
        let sorted: (Set<String>) -> [String] = { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        return Changes(date: date, added: sorted(after.subtracting(before)), removed: sorted(before.subtracting(after)))
    }

    // Unified diff (zero context) between the two lists as one normalized entry per line, sorted like `changes`.
    // Only lines that changed are written, grouped into hunks with correct line numbers, so diff viewers color it.
    nonisolated static func unifiedDiff(from old: [Entry], to new: [Entry], date: Date) -> String {
        let before = Set(old.map { key(for: $0.hostname) }), after = Set(new.map { key(for: $0.hostname) })
        let union = before.union(after).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var lines = [
            "# AmneziaVPN's list before and the new list after the Update of \(fileDate(date)), one entry per line, normalized and sorted.",
            "--- before",
            "+++ after",
        ]
        var oldLine = 0, newLine = 0, index = 0
        while index < union.count {
            if before.contains(union[index]) && after.contains(union[index]) {
                oldLine += 1; newLine += 1; index += 1
                continue
            }
            var removed: [String] = [], added: [String] = []
            while index < union.count, !(before.contains(union[index]) && after.contains(union[index])) {
                if before.contains(union[index]) { removed.append(union[index]) } else { added.append(union[index]) }
                index += 1
            }
            // An empty side names the line after which the other side's lines go, with a count of 0.
            let oldRange = removed.isEmpty ? "\(oldLine),0" : "\(oldLine + 1),\(removed.count)"
            let newRange = added.isEmpty ? "\(newLine),0" : "\(newLine + 1),\(added.count)"
            lines.append("@@ -\(oldRange) +\(newRange) @@")
            lines += removed.map { "-" + $0 } + added.map { "+" + $0 }
            oldLine += removed.count
            newLine += added.count
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // "2026-12-16_15-00-00.diff": the date of the Update in local time; sorts by date, no spaces or colons.
    nonisolated static func diffFileName(for date: Date) -> String {
        "\(fileDate(date)).diff"
    }

    nonisolated private static func fileDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter.string(from: date)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // Two entries are duplicates when they name the same host as AmneziaVPN reads it: same normalized, lowercased hostname.
    nonisolated private static func deduplicated(_ entries: [Entry]) -> [Entry] {
        var seen: Set<String> = []
        return entries.filter { seen.insert(key(for: $0.hostname)).inserted }
    }

    nonisolated private static func key(for hostname: String) -> String {
        (AppSettings.normalizeEntry(hostname) ?? hostname.trimmingCharacters(in: .whitespaces)).lowercased()
    }

    nonisolated private static func encode(_ entries: [Entry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(entries)
    }

    // Runs work, or throws downloadTimedOut once limit has passed; whichever loses is cancelled (cancelling a
    // URLSession request stops it).
    private func withTimeout<T: Sendable>(_ limit: Duration,
                                          _ work: @escaping @MainActor @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: limit)
                throw UpdateError.downloadTimedOut(seconds: limit.components.seconds)
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    // One source: HTTP 2xx and a JSON array of entries, otherwise an error naming the URL.
    private func fetch(_ url: URL) async throws -> [Entry] {
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(code) else { throw UpdateError.badStatus(code, url) }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { throw UpdateError.badFormat(url) }
        return entries
    }
}

#if DEBUG
// For Xcode previews only: an updater in a temporary folder, never touching AmneziaVPN or the network, put straight
// into a given state.
extension ListUpdater {
    static func preview(state: State = .idle, before: Snapshot? = nil, count: Int? = nil, changes: Changes? = nil) -> ListUpdater {
        let updater = ListUpdater(directory: FileManager.default.temporaryDirectory.appending(path: "ListUpdaterPreview"),
                                  defaults: UserDefaults(suiteName: "ListUpdaterPreview") ?? .standard, amnezia: nil)
        updater.state = state
        updater.beforeUpdate = before
        updater.savedCount = count
        updater.lastChanges = changes
        return updater
    }
}
#endif
