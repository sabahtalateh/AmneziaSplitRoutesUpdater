import AppIntents
import SwiftUI
import WidgetKit

@main
struct AmneziaSplitRoutesWidgetBundle: WidgetBundle {
    var body: some Widget {
        StatusWidget()
    }
}

// Desktop widget with the list status and an Update button. A click outside the button opens the app (its settings
// window), the system's default for a widget.
struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStatus.widgetKind, provider: StatusProvider()) { entry in
            StatusEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Split Routes")
        .description("When the route list was last updated, and a button to update it now.")
        .supportedFamilies([.systemSmall])
    }
}

// The shared view with the real Update intent on its button; a click elsewhere opens Settings. Reads the rendering
// mode, which StatusWidgetView (shared with the app's tests) takes as a plain flag.
struct StatusEntryView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        StatusWidgetView(status: entry.status, now: entry.date,
                         intentButton: { label in AnyView(Button(intent: UpdateListIntent()) { label }) },
                         monochrome: renderingMode != .fullColor)
            .widgetURL(WidgetStatus.settingsURL)
    }
}

struct StatusEntry: TimelineEntry {
    let date: Date
    let status: WidgetStatus?
}

// Reads the status the app wrote. The app reloads this widget whenever the status changes; in between, the timeline
// redraws only to keep "5 Minutes Ago" counting.
struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, status: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(StatusEntry(date: .now, status: WidgetStatus.read() ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let now = Date()
        let status = WidgetStatus.read()
        let dates = WidgetStatus.redrawDates(lastUpdate: status?.lastUpdate, nextUpdate: status?.nextUpdate,
                                             now: now)
        let entries = dates.map { StatusEntry(date: $0, status: status) }
        let reload = max(dates.last ?? now, now.addingTimeInterval(3600))
        completion(Timeline(entries: entries, policy: .after(reload)))
    }
}

// Xcode canvas: the widget in the states it shows (Editor > Canvas with this file open).
#Preview("Updated", as: .systemSmall) {
    StatusWidget()
} timeline: {
    StatusEntry(date: .now, status: WidgetStatus(phase: .updated, lastUpdate: .now.addingTimeInterval(-5 * 60), count: 13133,
                                                  added: 3, removed: 1,
                                                  nextUpdate: .now.addingTimeInterval(2 * 3600)))
    StatusEntry(date: .now, status: WidgetStatus(phase: .updating, lastUpdate: .now.addingTimeInterval(-3 * 3600),
                                                  count: 13133, nextUpdate: .now.addingTimeInterval(3600),
                                                  step: "Downloading…"))
    StatusEntry(date: .now, status: WidgetStatus(phase: .failed, lastUpdate: .now.addingTimeInterval(-3 * 3600),
                                                  count: 13133))
    StatusEntry(date: .now, status: nil)
}
