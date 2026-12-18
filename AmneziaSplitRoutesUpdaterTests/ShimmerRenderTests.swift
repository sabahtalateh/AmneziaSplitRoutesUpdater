import AppKit
import SwiftUI
import Testing
@testable import AmneziaSplitRoutesUpdater

// Renders the two status lines with the glint stopped halfway, in Light and Dark Mode, and checks the glint
// changes pixels on both lines. The images are attached to the test results.
@MainActor
struct ShimmerRenderTests {
    private func lines(active: Bool, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("5 Minutes Ago").font(.headline)
                .modifier(Shimmer(active: active, phase: 0.5))
            Text("13133 (+3; −1)").font(.callout.monospaced())
                .modifier(Shimmer(active: active, phase: 0.5))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(width: 220, alignment: .leading)
        .background(scheme == .dark ? Color(white: 0.17) : Color(white: 0.93))
        .environment(\.colorScheme, scheme)
    }

    private func bitmap(_ view: some View) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return NSBitmapImageRep(cgImage: image)
    }

    // Pixels that differ noticeably between the two images, counted in the top half (title) and bottom half (numbers).
    private func changed(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> (top: Int, bottom: Int) {
        var top = 0, bottom = 0
        for y in 0..<min(a.pixelsHigh, b.pixelsHigh) {
            for x in 0..<min(a.pixelsWide, b.pixelsWide) {
                guard let p = a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      let q = b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let d = abs(p.redComponent - q.redComponent) + abs(p.greenComponent - q.greenComponent) + abs(p.blueComponent - q.blueComponent)
                if d > 0.45 { if y < a.pixelsHigh / 2 { top += 1 } else { bottom += 1 } }
            }
        }
        return (top, bottom)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func glintShowsOnBothLines(scheme: ColorScheme) throws {
        let still = try bitmap(lines(active: false, scheme: scheme))
        let glint = try bitmap(lines(active: true, scheme: scheme))
        // Kept in the test results (.xcresult) for a look.
        for (name, rep) in [("still", still), ("glint", glint)] {
            if let png = rep.representation(using: .png, properties: [:]) {
                Attachment.record(png, named: "\(scheme == .dark ? "dark" : "light")-\(name).png")
            }
        }
        let diff = changed(still, glint)
        #expect(diff.top > 40, "title: \(diff.top) pixels changed")
        #expect(diff.bottom > 40, "numbers: \(diff.bottom) pixels changed")
    }
}
