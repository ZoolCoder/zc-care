import AppKit

/// Keep macOS's native button, tracking and accessibility, with the existing
/// live readings. Only the panel placement needs the status item's frame.
@MainActor
final class MenuStatusItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: Store
    private let panel: PanelWindow

    init(store: Store, panel: PanelWindow) {
        self.store = store
        self.panel = panel
        super.init()
        guard let button = item.button else { return }
        button.image = BrandMark.template
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(toggle(_:))
        button.setAccessibilityLabel("ZC Care")
        button.sendAction(on: .leftMouseDown)
        update()
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        guard let window = sender.window else { return }
        let frame = window.convertToScreen(sender.convert(sender.bounds, to: nil))
        panel.toggle(statusFrame: frame)
    }

    private func update() {
        let label = withObservationTracking {
            labelForCurrentReadings()
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        if item.button?.attributedTitle != label {
            item.button?.attributedTitle = label
        }
    }

    private func labelForCurrentReadings() -> NSAttributedString {
        let title = NSMutableAttributedString()
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        func append(_ text: String) {
            title.append(NSAttributedString(string: text, attributes: [.font: font]))
        }
        func add(_ symbol: String, _ text: String, _ description: String) {
            if title.length > 0 { append("  ") }
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description) {
                let attachment = NSTextAttachment()
                attachment.image = image
                let height: CGFloat = 12
                let width = height * image.size.width / max(1, image.size.height)
                attachment.bounds = CGRect(x: 0, y: -2, width: width, height: height)
                title.append(NSAttributedString(attachment: attachment))
                append(" ")
            }
            append(text)
        }
        if store.setupProblem != nil { append("!") }
        else if store.attention > 0 { append(String(store.attention)) }
        guard !store.barStats.isEmpty else { return title }
        let v = store.monitor.vitals
        for stat in Store.BarStat.allCases where store.barStats.contains(stat) {
            switch stat {
            case .cpu:
                if let cpu = v.cpuLoad { add("cpu", "\(Int((cpu * 100).rounded()))%", stat.title) }
            case .memory:
                if let m = v.memory, m.total > 0 { add("memorychip", "\(Int(m.used * 100 / m.total))%", stat.title) }
            case .disk:
                if let disk = v.disk { add("internaldrive", Store.compact(Double(disk.available)), stat.title) }
            case .network:
                if let net = v.network {
                    add("arrow.down", Store.compact(net.down), "Download")
                    add("arrow.up", Store.compact(net.up), "Upload")
                }
            case .battery:
                if let battery = v.battery { add(battery.symbol, "\(battery.percent)%", stat.title) }
            }
        }
        return title
    }
}
