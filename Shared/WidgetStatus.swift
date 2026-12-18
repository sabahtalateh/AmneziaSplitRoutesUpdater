import Foundation

// What the desktop widget shows. The app writes it into the App Group container whenever the Update state or the
// schedule changes; the widget extension only reads it. The widget cannot update the list itself: downloading,
// writing AmneziaVPN's settings and restarting it stay in the app, which the widget's Update button asks through
// an amneziasplitroutes://update link.
nonisolated struct WidgetStatus: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable {
        case idle, updating, updated, failed
    }

    var phase: Phase
    // When the saved list was last written; nil before the first Update.
    var lastUpdate: Date?
    // Entries in the saved list and the changes of the last comparison.
    var count: Int?
    var added: Int?
    var removed: Int?
    // Next automatic Update; nil when the schedule is Off.
    var nextUpdate: Date?
    // While an Update runs: the step, as the menu's button shows it ("Downloading…", "Merging…", …).
    var step: String?

    // Team-prefixed, so macOS gives both the app and the extension the same container without asking the user.
    static let appGroup = "RNWDXP8LK9.amneziasplitroutes"
    static let fileName = "widget-status.json"
    static let widgetKind = "AmneziaSplitRoutesWidget"
    static let urlScheme = "amneziasplitroutes"
    static let updateURL = URL(string: "\(urlScheme)://update")!
    // The widget's gear: opens the settings window.
    static let settingsURL = URL(string: "\(urlScheme)://settings")!
    static let appBundleID = "com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater"
    // Darwin notification the widget's button posts to a running app.
    static let updateNotification = "com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater.update"

    // Shown in the widget gallery before the app has written anything.
    static let sample = WidgetStatus(phase: .updated, lastUpdate: Date().addingTimeInterval(-5 * 60), count: 13133,
                                     added: 3, removed: 1, nextUpdate: nil)

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appending(path: fileName)
    }

    static func read() -> WidgetStatus? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetStatus.self, from: data)
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // "just now", "5 minutes ago", "3 hours ago"; days are not counted, past 24 hours it says so.
    static func timeAgo(_ date: Date, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        switch minutes {
        case 0: return "Just Now"
        case 1: return "1 Minute Ago"
        case 2..<60: return "\(minutes) Minutes Ago"
        case 60..<120: return "1 Hour Ago"
        case 120..<(24 * 60): return "\(minutes / 60) Hours Ago"
        default: return "More Than 24 Hours Ago"
        }
    }

    // "13133 (+3; −1)": a zero side is left out ("13133 (+3)"); with no changes at all, the brackets too ("13133").
    static func countText(count: Int?, added: Int?, removed: Int?) -> String? {
        guard let count else { return nil }
        let parts = [added.flatMap { $0 > 0 ? "+\($0)" : nil }, removed.flatMap { $0 > 0 ? "−\($0)" : nil }]
            .compactMap { $0 }
        return parts.isEmpty ? "\(count)" : "\(count) (\(parts.joined(separator: "; ")))"
    }

    // Short, to fit the line: "2h 15m", "2h", "45m"; whole minutes rounded up, at least 1m. The menu's "in …" and
    // the widget's use it.
    static func timeLeft(until next: Date, now: Date) -> String {
        let minutes = max(1, Int((next.timeIntervalSince(now) / 60).rounded(.up)))
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    // How far ahead the countdown's per-minute entries go; the widget asks for a new timeline after the last one.
    static let countdownWindow: TimeInterval = 3 * 3600

    // The moments the widget's text changes after now, sorted, starting with now. timeAgo: each minute for the
    // first hour after the Update, then each hour up to a day. With a next Update, timeLeft too: whole minutes
    // before it, and then only within countdownWindow from now. The widget gets one timeline entry per moment, so
    // it keeps counting without asking the app.
    static func redrawDates(lastUpdate: Date?, nextUpdate: Date? = nil, now: Date) -> [Date] {
        var dates: [Date] = []
        if let lastUpdate {
            let steps = (1..<60).map { TimeInterval($0 * 60) } + (1...24).map { TimeInterval($0 * 3600) }
            dates += steps.map { lastUpdate.addingTimeInterval($0) }
        }
        var end = Date.distantFuture
        if let nextUpdate, nextUpdate > now {
            end = now.addingTimeInterval(countdownWindow)
            // Whole minutes before nextUpdate that fall between now and end.
            let first = max(0, Int((nextUpdate.timeIntervalSince(end) / 60).rounded(.up)))
            let last = Int((nextUpdate.timeIntervalSince(now) / 60).rounded(.up))
            dates += (first...max(first, last)).map { nextUpdate.addingTimeInterval(-TimeInterval($0 * 60)) }
        }
        return [now] + Set(dates.filter { $0 > now && $0 <= end }).sorted()
    }
}
