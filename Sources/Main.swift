import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store: MonitorStore
    private var statusItem: NSStatusItem?
    private lazy var panel = MenuPanel(store: store)
    private var subscription: AnyCancellable?
    private var pendingQuit: AnyCancellable?
    init(store: MonitorStore) { self.store = store }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.imagePosition = .imageOnly
        subscription = store.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.updateStatus() } }
        updateStatus(); store.start()
        DispatchQueue.main.async { [weak self] in self?.showPanel() }
    }
    // Finder and Spotlight send a reopen event when the menu app is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard store.shutdownPhase == .sending else { return .terminateNow }
        // Keep ownership of the bounded child process until it exits or times out.
        pendingQuit = store.$shutdownPhase.filter { $0 != .sending }.first().sink { _ in
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) { store.stop() }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel.isVisible && !panel.position() { panel.orderOut(nil) }
    }
    @objc private func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            showPanel()
        }
    }
    private func showPanel() {
        guard let button = statusItem?.button else { return }
        panel.show(below: button)
        store.refresh()
    }
    private func updateStatus() {
        guard let button = statusItem?.button else { return }
        if let stats = store.current {
            let data = columns(for: stats)
            button.image = StatusArtwork.make(data, caution: stats.warning != nil, demo: store.isDemo)
            button.toolTip = (store.isDemo ? "Demo · " : "Pi · ") + data.map { "\($0.label) \($0.value)" }.joined(separator: " · ") + (stats.warning.map { " · \($0)" } ?? "")
            button.setAccessibilityLabel(button.toolTip)
        } else {
            let title = store.configuredAddress.isEmpty ? "Pi setup" : (store.connection == "Connecting…" ? "Pi connecting" : "Pi offline")
            button.image = StatusArtwork.message(title)
            button.toolTip = store.connection
            button.setAccessibilityLabel("Pi Monitor: \(store.connection)")
        }
        if panel.isVisible { panel.position() }
    }
}
enum StatusArtwork {
    static func make(_ values: [MetricColumn], caution: Bool, demo: Bool) -> NSImage {
        let start: CGFloat = demo ? 46 : 25
        let w: CGFloat = start + 191, h: CGFloat = 23
        let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            let plain: NSColor = .black
            func draw(_ s: String, x: CGFloat, y: CGFloat, font: NSFont, color: NSColor = .black) {
                (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
            }
            draw(demo ? "Demo" : (caution ? "Pi!" : "Pi"), x: 1, y: 4, font: .systemFont(ofSize: 13, weight: .semibold), color: plain)
            for (i, c) in values.enumerated() {
                let x = start + CGFloat(i) * 38
                draw(c.label, x: x, y: 13, font: .systemFont(ofSize: 8, weight: .medium))
                draw(c.value, x: x, y: -1, font: .monospacedDigitSystemFont(ofSize: 13, weight: .regular))
            }
            return true
        }
        image.isTemplate = true; return image
    }
    static func message(_ s: String) -> NSImage {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let size = (s as NSString).size(withAttributes: attrs)
        let image = NSImage(size: NSSize(width: ceil(size.width) + 4, height: 23), flipped: false) { _ in
            (s as NSString).draw(at: NSPoint(x: 2, y: 4), withAttributes: attrs); return true
        }
        image.isTemplate = true; return image
    }
}
@main struct PiMenuMonitor {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    static func main() {
        if CommandLine.arguments.contains("--check-version") { print("Pi Menu Monitor \(version)"); return }
        if CommandLine.arguments.contains("--check-json") {
            do { let stats = try PiStats.decode(FileHandle.standardInput.readDataToEndOfFile()); print(columns(for: stats).map { "\($0.label) \($0.value)" }.joined(separator: " · ")) }
            catch { fputs("Invalid pi-stats.v1 JSON\n", stderr); exit(1) }
            return
        }
        var sample: PiStats?
        if CommandLine.arguments.contains("--demo") {
            guard let url = Bundle.main.url(forResource: "pi-stats.v1", withExtension: "json"),
                  let decoded = try? PiStats.decode(Data(contentsOf: url)) else {
                fputs("Missing or invalid demo fixture\n", stderr)
                exit(1)
            }
            sample = decoded
        }
        // Launch Services handles ordinary reopens. Also prevent a second poller
        // if a developer runs the binary directly or forces another launch.
        // The offline demo has its own lock so it never switches to live data.
        let mode = sample == nil ? "live" : "demo"
        let lock = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.givtaj.PiMenuMonitor.\(mode).lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW, 0o600)
        if fd == -1 {
            if errno == EWOULDBLOCK { return }
            perror("Pi Menu Monitor instance lock")
            exit(1)
        }
        defer { close(fd) }
        let app = NSApplication.shared
        let delegate = AppDelegate(store: MonitorStore(sample: sample))
        withExtendedLifetime(delegate) { app.delegate = delegate; app.run() }
    }
}
