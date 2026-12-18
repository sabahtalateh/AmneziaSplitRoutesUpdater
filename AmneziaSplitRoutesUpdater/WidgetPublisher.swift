import Foundation
import Observation
import os
import WidgetKit

// Keeps the desktop widget's status file (WidgetStatus, in the App Group container) in step with the updater and the
// schedule. Writes and asks WidgetKit to redraw only when the status actually changed: redraws an app asks for while
// it is in the background are counted against a daily budget by the system.
final class WidgetPublisher {
    private let updater: ListUpdater
    private let defaults: UserDefaults
    private var lastWritten: WidgetStatus?
    private var defaultsObserver: NSObjectProtocol?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AmneziaSplitRoutesUpdater", category: "widget")

    init(updater: ListUpdater, defaults: UserDefaults = .standard) {
        self.updater = updater
        self.defaults = defaults
    }

    func start() {
        observeUpdater()
        // The schedule (next Update time) lives in defaults.
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publish() }
        }
        publish()
    }

    private func observeUpdater() {
        withObservationTracking {
            _ = updater.state
            _ = updater.savedCount
            _ = updater.lastChanges
        } onChange: { [weak self] in
            // onChange fires before the new value is set; publish on the next turn, then watch again. Unwrapped
            // here, so the task captures a constant (a captured weak var warned under Swift 6 rules).
            guard let self else { return }
            Task { @MainActor in
                self.publish()
                self.observeUpdater()
            }
        }
    }

    func publish() {
        let status = Self.status(state: updater.state, lastUpdate: updater.lastUpdate, count: updater.savedCount,
                                 changes: updater.lastChanges, nextUpdate: nextUpdate())
        guard status != lastWritten, let url = WidgetStatus.fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try WidgetStatus.encoder.encode(status).write(to: url, options: .atomic)
            lastWritten = status
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetStatus.widgetKind)
        } catch {
            log.error("Widget status not written: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func nextUpdate() -> Date? {
        AppSettings.autoUpdateSchedule(from: defaults).nextRun(lastRun: AppSettings.lastUpdateStart(from: defaults),
                                                               now: Date(),
                                                               timeOfDay: AppSettings.autoUpdateTime(from: defaults))
    }

    static func status(state: ListUpdater.State, lastUpdate: Date?, count: Int?, changes: ListUpdater.Changes?,
                       nextUpdate: Date?) -> WidgetStatus {
        let phase: WidgetStatus.Phase
        var date = lastUpdate
        var stepTitle: String?
        switch state {
        case .idle: phase = .idle
        case .updating(let step):
            phase = .updating
            stepTitle = step.title
        case .updated(let updated, _):
            phase = .updated
            date = updated
        case .failed: phase = .failed
        }
        return WidgetStatus(phase: phase, lastUpdate: date, count: count, added: changes?.added.count,
                            removed: changes?.removed.count, nextUpdate: nextUpdate, step: stepTitle)
    }
}
