import AppKit
import SwiftUI
@main enum Snap {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        let model = AppModel()
        let cal = Calendar.current, day = cal.startOfDay(for: Date())
        func at(_ d: Int, _ h: Double) -> Date { cal.date(byAdding: .day, value: d, to: day)!.addingTimeInterval(h * 3600) }
        var t = WorkTimer()
        for (d, h) in [(-6, 7.82), (-5, 8.11), (-4, 6.54), (-3, 8.03), (-2, 0.0), (-1, 7.37)] where h > 0 {
            t.start(at: at(d, 9)); t.pause(at: at(d, 9 + h))
        }
        t.start(at: at(0, 9.1)); t.pause(at: at(0, 12.4))
        var paused = t
        paused.start(at: at(0, 13.2)); paused.pause(at: at(0, 13.2 + 2.405))
        t.start(at: at(0, 13.2))
        let now = at(0, 13.2 + 2.405)
        func set(_ engine: WorkTimer, pulse: Bool) { model.engine = engine; model.now = now; model.pulseLit = pulse }
        func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func shot<V: View>(_ name: String, _ size: CGSize, scale: CGFloat, _ view: V) {
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 200), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: view); w.contentView = host; w.orderFrontRegardless(); spin(1.5)
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            host.cacheDisplay(in: host.bounds, to: rep)
            print("IMG \(name) \(rep.representation(using: .png, properties: [:])!.base64EncodedString())"); w.orderOut(nil)
        }
        let place = TimerPlacement()
        set(t, pulse: false)
        shot("pill", PillView.size, scale: 6, PillView(model: model, placement: place))
        shot("tag", TagView.size, scale: 6, TagView(model: model, placement: place, open: {}))
        shot("dash", CGSize(width: 500, height: 610), scale: 3, DashboardView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        set(paused, pulse: true)
        shot("pill-pulse", PillView.size, scale: 6, PillView(model: model, placement: place))
        shot("tag-pulse", TagView.size, scale: 6, TagView(model: model, placement: place, open: {}))
        for (n, s) in [("halo-pill", PillView.size), ("halo-tag", TagView.size)] {
            let r = ImageRenderer(content: PulseHaloView(model: model).frame(width: s.width + 64, height: s.height + 64)); r.scale = 6
            if let c = r.cgImage { print("IMG \(n) \(NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])!.base64EncodedString())") }
        }
    }
}
