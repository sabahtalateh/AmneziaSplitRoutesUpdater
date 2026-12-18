import AppKit
import SwiftUI
import Testing
@testable import AmneziaSplitRoutesUpdater

@MainActor
struct WidgetStatusTests {
    @Test func countText() {
        #expect(WidgetStatus.countText(count: nil, added: 1, removed: 1) == nil)
        #expect(WidgetStatus.countText(count: 13133, added: nil, removed: nil) == "13133")
        #expect(WidgetStatus.countText(count: 13133, added: 3, removed: 1) == "13133 (+3; −1)")
        #expect(WidgetStatus.countText(count: 5, added: 0, removed: 2) == "5 (−2)")
    }

    // One entry now, then one per minute for the first hour after the Update, then one per hour up to a day.
    @Test func redrawDates() {
        let update = Date(timeIntervalSince1970: 1_000_000)
        #expect(WidgetStatus.redrawDates(lastUpdate: nil, now: update) == [update])
        let fresh = WidgetStatus.redrawDates(lastUpdate: update, now: update)
        #expect(fresh.count == 1 + 59 + 24)
        #expect(fresh[1] == update.addingTimeInterval(60))
        let later = WidgetStatus.redrawDates(lastUpdate: update, now: update.addingTimeInterval(2 * 3600 + 30))
        #expect(later.count == 1 + 22)
        #expect(WidgetStatus.redrawDates(lastUpdate: update, now: update.addingTimeInterval(25 * 3600)).count == 1)
    }

    // The countdown ("in 2h 15m") changes each whole minute before the next Update, within the 3-hour window.
    @Test func redrawDatesWithCountdown() {
        let update = Date(timeIntervalSince1970: 1_000_000)
        let now = update.addingTimeInterval(25 * 3600)
        let next = now.addingTimeInterval(10 * 60 + 30)
        let soon = WidgetStatus.redrawDates(lastUpdate: update, nextUpdate: next, now: now)
        #expect(soon.first == now)
        #expect(soon.dropFirst().map { WidgetStatus.timeLeft(until: next, now: $0) }
                == (0...9).reversed().map { "\($0 + 1)m" } + ["1m"])
        let far = WidgetStatus.redrawDates(lastUpdate: update, nextUpdate: now.addingTimeInterval(8 * 3600), now: now)
        #expect(far.count == 1 + 180)
        #expect(far.last == now.addingTimeInterval(WidgetStatus.countdownWindow))
        #expect(far == far.sorted())
    }

    @Test func statusFromUpdaterState() {
        let date = Date(timeIntervalSince1970: 2_000_000)
        let changes = ListUpdater.Changes(date: date, added: ["a.com"], removed: [])
        let updated = WidgetPublisher.status(state: .updated(date, 10), lastUpdate: nil, count: 10, changes: changes,
                                             nextUpdate: nil)
        #expect(updated == WidgetStatus(phase: .updated, lastUpdate: date, count: 10, added: 1, removed: 0))
        let merging = WidgetPublisher.status(state: .updating(.merging), lastUpdate: date, count: 10, changes: nil,
                                             nextUpdate: nil)
        #expect(merging.phase == .updating && merging.step == "Merging…")
        let failed = WidgetPublisher.status(state: .failed("x"), lastUpdate: date, count: 10, changes: nil, nextUpdate: nil)
        #expect(failed.phase == .failed && failed.lastUpdate == date)
    }

    // The caption under the host count.
    @Test func changesCaption() {
        let now = Date()
        func caption(_ added: Int?, _ removed: Int?) -> String? {
            StatusWidgetView(status: WidgetStatus(phase: .updated, lastUpdate: now, count: 5, added: added,
                                                  removed: removed), now: now).changesCaption
        }
        #expect(caption(3, 1) == "+3 −1")
        #expect(caption(0, 2) == "−2")
        #expect(caption(0, 0) == nil)
        #expect(caption(nil, nil) == nil)
    }

    @Test func encodesAndDecodes() throws {
        let status = WidgetStatus(phase: .updated, lastUpdate: Date(timeIntervalSince1970: 3_000_000), count: 7,
                                  added: 1, removed: 2, nextUpdate: Date(timeIntervalSince1970: 3_003_600))
        let data = try WidgetStatus.encoder.encode(status)
        #expect(try WidgetStatus.decoder.decode(WidgetStatus.self, from: data) == status)
    }

    // Renders the widget in its states, Light and Dark, 170 pt square like a small desktop widget. The PNGs are
    // attached to the test results and written to the test host's temporary folder for a look.
    @Test(arguments: [ColorScheme.light, .dark], [false, true])
    func renders(scheme: ColorScheme, monochrome: Bool) throws {
        let now = Date()
        let states: [(String, WidgetStatus?)] = [
            ("updated", WidgetStatus(phase: .updated, lastUpdate: now.addingTimeInterval(-5 * 60), count: 13133, added: 3,
                                     removed: 1, nextUpdate: now.addingTimeInterval(2 * 3600 + 15 * 60))),
            ("unchanged", WidgetStatus(phase: .updated, lastUpdate: now.addingTimeInterval(-5 * 60), count: 13133, added: 0,
                                       removed: 0, nextUpdate: now.addingTimeInterval(45 * 60))),
            ("updating", WidgetStatus(phase: .updating, lastUpdate: now.addingTimeInterval(-3 * 3600), count: 13133,
                                      step: "Downloading…")),
            ("old", WidgetStatus(phase: .updated, lastUpdate: now.addingTimeInterval(-30 * 3600), count: 13133,
                                 added: 0, removed: 0, nextUpdate: now.addingTimeInterval(600))),
            ("failed", WidgetStatus(phase: .failed, lastUpdate: now.addingTimeInterval(-3 * 3600), count: 13133)),
            ("none", nil),
        ]
        let folder = FileManager.default.temporaryDirectory.appending(path: "WidgetRender")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, status) in states {
            let view = StatusWidgetView(status: status, now: now, monochrome: monochrome)
                .padding(16) // the system's content margin for a small macOS widget
                .frame(width: 170, height: 170)
                .background(scheme == .dark ? Color(white: 0.2) : Color(white: 0.92), in: .rect(cornerRadius: 22))
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            let file = "\(scheme == .dark ? "dark" : "light")\(monochrome ? "-mono" : "")-\(name).png"
            Attachment.record(png, named: file)
            try png.write(to: folder.appending(path: file))
        }
    }
}
