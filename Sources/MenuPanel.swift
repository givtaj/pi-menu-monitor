import AppKit
import Combine
import SwiftUI

/// A borderless panel lets us keep the top fixed when the SwiftUI content grows.
final class MenuPanel: NSPanel {
    private let store: MonitorStore
    private weak var anchorButton: NSStatusBarButton?
    private var anchorChanges: AnyCancellable?
    private var contentHeight: CGFloat
    override var canBecomeKey: Bool { true }

    init(store: MonitorStore) {
        self.store = store
        let content = MenuPopover(store: store)
        contentHeight = NSHostingView(rootView: content.frame(width: PanelLayout.width)).fittingSize.height
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]

        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 16
        backdrop.layer?.masksToBounds = true
        contentView = backdrop

        let host = NSHostingView(rootView: ScrollView(.vertical) {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                DispatchQueue.main.async { self?.resize(to: height) }
            }
        })
        host.sizingOptions = []
        host.frame = backdrop.bounds
        host.autoresizingMask = [.width, .height]
        backdrop.addSubview(host)
    }

    func show(below button: NSStatusBarButton, attemptsLeft: Int = 10) {
        anchorButton = button
        // On launch the system can finish placing the status item a few frames later.
        guard position() else {
            if attemptsLeft > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak button] in
                    guard let self, let button, !self.isVisible else { return }
                    self.show(below: button, attemptsLeft: attemptsLeft - 1)
                }
            }
            return
        }
        // The system can move or resize the button after the first live reading.
        let center = NotificationCenter.default
        anchorChanges = center.publisher(for: NSWindow.didMoveNotification, object: button.window)
            .merge(with: center.publisher(for: NSWindow.didResizeNotification, object: button.window))
            .sink { [weak self] _ in
                if let self, self.isVisible { self.position() }
            }
        makeKeyAndOrderFront(nil)
    }

    @discardableResult
    func position() -> Bool {
        guard let button = anchorButton, let window = button.window, let screen = window.screen else { return false }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        // The button may be inset vertically. Also clear the full menu bar on auto-hide displays.
        let anchor = CGRect(x: rect.minX, y: min(rect.minY, window.frame.minY),
                            width: rect.width, height: rect.height)
        guard let next = PanelLayout.frame(anchor: anchor, visible: screen.visibleFrame,
                                           contentHeight: contentHeight) else { return false }
        if frame != next { setFrame(next, display: true) }
        return true
    }

    private func resize(to height: CGFloat) {
        guard height > 0, contentHeight != height else { return }
        contentHeight = height
        if isVisible { position() }
    }

    override func orderOut(_ sender: Any?) {
        // Never reopen the panel on an armed confirmation.
        if store.showShutdown { store.showShutdown = false }
        super.orderOut(sender)
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() {
        super.resignKey()
        if isVisible { orderOut(nil) }
    }
}
