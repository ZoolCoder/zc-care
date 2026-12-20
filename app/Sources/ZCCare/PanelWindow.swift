import AppKit
import SwiftUI

/// The panel in a floating window, for a bar that hides the macOS menu bar:
/// SketchyBar's item opens zccare://panel, and the panel drops down under the
/// click, like the menu bar one.
@MainActor
final class PanelWindow: NSObject, NSWindowDelegate {
    private let store: Store
    private var panel: NSPanel?
    private var host: NSHostingController<AnyView>?
    /// Where the panel's top edge stays while its content grows and shrinks.
    private var top: CGFloat = 0
    private var anchorX: CGFloat = 0
    private var detailsOnRight = false
    private var bounds = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
    /// When a click elsewhere last closed the panel: a click on the bar item
    /// closes it that way first, and must not open it again.
    private var closedAt = Date.distantPast
    private var waitingForIdle = false

    init(store: Store) {
        self.store = store
    }

    func toggle() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
        } else if Date.now.timeIntervalSince(closedAt) > 0.4 {
            showDashboard()
        }
    }

    func showDashboard() {
        if store.busy == nil {
            store.tab = .mac
            store.macDetail = nil
        }
        show()
    }

    /// Opens the panel, or keeps it open: a notification or the hotkey.
    func show() {
        let panel = self.panel ?? make()
        self.panel = panel
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return }
        let frame = screen.frame
        // Expand toward the side with room, keeping the dashboard under the pointer.
        let right = mouse.x < screen.visibleFrame.midX
        if bounds != screen.visibleFrame || right != detailsOnRight {
            bounds = screen.visibleFrame
            detailsOnRight = right
            host?.rootView = root
        }
        anchorX = mouse.x - PanelView.width / 2
        top = min(frame.maxY - 46, bounds.maxY - 6)
        resize(content.size)
        panel.makeKeyAndOrderFront(nil)
        store.refreshIfStale()
    }

    private func make() -> NSPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
                             backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.goBack = { [weak store] in
            guard let store else { return false }
            if store.macDetail != nil { store.macDetail = nil; return true }
            if store.tab != .mac { store.tab = .mac; return true }
            return false
        }
        // The panel draws its own background: no blur behind it to keep live.
        let host = NSHostingController(rootView: root)
        host.sizingOptions = []
        panel.contentViewController = host
        self.host = host
        observeSize()
        return panel
    }

    private var content: PanelView { PanelView(store: store, screenSize: bounds.size, detailsOnRight: detailsOnRight) }
    private var root: AnyView { AnyView(content.environment(\.panelHost, .window)) }

    /// An NSPanel can keep its old frame when its hosting view shrinks.
    /// Resize between SwiftUI layout passes and keep the dashboard anchored.
    private func observeSize() {
        withObservationTracking { _ = content.size } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.panel?.isVisible == true { self.resize(self.content.size) }
                self.observeSize()
            }
        }
    }

    private func resize(_ size: CGSize) {
        let origin = detailsOnRight ? anchorX : anchorX + PanelView.width - size.width
        let x = min(max(origin, bounds.minX + 8), bounds.maxX - size.width - 8)
        panel?.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    /// The Mac tab samples only while someone can see it.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let panel else { return }
        if !panel.occlusionState.contains(.visible) {
            store.monitor.stop(host: .window)
        } else if store.tab == .mac {
            store.monitor.start(host: .window)
        }
    }

    /// Clicking elsewhere closes the panel, but not an alert the panel asked.
    /// While a job runs the panel stays open to show it, and closes once the
    /// job ends if the focus is still elsewhere.
    func windowDidResignKey(_ notification: Notification) {
        guard NSApp.modalWindow == nil else { return }
        guard store.busy == nil else { return closeWhenIdle() }
        close()
    }

    private func close() {
        panel?.orderOut(nil)
        closedAt = .now
    }

    private func closeWhenIdle() {
        guard !waitingForIdle else { return }
        waitingForIdle = true
        let store = store
        withObservationTracking { _ = store.busy } onChange: { [weak self] in
            Task { @MainActor in self?.busyChanged() }
        }
    }

    private func busyChanged() {
        waitingForIdle = false
        if store.busy != nil { return closeWhenIdle() }
        if let panel, panel.isVisible, !panel.isKeyWindow { close() }
    }
}

/// A borderless panel takes key only when it says it can, which its buttons
/// and the config chooser need.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// Escape goes back one level before dismissing the dashboard.
    var goBack: (() -> Bool)?
    override func cancelOperation(_ sender: Any?) {
        if goBack?() != true { orderOut(nil) }
    }
}
