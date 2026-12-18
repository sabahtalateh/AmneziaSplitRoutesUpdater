import AppKit
import Foundation
import Testing
@testable import AmneziaSplitRoutesUpdater

// Serves canned HTTP responses so tests never touch the network.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var statusCode = 200
    nonisolated(unsafe) static var body = Data()
    // Per-URL overrides for multi-source tests; falls back to body / statusCode.
    nonisolated(unsafe) static var bodies: [URL: Data] = [:]
    nonisolated(unsafe) static var statusCodes: [URL: Int] = [:]
    nonisolated(unsafe) static var lastURL: URL?
    nonisolated(unsafe) static var requestedURLs: [URL] = []
    // These URLs never answer (a source that hangs).
    nonisolated(unsafe) static var hanging: Set<URL> = []

    static func reset() {
        hanging = []
        statusCode = 200
        body = Data()
        bodies = [:]
        statusCodes = [:]
        lastURL = nil
        requestedURLs = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        Self.lastURL = url
        Self.requestedURLs.append(url)
        guard !Self.hanging.contains(url) else { return }
        let response = HTTPURLResponse(url: url, statusCode: Self.statusCodes[url] ?? Self.statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.bodies[url] ?? Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// Serialized: MockURLProtocol keeps its canned response in shared static state.
@MainActor
@Suite(.serialized)
struct ListUpdaterTests {
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // Without the minimum Update and step durations, so the suite runs fast; timing tests leave them on.
    private func fast(_ updater: ListUpdater) -> ListUpdater {
        updater.minimumDuration = .zero
        updater.minimumStepDuration = .zero
        return updater
    }

    private func mockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func list(_ hosts: String...) -> Data {
        Data(hosts.map { #"{"hostname":"\#($0)","ip":""}"# }.joined(separator: ",").utf8).withArrayBrackets
    }

    private func hostnames(at url: URL) throws -> [String] {
        try JSONDecoder().decode([ListUpdater.Entry].self, from: Data(contentsOf: url)).map(\.hostname)
    }

    // Fresh UserDefaults suite per test so settings never leak between tests or into the app.
    private func makeDefaults() throws -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultSourceURLIsUsedWhenUnset() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))
        await updater.update()

        #expect(MockURLProtocol.lastURL == AppSettings.defaultSourceURL)
    }

    @Test func configuredSourceURLIsUsed() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set("https://example.com/custom.json", forKey: AppSettings.sourceURLKey)
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        #expect(MockURLProtocol.lastURL?.absoluteString == "https://example.com/custom.json")
    }

    @Test(arguments: ["not a url", "ftp://example.com/list.json", "https://"])
    func invalidSourceURLFailsWithoutRequest(raw: String) async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(raw, forKey: AppSettings.sourceURLKey)
        MockURLProtocol.reset()

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed for \(raw), got \(updater.state)")
            return
        }
        #expect(message.contains("Source URL"))
        #expect(MockURLProtocol.lastURL == nil)
        #expect(!FileManager.default.fileExists(atPath: updater.destination.path))
    }

    @Test func successWritesFileAndReportsCount() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("example.com", "example.org")

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))
        await updater.update()

        guard case .updated(_, let count) = updater.state else {
            Issue.record("Expected .updated, got \(updater.state)")
            return
        }
        #expect(count == 2)
        #expect(try hostnames(at: updater.destination) == ["example.com", "example.org"])
        #expect(updater.lastUpdate != nil)
    }

    @Test func extraSourcesAreMergedWithoutDuplicates() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        let extra1 = URL(string: "https://example.com/one.json")!
        let extra2 = URL(string: "https://example.com/two.json")!
        defaults.set([extra1.absoluteString, " ", extra2.absoluteString], forKey: AppSettings.extraSourceURLsKey)
        MockURLProtocol.reset()
        MockURLProtocol.bodies = [
            AppSettings.defaultSourceURL: list("a.com", "b.com"),
            extra1: list("b.com", "c.com"),
            extra2: list("a.com", "d.com"),
        ]

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        guard case .updated(_, let count) = updater.state else {
            Issue.record("Expected .updated, got \(updater.state)")
            return
        }
        #expect(count == 4)
        #expect(try hostnames(at: updater.destination) == ["a.com", "b.com", "c.com", "d.com"])
        #expect(MockURLProtocol.requestedURLs == [AppSettings.defaultSourceURL, extra1, extra2])
    }

    @Test func failingExtraSourceKeepsOldFile() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        let extra = URL(string: "https://example.com/broken.json")!
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        defaults.set([extra.absoluteString], forKey: AppSettings.extraSourceURLsKey)
        MockURLProtocol.statusCodes = [extra: 500]
        await updater.update()

        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed, got \(updater.state)")
            return
        }
        #expect(message.contains("500"))
        #expect(message.contains(extra.absoluteString))
        #expect(try hostnames(at: updater.destination) == ["a.com"])
    }

    @Test func nonListPayloadFailsNamingTheSource() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = Data("<html>".utf8)

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))
        await updater.update()

        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed, got \(updater.state)")
            return
        }
        #expect(message.contains("Not a hostname list"))
        #expect(!FileManager.default.fileExists(atPath: updater.destination.path))
    }

    @Test func invalidExtraSourceFailsWithoutRequest() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(["ftp://example.com/x"], forKey: AppSettings.extraSourceURLsKey)
        MockURLProtocol.reset()

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed, got \(updater.state)")
            return
        }
        #expect(message.contains("ftp://example.com/x"))
        #expect(MockURLProtocol.requestedURLs.isEmpty)
    }

    @Test func secondUpdateReplacesExistingFile() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))

        MockURLProtocol.reset()
        MockURLProtocol.body = list("old.com")
        await updater.update()
        MockURLProtocol.body = list("new.com")
        await updater.update()

        #expect(try hostnames(at: updater.destination) == ["new.com"])
    }

    @Test func httpErrorFailsAndWritesNothing() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.statusCode = 404
        MockURLProtocol.body = Data("Not Found".utf8)

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))
        await updater.update()

        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed, got \(updater.state)")
            return
        }
        #expect(message.contains("404"))
        #expect(!FileManager.default.fileExists(atPath: updater.destination.path))
        #expect(updater.lastUpdate == nil)
    }

    // MARK: Checkboxes

    @Test func uncheckedListsAreNotDownloaded() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        let extra1 = URL(string: "https://example.com/one.json")!, extra2 = URL(string: "https://example.com/two.json")!
        MockURLProtocol.bodies = [extra1: list("one.com"), extra2: list("two.com")]
        let defaults = try makeDefaults()
        defaults.set([extra1.absoluteString, extra2.absoluteString], forKey: AppSettings.extraSourceURLsKey)
        // Nothing stored: everything checked.
        #expect(try AppSettings.sourceURLs(from: defaults).count == 3)
        // Primary and the first extra unchecked; flags for rows past the stored ones count as checked.
        defaults.set(false, forKey: AppSettings.sourceURLEnabledKey)
        defaults.set([false], forKey: AppSettings.extraSourceURLsEnabledKey)
        #expect(try AppSettings.sourceURLs(from: defaults) == [extra2])
        // An unchecked bad primary does not stop the Update.
        defaults.set("not a url", forKey: AppSettings.sourceURLKey)

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()
        #expect(MockURLProtocol.requestedURLs == [extra2])
        #expect(try hostnames(at: updater.destination) == ["two.com"])
    }

    @Test func uncheckedEntriesAreLeftOut() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        defaults.set(["mine.ru", "off.ru", "also.ru"], forKey: AppSettings.customEntriesKey)
        defaults.set([true, false], forKey: AppSettings.customEntriesEnabledKey)
        #expect(AppSettings.customEntries(from: defaults) == ["mine.ru", "also.ru"])

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()
        #expect(try hostnames(at: updater.destination) == ["mine.ru", "also.ru", "a.com"])

        // Unchecking a list leaves only the entries; with every list unchecked nothing is requested.
        defaults.set(false, forKey: AppSettings.sourceURLEnabledKey)
        MockURLProtocol.requestedURLs = []
        await updater.update()
        #expect(MockURLProtocol.requestedURLs.isEmpty)
        #expect(try hostnames(at: updater.destination) == ["mine.ru", "also.ru"])
    }

    @Test func editableLinesKeepTheirCheckboxes() {
        var lines = [EditableLine](texts: ["a", "b", "c"], enabled: [true, false])
        #expect(lines.enabledFlags == [true, false, true])
        lines.setEnabled(true, of: lines[1].id)
        let gone = UUID()
        lines.setEnabled(false, of: gone)
        #expect(lines.enabledFlags == [true, true, true])
        #expect(lines.isEnabled(gone))
    }

    // MARK: Automatic Update

    @Test func scheduleGivesTheNextRun() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Bangkok"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let now = at(16, 10)
        #expect(AutoUpdateSchedule.off.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == nil)
        // Every N hours: the next whole hour that is a multiple of N on the clock, after the last Update or now.
        #expect(AutoUpdateSchedule.hourly.nextRun(lastRun: nil, now: now, timeOfDay: 540, calendar: calendar) == at(16, 11))
        #expect(AutoUpdateSchedule.hourly.nextRun(lastRun: at(16, 9, 30), now: now, timeOfDay: 540, calendar: calendar) == at(16, 10))
        #expect(AutoUpdateSchedule.every2Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 10))
        #expect(AutoUpdateSchedule.every2Hours.nextRun(lastRun: at(16, 10), now: now, timeOfDay: 540, calendar: calendar) == at(16, 12))
        #expect(AutoUpdateSchedule.every3Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 12))
        #expect(AutoUpdateSchedule.every4Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 12))
        #expect(AutoUpdateSchedule.every6Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 12))
        #expect(AutoUpdateSchedule.every6Hours.nextRun(lastRun: at(16, 19), now: now, timeOfDay: 540, calendar: calendar) == at(17, 0))
        #expect(AutoUpdateSchedule.every8Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 16))
        #expect(AutoUpdateSchedule.every12Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(16, 12))
        #expect(AutoUpdateSchedule.every12Hours.nextRun(lastRun: at(16, 12), now: now, timeOfDay: 540, calendar: calendar) == at(17, 0))
        #expect(AutoUpdateSchedule.every24Hours.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(17, 0))
        #expect(AutoUpdateSchedule.every24Hours.nextRun(lastRun: at(15, 23, 59), now: now, timeOfDay: 540, calendar: calendar) == at(16, 0))
        // Missed while asleep: due already.
        let missedHour = try #require(AutoUpdateSchedule.every2Hours.nextRun(lastRun: at(16, 5), now: now, timeOfDay: 540, calendar: calendar))
        #expect(missedHour == at(16, 6) && missedHour <= now)
        // Daily at 9:00: after an Update today at 9:00 or later, tomorrow; none yet, the next 9:00 from now.
        #expect(AutoUpdateSchedule.daily.nextRun(lastRun: at(16, 9), now: now, timeOfDay: 540, calendar: calendar) == at(17, 9))
        #expect(AutoUpdateSchedule.daily.nextRun(lastRun: nil, now: now, timeOfDay: 540, calendar: calendar) == at(17, 9))
        #expect(AutoUpdateSchedule.daily.nextRun(lastRun: nil, now: now, timeOfDay: 14 * 60 + 15, calendar: calendar) == at(16, 14, 15))
        // Missed (the Mac slept through 9:00): due already, so it runs at once.
        let missed = try #require(AutoUpdateSchedule.daily.nextRun(lastRun: at(15, 9), now: now, timeOfDay: 540, calendar: calendar))
        #expect(missed <= now)
    }

    @Test func menuCountsDownToTheNextAutomaticUpdate() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(MenuBarView.timeLeft(until: now.addingTimeInterval(2 * 3600 + 15 * 60), now: now) == "2h 15m")
        #expect(MenuBarView.timeLeft(until: now.addingTimeInterval(3 * 3600), now: now) == "3h")
        #expect(MenuBarView.timeLeft(until: now.addingTimeInterval(44 * 60 + 10), now: now) == "45m")
        #expect(MenuBarView.timeLeft(until: now.addingTimeInterval(-30), now: now) == "1m")
        #expect(NSImage(systemSymbolName: MenuBarView.nextUpdateSymbol, accessibilityDescription: nil) != nil)
        #expect(NSImage(systemSymbolName: MenuBarView.hostsSymbol, accessibilityDescription: nil) != nil)
    }

    @Test func scheduleSaysWhenItRuns() {
        #expect(AutoUpdateSchedule.off.runTimes(timeOfDay: 540) == "Updates only when you click Update.")
        #expect(AutoUpdateSchedule.hourly.runTimes(timeOfDay: 540) == "At the start of every hour.")
        #expect(AutoUpdateSchedule.every2Hours.runTimes(timeOfDay: 540)
                == "At 00:00, 02:00, 04:00, 06:00, 08:00, 10:00, 12:00, 14:00, 16:00, 18:00, 20:00, 22:00.")
        #expect(AutoUpdateSchedule.every3Hours.runTimes(timeOfDay: 540) == "At 00:00, 03:00, 06:00, 09:00, 12:00, 15:00, 18:00, 21:00.")
        #expect(AutoUpdateSchedule.every4Hours.runTimes(timeOfDay: 540) == "At 00:00, 04:00, 08:00, 12:00, 16:00, 20:00.")
        #expect(AutoUpdateSchedule.every6Hours.runTimes(timeOfDay: 540) == "At 00:00, 06:00, 12:00, 18:00.")
        #expect(AutoUpdateSchedule.every8Hours.runTimes(timeOfDay: 540) == "At 00:00, 08:00, 16:00.")
        #expect(AutoUpdateSchedule.every12Hours.runTimes(timeOfDay: 540) == "At 00:00, 12:00.")
        #expect(AutoUpdateSchedule.every24Hours.runTimes(timeOfDay: 540) == "At 00:00.")
        #expect(AutoUpdateSchedule.daily.runTimes(timeOfDay: 9 * 60 + 5) == "Every day at 09:05.")
    }

    @Test func scheduleSettingsHaveDefaults() throws {
        let defaults = try makeDefaults()
        #expect(AppSettings.autoUpdateSchedule(from: defaults) == .every24Hours)
        #expect(AppSettings.autoUpdateTime(from: defaults) == 9 * 60)
        defaults.set("every2Hours", forKey: AppSettings.autoUpdateKey)
        defaults.set(13 * 60 + 5, forKey: AppSettings.autoUpdateTimeKey)
        #expect(AppSettings.autoUpdateSchedule(from: defaults) == .every2Hours)
        #expect(AppSettings.autoUpdateTime(from: defaults) == 13 * 60 + 5)
        defaults.set("weekly", forKey: AppSettings.autoUpdateKey)
        #expect(AppSettings.autoUpdateSchedule(from: defaults) == .every24Hours)
    }

    @Test func autoUpdaterRunsOnlyWhenDue() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        let auto = AutoUpdater(updater: updater, defaults: defaults)

        // Off: nothing.
        defaults.set(AutoUpdateSchedule.off.rawValue, forKey: AppSettings.autoUpdateKey)
        #expect(auto.check() == nil)
        // The default, every 24 hours, never updated: waits for the next 0:00.
        defaults.removeObject(forKey: AppSettings.autoUpdateKey)
        #expect(auto.check() == nil)
        #expect(MockURLProtocol.requestedURLs.isEmpty)

        // Every hour, last Update two hours ago: due (a missed hour), runs, and the start is recorded.
        defaults.set(AutoUpdateSchedule.hourly.rawValue, forKey: AppSettings.autoUpdateKey)
        defaults.set(Date().addingTimeInterval(-2 * 3600), forKey: AppSettings.lastUpdateStartKey)
        let task = try #require(auto.check())
        await task.value
        #expect(MockURLProtocol.requestedURLs.count == 1)
        let started = try #require(AppSettings.lastUpdateStart(from: defaults))
        let nextHour = try #require(AutoUpdateSchedule.hourly.nextRun(lastRun: started, now: started, timeOfDay: 0))

        // Not due again until the next whole hour.
        #expect(auto.check(now: nextHour.addingTimeInterval(-1)) == nil)
        let again = try #require(auto.check(now: nextHour))
        await again.value
        #expect(MockURLProtocol.requestedURLs.count == 2)
    }

    @Test func snapshotKeepsTheClockOfTheUpdateStart() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        let earlier = Date(timeIntervalSince1970: 1_000_000)
        defaults.set(earlier, forKey: AppSettings.lastUpdateStartKey)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        let before = Date()
        await updater.update()
        let snapshot = try #require(updater.beforeUpdate)
        #expect(snapshot.lastUpdateStart == earlier)
        #expect(snapshot.takenAt >= before.addingTimeInterval(-1) && snapshot.takenAt <= Date())
    }

    @Test func manualUpdateRecordsItsStart() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.statusCode = 500
        let defaults = try makeDefaults()
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        let before = Date()
        await updater.update()
        // Failed Updates count too, so a broken source is not retried every minute.
        let started = try #require(AppSettings.lastUpdateStart(from: defaults))
        #expect(started >= before.addingTimeInterval(-1))
    }

    @Test func downloadThatTakesTooLongFailsAndWritesNothing() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        let defaults = try makeDefaults()
        let url = try #require(try AppSettings.sourceURLs(from: defaults).first)
        MockURLProtocol.hanging = [url]

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        #expect(updater.downloadTimeout == .seconds(15))
        updater.downloadTimeout = .milliseconds(300)
        let clock = ContinuousClock(), started = clock.now
        await updater.update()

        #expect(clock.now - started < .seconds(5))
        guard case .failed(let message) = updater.state else {
            Issue.record("Expected .failed, got \(updater.state)")
            return
        }
        #expect(message.contains("took longer"))
        #expect(!FileManager.default.fileExists(atPath: updater.destination.path))
    }

    // MARK: Additional Entries

    @Test(arguments: [
        ("example.ru", "example.ru"),
        ("  https://Example.ru/path?q=1 ", "Example.ru"),
        ("http://sub.example.com", "sub.example.com"),
        ("10.0.0.1", "10.0.0.1"),
        ("10.0.0.0/8", "10.0.0.0/8"),
        ("ftp://192.168.1.0/24", "192.168.1.0/24"),
    ])
    func validEntryIsCleaned(raw: String, expected: String) {
        #expect(AppSettings.normalizeEntry(raw) == expected)
    }

    @Test(arguments: ["", "   ", "localhost", "https://", "exa mple.ru", "2001:db8::/32"])
    func invalidEntryIsRejected(raw: String) {
        #expect(AppSettings.normalizeEntry(raw) == nil)
    }

    @Test func customEntriesComeFirstWithoutDuplicates() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(["mine.ru", "", "b.com", "not valid", "https://10.1.0.0/16"], forKey: AppSettings.customEntriesKey)
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        guard case .updated(_, let count) = updater.state else {
            Issue.record("Expected .updated, got \(updater.state)")
            return
        }
        #expect(count == 4)
        #expect(try hostnames(at: updater.destination) == ["mine.ru", "b.com", "10.1.0.0/16", "a.com"])
        #expect(try hostnames(at: updater.downloadedDestination) == ["a.com", "b.com"])
    }

    @Test func duplicatesAreFoundAcrossSpellings() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(["Example.com", "https://mine.ru/page"], forKey: AppSettings.customEntriesKey)
        MockURLProtocol.reset()
        MockURLProtocol.body = list("example.com", "mine.ru", "other.com", "OTHER.com")

        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()

        #expect(try hostnames(at: updater.destination) == ["Example.com", "mine.ru", "other.com"])
    }

    @Test func editingCustomEntriesRebuildsWithoutDownload() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(["old.ru"], forKey: AppSettings.customEntriesKey)
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        await updater.update()
        MockURLProtocol.requestedURLs = []

        defaults.set(["new.ru"], forKey: AppSettings.customEntriesKey)
        updater.rebuildWithCustomEntries()

        #expect(try hostnames(at: updater.destination) == ["new.ru", "a.com"])
        #expect(MockURLProtocol.requestedURLs.isEmpty)
    }

    @Test func rebuildBeforeFirstDownloadLeavesListUntouched() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        defaults.set(["mine.ru"], forKey: AppSettings.customEntriesKey)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        // A list saved by an older version, which kept no downloaded.json.
        try list("old.com").write(to: updater.destination)

        updater.rebuildWithCustomEntries()

        #expect(try hostnames(at: updater.destination) == ["old.com"])
    }

    // MARK: Editable rows in Settings

    // The crash: removing a just-added row whose field has the cursor; the field then commits its text
    // for a row that is no longer in the array.
    @Test func lateEditOfRemovedRowIsIgnored() {
        var lines = [EditableLine](texts: ["a.com"])
        lines.append(EditableLine(""))
        let added = lines[1].id
        lines.setText("new.r", of: added)
        lines.remove(id: added)
        lines.setText("new.ru", of: added)
        #expect(lines.texts == ["a.com"])
        #expect(lines.text(of: added) == "")
    }

    @Test func editsGoToTheRightRowAfterAnEarlierRowIsRemoved() {
        var lines = [EditableLine](texts: ["a.com", "b.com", "c.com"])
        let last = lines[2].id
        lines.remove(id: lines[0].id)
        lines.setText("d.com", of: last)
        #expect(lines.texts == ["b.com", "d.com"])
    }

    // MARK: Diff Since Last Update

    @Test func changesAreNormalizedAndSorted() {
        let entry = { (host: String) in ListUpdater.Entry(hostname: host, ip: "") }
        let changes = ListUpdater.changes(
            from: [entry("b.com"), entry("https://A.com/path"), entry("10.0.0.0/8")],
            to: [entry("a.com"), entry("c.com"), entry("2.2.2.0/24")],
            date: Date())

        #expect(changes.added == ["2.2.2.0/24", "c.com"])
        #expect(changes.removed == ["10.0.0.0/8", "b.com"])
    }

    @Test func unifiedDiffHasHunksWithLineNumbers() {
        func entries(_ hosts: [String]) -> [ListUpdater.Entry] { hosts.map { ListUpdater.Entry(hostname: $0, ip: "") } }
        let diff = ListUpdater.unifiedDiff(
            from: entries(["a.com", "b.com", "d.com"]),
            to: entries(["a.com", "c.com", "d.com", "e.com"]),
            date: Date(timeIntervalSince1970: 3600))
        let lines = diff.split(separator: "\n").map(String.init)
        #expect(Array(lines.dropFirst(3)) == [
            "@@ -2,1 +2,1 @@", "-b.com", "+c.com",
            "@@ -3,0 +4,1 @@", "+e.com",
        ])
        #expect(lines[0].hasPrefix("# "))
        #expect(lines[1] == "--- before" && lines[2] == "+++ after")
    }

    @Test func diffFileIsNamedByUpdateDate() {
        let name = ListUpdater.diffFileName(for: Date(timeIntervalSince1970: 86_400 * 2))
        #expect(name.wholeMatch(of: /1970-01-0[23]_\d\d-\d\d-\d\d\.diff/) != nil)
    }

    @Test func secondUpdateRecordsChangesAndTheyPersist() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))

        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        await updater.update()
        #expect(updater.lastChanges == nil)
        #expect(!FileManager.default.fileExists(atPath: updater.changesDestination.path))

        MockURLProtocol.body = list("b.com", "c.com")
        await updater.update()
        let changes = try #require(updater.lastChanges)
        #expect(changes.added == ["c.com"])
        #expect(changes.removed == ["a.com"])
        let file = try #require(updater.lastDiffFile)
        #expect(file.deletingLastPathComponent().lastPathComponent == "Diffs")
        let diff = try String(contentsOf: file, encoding: .utf8)
        #expect(diff.contains("\n-a.com\n") && diff.contains("\n+c.com\n"))

        let reopened = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        #expect(reopened.lastChanges == changes)
    }

    @Test func failedUpdateKeepsPreviousChanges() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil))
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        await updater.update()
        MockURLProtocol.body = list("b.com")
        await updater.update()
        let before = try #require(updater.lastChanges)

        MockURLProtocol.statusCode = 500
        await updater.update()

        #expect(updater.lastChanges == before)
    }

    // MARK: Backup Folder

    @Test func backupFolderIsStoredAndResetToDefault() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try makeDefaults()
        #expect(AppSettings.chosenBackupFolder(from: defaults) == nil)
        #expect(AppSettings.backupFolder(from: defaults) == AppSettings.defaultBackupFolder)

        try AppSettings.setBackupFolder(dir, in: defaults)
        let stored = try #require(AppSettings.chosenBackupFolder(from: defaults))
        #expect(stored.standardizedFileURL.resolvingSymlinksInPath().path == dir.standardizedFileURL.resolvingSymlinksInPath().path)
        #expect(AppSettings.backupFolder(from: defaults) == stored)

        try AppSettings.setBackupFolder(nil, in: defaults)
        #expect(AppSettings.backupFolder(from: defaults) == AppSettings.defaultBackupFolder)
    }

    @Test func backupIsWrittenWithDateAndSkippedWhenUnchanged() throws {
        let folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings: [String: Any] = ["Conf.routeMode": 2, "Conf.ExceptSites": ["a.com": [String]()]]
        let first = try #require(try AmneziaBackup.write(settings, to: folder, date: Date(timeIntervalSince1970: 0)))
        #expect(first.lastPathComponent.wholeMatch(of: /AmneziaVPN_19\d\d-\d\d-\d\d_\d\d-\d\d-\d\d\.plist/) != nil)
        #expect(NSDictionary(contentsOf: first)?.isEqual(to: settings) == true)

        #expect(try AmneziaBackup.write(settings, to: folder, date: Date(timeIntervalSince1970: 60)) == nil)

        var changed = settings
        changed["Conf.routeMode"] = 1
        let second = try #require(try AmneziaBackup.write(changed, to: folder, date: Date(timeIntervalSince1970: 120)))
        #expect(AmneziaBackup.newestBackup(in: folder) == second)
    }

    // MARK: Writing the list into AmneziaVPN (fake AmneziaVPN, never the real one)

    // Runs one Update against a fake AmneziaVPN with the backup going to a temporary folder.
    private func runUpdate(_ fake: FakeAmneziaVPN, body: Data, status: Int = 200,
                           check: (ListUpdater, URL, [String]) throws -> Void) async throws {
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = body
        MockURLProtocol.statusCode = status
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        var messages: [String] = []
        updater.onLogMessage = { messages.append($0) }
        await updater.update()
        try check(updater, folder, messages)
    }

    @Test func updateBacksUpQuitsWritesAndReopens() async throws {
        let fake = FakeAmneziaVPN(settings: [
            "Conf.ExceptSites": ["old.com": [String]()],
            "Conf.routeMode": 2,
            "Servers/serversList": "SECRET-SERVER-VALUE",
        ])
        try await runUpdate(fake, body: list("a.com", "10.0.0.0/8")) { updater, folder, messages in
            #expect(fake.calls == ["quit", "write", "launch"])
            let sites = fake.settings["Conf.ExceptSites"] as? [String: [String]]
            #expect(sites == ["a.com": [], "10.0.0.0/8": []])
            #expect(fake.settings["Conf.routeMode"] as? Int == 2)
            #expect(fake.settings["Servers/serversList"] as? String == "SECRET-SERVER-VALUE")
            #expect(updater.lastApply == .applied(2, restarted: true))
            guard case .updated = updater.state else { Issue.record("state \(updater.state)"); return }
            // The backup holds the settings from before the change.
            let backup = try #require(AmneziaBackup.newestBackup(in: folder))
            let saved = try #require(NSDictionary(contentsOf: backup) as? [String: Any])
            #expect((saved["Conf.ExceptSites"] as? [String: Any])?.keys.sorted() == ["old.com"])
            // The system log gets the steps and never settings values.
            let text = messages.joined(separator: "\n")
            for step in ["Update started", "Backup of AmneziaVPN settings written", "Quitting AmneziaVPN",
                         "Replaced Conf.ExceptSites: 1 entries before, 2 now", "AmneziaVPN opened again", "Update finished"] {
                #expect(text.contains(step), "missing: \(step)")
            }
            #expect(!text.contains("SECRET"))
            #expect(!text.contains("old.com"))
        }
    }

    @Test func updateButtonShowsEachStep() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        var shown: [String] = []
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        fake.onCall = { _ in
            if case .updating(let step) = updater.state { shown.append(step.title) }
        }
        let task = Task { await updater.update() }
        // Right after starting, before the download answers, the button shows the download step.
        await Task.yield()
        if case .updating(let step) = updater.state { shown.insert(step.title, at: 0) }
        await task.value
        #expect(shown == ["Downloading…", "Restarting…", "Restarting…", "Restarting…"])
        #expect(!updater.isUpdating)
    }

    @Test func statusShowsTimeSinceUpdate() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let ago = { (seconds: TimeInterval) in MenuBarView.timeAgo(now.addingTimeInterval(-seconds), now: now) }
        #expect(ago(10) == "Just Now")
        #expect(ago(60) == "1 Minute Ago")
        #expect(ago(59 * 60 + 59) == "59 Minutes Ago")
        #expect(ago(60 * 60) == "1 Hour Ago")
        #expect(ago(5 * 3600 + 1800) == "5 Hours Ago")
        #expect(ago(24 * 3600 - 1) == "23 Hours Ago")
        #expect(ago(24 * 3600) == "More Than 24 Hours Ago")
        #expect(ago(10 * 24 * 3600) == "More Than 24 Hours Ago")
        #expect(ago(-30) == "Just Now")
    }

    // Everything is downloaded and merged before AmneziaVPN is stopped.
    @Test func amneziaIsStoppedOnlyAfterAllListsAreDownloadedAndMerged() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        let extra = URL(string: "https://example.com/extra.json")!
        MockURLProtocol.reset()
        MockURLProtocol.bodies[AppSettings.defaultSourceURL] = list("a.com")
        MockURLProtocol.bodies[extra] = list("b.com")
        let defaults = try makeDefaults()
        defaults.set([extra.absoluteString], forKey: AppSettings.extraSourceURLsKey)
        try AppSettings.setBackupFolder(folder, in: defaults)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        var requestsAtQuit = 0
        var savedAtQuit: [String] = []
        fake.onCall = { call in
            guard call == "quit" else { return }
            requestsAtQuit = MockURLProtocol.requestedURLs.count
            savedAtQuit = (try? hostnames(at: updater.destination)) ?? []
        }
        await updater.update()
        #expect(requestsAtQuit == 2)
        #expect(savedAtQuit == ["a.com", "b.com"])
        #expect(fake.calls == ["quit", "write", "launch"])
    }

    @Test func mergedListIsCopiedToExportFolderOnlyWhenChosen() async throws {
        let dir = try makeTempDirectory(), out = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: out) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        let defaults = try makeDefaults()
        defaults.set(["mine.ru", "a.com"], forKey: AppSettings.customEntriesKey)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        let file = out.appending(path: ListUpdater.fileName)

        // No folder chosen: nothing is copied.
        await updater.update()
        #expect(!FileManager.default.fileExists(atPath: file.path))

        try AppSettings.setExportFolder(out, in: defaults)
        await updater.update()
        #expect(try hostnames(at: file) == ["mine.ru", "a.com", "b.com"])
        #expect(try Data(contentsOf: file) == Data(contentsOf: updater.destination))

        // Editing Additional Entries updates the copy too.
        defaults.set(["new.ru"], forKey: AppSettings.customEntriesKey)
        updater.rebuildWithCustomEntries()
        #expect(try hostnames(at: file) == ["new.ru", "a.com", "b.com"])

        // Don't Save: later changes are not copied; the file already there stays.
        try AppSettings.setExportFolder(nil, in: defaults)
        #expect(AppSettings.exportFolder(from: defaults) == nil)
        defaults.set([String](), forKey: AppSettings.customEntriesKey)
        updater.rebuildWithCustomEntries()
        #expect(try hostnames(at: file) == ["new.ru", "a.com", "b.com"])
        #expect(try updater.exportList() == nil)
    }

    @Test func statusDetailLineShowsCountsAndChanges() {
        let changes = ListUpdater.Changes(date: Date(), added: ["a.com", "b.com"], removed: ["c.com"])
        #expect(MenuBarView.detail(count: nil, changes: changes) == nil)
        #expect(MenuBarView.detail(count: 13133, changes: nil) == "13133")
        #expect(MenuBarView.detail(count: 1, changes: nil) == "1")
        #expect(MenuBarView.detail(count: 13133, changes: changes) == "13133 (+2; −1)")
        #expect(MenuBarView.detail(count: 5, changes: ListUpdater.Changes(date: Date(), added: [], removed: [])) == "5")
        #expect(MenuBarView.detail(count: 5, changes: ListUpdater.Changes(date: Date(), added: ["a.com"], removed: [])) == "5 (+1)")
        #expect(MenuBarView.detail(count: 5, changes: ListUpdater.Changes(date: Date(), added: [], removed: ["a.com", "b.com"])) == "5 (−2)")
    }

    @Test func savedCountFollowsTheSavedList() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        let defaults = try makeDefaults()
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil))
        #expect(updater.savedCount == nil)
        await updater.update()
        #expect(updater.savedCount == 2)
        defaults.set(["mine.ru"], forKey: AppSettings.customEntriesKey)
        updater.rebuildWithCustomEntries()
        #expect(updater.savedCount == 3)
        #expect(fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil)).savedCount == 3)
    }

    @Test func statusStaysAsBeforeWhileUpdating() async throws {
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        // The first list comes from an earlier run without AmneziaVPN (two backups in one second would collide).
        await fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil)).update()
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        let first = Date()
        MockURLProtocol.body = list("a.com", "c.com", "d.com")

        var seen: [(String, String?)] = []
        fake.onCall = { _ in
            guard let before = updater.beforeUpdate, case .updating = updater.state else { return }
            seen.append((MenuBarView.title(before, now: first), MenuBarView.detail(before)))
        }
        await updater.update()
        #expect(!seen.isEmpty)
        for (title, detail) in seen {
            #expect(title == "Just Now")
            #expect(detail == "2")
        }
    }

    @Test func updateLastsAtLeastHalfASecond() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let updater = ListUpdater(session: mockSession(), directory: dir, defaults: try makeDefaults(), amnezia: nil)
        let clock = ContinuousClock()
        let took = await clock.measure { await updater.update() }
        #expect(took >= .milliseconds(500))
        #expect(took < .seconds(3))
        guard case .updated = updater.state else { Issue.record("not updated: \(updater.state)"); return }

        // A failed Update is held just as long.
        MockURLProtocol.statusCode = 500
        let failed = await clock.measure { await updater.update() }
        #expect(failed >= .milliseconds(500))
    }

    @Test func everyStepStaysOnTheButtonAtLeast500ms() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        try AppSettings.setExportFolder(folder, in: defaults)
        let updater = ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake)

        // Sample the button many times a second and note when each title first appears.
        var firstSeen: [(String, ContinuousClock.Instant)] = []
        let sampler = Task { @MainActor in
            while !Task.isCancelled {
                if case .updating(let step) = updater.state, firstSeen.last?.0 != step.title {
                    firstSeen.append((step.title, ContinuousClock.now))
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        await updater.update()
        let end = ContinuousClock.now
        sampler.cancel()

        #expect(firstSeen.map(\.0) == ["Downloading…", "Merging…", "Exporting…", "Backing Up…", "Restarting…"])
        let starts = firstSeen.map(\.1) + [end]
        for i in firstSeen.indices {
            // A little under 500 ms allows for the sampling interval.
            #expect(starts[i + 1] - starts[i] >= .milliseconds(480), "\(firstSeen[i].0)")
        }
    }

    @Test func buttonSaysWritingWhenAmneziaIsNotRunning() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]], running: false)
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        var shown: [String] = []
        fake.onCall = { _ in
            if case .updating(let step) = updater.state { shown.append(step.title) }
        }
        await updater.update()
        #expect(shown == ["Writing…"])
        #expect(fake.calls == ["write"])
    }

    @Test func changesAreCountedAgainstTheListInAmnezia() async throws {
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        // The app's own last list equals the new one, so against it nothing would change.
        await fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil)).update()

        // AmneziaVPN holds a different list: counted against that.
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["a.com": [String](), "old.com": [String]()], "Other": 1])
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        await updater.update()
        #expect(updater.lastChanges?.added == ["b.com"])
        #expect(updater.lastChanges?.removed == ["old.com"])
        let diff = try String(contentsOf: try #require(updater.lastDiffFile), encoding: .utf8)
        #expect(diff.contains("+b.com") && diff.contains("-old.com"))
        #expect(MenuBarView.detail(count: updater.savedCount, changes: updater.lastChanges) == "2 (+1; −1)")
    }

    @Test func listRemovedFromAmneziaCountsEverythingAsAdded() async throws {
        let dir = try makeTempDirectory(), folder = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: folder) }
        MockURLProtocol.reset()
        MockURLProtocol.body = list("a.com", "b.com")
        let defaults = try makeDefaults()
        try AppSettings.setBackupFolder(folder, in: defaults)
        await fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: nil)).update()

        // Conf.ExceptSites deleted from AmneziaVPN's settings, other settings still there.
        let fake = FakeAmneziaVPN(settings: ["Other": 1], running: false)
        let updater = fast(ListUpdater(session: mockSession(), directory: dir, defaults: defaults, amnezia: fake))
        await updater.update()
        #expect(updater.lastChanges?.added == ["a.com", "b.com"])
        #expect(updater.lastChanges?.removed == [])
        #expect(MenuBarView.detail(count: updater.savedCount, changes: updater.lastChanges) == "2 (+2)")
    }

    @Test func mergeMatchesTheSavedListAndChanges() throws {
        let previous = [ListUpdater.Entry(hostname: "old.com", ip: ""), ListUpdater.Entry(hostname: "a.com", ip: "")]
        let downloaded = ["a.com", "b.com", "A.com"].map { ListUpdater.Entry(hostname: $0, ip: "") }
        let merged = try ListUpdater.merge(downloaded: downloaded, custom: ["mine.ru", "b.com"], previous: previous, date: Date())
        #expect(merged.list.map(\.hostname) == ["mine.ru", "b.com", "a.com"])
        #expect(try JSONDecoder().decode([ListUpdater.Entry].self, from: merged.downloadedData).map(\.hostname) == ["a.com", "b.com"])
        #expect(merged.changes?.added == ["b.com", "mine.ru"])
        #expect(merged.changes?.removed == ["old.com"])
        #expect(merged.diff?.contains("-old.com") == true)
        #expect(try ListUpdater.merge(downloaded: downloaded, custom: [], previous: nil, date: Date()).changes == nil)
    }

    @Test func stepTitlesAreShort() {
        #expect(ListUpdater.Step.downloading(2, of: 3).title == "Downloading…")
        #expect(ListUpdater.Step.backingUp.title == "Backing Up…")
    }

    @Test func failedBackupLeavesAmneziaAlone() async throws {
        // Not a property list value, so the backup cannot be written.
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()], "bad": NSObject()])
        try await runUpdate(fake, body: list("a.com")) { updater, _, messages in
            #expect(fake.calls.isEmpty)
            #expect(updater.lastApply == nil)
            guard case .failed(let message) = updater.state else { Issue.record("state \(updater.state)"); return }
            #expect(message.contains("Backup failed"))
            #expect(messages.contains { $0.hasPrefix("Update failed: Backup failed") })
        }
    }

    @Test func sameListDoesNotRestartAmnezia() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["a.com": [String](), "b.com": [String]()]])
        try await runUpdate(fake, body: list("b.com", "a.com")) { updater, _, _ in
            #expect(fake.calls.isEmpty)
            #expect(updater.lastApply == .unchanged(2))
        }
    }

    @Test func amneziaNotRunningIsWrittenButNotOpened() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": [String: [String]]()], running: false)
        try await runUpdate(fake, body: list("a.com")) { updater, _, _ in
            #expect(fake.calls == ["write"])
            #expect(updater.lastApply == .applied(1, restarted: false))
        }
    }

    @Test func amneziaThatDoesNotQuitIsNotChanged() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        fake.quitError = AmneziaVPNError.quitTimedOut(20)
        try await runUpdate(fake, body: list("a.com")) { updater, _, messages in
            #expect(fake.calls == ["quit"])
            #expect((fake.settings["Conf.ExceptSites"] as? [String: [String]]) == ["old.com": []])
            guard case .failed = updater.state else { Issue.record("state \(updater.state)"); return }
            #expect(messages.contains { $0.contains("did not quit") })
        }
    }

    @Test func failedWriteStillReopensAmnezia() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        fake.writeError = AmneziaVPNError.writeFailed
        try await runUpdate(fake, body: list("a.com")) { updater, _, _ in
            #expect(fake.calls == ["quit", "write", "launch"])
            guard case .failed = updater.state else { Issue.record("state \(updater.state)"); return }
        }
    }

    @Test func failedDownloadDoesNotTouchAmnezia() async throws {
        let fake = FakeAmneziaVPN(settings: ["Conf.ExceptSites": ["old.com": [String]()]])
        try await runUpdate(fake, body: Data(), status: 500) { updater, folder, _ in
            #expect(fake.calls.isEmpty)
            #expect(AmneziaBackup.newestBackup(in: folder) == nil)
            guard case .failed = updater.state else { Issue.record("state \(updater.state)"); return }
        }
    }

    @Test func amneziaWithoutSettingsIsNotChanged() async throws {
        let fake = FakeAmneziaVPN(settings: [:])
        try await runUpdate(fake, body: list("a.com")) { updater, _, _ in
            #expect(fake.calls.isEmpty)
            guard case .failed(let message) = updater.state else { Issue.record("state \(updater.state)"); return }
            #expect(message.contains("no settings"))
        }
    }

    // Reads the real AmneziaVPN settings through the sandbox exception; prints only the number of keys.
    // Off unless TEST_RUNNER_CHECK_AMNEZIA=1 is set for xcodebuild, since it depends on this Mac.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CHECK_AMNEZIA"] == "1"))
    func realAmneziaSettingsAreReadable() throws {
        let settings = try #require(AmneziaBackup.readSettings())
        print("AmneziaVPN settings keys: \(settings.count)")
        #expect(settings["Conf.routeMode"] != nil)
    }

    // The default lives in the app's own container (the test host runs sandboxed like the app).
    @Test func defaultBackupFolderIsInAppContainer() {
        let path = AppSettings.defaultBackupFolder.path(percentEncoded: false)
        #expect(path.contains("/Library/Containers/"))
        #expect(path.contains("/Data/Library/Application Support/Preference Backup"))
    }

    // Real download: checks that the GitHub release URL is alive and serves the expected JSON shape.
    @Test(.tags(.network)) func realDownloadReturnsHostnameList() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let updater = ListUpdater(directory: dir, defaults: try makeDefaults(), amnezia: nil)
        await updater.update()

        guard case .updated = updater.state else {
            Issue.record("Expected .updated, got \(updater.state)")
            return
        }
        let data = try Data(contentsOf: updater.destination)
        let entries = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(entries.count > 1000)
        #expect(entries.allSatisfy { $0["hostname"] is String })
    }
}

private extension Data {
    var withArrayBrackets: Data { Data("[".utf8) + self + Data("]".utf8) }
}

extension Tag {
    @Tag static var network: Self
}

// Stands in for AmneziaVPN: settings in memory, and a record of what Update asked it to do.
final class FakeAmneziaVPN: AmneziaVPNControl {
    var settings: [String: Any]
    var running: Bool
    var calls: [String] = []
    var quitError: Error?
    var writeError: Error?
    // Called at each step, before it acts; tests use it to see what the Update button shows at that moment.
    var onCall: ((String) -> Void)?

    init(settings: [String: Any], running: Bool = true) {
        self.settings = settings
        self.running = running
    }

    func readSettings() -> [String: Any]? { settings.isEmpty ? nil : settings }

    func writeExceptSites(_ sites: [String: [String]]) throws {
        onCall?("write")
        calls.append("write")
        if let writeError { throw writeError }
        settings["Conf.ExceptSites"] = sites
    }

    var isRunning: Bool { running }

    func quit() async throws {
        onCall?("quit")
        calls.append("quit")
        if let quitError { throw quitError }
        running = false
    }

    func launch() async throws {
        onCall?("launch")
        calls.append("launch")
        running = true
    }
}
