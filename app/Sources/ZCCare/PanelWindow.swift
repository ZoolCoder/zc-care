import AppKit
import SwiftUI
import ZCCareCore

/// The status item, hotkey and URL routes share one dashboard. Its frame
/// stays fixed for the whole visit, even as the status readings change width.
@MainActor
final class PanelWindow: NSObject, NSWindowDelegate {
    private let store: Store
    private lazy var dashboard = makePanel(title: "ZC Care Dashboard")
    private lazy var inspector = makePanel(title: "ZC Care Details")
    private var placement: MenuPlacement?
    private var presented: MacDetail?
    private var closedAt = Date.distantPast
    private var waitingForIdle = false
    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(store: Store) {
        self.store = store
        super.init()
        observeSelection()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func toggle(statusFrame: CGRect? = nil) {
        if dashboard.isVisible {
            close()
        } else if Date.now.timeIntervalSince(closedAt) > 0.25 {
            showDashboard(statusFrame: statusFrame)
        }
    }

    func showDashboard(statusFrame: CGRect? = nil) {
        if store.busy == nil {
            store.tab = .mac
            store.macDetail = nil
        }
        show(statusFrame: statusFrame)
    }

    func show(statusFrame: CGRect? = nil) {
        if !dashboard.isVisible {
            let point = statusFrame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
            let anchor = CGPoint(x: point.x, y: (statusFrame?.minY ?? (screen.frame.maxY - 40)) - 6)
            let layout = MenuPlacement(visibleFrame: screen.visibleFrame, anchor: anchor)
            placement = layout
            dashboard.setFrame(layout.dashboard, display: false)
            let host = NSHostingController(rootView: PanelView(store: store, inline: layout.inspector == nil))
            host.sizingOptions = []
            dashboard.contentViewController = host
            dashboard.setFrame(layout.dashboard, display: true)
        }
        dashboard.makeKeyAndOrderFront(nil)
        syncSelection()
        store.refreshIfStale()
        Task { await store.system.refreshIfStale() }
    }

    private func makePanel(title: String) -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
                             backing: .buffered, defer: true)
        panel.title = title
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.goBack = { [weak self] in self?.goBack() }
        return panel
    }

    private func observeSelection() {
        withObservationTracking {
            _ = store.tab
            _ = store.macDetail
            _ = store.setupProblem
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observeSelection()
                self?.syncSelection()
            }
        }
    }

    private func syncSelection() {
        guard let placement, dashboard.isVisible else { return }
        updateSampling()
        let detail = store.tab == .mac && store.setupProblem == nil ? store.macDetail : nil
        guard let detail, let frame = placement.inspector else {
            hideInspector()
            return
        }
        guard detail != presented else { return }
        presented = detail
        let content = InspectorContent(store: store, detail: detail) { [weak self] height in
            self?.fitInspector(height: height, for: detail)
        }
        if let host = inspector.contentViewController as? NSHostingController<InspectorContent> {
            host.rootView = content
            inspector.alphaValue = 1
            return
        }

        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        inspector.contentViewController = host
        inspector.setFrame(frame, display: true)
        inspector.alphaValue = reduced ? 1 : 0
        dashboard.addChildWindow(inspector, ordered: .above)
        inspector.orderFront(nil)
        if !reduced {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                inspector.animator().alphaValue = 1
            }
        }
    }

    private func fitInspector(height: CGFloat, for detail: MacDetail) {
        guard presented == detail, let frame = placement?.inspectorFrame(height: height),
              inspector.frame != frame else { return }
        if reduced || !inspector.isVisible {
            inspector.setFrame(frame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                inspector.animator().setFrame(frame, display: true)
            }
        }
    }

    private func hideInspector() {
        guard presented != nil else { return }
        presented = nil
        if inspector.isKeyWindow { dashboard.makeKey() }
        if reduced {
            detachInspector()
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                inspector.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.presented == nil else { return }
                    self.detachInspector()
                }
            }
        }
    }

    private func detachInspector() {
        if inspector.parent === dashboard { dashboard.removeChildWindow(inspector) }
        inspector.orderOut(nil)
        inspector.contentViewController = nil
    }

    private func goBack() {
        if store.macDetail != nil { store.macDetail = nil }
        else if store.tab != .mac { store.tab = .mac }
        else { close() }
    }

    private func updateSampling() {
        if dashboard.occlusionState.contains(.visible), store.tab == .mac, store.setupProblem == nil {
            store.monitor.start()
        } else {
            store.monitor.stop()
        }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        if placement != nil { updateSampling() }
    }

    /// A click across the gap changes the key window inside the pair. Wait
    /// until AppKit has delivered the new key before treating it as an exit.
    func windowDidResignKey(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.dismissIfOutside() }
    }

    private func dismissIfOutside() {
        guard placement != nil, !dashboard.isKeyWindow, !inspector.isKeyWindow, NSApp.modalWindow == nil else { return }
        guard store.busy != nil else { return close() }
        guard !waitingForIdle else { return }
        waitingForIdle = true
        withObservationTracking { _ = store.busy } onChange: { [weak self] in
            Task { @MainActor in
                self?.waitingForIdle = false
                self?.dismissIfOutside()
            }
        }
    }

    @objc private func screenChanged() {
        if placement != nil { close() }
    }

    func closeForHandoff() {
        if placement != nil, store.busy == nil { close() }
    }

    /// A status-level panel would cover a normal modal alert. Keep both
    /// panels in place, underneath the dialog, until the user decides.
    static func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let panels = NSApp.windows.compactMap { $0 as? KeyPanel }
            .filter { $0.isVisible && $0.level == .statusBar }
        for panel in panels { panel.level = .floating }
        defer { for panel in panels { panel.level = .statusBar } }
        if !panels.isEmpty { alert.window.level = .modalPanel }
        return alert.runModal()
    }

    private func close() {
        placement = nil
        presented = nil
        detachInspector()
        dashboard.orderOut(nil)
        dashboard.contentViewController = nil
        store.monitor.stop()
        store.macDetail = nil
        closedAt = .now
    }
}

private struct InspectorContent: View {
    let store: Store
    let detail: MacDetail
    let fit: (CGFloat) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack {
            MonitorDetails(store: store, detail: detail, fit: fit)
                .id(detail)
                .transition(.opacity)
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.16), value: detail)
        .panelChrome()
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var goBack: (() -> Void)?
    // A hosting view can consume Escape before AppKit reaches the responder
    // chain. Keep navigation local to these two panels, leaving menus, sheets
    // and text composition their standard cancellation behavior.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           attachedSheet == nil, NSApp.modalWindow == nil,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if !event.isARepeat { goBack?() }
            return
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) { goBack?() }
}
