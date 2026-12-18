import AppKit
import os

// How often the list is updated without a click. Stored in UserDefaults by raw value.
nonisolated enum AutoUpdateSchedule: String, CaseIterable, Identifiable, Sendable {
    case off, hourly, every2Hours, every3Hours, every4Hours, every6Hours, every8Hours, every12Hours, every24Hours, daily

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Off"
        case .hourly: "Every Hour"
        case .every2Hours: "Every 2 Hours"
        case .every3Hours: "Every 3 Hours"
        case .every4Hours: "Every 4 Hours"
        case .every6Hours: "Every 6 Hours"
        case .every8Hours: "Every 8 Hours"
        case .every12Hours: "Every 12 Hours"
        case .every24Hours: "Every 24 Hours"
        case .daily: "Daily"
        }
    }

    // Every N hours divides the day evenly, so the runs fall on the same clock hours every day.
    private var hours: Int? {
        switch self {
        case .off, .daily: nil
        case .hourly: 1
        case .every2Hours: 2
        case .every3Hours: 3
        case .every4Hours: 4
        case .every6Hours: 6
        case .every8Hours: 8
        case .every12Hours: 12
        // Once a day at 0:00, the only hour that is a multiple of 24.
        case .every24Hours: 24
        }
    }

    // Which times of day the Update runs at, for the line under the picker.
    func runTimes(timeOfDay: Int) -> String {
        func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
        switch self {
        case .off:
            return "Updates only when you click Update."
        case .hourly:
            return "At the start of every hour."
        case .daily:
            return "Every day at \(clock(timeOfDay))."
        case .every2Hours, .every3Hours, .every4Hours, .every6Hours, .every8Hours, .every12Hours, .every24Hours:
            guard let hours else { return "" }
            let times = stride(from: 0, to: 24, by: hours).map { clock($0 * 60) }
            return "At " + times.joined(separator: ", ") + "."
        }
    }

    // When the next automatic Update is due; nil when off. Counted from lastRun, the start of the last Update
    // (manual or automatic), or from now when there was none. Every N hours: the first whole hour after it that is
    // a multiple of N on the clock (every 2 hours: 0:00, 2:00, 4:00…). Daily: the first time of day (minutes after
    // midnight) after it. A due time already past (the Mac slept, the app was not running) means at once.
    func nextRun(lastRun: Date?, now: Date, timeOfDay: Int, calendar: Calendar = .current) -> Date? {
        let from = lastRun ?? now
        switch self {
        case .off:
            return nil
        case .daily:
            let time = DateComponents(hour: timeOfDay / 60, minute: timeOfDay % 60, second: 0)
            return calendar.nextDate(after: from, matching: time, matchingPolicy: .nextTime)
        case .hourly, .every2Hours, .every3Hours, .every4Hours, .every6Hours, .every8Hours, .every12Hours, .every24Hours:
            guard let hours else { return nil }
            var next = from
            // At most 24 whole hours ahead (one more for a daylight saving change).
            for _ in 0..<25 {
                guard let hour = calendar.nextDate(after: next, matching: DateComponents(minute: 0, second: 0),
                                                   matchingPolicy: .nextTime) else { return nil }
                if calendar.component(.hour, from: hour) % hours == 0 { return hour }
                next = hour
            }
            return nil
        }
    }
}

// Starts an Update when the schedule says so, whether AmneziaVPN is open or not: like the button, the Update writes
// the list either way and restarts AmneziaVPN only if it was running. No thread of its own: a timer on the main run
// loop checks once a minute, and a change of the schedule checks at once. After the Mac wakes, a minute's pause lets
// the network come back before a missed Update runs.
final class AutoUpdater {
    private let updater: ListUpdater
    private let defaults: UserDefaults
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var running: Task<Void, Never>?
    private var quietUntil = Date.distantPast
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AmneziaSplitRoutesUpdater", category: "update")

    static let checkInterval: TimeInterval = 60
    static let pauseAfterWake: TimeInterval = 60

    init(updater: ListUpdater, defaults: UserDefaults = .standard) {
        self.updater = updater
        self.defaults = defaults
    }

    func start() {
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.check() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.quietUntil = Date().addingTimeInterval(Self.pauseAfterWake) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.check() }
        })
        check()
    }

    // Starts the Update if one is due and none is running; returns its task (tests wait on it).
    @discardableResult
    func check(now: Date = Date()) -> Task<Void, Never>? {
        guard running == nil, !updater.isUpdating, now >= quietUntil else { return nil }
        let schedule = AppSettings.autoUpdateSchedule(from: defaults)
        guard let due = schedule.nextRun(lastRun: AppSettings.lastUpdateStart(from: defaults), now: now,
                                         timeOfDay: AppSettings.autoUpdateTime(from: defaults)),
              due <= now else { return nil }
        log.info("Automatic Update (\(schedule.rawValue, privacy: .public))")
        let task = Task { [weak self] in
            guard let self else { return }
            await updater.update()
            running = nil
        }
        running = task
        return task
    }
}
