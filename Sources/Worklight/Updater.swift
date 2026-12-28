import AppKit
import CryptoKit
import WorklightCore

/// Checks GitHub releases when asked, then replaces and relaunches the app.
@MainActor
final class Updater {
    static let resumeArgument = "--resume-after-update"
    private nonisolated static let latestURL = URL(string: "https://api.github.com/repos/temmuz/WorkLight/releases/latest")!
    private static let releasesPage = URL(string: "https://github.com/temmuz/WorkLight/releases/latest")!

    /// Shown in place of the menu item's title while an update is in progress.
    private(set) var activity: String?
    private let isRunning: @MainActor () -> Bool
    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    init(isRunning: @escaping @MainActor () -> Bool) { self.isRunning = isRunning }

    func check() {
        guard activity == nil else { return }
        activity = "Checking for updates…"
        Task {
            defer { activity = nil }
            do {
                let release = try await Self.latestRelease()
                guard release.isNewer(than: currentVersion) else {
                    alert("You’re up to date.", "Worklight \(currentVersion) is the latest version.")
                    return
                }
                guard !release.assets.isEmpty else {
                    alert("Worklight \(release.version) is almost ready.", "The update is still being prepared. Try again in a few minutes.")
                    return
                }
                guard alert("Worklight \(release.version) is available.",
                    "You have \(currentVersion). Worklight will download the update and restart. Your history is kept, and a running timer continues afterwards.",
                    buttons: ["Update and Restart", "Later"]) == .alertFirstButtonReturn else { return }
                guard let image = release.diskImage else { throw UpdateError.noVerifiedDownload }
                activity = "Updating to \(release.version)…"
                let appURL = Bundle.main.bundleURL
                try await Self.install(image: image.url, sha256: image.sha256, version: release.version, over: appURL)
                try relaunch(appURL)
            } catch {
                if alert("The update didn’t finish.",
                    "\(error.localizedDescription)\n\nYou can download it from GitHub and replace Worklight in Applications yourself.",
                    buttons: ["Open Download Page", "Cancel"]) == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(Self.releasesPage)
                }
            }
        }
    }

    @discardableResult
    private func alert(_ title: String, _ message: String, buttons: [String] = ["OK"]) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    private func relaunch(_ appURL: URL) throws {
        var arguments = ProcessInfo.processInfo.arguments.dropFirst().filter { $0 != Self.resumeArgument }
        if isRunning() { arguments.append(Self.resumeArgument) }
        // Wait for this copy to save and exit before opening its replacement.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "pid=$1; app=$2; shift 2; while kill -0 \"$pid\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$app\" --args \"$@\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), appURL.path] + arguments
        try process.run()
        NSApp.terminate(nil)
    }

    private nonisolated static func latestRelease() async throws -> AppRelease {
        var request = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unavailable }
        return try JSONDecoder().decode(AppRelease.self, from: data)
    }

    private nonisolated static func install(image: URL, sha256: String, version: String, over appURL: URL) async throws {
        let files = FileManager.default
        guard appURL.pathExtension == "app", !appURL.path.contains("/AppTranslocation/"),
              files.isWritableFile(atPath: appURL.deletingLastPathComponent().path) else { throw UpdateError.notReplaceable }

        let (temporary, response) = try await URLSession.shared.download(from: image)
        // On the app's own volume, so the final swap is atomic.
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true)
        defer { try? files.removeItem(at: work); try? files.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unavailable }
        let hash = SHA256.hash(data: try Data(contentsOf: temporary)).map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { throw UpdateError.invalidDownload }

        let dmg = work.appendingPathComponent("Worklight.dmg")
        let mount = work.appendingPathComponent("mount")
        let staged = work.appendingPathComponent("Worklight.app")
        try files.moveItem(at: temporary, to: dmg)
        try files.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", "attach", dmg.path, "-nobrowse", "-readonly", "-mountpoint", mount.path)
        do {
            defer { try? run("/usr/bin/hdiutil", "detach", mount.path, "-force") }
            try run("/usr/bin/ditto", mount.appendingPathComponent("Worklight.app").path, staged.path)
        }
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", staged.path)
        let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == "app.worklight.timer",
              info?["CFBundleShortVersionString"] as? String == version else { throw UpdateError.invalidDownload }
        _ = try files.replaceItemAt(appURL, withItemAt: staged)
    }

    private nonisolated static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.toolFailed(URL(fileURLWithPath: tool).lastPathComponent) }
    }
}

private enum UpdateError: LocalizedError {
    case unavailable, noVerifiedDownload, invalidDownload, notReplaceable, toolFailed(String)
    var errorDescription: String? {
        switch self {
        case .unavailable: return "GitHub didn’t return the update. Check your connection and try again later."
        case .noVerifiedDownload: return "This release has no download that Worklight can verify."
        case .invalidDownload: return "The download didn’t match the published release, so it wasn’t installed."
        case .notReplaceable: return "Worklight can’t replace itself where it is now. Move it to Applications first."
        case .toolFailed(let tool): return "The update couldn’t be prepared (\(tool) failed)."
        }
    }
}
