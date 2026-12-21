import SwiftUI
import Charts
import ZCCareCore

private let aqua = Theme.adaptive(0x63E9F0, 0x007F96)
private let coral = Theme.adaptive(0xFF919D, 0xBF3A60)

/// Reveal once per inspector. Changing samples keeps the current graph in place.
private struct Reveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .mask(Circle().trim(from: 0, to: shown || reduced ? 1 : 0)
                .stroke(lineWidth: 48).padding(14).rotationEffect(.degrees(-90)))
            .onAppear { withAnimation(reduced ? nil : .easeOut(duration: 0.64)) { shown = true } }
    }
}

struct ReadingCard: View {
    let icon: String
    let title: String
    let value: String
    let caption: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(caption).font(.callout).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.78)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(GlassSurface(radius: 14, tint: color))
        .accessibilityElement(children: .combine)
    }
}

struct ChargeOverview: View {
    let battery: Battery
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var level: Int { min(100, max(0, battery.percent)) }
    private var warm: Bool { (battery.temperature ?? 0) >= 40 }
    private var condition: String {
        if battery.isWorn { return battery.health ?? "Service recommended" }
        if battery.isFaded { return "Reduced capacity" }
        return battery.health == nil ? "Condition unavailable" : "Normal condition"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 24) {
                ZStack {
                    // Sixty dashes share the same circumference at every charge.
                    let style = StrokeStyle(lineWidth: 17, dash: [5, .pi * 122 / 60 - 5])
                    Circle().stroke(Color.primary.opacity(0.11), style: style).padding(9)
                    Circle().trim(from: 0, to: CGFloat(level) / 100)
                        .stroke(AngularGradient(colors: level <= 15 && !battery.onAC
                            ? [coral, Theme.warning] : [Theme.hex(0x1DDDE3), Theme.hex(0x13BF98), Theme.hex(0x8BE897), Theme.hex(0x1DDDE3)],
                            center: .center), style: style)
                        .padding(9).rotationEffect(.degrees(-90))
                        .shadow(color: Theme.good.opacity(0.32), radius: 5)
                        .modifier(Reveal())
                        .animation(reduced ? nil : .easeOut(duration: 0.42), value: level)
                    VStack(spacing: 1) {
                        Image(systemName: battery.onAC ? "bolt.fill" : "battery.75percent")
                            .foregroundStyle(battery.onAC ? Theme.good : .primary)
                        Text("\(level)%").font(.system(size: 28, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: 140, height: 140)
                .accessibilityElement(children: .ignore).accessibilityLabel("Battery charge \(level) percent")
                VStack(alignment: .leading, spacing: 7) {
                    Text(battery.state).font(.system(size: 18, weight: .semibold))
                    if battery.countsDown { Text(battery.timeLeft ?? "Estimating time…") }
                    Text(battery.onAC ? battery.adapterWatts.map { "\($0) W power adapter" } ?? "Power adapter" : "Battery power")
                        .foregroundStyle(.secondary)
                    if let cycles = battery.cycles {
                        Label("\(cycles) charge cycles", systemImage: "arrow.triangle.2.circlepath")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Button("Battery Settings") { store.openInspectorDestination?(.batterySettings) }
                        .buttonStyle(.zcLink).help("Open Battery Settings").disabled(store.busy != nil)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            HStack(spacing: 10) {
                ReadingCard(icon: "heart.fill", title: "Maximum capacity",
                            value: battery.capacity.map { "\($0)%" } ?? "—", caption: condition,
                            color: battery.needsService ? Theme.warning : Theme.good)
                ReadingCard(icon: "thermometer.medium", title: "Temperature",
                            value: battery.temperature.map { "\(Int($0.rounded())) °C" } ?? "—",
                            caption: battery.temperature == nil ? "No sensor reading" : warm ? "Running warm" : "Battery sensor",
                            color: warm ? Theme.warning : aqua)
            }
        }
    }
}

struct CapacitySlice {
    var title: String
    var bytes: Int64
    var color: Color
}

struct CapacityBreakdown: View {
    let parts: [CapacitySlice]
    let available: Int64
    let style: ByteCountFormatter.CountStyle

    var body: some View {
        let total = parts.reduce(Int64(0)) { $0 + $1.bytes }
        // An empty disk reading must not divide by zero.
        let scale = Double(max(total, 1))
        HStack(spacing: 20) {
            ZStack {
                ZStack {
                    ForEach(parts.indices, id: \.self) { index in
                        let start = Double(parts.prefix(index).reduce(Int64(0)) { $0 + $1.bytes }) / scale
                        let span = Double(parts[index].bytes) / scale
                        let gap = min(0.002, span * 0.12)
                        Circle().trim(from: start + gap, to: start + span - gap)
                            .stroke(parts[index].color.gradient, lineWidth: 19)
                            .padding(10).shadow(color: parts[index].color.opacity(0.25), radius: 4)
                    }
                }
                .rotationEffect(.degrees(-90))
                .modifier(Reveal())
                VStack(spacing: 3) {
                    Text(Store.bytes(available, style))
                        .font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text("Available").font(.callout).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.7).frame(width: 104)
            }
            .frame(width: 150, height: 150)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(Store.bytes(available, style)) available")
            VStack(spacing: 11) {
                ForEach(parts.indices, id: \.self) { i in
                    HStack(spacing: 7) {
                        Circle().fill(parts[i].color).frame(width: 8, height: 8)
                        Text(parts[i].title)
                        Spacer(minLength: 3)
                        Text(Store.bytes(parts[i].bytes, style)).fontWeight(.medium).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                Divider()
                HStack { Text("Total"); Spacer(); Text(Store.bytes(total, style)).bold() }
            }
            .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.78)
        }
        .padding(.horizontal, 5).padding(.top, 4)
    }
}

struct StorageOverview: View {
    let disk: Disk
    @State private var storage: StartupStorage?
    @State private var measured = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var slices: [CapacitySlice] {
        guard let parts = storage?.space?.breakdown else {
            let available = min(disk.total, max(0, disk.available))
            return [CapacitySlice(title: "Used", bytes: disk.total - available, color: Theme.violet),
                    CapacitySlice(title: "Available", bytes: available, color: aqua)]
        }
        return [CapacitySlice(title: "Data", bytes: parts.data, color: Theme.adaptive(0x958CFF, 0x7962E7)),
                CapacitySlice(title: "macOS", bytes: parts.system, color: coral),
                CapacitySlice(title: "Other", bytes: parts.other, color: Theme.adaptive(0xFFCF79, 0xE59725)),
                CapacitySlice(title: "Free", bytes: parts.free, color: Theme.adaptive(0x64E3E7, 0x16A6BD))]
    }

    private var verdict: String {
        switch storage?.health?.verdict {
        case .good: "Good"
        case .watch: "Check drive"
        case .failing: "At risk"
        case .unknown, nil: measured ? "Unavailable" : "Reading…"
        }
    }

    var body: some View {
        let parts = slices
        let available = min(disk.total, max(0, disk.available))
        let health = storage?.health
        let warning = health?.concerns.first
        VStack(spacing: 12) {
            CapacityBreakdown(parts: parts, available: available, style: .file)
            Text("Available space includes what macOS can purge.")
                .font(.callout).foregroundStyle(disk.isLow ? Theme.warning : .secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 10) {
                ReadingCard(icon: "heart.fill", title: "Drive health", value: verdict,
                            caption: health?.wear.map { "\($0)% of endurance used" } ?? health?.smart ?? "SMART status",
                            color: warning != nil ? Theme.warning : health?.verdict == .good ? Theme.good : .secondary)
                ReadingCard(icon: "thermometer.medium", title: "Temperature",
                            value: health?.celsius.map { "\($0) °C" } ?? "—",
                            caption: health?.celsius != nil ? "Drive sensor" : measured ? "No sensor reading" : "Reading…",
                            color: (health?.criticalWarning ?? 0) & 2 != 0 ? Theme.warning : aqua)
            }
            if let warning { Text(warning).font(.callout).foregroundStyle(Theme.warning) }
        }
        .animation(reduced ? nil : .easeOut(duration: 0.34), value: parts.map(\.bytes))
        .task {
            while !Task.isCancelled {
                let next = await StartupStorage.read(using: ProcessRunner(timeout: 10))
                guard !Task.isCancelled else { return }
                storage = next
                measured = true
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

struct RateGraphs: View {
    let rates: RateHistory
    var disk = false

    var body: some View {
        HStack(spacing: 10) {
            RateGraph(title: disk ? "Reading" : "Download", symbol: "arrow.down",
                      series: rates.incoming, tint: aqua)
            RateGraph(title: disk ? "Writing" : "Upload", symbol: "arrow.up",
                      series: rates.outgoing, tint: coral)
        }
    }
}

private struct RateGraph: View {
    let title: String
    let symbol: String
    let series: Recent
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduced

    private func rate(_ value: Double) -> String {
        Store.rate(Int64(value))
    }

    var body: some View {
        let values = series.values
        let ceiling = max(series.peak ?? 0, 1024)
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(values.last.map(rate) ?? "Measuring…")
                .font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.72)
                .contentTransition(.numericText())
            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<3) { _ in Divider(); Spacer() }
                    Divider()
                }
                Chart {
                    ForEach(values.indices, id: \.self) { index in
                        let x = PlottableValue.value("Sample", index)
                        let y = PlottableValue.value("Bytes per second", values[index])
                        AreaMark(x: x, y: y)
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.48), tint.opacity(0.02)],
                                                             startPoint: .top, endPoint: .bottom))
                        LineMark(x: x, y: y)
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round)).foregroundStyle(tint)
                        if index == values.count - 1 {
                            PointMark(x: x, y: y).symbolSize(23).foregroundStyle(tint)
                        }
                    }
                }
                .chartXScale(domain: 0...max(1, values.count - 1))
                .chartYScale(domain: 0...ceiling * 1.08)
                .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                .padding(.horizontal, 3)
                .animation(reduced ? nil : .easeInOut(duration: 0.45), value: values)
            }
            .frame(height: 48)
            Text(values.count > 1 ? "Peak \(rate(series.peak ?? 0)) · \(series.span)" : "Waiting for samples")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassSurface(radius: 14, tint: tint))
        .accessibilityElement(children: .combine)
    }
}

struct ConnectionOverview: View {
    let connection: Connection
    let link: WiFiLink?
    let wireless: Bool

    private var signal: String {
        if let link { return "\(link.quality.rawValue) · \(link.rssi) dBm" }
        return wireless ? "Wi-Fi" : connection.interface
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: wireless ? "wifi" : "network")
                .font(.system(size: 27, weight: .medium))
                .foregroundStyle(link?.quality == .poor ? Theme.warning : aqua)
                .frame(width: 48, height: 48)
                .background(Circle().fill(aqua.opacity(0.12)))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(connection.service).font(.headline)
                    Spacer()
                    Text(signal).font(.callout).foregroundStyle(.secondary)
                }
                if let link {
                    Label(link.securityText, systemImage: link.isInsecure ? "exclamationmark.triangle.fill" : "shield")
                        .foregroundStyle(link.isInsecure ? Theme.warning : Color.primary)
                        .font(.callout)
                } else {
                    Text(wireless ? "Wi-Fi signal unavailable" : "Connected").foregroundStyle(.secondary)
                }
                if !connection.tunnels.isEmpty {
                    Text("VPN · \(connection.tunnels.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(14).background(GlassSurface(radius: 14, tint: aqua))
        .accessibilityElement(children: .combine)
    }
}
