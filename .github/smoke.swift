import AppKit
func windows() -> [CGRect] {
    let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
    return l.filter { $0[kCGWindowOwnerName as String] as? String == "Worklight" && ($0[kCGWindowLayer as String] as? Int ?? 0) == 3 }
        .compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
}
func wait(_ s: Double) { usleep(UInt32(s * 1e6)) }
func mouse(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left) {
    CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: b)!.post(tap: .cghidEventTap); wait(0.03)
}
func key(_ k: CGKeyCode) { for d in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: d)!.post(tap: .cghidEventTap); wait(0.05) } }
func click(_ p: CGPoint) { mouse(.mouseMoved, p); mouse(.leftMouseDown, p); mouse(.leftMouseUp, p) }
func right(_ p: CGPoint) { mouse(.mouseMoved, p); mouse(.rightMouseDown, p, .right); mouse(.rightMouseUp, p, .right); wait(0.8) }
func drag(_ a: CGPoint, _ b: CGPoint) {
    mouse(.mouseMoved, a); mouse(.leftMouseDown, a)
    for i in 1...20 { let f = CGFloat(i) / 20; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) }
    mouse(.leftMouseUp, b); wait(0.5)
}
func shot(_ n: String, _ r: CGRect? = nil) {
    let p = "/tmp/\(n).png", t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    let s = NSScreen.screens[0].frame
    let r = r ?? CGRect(x: s.width - 420, y: s.height - 420, width: 420, height: 420)
    t.arguments = ["-x", "-R\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", p]; try! t.run(); t.waitUntilExit()
    if let d = try? Data(contentsOf: URL(fileURLWithPath: p)) { print("IMG \(n) \(d.base64EncodedString())") } else { print("no shot \(n)") }
}
func pill() -> CGRect { windows().first { $0.width == 172 } ?? .zero }
func tag() -> CGRect { windows().first { $0.width == 72 } ?? .zero }
func log(_ s: String) { print("STEP \(s): \(windows())") }
let screen = NSScreen.screens[0].frame, away = CGPoint(x: 600, y: 300)
print("screen", screen, NSScreen.screens[0].visibleFrame, "AX", AXIsProcessTrusted())
if CommandLine.arguments.last == "update" {
    let p = tag() == .zero ? pill() : tag()
    right(CGPoint(x: p.midX, y: p.midY)); key(8); shot("update-menu"); key(36); wait(6)
    shot("update-alert", screen); key(36); wait(20); shot("updated"); exit(0)
}
if CommandLine.arguments.last == "play" {
    mouse(.mouseMoved, CGPoint(x: tag().midX, y: tag().midY)); wait(1)
    click(CGPoint(x: pill().minX + 25, y: pill().midY)); wait(3); mouse(.mouseMoved, away); wait(1); exit(0)
}
if CommandLine.arguments.last == "tick" {
    for i in 0..<4 { shot("tick\(i)", CGRect(x: screen.width - 200, y: tag().minY - 60, width: 200, height: 150)); wait(i == 2 ? 62 : 2) }; exit(0)
}
if CommandLine.arguments.last == "pulse" {
    for i in 0..<5 { shot("pulse\(i)", CGRect(x: screen.width - 200, y: tag().minY - 60, width: 200, height: 150)); wait(0.6) }; log("pulse"); exit(0)
}
log("open"); let start = pill(); shot("open")
right(CGPoint(x: start.midX + 20, y: start.midY)); shot("menu"); key(53); wait(0.4)
right(CGPoint(x: start.minX + 25, y: start.midY)); shot("menu-over-button"); key(53); wait(0.4)
let grab = CGPoint(x: start.midX + 20, y: start.midY)
drag(grab, CGPoint(x: screen.width - 1, y: grab.y - 60)); mouse(.mouseMoved, away); wait(1)
log("tucked"); shot("tucked")
mouse(.mouseMoved, CGPoint(x: tag().midX, y: tag().midY)); wait(0.35); shot("sliding"); wait(0.6); log("peek"); shot("peek")
click(CGPoint(x: pill().minX + 25, y: pill().midY)); wait(1.5); log("still peeking after play"); shot("peek-working")
mouse(.mouseMoved, away); wait(1.2); log("retucked"); shot("tag-working")
let t = tag(); drag(CGPoint(x: t.midX, y: t.midY), CGPoint(x: t.midX - 5, y: t.midY - 100)); mouse(.mouseMoved, away); wait(1); log("tag dragged up")
click(CGPoint(x: tag().midX, y: tag().midY)); mouse(.mouseMoved, away); wait(1.2); log("click opens"); print("restored position", pill() == start)
drag(grab, CGPoint(x: 1, y: 500)); mouse(.mouseMoved, away); wait(1); log("left"); shot("left", CGRect(x: 0, y: 300, width: 420, height: 300))
mouse(.mouseMoved, CGPoint(x: tag().midX, y: tag().midY)); wait(1); let q = pill()
drag(CGPoint(x: q.midX + 20, y: q.midY), CGPoint(x: q.midX + 320, y: q.midY)); mouse(.mouseMoved, away); wait(1); log("dragged away stays open")
drag(CGPoint(x: pill().midX + 20, y: pill().midY), CGPoint(x: screen.width - 1, y: 500)); mouse(.mouseMoved, away); wait(1); log("tucked for restart")
