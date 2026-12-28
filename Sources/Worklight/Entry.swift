import AppKit
import SwiftUI
import WorklightCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var timer: FloatingTimer!
    private var updater: Updater!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var prompt: NSPanel?
    private var defaults: UserDefaults {
        ProcessInfo.processInfo.arguments.contains("--data-dir")
            ? UserDefaults(suiteName: "app.worklight.preview")! : .standard
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar app: no Dock tile and no accidental activation on timer clicks.
        NSApp.setActivationPolicy(.accessory)
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Worklight")
        appMenu.addItem(withTitle: "Today & settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Worklight", action: #selector(quit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
        updater = Updater(isRunning: { [weak self] in self?.model.isRunning ?? false })
        timer = FloatingTimer(model: model, defaults: defaults, showMenu: { [weak self] in self?.openTimerMenu() })

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "WorklightStatusItem"
        statusItem.isVisible = true
        statusItem.button?.image = NSImage(systemSymbolName: "stopwatch", accessibilityDescription: "Worklight")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.target = self
        statusItem.button?.action = #selector(openStatusMenu)
        model.showMenu = { [weak self] in self?.openTimerMenu() }
        model.showReturn = { [weak self] in self?.showPrompt(.returned) }
        model.dismissPrompt = { [weak self] in self?.prompt?.orderOut(nil) }
        model.showSettings = { [weak self] in self?.openSettings() }
        model.showFallbackReminder = { [weak self] in self?.showPrompt(.reminder) }
        model.showFallbackTarget = { [weak self] in self?.showPrompt(.target) }
        model.onTick = { [weak self] in
            guard let self else { return }
            self.statusItem.button?.toolTip = "Worklight · \(clockString(self.model.total)) · \(self.model.caption.lowercased())"
            self.statusItem.button?.image = NSImage(systemSymbolName: self.model.pulseLit ? "exclamationmark.circle.fill" : "stopwatch", accessibilityDescription: self.model.resumeReminderDue ? "Worklight · resume reminder" : "Worklight")
            self.statusItem.button?.image?.isTemplate = true
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        model.launch()
        if ProcessInfo.processInfo.arguments.contains(Updater.resumeArgument), model.engine.mode == .paused { model.resume() }
        if !defaults.bool(forKey: "hasLaunched") {
            defaults.set(true, forKey: "hasLaunched")
            openSettings()
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let heading = NSMenuItem(title: "Today  \(clockString(model.total)) / \(String(format: "%g", model.preferences.targetHours))h", action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        menu.addItem(.separator())
        add(menu, model.engine.awayStart != nil ? "Review away time…" : model.isRunning ? "Pause work" : "Start / resume work", #selector(toggle))
        add(menu, "Snooze reminders for 10 min", #selector(snooze), enabled: model.engine.mode == .paused)
        add(menu, "Finish day", #selector(finish), enabled: model.engine.mode != .finished && model.engine.awayStart == nil)
        menu.addItem(.separator())
        add(menu, "Today & settings…", #selector(openSettings), key: ",")
        add(menu, timer.isTucked ? "Keep timer open" : "Tuck to side", #selector(toggleTuck))
        add(menu, "Move timer to bottom-right", #selector(resetPosition))
        menu.addItem(.separator())
        add(menu, updater.activity ?? "Check for Updates…", #selector(checkForUpdates), enabled: updater.activity == nil)
        add(menu, "Quit Worklight", #selector(quit), key: "q")
        return menu
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", enabled: Bool = true) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self; item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc private func openStatusMenu() {
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func openTimerMenu() {
        makeMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func toggle() { model.toggle() }
    @objc private func snooze() { model.snooze() }
    @objc private func finish() { model.finish() }
    @objc private func toggleTuck() { if timer.isTucked { timer.open() } else { timer.tuck() } }
    @objc private func resetPosition() { timer.resetPosition() }
    @objc private func checkForUpdates() { updater.check() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 610),
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Worklight"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MainView(model: model))
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func showPrompt(_ kind: PromptKind) {
        guard !model.isAway else { return }
        // Away-time classification always takes priority over gentle nudges.
        if model.engine.awaitingReturnDecision && kind != .returned { return }
        prompt?.orderOut(nil)
        let hosting = FirstClickHostingView(rootView: PromptView(model: model, kind: kind))
        let size = hosting.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "Worklight"
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = hosting
        p.setContentSize(size)
        if let s = NSScreen.screens.first {
            let f = s.visibleFrame
            let y = min(f.maxY - p.frame.height - 12, timer.frame.maxY + 12)
            p.setFrameOrigin(NSPoint(x: max(f.minX + 12, min(timer.frame.maxX - p.frame.width, f.maxX - p.frame.width - 12)), y: max(f.minY + 12, y)))
        }
        prompt = p
        // Draw attention without taking keyboard focus away from another app.
        p.orderFrontRegardless()
    }

    @objc private func displaysChanged() { timer.reposition() }
    @objc private func spaceChanged() { timer.bringForward() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshNotificationStatus()
        model.refreshLaunchAtLoginStatus()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { model.prepareToQuit() }
}

@main
enum WorklightMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
