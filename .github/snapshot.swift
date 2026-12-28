import AppKit
import SwiftUI
final class SharpWindow: NSWindow { nonisolated(unsafe) static var s: CGFloat = 1; override var backingScaleFactor: CGFloat { Self.s } }
@main enum Snap {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        let model = AppModel()
        let cal = Calendar.current, day = cal.date(from: DateComponents(year: 2026, month: 11, day: 20))!
        func at(_ d: Int, _ h: Double) -> Date { cal.date(byAdding: .day, value: d, to: day)!.addingTimeInterval(h * 3600) }
        var t = WorkTimer()
        for (d, h) in [(-6, 0.0), (-5, 0.0), (-4, 7.8233), (-3, 8.1147), (-2, 6.5419), (-1, 7.3781)] where h > 0 {
            t.start(at: at(d, 9)); t.pause(at: at(d, 9 + h))
        }
        t.start(at: at(0, 9.1)); t.pause(at: at(0, 12.4))
        var paused = t
        paused.start(at: at(0, 13.2)); paused.pause(at: at(0, 13.2 + 2.405))
        t.start(at: at(0, 13.2))
        let now = at(0, 13.2 + 2.405)
        func set(_ engine: WorkTimer, pulse: Bool) { model.engine = engine; model.now = now; model.pulseLit = pulse; model.resumeReminderDue = pulse; model.reminderStatus = "Counting work · no resume reminder needed." }
        func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func shot<V: View>(_ name: String, _ size: CGSize, scale: CGFloat, _ view: V) {
            SharpWindow.s = scale; let w = SharpWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: view.environment(\.displayScale, scale).environment(\.controlActiveState, .key)); w.contentView = host; w.orderFrontRegardless(); spin(1.5)
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            host.cacheDisplay(in: host.bounds, to: rep)
            print("IMG \(name) \(rep.representation(using: .png, properties: [:])!.base64EncodedString())"); print("IMG \(name)-pdf \(host.dataWithPDF(inside: host.bounds).base64EncodedString())"); w.orderOut(nil)
        }
        let place = TimerPlacement()
        set(t, pulse: false)
        shot("pill", PillView.size, scale: 6, PillView(model: model, placement: place))
        shot("tag", TagView.size, scale: 6, TagView(model: model, placement: place, open: {}))
        shot("dash", CGSize(width: 500, height: 610), scale: 3, DashboardView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        set(paused, pulse: true)
        shot("pill-pulse", PillView.size, scale: 6, PillView(model: model, placement: place))
        shot("tag-pulse", TagView.size, scale: 6, TagView(model: model, placement: place, open: {}))
        func vector<V: View>(_ name: String, _ view: V) {
            let data = NSMutableData()
            ImageRenderer(content: view.environment(\.colorScheme, .dark)).render { size, draw in
                var box = CGRect(origin: .zero, size: size)
                let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
                c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF()
            }
            print("IMG \(name)-vec \((data as Data).base64EncodedString())")
        }
        vector("pill-pulse", PillView(model: model, placement: place)); vector("tag-pulse", TagView(model: model, placement: place, open: {}))
        set(t, pulse: false)
        vector("pill", PillView(model: model, placement: place)); vector("tag", TagView(model: model, placement: place, open: {}))
    }
}
