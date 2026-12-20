import AppKit
import Charts
import CoreWLAN
import SwiftUI
import ZCCareCore

extension EnvironmentValues {
    /// Which window the panel's views are in; the floating panel sets it.
    @Entry var panelHost: Monitor.Host = .menu
}

/// The Mac itself: a grade, protection, a tile for each vital, and one
/// recommendation. It samples only while it shows.
struct MacTab: View {
    @Bindable var store: Store
    @Environment(\.panelHost) private var host
    private var open: Store.MacDetail? { store.macDetail }

    private var monitor: Monitor { store.monitor }
    private var vitals: Vitals { monitor.vitals }

    var body: some View {
        content
            .onAppear { monitor.start(host: host) }
            .onDisappear {
                monitor.stop(host: host)
                // The other host's tab may still show it.
                if !monitor.readers.contains(.panel) { store.macDetail = nil }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            healthHeader
            if let snapshot = store.snapshot {
                protection(snapshot)
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Checking protection…").font(.headline)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
                .background(MenuSurface())
            }
            HStack(spacing: 8) {
                diskTile
                memoryTile
            }
            HStack(spacing: 8) {
                if let battery = vitals.battery {
                    tile(.battery, battery.symbol, "Battery", height: 59, value: "\(battery.percent)%") {
                        Text(battery.timeLeft ?? battery.state)
                    }
                }
                tile(.cpu, "cpu", "CPU", height: 59, value: vitals.sensors.map { "\(Int($0.cpuTemp.rounded()))°C" }) {
                    Text(vitals.cpuLoad.map { "Load: \(Int(($0 * 100).rounded()))%" } ?? "Reading load…")
                }
            }
            HStack(alignment: .top, spacing: 8) {
                networkTile
                devicesTile
            }
            Text("Today’s Recommendation")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.78))
                .padding(.top, 10).padding(.leading, 11)
            if let snapshot = store.snapshot {
                recommendation(snapshot)
            } else {
                HStack(spacing: 12) {
                    GlassIcon(.introSmartCare, size: 53)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Checking your Mac…").font(.headline)
                        Text("You can explore the live monitors while the checks finish.").foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
                .background(MenuSurface())
            }
        }
        .font(.system(size: 13))
    }

    private var healthHeader: some View {
        let grade = vitals.grade(insecure: store.insecure)
        return Button { toggle(.summary) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("Mac Health:")
                        Text(store.snapshot == nil || vitals.memory == nil ? "Checking…" : grade.rawValue)
                            .foregroundStyle(grade == .good || grade == .excellent ? Theme.hex(0xA6ECFF) : grade.color)
                    }
                    .font(.system(size: 18, weight: .bold))
                    Text(monitor.model).foregroundStyle(.white.opacity(0.78))
                }
                Spacer()
                MenuComputer(portable: vitals.battery != nil || monitor.model.contains("Book"))
            }
            .padding(.horizontal, 12)
            .frame(height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show Mac health details")
    }

    private func protection(_ snapshot: Snapshot) -> some View {
        let checks = snapshot.security
        let passing = checks.filter(\.isOK)
        let failing = store.findings.filter(\.isSecurity)
        let fixes = failing.filter { !$0.isUnknown }
        let unknown = store.healthUnknown || checks.isEmpty
        let ignored = store.ignoredFindings.filter(\.isSecurity)
        let unsure = unknown || store.insecure == nil || (fixes.isEmpty && !ignored.isEmpty)
        let names = fixes.isEmpty ? (failing.isEmpty ? passing : failing) : fixes
        let status: String
        if unknown { status = "Not checked" }
        else if !fixes.isEmpty { status = "\(fixes.count) to fix" }
        else if !failing.isEmpty { status = "\(failing.count) unread" }
        else if !ignored.isEmpty { status = "\(ignored.count) ignored" }
        else { status = "Protected" }
        let color = unsure ? Color.white.opacity(0.7) : fixes.isEmpty ? Theme.good : Theme.warning
        return Button { toggle(.protection) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "shield.lefthalf.filled").foregroundStyle(color)
                    Text("Protection by")
                    BrandMark.image(size: 15)
                    Text("ZC Care")
                    Spacer(minLength: 2)
                    Image(systemName: unsure ? "questionmark.circle" : fixes.isEmpty ? "checkmark" : "exclamationmark.triangle")
                        .foregroundStyle(color)
                    Text(status).font(.system(size: 12, weight: .medium))
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.bottom, 2)
                Text(unknown ? "Security checks could not be read" : "\(passing.count) of \(checks.count) security checks passed")
                ViewThatFits(in: .horizontal) {
                    if !unknown, !names.isEmpty {
                        Text(names.prefix(3).map(\.title).joined(separator: ", ")).fixedSize()
                        if names.count > 1 { Text(names[0].title + " and \(names.count - 1) more").fixedSize() }
                    }
                    Text("Review your security checks")
                }
                .foregroundStyle(.white.opacity(0.72))
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
        }
        .buttonStyle(MenuCardStyle(selected: open == .protection, dimmed: open != nil && open != .protection))
        .help(open == .protection ? "Close details" : "Review security checks")
    }

    private var diskTile: some View {
        tile(.disk, "internaldrive.fill", vitals.disk?.name ?? "Disk", height: 79, link: "Free Up") {
            Text(vitals.disk.map { "Available: \(Store.bytes($0.available))" } ?? "Reading storage…")
                .foregroundStyle(vitals.disk?.isLow == true ? Theme.warning : .white.opacity(0.82))
        }
    }

    private var memoryTile: some View {
        tile(.memory, "memorychip", "Memory", height: 79, link: "Top Apps") {
            Text(vitals.memory.map { "Pressure: \($0.pressure)%" } ?? "Reading memory…")
                .foregroundStyle((vitals.memory?.pressure ?? 0) >= 50 ? Theme.warning : .white.opacity(0.82))
        }
    }

    private var networkTile: some View {
        let net = vitals.network
        let title = net.map { $0.wifi ? "Wi-Fi" : $0.interface } ?? "Network"
        return tile(.network, net?.wifi == false ? "network" : "wifi", title,
                    height: 115) {
            if let net {
                HStack(spacing: 6) { Image(systemName: "arrow.up"); Text(Store.rate(Int64(net.up))) }
                HStack(spacing: 6) { Image(systemName: "arrow.down"); Text(Store.rate(Int64(net.down))) }
            } else {
                Text(monitor.connectionRead && monitor.connection == nil ? "Not connected" : "Reading traffic…")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button(monitor.testingSpeed ? "Testing…" : monitor.speed == nil ? "Test Speed" : "Test Again") {
                store.macDetail = .network
                monitor.startSpeedTest()
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(Theme.hex(0x8ADFFF))
            .disabled(monitor.testingSpeed)
            .padding(.trailing, 12).padding(.bottom, 10)
            .help("Run a network speed test using your internet connection")
        }
    }

    private var devicesTile: some View {
        tile(.devices, nil, "Connected Devices", height: 115) {
            if vitals.devices.isEmpty {
                Text("No Bluetooth devices")
                Text("Displays and USB").font(.callout).foregroundStyle(Theme.hex(0x8ADFFF))
            }
            ForEach(vitals.devices.prefix(vitals.devices.count > 3 ? 2 : 3)) { device in
                HStack(spacing: 6) {
                    Image(systemName: deviceSymbol(device.kind)).frame(width: 15)
                    Text(device.name)
                    Spacer(minLength: 1)
                    if let battery = device.battery {
                        Text("\(battery)%").foregroundStyle(battery <= 20 ? Theme.warning : Theme.good)
                    }
                }
            }
            if vitals.devices.count > 3 { Text("+ \(vitals.devices.count - 2) more").font(.caption) }
        }
    }

    private func tile<Lines: View>(_ detail: Store.MacDetail, _ symbol: String?, _ title: String,
                                   height: CGFloat, value: String? = nil, link: String? = nil,
                                   @ViewBuilder lines: () -> Lines) -> some View {
        Button { toggle(detail) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if let symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(.white.opacity(0.84).gradient)
                            .shadow(color: .black.opacity(0.28), radius: 1, y: 1)
                            .accessibilityHidden(true)
                    }
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 1)
                    if let value { Text(value).monospacedDigit() }
                }
                VStack(alignment: .leading, spacing: 4) { lines() }
                    .foregroundStyle(.white.opacity(0.82))
                    .monospacedDigit()
                if let link {
                    Spacer(minLength: 0)
                    Text(link).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.hex(0x8ADFFF))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        }
        .buttonStyle(MenuCardStyle(selected: open == detail, dimmed: open != nil && open != detail))
        .help(open == detail ? "Close details" : "Show \(title) details")
    }

    private func recommendation(_ snapshot: Snapshot) -> some View {
        let advice = vitals.advice(insecure: store.insecure, updates: snapshot.outdated.count,
                                   updatesUnknown: snapshot.updatesUnknown)
        return HStack(spacing: 12) {
            GlassIcon(.introSmartCare, size: 53)
            VStack(alignment: .leading, spacing: 5) {
                Text(advice.title).font(.system(size: 14, weight: .semibold))
                Text(advice.body).foregroundStyle(.white.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
                Button(advice.button ?? "Open Smart Care") { act(advice.action) }
                    .controlSize(.small).padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
        .background(MenuSurface())
        .opacity(open == nil ? 1 : 0.7)
    }

    // MARK: Actions

    private func toggle(_ detail: Store.MacDetail) {
        store.macDetail = open == detail ? nil : detail
    }

    private func act(_ action: Advice.Action) {
        if let detail = action.detail {
            store.macDetail = detail
        } else {
            store.openCare?(.smartCare)
        }
    }

    private func deviceSymbol(_ kind: String) -> String {
        switch kind.lowercased() {
        case "headset", "headphones": "headphones"
        case "keyboard": "keyboard"
        case "mouse": "computermouse"
        case "speaker": "hifispeaker"
        default: "dot.radiowaves.right"
        }
    }
}

/// Only the selected monitor creates its expensive detail views.
struct MonitorDetails: View {
    let store: Store
    let detail: Store.MacDetail
    private var monitor: Monitor { store.monitor }
    private var vitals: Vitals { monitor.vitals }

    private var title: String {
        switch detail {
        case .summary: "Mac Health"
        case .protection: "Protection"
        case .updates: "Updates"
        case .disk: vitals.disk?.name ?? "Storage"
        case .memory: "Memory"
        case .cpu: "CPU"
        case .battery: "Battery"
        case .network: "Network"
        case .devices: "Connected Devices"
        }
    }

    private var destination: Care.Module? {
        switch detail {
        case .summary: .smartCare
        case .protection: .protection
        case .updates: .apps
        case .disk: .cleanup
        case .memory, .battery, .cpu: .performance
        case .devices, .network: nil
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.system(size: 18, weight: .bold)).lineLimit(1)
                Spacer()
                Button { store.macDetail = nil } label: {
                    Image(systemName: "xmark").accessibilityLabel("Close details")
                }
                .buttonStyle(.icon)
                .keyboardShortcut("[")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    contents
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(detail)
            if let destination {
                Divider()
                Button {
                    store.openCare?(destination)
                } label: {
                    Label("Open " + destination.rawValue, systemImage: "arrow.up.forward.square")
                }
                .buttonStyle(.zcLink)
                .disabled(store.busy != nil)
            }
        }
        .padding(16)
    }

    @ViewBuilder private var contents: some View {
        switch detail {
        case .summary:
            HStack {
                MenuComputer(portable: vitals.battery != nil || monitor.model.contains("Book"))
                VStack(alignment: .leading, spacing: 4) {
                    Text(monitor.model).font(.headline)
                    Text(store.statusSummary).foregroundStyle(.secondary)
                }
                Spacer()
                RefreshButton(store: store)
            }
            .padding().background(MenuSurface())
            if store.snapshot == nil {
                ProgressView("Checking your Mac…").frame(maxWidth: .infinity)
            } else {
                ForEach(vitals.concerns(insecure: store.insecure), id: \.title) { advice in
                    Button {
                        store.macDetail = advice.action.detail
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(advice.title).font(.headline)
                                Text(advice.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(12)
                    }
                    .buttonStyle(MenuCardStyle())
                }
                HealthTab(store: store)
            }
        case .protection:
            SecurityReview(store: store)
        case .updates:
            if let snapshot = store.snapshot {
                UpdatesTab(store: store, system: store.system, items: snapshot.outdated, unknown: snapshot.updatesUnknown)
            }
        case .disk:
            if let disk = vitals.disk, disk.total > 0 {
                CapacityRing(total: disk.total, available: disk.available, memory: false)
            }
            FreeUpList(store: store)
            DiskActivity(io: vitals.diskIO)
            if !monitor.volumes.isEmpty { DriveList(store: store, volumes: monitor.volumes) }
        case .memory:
            if let memory = vitals.memory, memory.total > 0 {
                CapacityRing(total: memory.total, available: max(0, memory.total - memory.used), memory: true)
                HStack(spacing: 8) {
                    metric("Pressure", "\(memory.pressure)%")
                    metric("Swap Used", memory.swapUsed == 0 ? "None" : Store.bytes(memory.swapUsed, .memory))
                }
            }
            TopList(store: store, order: .memory)
            HistoryChart(title: "Memory Used", monitor: monitor, history: \.memoryHistory)
            if let memory = vitals.memory, memory.total > 0, memory.used > 0 { MemoryList(memory: memory) }
        case .cpu:
            HistoryChart(title: "CPU Load", monitor: monitor, history: \.cpuHistory)
            TopList(store: store, order: .cpu)
            if let sensors = vitals.sensors { SensorList(sensors: sensors) }
            if let tiers = vitals.sensors?.tiers, !tiers.isEmpty { CoreList(tiers: tiers) }
        case .battery:
            if let battery = vitals.battery { BatteryDetail(battery: battery) }
            AwakeList(store: store)
            SleepList(store: store)
            TopList(store: store, order: .cpu)
        case .network: NetworkDetail(store: store)
        case .devices:
            if !vitals.devices.isEmpty {
                SectionTitle(title: "Bluetooth")
                ListCard {
                    ForEach(vitals.devices) { device in
                        ValueRow(title: device.name, value: device.battery.map { "\($0)%" } ?? "Connected")
                    }
                }
            }
            DevicesDetail()
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.title3.bold().monospacedDigit())
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(MenuSurface())
    }
}

private struct SecurityReview: View {
    let store: Store

    var body: some View {
        let checks = store.snapshot?.security ?? []
        let passed = checks.filter(\.isOK)
        let findings = store.findings.filter(\.isSecurity)
        let ignored = store.ignoredFindings.filter(\.isSecurity)
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                if store.healthUnknown || checks.isEmpty {
                    Text("Security checks unavailable").font(.headline)
                    Text("Refresh to try again.").foregroundStyle(.secondary)
                } else {
                    Text("\(passed.count) of \(checks.count) checks passed").font(.headline)
                    if let at = store.refreshedAt {
                        Text("Checked \(at, style: .relative) ago").foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            RefreshButton(store: store)
        }
        .padding(12).background(MenuSurface())
        if !findings.isEmpty {
            SectionTitle(title: "Needs review", count: findings.count)
            ListCard {
                ForEach(findings) { check in FindingRow(store: store, check: check) }
            }
        }
        if !ignored.isEmpty {
            SectionTitle(title: "Ignored", count: ignored.count)
            ListCard {
                ForEach(ignored) { check in
                    HStack {
                        Text(check.title)
                        Spacer()
                        Button("Restore") { store.ignored.remove(check.name) }.controlSize(.small)
                    }
                    .modifier(Hover())
                }
            }
        }
        if !passed.isEmpty {
            SectionTitle(title: "Passed", count: passed.count)
            ListCard {
                ForEach(passed) { check in
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                        Text(check.title)
                        Spacer()
                    }
                    .modifier(Hover())
                }
            }
        }
    }
}

private struct CapacityRing: View {
    let total: Int64
    let available: Int64
    let memory: Bool
    private var used: Int64 { max(0, total - available) }
    private let cyan = Theme.hex(0x70EAF1)
    private let violet = Theme.hex(0xA07CFF)

    private func bytes(_ value: Int64) -> String {
        Store.bytes(value, memory ? .memory : .file)
    }

    var body: some View {
        HStack(spacing: 28) {
            ZStack {
                Circle().stroke(cyan, lineWidth: 15)
                Circle().trim(from: 0, to: CGFloat(used) / CGFloat(total))
                    .stroke(AngularGradient(colors: [violet, Theme.hex(0x616DFF), violet], center: .center), lineWidth: 15)
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 3) {
                    Text(bytes(total)).font(.system(size: 19, weight: .bold)).minimumScaleFactor(0.7).lineLimit(1)
                    Text("Total").foregroundStyle(.secondary)
                }.padding(10)
            }
            .frame(width: 126, height: 126)
            .shadow(color: violet.opacity(0.32), radius: 10)
            VStack(alignment: .leading, spacing: 15) {
                legend("Used", bytes(used), violet)
                legend("Available", bytes(available), cyan)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func legend(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Circle().fill(color).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).foregroundStyle(.secondary)
                Text(value).font(.title3.bold().monospacedDigit())
            }
        }
    }
}

/// What every drive reads and writes now. A dash until the second read.
private struct DiskActivity: View {
    let io: DiskIO?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Activity")
            ListCard {
                ValueRow(title: "Reading", value: io.map { Store.rate(Int64($0.read)) } ?? "–")
                ValueRow(title: "Writing", value: io.map { Store.rate(Int64($0.write)) } ?? "–")
            }
        }
    }
}

/// What can be ejected, each with its space and an Eject button.
private struct DriveList: View {
    let store: Store
    let volumes: [Volume]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Drives", count: volumes.count)
            ListCard {
                ForEach(volumes) { volume in
                    HStack(spacing: 8) {
                        Image(systemName: volume.isLocal ? "externaldrive" : "server.rack")
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(volume.name).lineLimit(1)
                            Text(detail(volume)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if store.monitor.ejecting.contains(volume.path) {
                            ProgressView().controlSize(.small)
                        } else {
                            Button {
                                Task { await store.eject(volume) }
                            } label: {
                                Image(systemName: "eject.fill")
                            }
                            .buttonStyle(.borderless)
                            .help("Eject “\(volume.name)”")
                            .accessibilityLabel("Eject \(volume.name)")
                        }
                    }
                    .modifier(Hover())
                }
            }
        }
    }

    private func detail(_ volume: Volume) -> String {
        guard volume.total > 0 else { return volume.kind }
        return "\(volume.kind) · \(Store.bytes(volume.available)) free of \(Store.bytes(volume.total))"
    }
}

/// The folders Free Up can clear, each with its size, and the Trash.
private struct FreeUpList: View {
    let store: Store

    var body: some View {
        let spots = Junk.spots(home: NSHomeDirectory())
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title: "Free Up")
                if let total = total(spots) {
                    Text(Store.bytes(total)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }
                Spacer()
                if store.monitor.scanning {
                    ProgressView().controlSize(.mini)
                } else {
                    Button("Rescan") { Task { await store.monitor.scan() } }.buttonStyle(.zcLink).font(.caption)
                }
            }
            ListCard {
            ForEach(spots) { spot in
                let size = store.monitor.junk[spot.id]
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(spot.title).lineLimit(1)
                        Text(spot.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(size.map { Store.bytes($0) } ?? "…").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button("Clear") { Task { await store.clean(spot) } }
                        .controlSize(.small)
                        .disabled(store.busy != nil || (size ?? 0) == 0)
                }
                .modifier(Hover())
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Trash")
                    Text("What is in it is deleted for good.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Empty") { Task { await store.emptyTrash() } }
                    .controlSize(.small)
                    .disabled(store.busy != nil)
            }
            .modifier(Hover())
            }
        }
    }

    private func total(_ spots: [Junk]) -> Int64? {
        let sizes = spots.compactMap { store.monitor.junk[$0.id] }
        return sizes.isEmpty ? nil : sizes.reduce(0, +)
    }
}

/// The connection's addresses, router and DNS, the last speed test, and
/// the user's apps waiting for connections.
private struct NetworkDetail: View {
    let store: Store
    @State private var listeners: [Listener]?
    @State private var listenersFailed = false
    @State private var reading = false

    private var monitor: Monitor { store.monitor }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            speed
            if let connection = monitor.connection {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SectionTitle(title: "Connection")
                        Spacer()
                        Button("Network Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)
                        }
                        .buttonStyle(.zcLink).font(.caption)
                    }
                    ListCard {
                        ValueRow(title: "Service", value: connection.service == connection.interface
                                 ? connection.interface : "\(connection.service) (\(connection.interface))")
                        ForEach(connection.addresses, id: \.self) { address in
                            ValueRow(title: address.contains(":") ? "IPv6 address" : "IP address", value: address)
                        }
                        if let mask = connection.subnetMask { ValueRow(title: "Subnet mask", value: mask) }
                        if let router = connection.router { ValueRow(title: "Router", value: router) }
                        if !connection.dns.isEmpty { ValueRow(title: "DNS", value: connection.dns.joined(separator: ", ")) }
                        if !connection.searchDomains.isEmpty {
                            ValueRow(title: "Search domains", value: connection.searchDomains.joined(separator: ", "))
                        }
                        ForEach(connection.proxies, id: \.self) { proxy in ValueRow(title: "Proxy", value: proxy) }
                        if !connection.tunnels.isEmpty { ValueRow(title: "VPN", value: connection.tunnels.joined(separator: ", ")) }
                    }
                    .textSelection(.enabled)
                }
                if monitor.vitals.network?.wifi == true { WiFiLinkSection(store: store, interface: connection.interface) }
            } else {
                Text(monitor.connectionRead ? "Not connected" : "…").foregroundStyle(.secondary)
            }
            TrafficList(store: store)
            listening
        }
        .task { await readListeners() }
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(title: "Speed")
                Spacer()
                if monitor.testingSpeed {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { monitor.cancelSpeedTest() }
                } else {
                    Button(monitor.speed == nil ? "Test Speed" : "Test Again") { monitor.startSpeedTest() }
                }
            }
            .buttonStyle(.zcLink)
            ListCard {
                if monitor.testingSpeed {
                    Text("Measuring download, upload and latency…").modifier(Hover())
                } else if let speed = monitor.speed {
                    ValueRow(title: "Download", value: mbps(speed.down))
                    ValueRow(title: "Upload", value: mbps(speed.up))
                    if let latency = speed.latency {
                        ValueRow(title: "Latency", value: "\(Int(latency.rounded())) ms", warn: latency >= 100)
                    }
                    if let at = monitor.speedMeasuredAt {
                        Text("Last tested \(at, style: .time)").font(.caption).foregroundStyle(.secondary).modifier(Hover())
                    }
                } else {
                    Text("Test your internet connection. This uses network data.")
                        .foregroundStyle(.secondary).modifier(Hover())
                }
                if let issue = monitor.speedIssue {
                    Text(issue).foregroundStyle(Theme.warning).modifier(Hover())
                }
            }
        }
    }

    private var listening: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title: "Listening")
                Spacer()
                if reading {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Refresh") { Task { await readListeners() } }.buttonStyle(.zcLink).font(.caption)
                }
            }
            ListCard {
                if !listenersFailed, let listeners, !listeners.isEmpty {
                    ForEach(listeners) { listener in
                        ValueRow(title: NSRunningApplication(processIdentifier: listener.pid)?.localizedName ?? listener.command,
                                 value: "\(listener.port) · \(listener.reachable ? "Network" : "This Mac")")
                    }
                } else {
                    Text(listenersFailed ? "Could not read the open ports." : listeners == nil ? "…" : "None of your apps is waiting for connections.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Text("Your apps waiting for connections on a port. Network means other devices can try to connect, unless the firewall stops them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func readListeners() async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        let read = await Listener.read(runner: ProcessRunner(timeout: 10))
        listenersFailed = read == nil
        // A failed refresh shows the failure, not the rows from before.
        listeners = read
    }
}

/// The processes moving the most data now, measured while the detail shows:
/// a hidden panel keeps its views, so the loop stops with the panel's
/// reading. nettop takes about five seconds a reading, and little CPU.
private struct TrafficList: View {
    let store: Store
    @State private var traffic: [AppTraffic]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Apps Using the Network")
            ListCard {
                if !failed, let traffic, !traffic.isEmpty {
                    ForEach(traffic.prefix(5)) { app in
                        HStack {
                            Text(NSRunningApplication(processIdentifier: app.pid)?.localizedName
                                 ?? SleepBlocker.processName(app.pid) ?? app.name)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text("↓ \(Store.rate(Int64(app.down)))  ↑ \(Store.rate(Int64(app.up)))")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                                .accessibilityLabel("receiving \(Store.rate(Int64(app.down))), sending \(Store.rate(Int64(app.up)))")
                        }
                        .accessibilityElement(children: .combine)
                        .modifier(Hover())
                    }
                } else {
                    Text(failed ? "Could not read the network use." : traffic == nil ? "Measuring…" : "No app is using the network.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: store.monitor.readers.contains(.panel)) {
            guard store.monitor.readers.contains(.panel) else { return }
            // Rates from before the panel hid are not current.
            traffic = nil
            failed = false
            var last: (at: Date, totals: [Int32: AppTraffic.Totals])?
            while !Task.isCancelled, store.monitor.readers.contains(.panel) {
                let started = Date.now
                guard let totals = await AppTraffic.read(runner: ProcessRunner(timeout: 15)) else {
                    guard !Task.isCancelled else { return }
                    failed = true
                    last = nil
                    try? await Task.sleep(for: .seconds(10))
                    continue
                }
                let now = Date.now
                if let last {
                    failed = false
                    traffic = AppTraffic.rates(from: last.totals, to: totals, over: now.timeIntervalSince(last.at))
                }
                last = (now, totals)
                // nettop takes about five seconds; never run it back to back.
                try? await Task.sleep(for: .seconds(max(0, 5 - now.timeIntervalSince(started))))
            }
        }
    }
}

/// The Wi-Fi link when the connection is Wi-Fi, read again every five
/// seconds while the panel shows; nothing for Ethernet or a link that is down.
private struct WiFiLinkSection: View {
    let store: Store
    let interface: String
    @State private var link: WiFiLink?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let link {
                SectionTitle(title: "Wi-Fi")
                ListCard {
                    ValueRow(title: "Signal", value: "\(link.quality.rawValue) · \(link.rssi) dBm"
                             + (link.noise.map { ", noise \($0) dBm" } ?? ""), warn: link.quality == .poor)
                    if let standard = link.standard { ValueRow(title: "Standard", value: standard) }
                    ValueRow(title: "Channel", value: link.channelText)
                    ValueRow(title: "Transmit rate", value: "\(Int(link.rate)) Mbps")
                    ValueRow(title: "Security", value: link.securityText, warn: link.isInsecure)
                    if link.isInsecure {
                        Text("Others nearby can read what is not otherwise encrypted on this network.")
                            .font(.caption).foregroundStyle(Theme.warning)
                    }
                }
            }
        }
        .task(id: [store.monitor.readers.contains(.panel) ? interface : ""]) {
            while !Task.isCancelled, store.monitor.readers.contains(.panel) {
                // CoreWLAN asks the Wi-Fi daemon, which can stall while it scans.
                link = await Task.detached { Self.read(interface) }.value
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    nonisolated private static func read(_ name: String) -> WiFiLink? {
        guard let wifi = CWWiFiClient.shared().interface(withName: name), wifi.powerOn() else { return nil }
        let rssi = wifi.rssiValue()
        guard rssi != 0, let channel = wifi.wlanChannel() else { return nil }
        let noise = wifi.noiseMeasurement()
        return WiFiLink(rssi: rssi, noise: noise < 0 ? noise : nil, rate: wifi.transmitRate(),
                        phy: wifi.activePHYMode().rawValue, security: wifi.security().rawValue,
                        channel: channel.channelNumber, band: channel.channelBand.rawValue,
                        width: channel.channelWidth.rawValue)
    }
}

/// The displays in use and what is plugged into the USB ports; the
/// Bluetooth devices are on the tile.
private struct DevicesDetail: View {
    @State private var screens = NSScreen.screens
    @State private var usb: [String]?
    @State private var usbFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SectionTitle(title: "Displays")
                    Spacer()
                    Button("Displays Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!)
                    }
                    .buttonStyle(.zcLink).font(.caption)
                }
                ListCard {
                    ForEach(screens, id: \.self) { screen in
                        ValueRow(title: screen.localizedName, value: Self.describe(screen))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: "USB")
                ListCard {
                    if !usbFailed, let usb, !usb.isEmpty {
                        ForEach(Array(usb.enumerated()), id: \.offset) { _, name in
                            Text(name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).modifier(Hover())
                        }
                    } else {
                        Text(usbFailed ? "Could not read the USB devices." : usb == nil ? "…" : "Nothing plugged into USB.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task { await readUSB() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    private func readUSB() async {
        let read = await USBDevices.read(runner: ProcessRunner(timeout: 15))
        usbFailed = read == nil
        usb = read
    }

    /// "External · 3840 × 2160 · 60 Hz": the pixels drawn, not the size
    /// macOS lays things out at. A built-in display says so in its name.
    private static func describe(_ screen: NSScreen) -> String {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let pixels = screen.convertRectToBacking(screen.frame).size
        var parts = id.flatMap { CGDisplayIsBuiltin($0) == 0 ? ["External"] : nil } ?? []
        parts.append("\(Int(pixels.width)) × \(Int(pixels.height))")
        if screen.maximumFramesPerSecond > 0 { parts.append("\(screen.maximumFramesPerSecond) Hz") }
        return parts.joined(separator: " · ")
    }
}

private func mbps(_ bits: Double) -> String { "\(Int((bits / 1_000_000).rounded())) Mbps" }

/// What macOS and the battery itself say about its wear and charge.
private struct BatteryDetail: View {
    let battery: Battery

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title: "Battery")
                Spacer()
                Button("Battery Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
                }
                .buttonStyle(.zcLink).font(.caption)
            }
            ListCard {
                ValueRow(title: "Condition", value: battery.health.map { $0 == "Good" ? "Normal" : $0 } ?? "…", warn: battery.isWorn)
                ValueRow(title: "Maximum capacity", value: battery.capacity.map { "\($0) %" } ?? "…", warn: battery.isFaded)
                ValueRow(title: "Charge cycles", value: battery.cycles.map(String.init) ?? "…")
                if let t = battery.temperature {
                    ValueRow(title: "Temperature", value: "\(Int(t.rounded())) °C", warn: t >= 40)
                }
                if battery.countsDown {
                    ValueRow(title: battery.charging ? "Time to full" : "Time left", value: battery.clock ?? "Estimating…")
                } else {
                    ValueRow(title: "Power", value: battery.state)
                }
                if let watts = battery.adapterWatts { ValueRow(title: "Charger", value: "\(watts) W") }
            }
        }
    }
}

/// The apps that stop the Mac, or its screen, sleeping when idle, read
/// again every five seconds while the panel shows; a hidden panel keeps its
/// views, so the loop stops with the panel's reading, not on disappear.
private struct AwakeList: View {
    let store: Store
    @State private var blockers: [SleepBlocker]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Keeping Awake")
            ListCard {
                if let blockers, !blockers.isEmpty {
                    ForEach(blockers) { row($0) }
                } else {
                    Text(failed ? "Could not ask macOS what keeps it awake." : blockers == nil ? "…" : "Nothing keeps the Mac awake.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: store.monitor.readers.contains(.panel)) {
            while !Task.isCancelled, store.monitor.readers.contains(.panel) {
                read()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func read() {
        let read = SleepBlocker.read { NSRunningApplication(processIdentifier: $0)?.localizedName ?? SleepBlocker.processName($0) }
        failed = read == nil
        blockers = read
    }

    private func row(_ blocker: SleepBlocker) -> some View {
        let app = NSRunningApplication(processIdentifier: blocker.pid)
        let what = blocker.display ? "Screen on" : "Awake"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(blocker.name).lineLimit(1)
                if let via = blocker.via { Text("through \(via)").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text([what, blocker.held(at: .now)].compactMap { $0 }.joined(separator: " · "))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if let app, app.activationPolicy == .regular, app != .current {
                Button("Quit") {
                    store.quit(app)
                    // Drop the row once the app is gone, not at the next five-second read.
                    Task {
                        try? await Task.sleep(for: .seconds(1))
                        read()
                    }
                }
                .controlSize(.small).gatedOnBusy(store)
            }
        }
        .modifier(Hover())
    }
}

/// How the Mac slept over the last day, from the power management log.
/// pmset takes seconds of CPU to print it, so a reading is kept for five
/// minutes across detail switches, not taken on a loop.
private struct SleepList: View {
    let store: Store
    @State private var log = Self.kept?.log
    @State private var failed = false
    @MainActor private static var kept: (log: SleepLog, at: Date)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Sleep")
            ListCard {
                if let log {
                    ValueRow(title: "Last slept", value: Self.describe(log.lastSleep))
                    ValueRow(title: "Last woke", value: Self.describe(log.lastWake))
                    ValueRow(title: "Upkeep wakes, past day", value: "\(log.darkWakes)")
                    ValueRow(title: "Battery used asleep, past day", value: "\(log.drained) %", warn: log.drained >= 10)
                    if failed {
                        Text("Could not read the sleep log again; this is an earlier reading.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(failed ? "Could not read the sleep log." : "Reading the sleep log…")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: store.monitor.readers.contains(.panel)) {
            guard store.monitor.readers.contains(.panel),
                  Self.kept.map({ Date.now.timeIntervalSince($0.at) > 300 }) ?? true else { return }
            let read = await SleepLog.read(runner: ProcessRunner(timeout: 30))
            guard !Task.isCancelled else { return }
            failed = read == nil
            if let read {
                log = read
                Self.kept = (read, .now)
            }
        }
    }

    /// "Lid closed · Thu 19:11", with the date once a week could make the
    /// weekday ambiguous.
    private static func describe(_ event: SleepLog.Event?) -> String {
        guard let event else { return "Not in the last log" }
        var format = Date.FormatStyle().weekday(.abbreviated).hour().minute()
        if Date.now.timeIntervalSince(event.at) > 6 * 86_400 { format = format.day().month(.abbreviated) }
        return "\(event.reason) · \(event.at.formatted(format))"
    }
}

/// A reading in a detail list: a name and its value on the right.
private struct ValueRow: View {
    let title: String
    let value: String
    var warn = false

    var body: some View {
        HStack {
            Text(title).fixedSize()
            Spacer()
            Text(value).font(.callout.monospacedDigit()).foregroundStyle(warn ? Theme.warning : .secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .modifier(Hover())
    }
}

/// What memory holds, as one bar and a row for each part, and swap.
private struct MemoryList: View {
    let memory: Memory

    private var parts: [(title: String, bytes: Int64, color: Color)] {
        [("App memory", memory.app, Theme.accent), ("Wired", memory.wired, Theme.violet),
         ("Compressed", memory.compressed, Theme.warning), ("Cached files", memory.cached, Theme.good)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Memory")
            ListCard {
                bar.padding(.vertical, 4)
                ForEach(parts, id: \.title) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.color).frame(width: 7, height: 7)
                        ValueRow(title: part.title, value: Store.bytes(part.bytes, .memory))
                    }
                }
                HStack(spacing: 6) {
                    Circle().fill(.quaternary).frame(width: 7, height: 7)
                    ValueRow(title: "Free", value: Store.bytes(memory.free, .memory))
                }
                HStack(spacing: 6) {
                    Color.clear.frame(width: 7, height: 7)
                    ValueRow(title: "Swap used", value: memory.swapUsed > 0 ? Store.bytes(memory.swapUsed, .memory) : "None",
                             warn: memory.isSwapping)
                }
            }
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            // Scaled to the larger of the parts and RAM, so the bar never spills.
            let scale = geo.size.width / CGFloat(max(memory.total, parts.reduce(0) { $0 + $1.bytes }))
            HStack(spacing: 0) {
                ForEach(parts, id: \.title) { part in
                    part.color.frame(width: CGFloat(part.bytes) * scale)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 8)
        .background(.quaternary)
        .clipShape(Capsule())
        .accessibilityElement()
        .accessibilityLabel("\(Store.bytes(memory.used, .memory)) of \(Store.bytes(memory.total, .memory)) used")
    }
}

/// A share, 0 to 1, over the last five minutes or as long as it has been
/// read, with its peak. It reads the history itself, so a new reading
/// redraws only the chart.
private struct HistoryChart: View {
    let title: String
    let monitor: Monitor
    let history: KeyPath<Monitor, Recent>
    @State private var copied = false

    var body: some View {
        let recent = monitor[keyPath: history]
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: title)
                Spacer()
                if let peak = recent.peak, recent.values.count >= 2 {
                    Text("Peak \(percent(peak)) · last \(recent.span)").font(.caption).foregroundStyle(.secondary)
                    Button(copied ? "Copied" : "Copy Readings") { copy(recent) }
                        .buttonStyle(.zcLink).font(.caption)
                        .help("Copy each reading with its time, for a spreadsheet")
                }
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copied = false }
            }
            ListCard {
                // The space stays while the first readings come, so what is
                // below does not jump.
                if recent.values.count >= 2 {
                    chart(recent)
                } else {
                    Text("Reading…").font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
            }
        }
    }

    private func copy(_ recent: Recent) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(recent.table(column: title), forType: .string)
        copied = true
    }

    private func chart(_ recent: Recent) -> some View {
        Chart {
            ForEach(Array(recent.values.enumerated()), id: \.offset) { item in
                AreaMark(x: .value("Reading", item.offset), y: .value("Share", item.element))
                    .foregroundStyle(Theme.accent.opacity(0.2))
                LineMark(x: .value("Reading", item.offset), y: .value("Share", item.element))
                    .foregroundStyle(Theme.accent)
            }
        }
        .chartXScale(domain: 0...(recent.capacity - 1))
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 1]) { value in
                AxisGridLine()
                AxisValueLabel { Text(percent(value.as(Double.self) ?? 0)) }
            }
        }
        .frame(height: 64)
        .accessibilityElement()
        .accessibilityLabel("\(title) over the last \(recent.span): now \(percent(recent.values.last ?? 0)), peak \(percent(recent.peak ?? 0))")
    }

    private func percent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }
}

/// Each kind of core with its load and clock, and a bar for each core.
private struct CoreList: View {
    let tiers: [CoreTier]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Cores", count: tiers.reduce(0) { $0 + $1.cores.count }.nonZero)
            ListCard {
                ForEach(Array(tiers.enumerated()), id: \.offset) { _, tier in
                    VStack(alignment: .leading, spacing: 4) {
                        ValueRow(title: tier.title, value: value(tier), warn: tier.load >= 0.9)
                        if !tier.cores.isEmpty { bars(tier) }
                    }
                }
            }
        }
    }

    private func value(_ tier: CoreTier) -> String {
        let clock = tier.megahertz > 0 ? String(format: "%.1f GHz · ", Double(tier.megahertz) / 1000) : ""
        return clock + "\(Int((tier.load * 100).rounded())) %"
    }

    private func bars(_ tier: CoreTier) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(tier.cores.enumerated()), id: \.offset) { _, load in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(load >= 0.9 ? Theme.warning : Theme.accent)
                        .frame(height: max(2, 22 * min(1, load)))
                }
                .frame(maxWidth: 14)
                .frame(height: 22)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
        .accessibilityElement()
        .accessibilityLabel(tier.title + ": " + tier.cores.enumerated()
            .map { "core \($0.offset + 1) \(Int(($0.element * 100).rounded())) %" }.joined(separator: ", "))
    }
}

private extension Int {
    var nonZero: Int? { self > 0 ? self : nil }
}

/// What macmon reads beyond the CPU tile: the GPU, each fan against its
/// top speed, and the power drawn.
private struct SensorList: View {
    let sensors: Sensors

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Sensors")
            ListCard {
                ValueRow(title: "CPU temperature", value: degrees(sensors.cpuTemp), warn: sensors.cpuTemp >= 80)
                if let t = sensors.gpuTemp { ValueRow(title: "GPU temperature", value: degrees(t), warn: t >= 80) }
                if let load = sensors.gpuLoad { ValueRow(title: "GPU load", value: "\(Int((load * 100).rounded())) %") }
                ForEach(Array(sensors.fans.enumerated()), id: \.offset) { i, rpm in
                    let limit = i < sensors.fanLimits.count ? sensors.fanLimits[i] : nil
                    ValueRow(title: sensors.fans.count > 1 ? "Fan \(i + 1)" : "Fan",
                             value: limit.map { "\(rpm) of \($0) rpm" } ?? "\(rpm) rpm")
                }
                if let w = sensors.cpuPower { ValueRow(title: "CPU power", value: watts(w)) }
                if let w = sensors.gpuPower { ValueRow(title: "GPU power", value: watts(w)) }
                if let w = sensors.systemPower { ValueRow(title: "Whole Mac power", value: watts(w)) }
            }
        }
    }

    private func degrees(_ t: Double) -> String { "\(Int(t.rounded())) °C" }

    private func watts(_ w: Double) -> String { String(format: w < 10 ? "%.1f W" : "%.0f W", w) }
}

/// The busiest processes by memory or CPU; an app can be quit from here.
private struct TopList: View {
    let store: Store
    let order: Monitor.Order

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: order == .memory ? "Using the most memory" : "Using the most CPU")
            ListCard {
            if store.monitor.top.isEmpty {
                ProgressView("Reading apps…").controlSize(.small).frame(maxWidth: .infinity)
            }
            ForEach(store.monitor.top) { proc in
                let app = NSRunningApplication(processIdentifier: proc.pid)
                HStack(spacing: 8) {
                    if let icon = app?.icon {
                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 16)
                    }
                    Text(app?.localizedName ?? proc.name).lineLimit(1)
                    Spacer()
                    Text(order == .memory ? Store.bytes(proc.memory, .memory) : "\(Int(proc.cpu.rounded())) %")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if let app, app.activationPolicy == .regular, app != .current {
                        Button("Quit") { store.quit(app) }.controlSize(.small).gatedOnBusy(store)
                    }
                }
                .modifier(Hover())
            }
            }
        }
    }
}

extension Grade {
    var color: Color {
        switch self {
        case .excellent: Theme.accent
        case .good: Theme.good
        case .fair: Theme.warning
        case .poor: Theme.bad
        }
    }
}
