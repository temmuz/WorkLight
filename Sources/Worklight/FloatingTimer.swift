import AppKit
import SwiftUI
import WorklightCore

final class FloatingPanel: NSPanel {
    var onMenu: (() -> Void)?
    var onClick: (() -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onDrop: (() -> Void)?
    var onHover: (() -> Void)?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(title: String, size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.title = title
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        animationBehavior = .none
    }

    // Catch menu clicks here so they work everywhere, including over SwiftUI buttons.
    override func sendEvent(_ event: NSEvent) {
        if let onMenu, event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            onMenu()
        } else {
            super.sendEvent(event)
        }
    }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Tells clicks from drags and forwards both, plus hovering, to its panel.
struct DragArea: NSViewRepresentable {
    final class Grip: NSView {
        private var start: (mouse: NSPoint, origin: NSPoint)?
        private var dragging = false
        private var panel: FloatingPanel? { window as? FloatingPanel }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { panel?.onHover?() }
        override func mouseMoved(with event: NSEvent) { panel?.onHover?() }
        override func mouseDown(with event: NSEvent) {
            guard let panel else { return }
            start = (NSEvent.mouseLocation, panel.frame.origin)
            dragging = false
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - start.mouse.x, dy = mouse.y - start.mouse.y
            if !dragging && hypot(dx, dy) < 3 { return }
            dragging = true
            panel?.onDrag?(NSPoint(x: start.origin.x + dx, y: start.origin.y + dy))
        }
        override func mouseUp(with event: NSEvent) {
            guard start != nil else { return }
            start = nil
            if dragging { panel?.onDrop?() } else { panel?.onClick?() }
            dragging = false
        }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ nsView: Grip, context: Context) {}
}

final class TimerPlacement: ObservableObject {
    @Published var edge: ScreenEdge = .right
    /// Moves the timer's content within its window, so sliding never spills onto another display.
    @Published var slide: CGFloat = 0
}

/// Owns the floating timer, its edge tag and the reminder halo, and moves between them.
@MainActor
final class FloatingTimer {
    private enum State { case open, tucked, peeking }

    private let model: AppModel
    private let defaults: UserDefaults
    private let placement = TimerPlacement()
    private let pill = FloatingPanel(title: "Worklight timer", size: PillView.size)
    private let tag = FloatingPanel(title: "Worklight tag", size: TagView.size)
    private let halo = FloatingPanel(title: "Worklight reminder glow", size: .zero)
    private var state = State.open
    private var hoverTimer: Timer?
    private var leaveTimer: Timer?
    private var outsideSince: Date?
    private var transition = 0
    private static let slideDuration = 0.18
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var screen: NSRect? { NSScreen.screens.first?.visibleFrame }

    var isTucked: Bool { state != .open }
    /// The visible timer or tag, for placing related windows.
    var frame: NSRect { state == .tucked ? tag.frame : pill.frame }

    init(model: AppModel, defaults: UserDefaults, showMenu: @escaping () -> Void) {
        self.model = model
        self.defaults = defaults
        pill.identifier = .init("WorklightPill")
        pill.contentView = FirstClickHostingView(rootView: PillView(model: model, placement: placement))
        pill.hasShadow = true
        pill.onMenu = showMenu
        pill.onDrag = { [weak self] in self?.dragPill(to: $0) }
        pill.onDrop = { [weak self] in self?.dropPill() }
        pill.onClick = { [weak self] in self?.open() }

        tag.identifier = .init("WorklightTag")
        tag.contentView = FirstClickHostingView(rootView: TagView(model: model, placement: placement,
            open: { [weak self] in self?.open() }))
        tag.hasShadow = true
        tag.onMenu = showMenu
        tag.onDrag = { [weak self] in self?.dragTag(to: $0) }
        tag.onDrop = { [weak self] in self?.saveTag() }
        tag.onClick = { [weak self] in self?.open() }
        tag.onHover = { [weak self] in self?.hoverTag() }

        halo.hasShadow = false
        halo.ignoresMouseEvents = true
        halo.contentView = NSHostingView(rootView: PulseHaloView(model: model))

        if let saved = defaults.string(forKey: "tuckedEdge"), let edge = ScreenEdge(rawValue: saved) {
            placement.edge = edge
            state = .tucked
        }
        reposition()
    }

    /// Puts everything back where it belongs, for example after a display change.
    func reposition() {
        guard let screen else { return }
        stopTimers()
        transition += 1
        placement.slide = 0
        if state == .open {
            let right = defaults.object(forKey: "rightInset") as? Double ?? 18
            let bottom = defaults.object(forKey: "bottomInset") as? Double ?? 18
            let wanted = NSRect(x: screen.maxX - PillView.size.width - right, y: screen.minY + bottom,
                width: PillView.size.width, height: PillView.size.height)
            pill.setFrame(EdgeTuck.clamp(wanted, to: screen), display: true)
        } else {
            state = .tucked
            let midY = screen.minY + (defaults.object(forKey: "tagMidInset") as? Double ?? 48)
            tag.setFrame(EdgeTuck.flushFrame(size: TagView.size, edge: placement.edge, midY: midY, on: screen), display: true)
        }
        showCurrent()
    }

    func bringForward() {
        halo.orderFrontRegardless()
        (state == .tucked ? tag : pill).orderFrontRegardless()
    }

    func resetPosition() {
        defaults.removeObject(forKey: "rightInset")
        defaults.removeObject(forKey: "bottomInset")
        open()
    }

    func open() {
        guard state != .open else { reposition(); return }
        state = .open
        defaults.removeObject(forKey: "tuckedEdge")
        reposition()
    }

    func tuck() {
        guard state == .open, let screen else { return }
        tuck(into: EdgeTuck.nearestEdge(for: pill.frame, on: screen))
    }

    private func tuck(into edge: ScreenEdge) {
        guard let screen else { return }
        placement.edge = edge
        state = .tucked
        tag.setFrame(EdgeTuck.flushFrame(size: TagView.size, edge: edge, midY: pill.frame.midY, on: screen), display: true)
        saveTag()
        reposition()
    }

    private func saveTag() {
        guard let screen else { return }
        defaults.set(placement.edge.rawValue, forKey: "tuckedEdge")
        defaults.set(tag.frame.midY - screen.minY, forKey: "tagMidInset")
    }

    private func showCurrent() {
        let hidden = state == .tucked ? pill : tag
        placeHalo()
        bringForward()
        hidden.orderOut(nil)
    }

    private func placeHalo() {
        halo.setFrame(frame.insetBy(dx: -PulseHaloView.margin, dy: -PulseHaloView.margin), display: true)
    }

    // MARK: Dragging

    private func dragPill(to origin: NSPoint) {
        guard let screen else { return }
        let wanted = NSRect(origin: origin, size: pill.frame.size)
        pill.setFrameOrigin(EdgeTuck.clamp(wanted, to: screen, margin: 0).origin)
        placeHalo()
    }

    private func dropPill() {
        guard let screen else { return }
        // A peeking timer starts at the edge, so moving it up or down shouldn't detach it.
        if let edge = EdgeTuck.edge(for: pill.frame, on: screen, tolerance: state == .peeking ? 24 : 2) {
            tuck(into: edge)
            return
        }
        let frame = EdgeTuck.clamp(pill.frame, to: screen)
        defaults.set(screen.maxX - frame.maxX, forKey: "rightInset")
        defaults.set(frame.minY - screen.minY, forKey: "bottomInset")
        open()
    }

    private func dragTag(to origin: NSPoint) {
        guard let screen else { return }
        tag.setFrame(EdgeTuck.flushFrame(size: TagView.size, edge: placement.edge,
            midY: origin.y + TagView.size.height / 2, on: screen), display: true)
        placeHalo()
    }

    // MARK: Peeking

    private func hoverTag() {
        guard state == .tucked, hoverTimer == nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hoverTimer = nil
                if self.state == .tucked, NSEvent.pressedMouseButtons == 0,
                   self.tag.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) { self.peek() }
            }
        }
    }

    private func peek() {
        guard let screen else { return }
        state = .peeking
        transition += 1
        pill.setFrame(EdgeTuck.flushFrame(size: PillView.size, edge: placement.edge, midY: tag.frame.midY, on: screen), display: true)
        placement.slide = hiddenSlide
        showCurrent()
        slide(to: 0) {}

        // Poll the pointer rather than track it: panels swap underneath it, and the default
        // run-loop mode keeps the timer open while its menu is showing.
        outsideSince = nil
        leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .peeking else { return }
                if NSEvent.pressedMouseButtons != 0
                    || self.pill.frame.insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation) {
                    self.outsideSince = nil
                } else if let since = self.outsideSince {
                    if Date().timeIntervalSince(since) >= 0.5 { self.endPeek() }
                } else {
                    self.outsideSince = Date()
                }
            }
        }
    }

    private func endPeek() {
        stopTimers()
        slide(to: hiddenSlide) { [weak self] in
            guard let self, self.state == .peeking else { return }
            self.state = .tucked
            self.reposition()
        }
    }

    private var hiddenSlide: CGFloat { placement.edge == .left ? -PillView.size.width : PillView.size.width }

    private func slide(to value: CGFloat, completion: @escaping () -> Void) {
        transition += 1
        let current = transition
        pill.hasShadow = false
        let duration = reduceMotion ? 0 : Self.slideDuration
        // Let SwiftUI render the starting offset before animating away from it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.transition == current else { return }
            withAnimation(self.reduceMotion ? nil : .easeOut(duration: duration)) { self.placement.slide = value }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pill.hasShadow = true
                self.pill.invalidateShadow()
                if self.transition == current { completion() }
            }
        }
    }

    private func stopTimers() {
        hoverTimer?.invalidate(); hoverTimer = nil
        leaveTimer?.invalidate(); leaveTimer = nil
    }
}
