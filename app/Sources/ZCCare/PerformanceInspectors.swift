import AppKit
import Charts
import SwiftUI
import ZCCareCore

private let userTint = Theme.adaptive(0x89BAFF, 0x2765C8)
private let systemTint = Theme.adaptive(0xFF91AA, 0xBC345E)
private let availableTint = Theme.adaptive(0x61E4E5, 0x087F8F)

private func percent(_ reading: Double?) -> String {
    reading.map { String(format: "%.1f%%", 100 * $0) } ?? "—"
}

struct ProcessorOverview: View {
    let monitor: Monitor

    private var uptime: String {
        guard let boot = Sampler.bootDate else { return "—" }
        let minutes = max(0, Int(-boot.timeIntervalSinceNow / 60))
        let hours = minutes / 60
        return hours >= 24 ? "\(hours / 24)d \(hours % 24)h" : "\(hours)h \(minutes % 60)m"
    }

    var body: some View {
        let history = monitor.cpuHistory
        let sensors = monitor.vitals.sensors
        let temperature = sensors?.cpuTemp
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ActivityPlot(primary: history.user, secondary: history.system)
                    .frame(height: 126)
                    .accessibilityLabel("User and system CPU history over \(history.total.span)")
                VStack(alignment: .leading, spacing: 12) {
                    share("Available", history.total.values.last.map { max(0, 1 - $0) }, availableTint)
                    share("User", history.user.values.last, userTint)
                    share("System", history.system.values.last, systemTint)
                }
                .frame(width: 102, alignment: .leading)
            }
            .padding(.horizontal, 5)
            HistoryControls(title: "CPU Load", recent: history.total)
            HStack(spacing: 10) {
                ReadingCard(icon: "clock.fill", title: "Uptime", value: uptime,
                            caption: Sampler.processorName, color: availableTint)
                ReadingCard(icon: "thermometer.medium", title: "Temperature",
                            value: temperature.map { "\(Int($0.rounded())) °C" } ?? "—",
                            caption: temperature == nil ? "Sensor unavailable" : "CPU sensor",
                            color: (temperature ?? 0) >= 80 ? Theme.warning : Theme.violet)
            }
        }
    }

    private func share(_ name: String, _ reading: Double?, _ tint: Color) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(tint).frame(width: 4, height: 31)
            VStack(alignment: .leading, spacing: 1) {
                Text(percent(reading)).font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit().contentTransition(.numericText())
                Text(name).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct MemoryOverview: View {
    let monitor: Monitor
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        if let memory = monitor.vitals.memory, let available = memory.availableForApps {
            VStack(spacing: 10) {
                CapacityBreakdown(parts: [
                    CapacitySlice(title: "App memory", bytes: memory.app, color: userTint),
                    CapacitySlice(title: "Wired", bytes: memory.wired, color: Theme.violet),
                    CapacitySlice(title: "Compressed", bytes: memory.compressed, color: systemTint),
                    CapacitySlice(title: "Available", bytes: available, color: availableTint)
                ], available: available, style: .memory)
                .animation(reduced ? nil : .easeInOut(duration: 0.42), value: memory)
                HistoryControls(title: "Memory Used", recent: monitor.memoryHistory, sparkline: true)
                HStack(spacing: 10) {
                    ReadingCard(icon: "gauge.with.dots.needle.50percent", title: "Pressure",
                                value: "\(memory.pressure)%", caption: "\(Store.bytes(memory.used, .memory)) in use",
                                color: memory.pressure >= 50 ? Theme.warning : Theme.good)
                    ReadingCard(icon: "square.stack.3d.up.fill", title: "Swap used",
                                value: memory.swapUsed > 0 ? Store.bytes(memory.swapUsed, .memory) : "None",
                                caption: "\(Store.bytes(memory.cached, .memory)) cached",
                                color: memory.isSwapping ? Theme.warning : Theme.violet)
                }
            }
        } else {
            LoadingStatus("Waiting for memory readings…").frame(maxWidth: .infinity, minHeight: 150)
        }
    }
}

/// Fill the plot as readings arrive, keeping each curve on a 0–100% scale.
private struct ActivityPlot: View {
    let primary: Recent
    var secondary: Recent?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = false

    var body: some View {
        ZStack {
            if secondary != nil {
                Canvas { context, size in
                    var grid = Path()
                    for column in 0...16 {
                        let x = CGFloat(column) * size.width / 16
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for row in 0...8 {
                        let y = CGFloat(row) * size.height / 8
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(grid, with: .color(.primary.opacity(0.09)), lineWidth: 0.75)
                }
            }
            if primary.values.count >= 2 {
                Chart {
                    trace(primary.values, title: secondary == nil ? "Memory" : "User", color: userTint)
                    if let secondary { trace(secondary.values, title: "System", color: systemTint) }
                }
                .chartXScale(domain: 0...max(1, primary.values.count - 1))
                .chartYScale(domain: 0...1)
                .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                .padding(3)
                .animation(reduced ? nil : .easeInOut(duration: 0.42), value: primary.values)
                .animation(reduced ? nil : .easeInOut(duration: 0.42), value: secondary?.values)
                .mask(Rectangle().scaleEffect(x: shown || reduced ? 1 : 0, anchor: .leading))
                .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.55)) { shown = true } }
            } else {
                Text("Sampling…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .background(userTint.opacity(0.055)).clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .ignore)
    }

    @ChartContentBuilder private func trace(_ values: [Double], title: String, color: Color) -> some ChartContent {
        ForEach(values.indices, id: \.self) { i in
            let x = PlottableValue.value("Reading", i)
            let y = PlottableValue.value("Share", values[i])
            let series = PlottableValue.value("Activity", title)
            AreaMark(x: x, y: y, series: series, stacking: .unstacked)
                .interpolationMethod(.monotone)
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.42), color.opacity(0.02)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: x, y: y, series: series)
                .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 1.8)).foregroundStyle(color)
            if i == values.count - 1 {
                PointMark(x: x, y: y).symbolSize(23).foregroundStyle(color)
            }
        }
    }
}

private struct HistoryControls: View {
    let title: String
    let recent: Recent
    var sparkline = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 9) {
            if sparkline {
                ActivityPlot(primary: recent).frame(width: 92, height: 24)
                    .accessibilityLabel("Memory used over \(recent.span)")
            } else { Text(title).fontWeight(.medium) }
            Text(recent.values.count >= 2 ? "Peak \(percent(recent.peak)) · \(recent.span)" : "Gathering readings…")
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(copied ? "Copied" : "Copy Readings") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(recent.table(column: title), forType: .string)
            }
            .buttonStyle(.zcLink).disabled(recent.values.count < 2)
            .help("Copy \(title) readings with timestamps")
        }
        .font(.callout).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 3)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}

/// Freeze the ranked processes independently of the live hardware graphs.
/// A pinned row retains its running application, even if macOS reuses its PID.
struct TopConsumers: View {
    let store: Store
    let order: Monitor.Order
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var paused: [Row]?
    @State private var expanded: Int32?

    private struct Row: Identifiable {
        let proc: Proc
        let app: NSRunningApplication?
        var id: Int32 { proc.pid }
        var name: String { app?.localizedName ?? proc.name }
    }

    var body: some View {
        let rows = paused ?? store.monitor.top.map { Row(proc: $0, app: NSRunningApplication(processIdentifier: $0.pid)) }
        let peak = rows.map { usage($0.proc) }.max() ?? 0
        VStack(spacing: 7) {
            HStack {
                Text("Top Consumers").font(.headline)
                Spacer()
                Button {
                    if paused == nil { paused = rows }
                    else { paused = nil; expanded = nil }
                } label: {
                    Label(paused == nil ? "Pause" : "Resume", systemImage: paused == nil ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.zcLink).font(.callout)
                .disabled(rows.isEmpty)
                .help(paused == nil ? "Pause Top Consumers" : "Resume Top Consumers")
            }
            .padding(.horizontal, 3)
            ListCard {
                if rows.isEmpty {
                    LoadingStatus("Reading processes…").frame(maxWidth: .infinity, minHeight: 162)
                }
                ForEach(rows) { row in
                    consumer(row, rows: rows, peak: peak)
                }
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.24), value: rows.map(\.id))
            .animation(reduced ? nil : .easeOut(duration: 0.18), value: expanded)
        }
    }

    private func usage(_ proc: Proc) -> Double {
        order == .cpu ? proc.cpu : Double(proc.memory)
    }

    private func consumer(_ row: Row, rows: [Row], peak: Double) -> some View {
        let proc = row.proc
        let cpu = String(format: "%.1f%%", proc.cpu)
        let memory = Store.bytes(proc.memory, .memory)
        let fraction = peak > 0 ? usage(proc) / peak : 0
        let selected = expanded == proc.pid
        let color = order == .cpu ? userTint : Theme.violet
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Button {
                    if selected { expanded = nil }
                    else { paused = rows; expanded = proc.pid }
                } label: {
                    HStack(spacing: 7) {
                        if let icon = row.app?.icon {
                            Image(nsImage: icon).resizable().frame(width: 19, height: 19)
                        } else {
                            Image(systemName: "gearshape.fill").foregroundStyle(.secondary).frame(width: 19)
                        }
                        Text(row.name).lineLimit(selected ? nil : 1).truncationMode(.middle)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Capsule().fill(color.opacity(0.16))
                            .overlay(alignment: .leading) {
                                Capsule().fill(color.gradient).scaleEffect(x: fraction, anchor: .leading)
                                    .animation(reduced ? nil : .easeInOut(duration: 0.35), value: fraction)
                            }
                            .frame(width: 46, height: 5)
                            .accessibilityHidden(true)
                        Text(order == .cpu ? cpu : memory)
                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .frame(width: 72, alignment: .trailing)
                        Image(systemName: selected ? "chevron.down" : "chevron.right")
                            .font(.caption2).foregroundStyle(.secondary).frame(width: 10)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(selected ? "Hide process details" : "Show process details for \(row.name)")
                if let app = row.app, app.activationPolicy == .regular, !app.isTerminated,
                   Processes.protection(of: proc) == nil {
                    Button("Quit…") { store.quit(app) }.buttonStyle(.zcLink).font(.callout)
                        .gatedOnBusy(store).help("Review quitting \(row.name)")
                        .frame(width: 40, alignment: .trailing)
                } else {
                    Color.clear.frame(width: 40, height: 1)
                }
            }
            if selected {
                Text("PID \(String(proc.pid))   ·   \(cpu) CPU   ·   \(memory) memory")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.leading, 26).padding(.top, 5)
            }
        }
        .modifier(Hover())
    }
}
