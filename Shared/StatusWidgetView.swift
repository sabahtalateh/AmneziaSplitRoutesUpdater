import SwiftUI

// The desktop widget's content (small size). Lives in Shared so the app's tests can render it; the extension adds the
// container background and its content margins (16 pt). Chosen from the sketches in docs/widget-variants (3a), then
// rearranged in Xcode: the app's name on the top row, the time since the Update, then hosts with +/− and the next
// Update in one column with the round Update button beside them; symbols in one column. Spacing on the 4/8 pt grid, two text
// levels (primary, secondary).
//
// A click on the widget opens Settings (the widget's widgetURL); the Update button runs an Update in the background.
// Not the whole widget as the Update button: WidgetKit cannot tell a drag of the widget from a click, so moving the
// widget ran an Update.
struct StatusWidgetView: View {
    // nil: the app has not written a status yet.
    let status: WidgetStatus?
    let now: Date
    // The widget passes Button(intent:) around the button's symbol; without it the view shows a plain Button (render
    // tests, where ImageRenderer would draw an intent button as a placeholder).
    var intentButton: ((AnyView) -> AnyView)? = nil
    // True when the system draws the widget in one color (the desktop's dimmed look while another app is in front:
    // widgetRenderingMode .vibrant). There a filled button and its white symbol came out as the same solid gray.
    var monochrome = false

    static let buttonSize: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Label("Split Routes", systemImage: "arrow.triangle.branch")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            row(failed ? "exclamationmark.triangle" : "clock.arrow.circlepath", Text(title), primary: true)
            Spacer()
            if failed {
                withButton(row("doc.text.magnifyingglass", Text("Details in the System Log"), primary: false))
            } else {
                row("arrow.triangle.branch", hostsText, primary: false)
                Spacer()
                // The Update button at the right end of the last row.
                withButton(row("calendar.badge.clock", Text(countdownText), primary: false))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var failed: Bool { status?.phase == .failed }

    private func withButton(_ row: some View) -> some View {
        HStack(alignment: .center, spacing: 6) {
            row
            Spacer(minLength: 0)
            updateButton
        }
    }

    // A symbol in a fixed-width column, so the texts of all rows start at one edge.
    private func row(_ symbol: String, _ text: Text, primary: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .frame(width: 20)
            // One line each; a long one ("More Than 24 Hours Ago") is scaled down instead of wrapping.
            text
                .lineLimit(1)
                .minimumScaleFactor(primary ? 0.55 : 0.7)
        }
        .font(primary ? .title3.weight(.semibold) : .body.monospacedDigit())
        .foregroundStyle(primary ? .primary : .secondary)
    }

    private var title: String {
        guard let status else { return "Open the App Once" }
        switch status.phase {
        case .failed: return "Update Failed"
        // The step, as on the menu's Update button.
        case .updating: return status.step ?? "Updating…"
        case .idle, .updated:
            guard let date = status.lastUpdate else { return "List Not Downloaded Yet" }
            return WidgetStatus.timeAgo(date, now: now)
        }
    }

    // "13133" and, smaller and lighter, "+3 −1" when the last comparison found changes.
    private var hostsText: Text {
        let count = status?.count.map { String($0) } ?? "—"
        guard let changesCaption else { return Text(count) }
        // Interpolation, not Text + Text (deprecated in macOS 26).
        return Text("\(count)  \(Text(changesCaption).font(.footnote).foregroundStyle(.tertiary))")
    }

    // "+3 −1" from the last comparison; nil when it found none or there was none.
    var changesCaption: String? {
        guard let status, status.added != nil || status.removed != nil else { return nil }
        let parts = [status.added.flatMap { $0 > 0 ? "+\($0)" : nil },
                     status.removed.flatMap { $0 > 0 ? "−\($0)" : nil }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // "in 2h 15m" as in the menu; "Off" when Automatic Update is off.
    private var countdownText: String {
        status?.nextUpdate.map { "in " + WidgetStatus.timeLeft(until: $0, now: now) } ?? "Off"
    }

    // Round, the refresh symbol (a spinner symbol while an Update runs, when it is paler and does nothing). The system
    // Liquid Glass style, drawn flat by WidgetKit on the desktop, accepted as is; in one color, an outlined faint
    // circle with the symbol in the text color. Its outer size is fixed from outside: on the desktop .glassProminent
    // added more inset than in previews.
    private var updateButton: some View {
        let updating = status?.phase == .updating
        let label = Image(systemName: updating ? "progress.indicator" : "arrow.clockwise")
            .font(.system(size: 14, weight: .bold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(updating ? "Updating…" : "Update Now")
        let button = Group {
            if let intentButton {
                intentButton(AnyView(label))
            } else {
                Button {} label: { label }
            }
        }
        return Group {
            if monochrome {
                button
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary.opacity(updating ? 0.6 : 1))
                    .background(.primary.opacity(0.12), in: .circle)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1))
            } else {
                button
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(updating ? Color.accentColor.opacity(0.5) : Color.accentColor)
            }
        }
        .frame(width: Self.buttonSize, height: Self.buttonSize)
        .allowsHitTesting(!updating)
    }
}
