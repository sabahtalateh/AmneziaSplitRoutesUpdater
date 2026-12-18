import SwiftUI

// The block at the top of the menu bar menu: status and the Update button. It is the menu's one custom item
// (StatusMenu.swift), so a click on Update leaves the menu open; Settings… and Quit below it are ordinary menu items
// drawn by macOS.
struct MenuBarView: View {
    let updater: ListUpdater
    // Observed, so a change in Settings redraws the countdown at once (plain UserDefaults reads are not).
    @AppStorage(AppSettings.autoUpdateKey) private var autoUpdate = AppSettings.defaultAutoUpdate
    @AppStorage(AppSettings.autoUpdateTimeKey) private var autoUpdateTime = AppSettings.defaultAutoUpdateTime

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Re-evaluated every 5 s so "5 minutes ago" and the countdown keep counting while the menu is open.
            // Two lines so nothing is cut off: the title, then counts in smaller gray text.
            // Frame-driven like the glint, at most every 5 s: a .periodic timeline waits on a timer that does not fire
            // while the menu is open (the menu tracks events in its own run loop mode), so the lines stood still.
            TimelineView(.animation(minimumInterval: 5)) { context in
                let now = clock(context.date)
                let title = statusText(now: now)
                VStack(alignment: .leading, spacing: 2) {
                    // A clock in place of the word "Updated" when the line says how long ago.
                    HStack(spacing: 4) {
                        if Self.showsClock(shown) {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        Text(title)
                    }
                    .font(.headline)
                    // A new text fades over the old one instead of jumping ("Just Now" → "1 Minute Ago").
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: title)
                    .modifier(Shimmer(active: updater.isUpdating))
                    // The same white glint as the title, sized to this line.
                    if let detailText = detailText(now: now) {
                        detailText
                            .font(.callout.monospacedDigit())
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.25), value: detailKey(now: now))
                            .modifier(Shimmer(active: updater.isUpdating))
                            // After the glint, so the glint's mask gets the letters at full strength, not gray.
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            // Stays in the open panel; while updating it shows the current step.
            Button {
                guard !updater.isUpdating else { return }
                Task { await updater.update() }
            } label: {
                HStack(spacing: 6) {
                    if updater.isUpdating {
                        // A symbol spinner, not ProgressView: the system spinner keeps its own dark color on the
                        // prominent button, the symbol takes the button's white text color.
                        Image(systemName: "progress.indicator")
                            .symbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing, options: .repeating)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    // A new title slides in from below and pushes the old one out, instead of jumping.
                    Text(buttonTitle)
                        .fontWeight(.semibold)
                        .id(buttonTitle)
                        .transition(.push(from: .bottom))
                }
                // Text and symbol a level paler during an Update, like the button's tint (the button's own white,
                // at the system's secondary level).
                .foregroundStyle(updater.isUpdating ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .animation(.easeInOut(duration: 0.25), value: buttonTitle)
                .clipped()
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            // Liquid Glass, tinted with the accent color.
            .buttonStyle(.glassProminent)
            // During an Update the button stays blue, only paler (the accent color's secondary level, chosen by the
            // system), and ignores clicks. Not .disabled: that drew it white.
            .tint(updater.isUpdating ? AnyShapeStyle(Color.accentColor.secondary) : AnyShapeStyle(Color.accentColor))
            .allowsHitTesting(!updater.isUpdating)
            .accessibilityAddTraits(updater.isUpdating ? .isStaticText : [])
            // The dimming fades instead of jumping.
            .animation(.easeInOut(duration: 0.25), value: updater.isUpdating)
        }
        // The system's default padding, no number of our own.
        .padding(.horizontal)
        .padding(.vertical, 6)
        .frame(width: 250, alignment: .leading)
        // The menu's window is never the key window while this app has no window of its own in front, so SwiftUI
        // drew the Update button inactive (white, as if disabled). A menu is always active while it is open.
        .environment(\.controlActiveState, .key)
    }

    // "just now", "5 minutes ago", "3 hours ago"; days are not counted, past 24 hours it says so.
    static func timeAgo(_ date: Date, now: Date) -> String {
        WidgetStatus.timeAgo(date, now: now)
    }

    private var buttonTitle: String {
        if case .updating(let step) = updater.state { return step.title }
        return "Update Now"
    }

    // While an Update runs, the status from before it started; afterwards the live one.
    private var shown: ListUpdater.Snapshot {
        if case .updating = updater.state, let before = updater.beforeUpdate { return before }
        return ListUpdater.Snapshot(state: updater.state, lastUpdate: updater.lastUpdate,
                                    savedCount: updater.savedCount, changes: updater.lastChanges)
    }

    // While an Update runs, time stands still at its start: the status lines do not change ("Just Now" to
    // "1 Minute Ago", the countdown) until it ends.
    private func clock(_ now: Date) -> Date {
        if case .updating = updater.state, let before = updater.beforeUpdate { return before.takenAt }
        return now
    }

    private func statusText(now: Date) -> String {
        Self.title(shown, now: now)
    }

    // The counts get the split-routes symbol (the menu bar icon); the failure note does not. Then
    // " · 🗓 in 2h 15m" to the next automatic Update (also while one runs; not when Off).
    private func detailText(now: Date) -> Text? {
        let detail: Text? = Self.detail(shown).map { text in
            if case .failed = shown.state { return Text(text) }
            return Text("\(Image(systemName: Self.hostsSymbol)) \(text)")
        }
        guard let next = nextUpdate(now: now) else { return detail }
        let countdown = Text("\(Image(systemName: Self.nextUpdateSymbol)) in \(Self.timeLeft(until: next, now: now))")
        guard let detail else { return countdown }
        // En spaces (U+2002) around the dot: plain spaces left the two parts too close.
        return Text("\(detail)\u{2002}·\u{2002}\(countdown)")
    }

    // What the gray line says, as a value the fade can watch (the line itself is a Text with symbols).
    private func detailKey(now: Date) -> String {
        (Self.detail(shown) ?? "") + "|" + (nextUpdate(now: now).map { Self.timeLeft(until: $0, now: now) } ?? "")
    }

    // When the next automatic Update is due; nil when Off. While one runs, counted as before it started.
    private func nextUpdate(now: Date) -> Date? {
        let defaults = UserDefaults.standard
        let lastRun: Date?
        if case .updating = updater.state, let before = updater.beforeUpdate {
            lastRun = before.lastUpdateStart
        } else {
            lastRun = AppSettings.lastUpdateStart(from: defaults)
        }
        return autoUpdate.nextRun(lastRun: lastRun, now: now, timeOfDay: autoUpdateTime)
    }

    // Split routes, the same symbol as the menu bar icon.
    static let hostsSymbol = "arrow.triangle.branch"

    // "Scheduled": a calendar with a clock.
    static let nextUpdateSymbol = "calendar.badge.clock"

    static func timeLeft(until next: Date, now: Date) -> String {
        WidgetStatus.timeLeft(until: next, now: now)
    }

    static func title(_ shown: ListUpdater.Snapshot, now: Date) -> String {
        switch shown.state {
        case .updated(let date, _):
            return timeAgo(date, now: now)
        case .failed:
            return "Update Failed"
        case .idle, .updating:
            guard let date = shown.lastUpdate else { return "List Not Downloaded Yet" }
            return timeAgo(date, now: now)
        }
    }

    // The title is a time ago ("5 Minutes Ago"), shown after a clock symbol.
    static func showsClock(_ shown: ListUpdater.Snapshot) -> Bool {
        switch shown.state {
        case .updated: true
        case .failed: false
        case .idle, .updating: shown.lastUpdate != nil
        }
    }

    static func detail(_ shown: ListUpdater.Snapshot) -> String? {
        if case .failed = shown.state { return "Details in the System Log" }
        return detail(count: shown.savedCount, changes: shown.changes)
    }

    // "13133 (+3; −1)": entries in the saved list and the changes of the last Update that had something to compare.
    // A zero side is left out ("13133 (+3)"); with no changes at all, the brackets too ("13133").
    static func detail(count: Int?, changes: ListUpdater.Changes?) -> String? {
        WidgetStatus.countText(count: count, added: changes?.added.count, removed: changes?.removed.count)
    }
}

// A white glint that sweeps across the text from the left edge while active (the status lines during an Update),
// drawn only on the letters, at full strength whatever their color. While it runs the letters dim (in Light and
// Dark Mode alike; in Dark Mode white would not show on white otherwise) and the glint lights them up as it passes.
// With Reduce Motion on, the text only dims.
struct Shimmer: ViewModifier {
    var active: Bool
    var period: TimeInterval = 1.2
    // Fixed position of the glint, 0…1 across the line; for rendering tests. nil: it moves.
    var phase: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // When the glint was switched on: every sweep is counted from here, so the first one starts at the left edge.
    @State private var start = Date()

    private var baseOpacity: Double {
        guard active else { return 1 }
        return reduceMotion ? 0.6 : 0.45
    }

    func body(content: Content) -> some View {
        content
            .opacity(baseOpacity)
            // Dimming and the glint fade in and out instead of switching at once.
            .animation(.easeInOut(duration: 0.25), value: baseOpacity)
            .overlay {
                ZStack {
                    if active && !reduceMotion {
                    TimelineView(.animation(paused: phase != nil)) { context in
                        let t = phase ?? max(0, context.date.timeIntervalSince(start))
                            .truncatingRemainder(dividingBy: period) / period
                        GeometryReader { geo in
                            let band = max(40, geo.size.width * 0.35)
                            LinearGradient(colors: [.white.opacity(0), .white, .white.opacity(0)],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: band, height: geo.size.height)
                                .offset(x: -band + t * (geo.size.width + band))
                        }
                    }
                    .mask { content.foregroundStyle(.white) }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: active)
            }
            .onChange(of: active, initial: true) { _, isActive in
                if isActive { start = Date() }
            }
    }
}

// The top block of the menu bar menu in its main states. Settings… and Quit are real menu items drawn by macOS and
// cannot be shown in a preview; run the app to see the whole menu.
#if DEBUG
private let previewChanges = ListUpdater.Changes(date: .now.addingTimeInterval(-300), added: ["a.com", "b.com", "c.com"], removed: ["d.com"])

#Preview("Updated") {
    MenuBarView(updater: .preview(state: .updated(.now.addingTimeInterval(-300), 13133), count: 13133, changes: previewChanges))
}

#Preview("Updating") {
    MenuBarView(updater: .preview(
        state: .updating(.merging),
        before: ListUpdater.Snapshot(state: .updated(.now.addingTimeInterval(-300), 13133), lastUpdate: nil,
                                     savedCount: 13133, changes: previewChanges)))
}

#Preview("Failed") {
    MenuBarView(updater: .preview(state: .failed("Server returned HTTP 500")))
}

#Preview("First Launch") {
    MenuBarView(updater: .preview())
}
#endif
