import Foundation

/// Where the vitals alerts fire, as Settings sets them.
public struct VitalLimits: Codable, Sendable, Equatable {
    /// Free space warns under this many GB or this share of the disk,
    /// whichever is more. A tenth of a 1 TB disk is 100 GB, plenty to work
    /// with, so the share is small unless Settings raises it.
    public var diskFreeGB = 30
    public var diskFreePercent = 5
    public var memoryPressure = 80
    public var cpuTemp = 95
    public var batteryCapacity = 80
    public var trashGB = 5
    /// A Bluetooth device's battery, in percent.
    public var deviceBattery = 20
    /// One app's CPU, in percent of a core, and its memory in GB.
    public var appCPU = 100
    public var appMemoryGB = 8

    public init() {}

    // Settings saved by an older version lack the newer limits: those take
    // their default, and the rest are kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        diskFreeGB = try c.decodeIfPresent(Int.self, forKey: .diskFreeGB) ?? diskFreeGB
        // Settings from before the share kept warning at the size alone.
        diskFreePercent = try c.decodeIfPresent(Int.self, forKey: .diskFreePercent) ?? 0
        memoryPressure = try c.decodeIfPresent(Int.self, forKey: .memoryPressure) ?? memoryPressure
        cpuTemp = try c.decodeIfPresent(Int.self, forKey: .cpuTemp) ?? cpuTemp
        batteryCapacity = try c.decodeIfPresent(Int.self, forKey: .batteryCapacity) ?? batteryCapacity
        trashGB = try c.decodeIfPresent(Int.self, forKey: .trashGB) ?? trashGB
        deviceBattery = try c.decodeIfPresent(Int.self, forKey: .deviceBattery) ?? deviceBattery
        appCPU = try c.decodeIfPresent(Int.self, forKey: .appCPU) ?? appCPU
        appMemoryGB = try c.decodeIfPresent(Int.self, forKey: .appMemoryGB) ?? appMemoryGB
    }

    /// The free space under which a disk of this size warns.
    public func diskFree(total: Int64) -> Int64 {
        max(Int64(diskFreeGB) * 1_000_000_000, total / 100 * Int64(diskFreePercent))
    }
}

/// Turns vitals samples into alerts. Memory and heat must hold for a few
/// checks in a row, so a spike stays quiet, and each alert keeps still for
/// a while once posted.
public struct VitalsWatch: Sendable {
    public var limits: VitalLimits
    private var streaks: [String: Int] = [:]
    /// When each kind last warned. The Store keeps it across launches, so
    /// quitting and opening the app does not post the same warning again.
    public var posted: [String: Date] = [:]
    private var lastCheck: Date?

    /// Checks in a row before memory or heat counts.
    static let sustained = 3
    static let quiet: [String: TimeInterval] = [
        "disk": 12 * 3600, "disk critical": 1800, "disk falling": 1800, "memory": 3600, "heat": 3600, "battery": 7 * 86400, "trash": 86400,
    ]
    /// Free space under which builds fail and apps cannot save. It warns
    /// apart from the limit in Settings, and more often.
    static let diskCritical: Int64 = 5_000_000_000
    /// Space lost within an hour that warns whatever is still free: a
    /// runaway build fills a disk between two checks of its level.
    static let diskFall: Int64 = 10_000_000_000
    /// Free space above the limit by this much is a recovery: the next drop
    /// under it warns at once. Less would warn each minute on a disk
    /// hovering at the limit.
    static let diskRearm: Int64 = 5_000_000_000
    /// After a recovery the next drop warns once this long has passed since
    /// the last warning, not the usual twelve hours, nor at once: a disk
    /// that swings by more than `diskRearm` would warn at every swing.
    static let diskRearmQuiet: TimeInterval = 2 * 3600
    private var diskRearmed = false
    /// The free space read at each check of the last hour: a fall is
    /// measured from the most among them.
    private var diskReadings: [(at: Date, available: Int64)] = []
    /// Each device keeps still this long once it has warned.
    static let deviceQuiet: TimeInterval = 6 * 3600
    /// Checks in a row before one app counts as hogging: ten minutes, so a
    /// build or an export stays quiet.
    static let hogging = 10
    /// Each app keeps still this long once it has warned.
    static let appQuiet: TimeInterval = 3 * 3600

    private static func quiet(_ kind: String) -> TimeInterval {
        if kind.hasPrefix("device ") { return deviceQuiet }
        if kind.hasPrefix("cpu ") || kind.hasPrefix("ram ") { return appQuiet }
        return quiet[kind, default: 3600]
    }

    public init(limits: VitalLimits = VitalLimits()) {
        self.limits = limits
    }

    public mutating func alerts(for v: Vitals, now: Date = .now) -> [Alert] {
        var alerts: [Alert] = []
        // Streaks count checks a minute apart; after sleep, or alerts turned
        // off and on, the count starts again.
        if let lastCheck, now.timeIntervalSince(lastCheck) > 180 { streaks = [:] }
        lastCheck = now
        func check(_ kind: String, _ over: Bool, needs streak: Int = 1, _ alert: () -> Alert) {
            // Nil, not 0, when under: every running app passes through here.
            streaks[kind] = over ? streaks[kind, default: 0] + 1 : nil
            guard over, streaks[kind, default: 0] >= streak else { return }
            if let last = posted[kind], now.timeIntervalSince(last) < Self.quiet(kind) { return }
            posted[kind] = now
            alerts.append(alert())
        }
        if let disk = v.disk {
            let critical = disk.available < Self.diskCritical
            check("disk critical", critical) {
                Alert(id: "vitals disk critical", title: "\(disk.name) is nearly out of space",
                      body: "\(Self.gb(disk.available)) left. Developer lists what builds and Docker hold.")
            }
            diskReadings.removeAll { now.timeIntervalSince($0.at) > 3600 }
            diskReadings.append((now, disk.available))
            let fallen = (diskReadings.map(\.available).max() ?? disk.available) - disk.available
            check("disk falling", !critical && fallen >= Self.diskFall) {
                Alert(id: "vitals disk falling", title: "\(disk.name) is filling fast",
                      body: "\(Self.gb(fallen)) gone within the hour, \(Self.gb(disk.available)) left. Developer lists what builds and Docker hold.")
            }
            // One fall warns once: the next is measured from here.
            if posted["disk falling"] == now { diskReadings = [(now, disk.available)] }
            let limit = limits.diskFree(total: disk.total)
            if disk.available >= limit + Self.diskRearm { diskRearmed = true }
            if diskRearmed, let last = posted["disk"], now.timeIntervalSince(last) >= Self.diskRearmQuiet { posted["disk"] = nil }
            check("disk", !critical && disk.available < limit) {
                Alert(id: "vitals disk", title: "\(disk.name) is almost full",
                      body: "\(Self.gb(disk.available)) left. Cleanup can free space.")
            }
            if posted["disk"] == now { diskRearmed = false }
        }
        if let memory = v.memory {
            check("memory", memory.pressure >= limits.memoryPressure, needs: Self.sustained) {
                Alert(id: "vitals memory", title: "Memory pressure is high",
                      body: "\(memory.pressure)% for a few minutes. Quitting a heavy app frees memory.")
            }
        }
        if let sensors = v.sensors {
            check("heat", sensors.cpuTemp >= Double(limits.cpuTemp), needs: Self.sustained) {
                Alert(id: "vitals heat", title: "The CPU is running hot",
                      body: "\(Int(sensors.cpuTemp.rounded())) °C for a few minutes. Check what is busy in the panel.")
            }
        }
        if let battery = v.battery, let capacity = battery.capacity {
            check("battery", capacity < limits.batteryCapacity || battery.health.map { $0 != "Good" } ?? false) {
                Alert(id: "vitals battery", title: "The battery is wearing out",
                      body: "\(capacity)% of its new capacity" + (battery.health.map { ", \($0)." } ?? "."))
            }
        }
        if let trash = v.trash {
            check("trash", trash >= Int64(limits.trashGB) * 1_000_000_000) {
                Alert(id: "vitals trash", title: "The Trash holds \(Self.gb(trash))",
                      body: "Files in the Trash still take space until it is emptied. Cleanup can empty it.")
            }
        }
        // Devices that share a name count as one, at the lowest level.
        let levels = v.devices.reduce(into: [String: Int]()) { levels, device in
            guard let level = device.battery else { return }
            levels[device.name] = min(level, levels[device.name] ?? level)
        }
        if !v.devices.isEmpty { forget("device ", except: Set(levels.keys), now: now) }
        for (name, level) in levels.sorted(by: { $0.key < $1.key }) {
            check("device " + name, level <= limits.deviceBattery) {
                // Quoted: a device chooses its own name.
                let shown = LeftoverWatch.shown(name)
                return Alert(id: "vitals device " + shown, title: "“\(shown)” is low on battery",
                             body: "\(level)% left. Charge it soon.")
            }
        }
        // An app that holds a core, or a lot of memory, for ten minutes; by
        // name, so its helpers count at the heaviest of them.
        let heaviest = v.processes.reduce(into: [String: (cpu: Double, memory: Int64)]()) { apps, proc in
            let seen = apps[proc.name] ?? (0, 0)
            apps[proc.name] = (max(seen.cpu, proc.cpu), max(seen.memory, proc.memory))
        }
        if !v.processes.isEmpty {
            forget("cpu ", except: Set(heaviest.keys), now: now)
            forget("ram ", except: Set(heaviest.keys), now: now)
        }
        for (name, use) in heaviest.sorted(by: { $0.key < $1.key }) {
            let shown = LeftoverWatch.shown(name)
            check("cpu " + name, use.cpu >= Double(limits.appCPU), needs: Self.hogging) {
                Alert(id: "vitals app cpu " + shown, title: "“\(shown)” is keeping the CPU busy",
                      body: "\(Int(use.cpu.rounded()))% of a core for ten minutes. Quit it from the panel if it is stuck.")
            }
            check("ram " + name, use.memory >= Int64(limits.appMemoryGB) * 1_000_000_000, needs: Self.hogging) {
                Alert(id: "vitals app memory " + shown, title: "“\(shown)” is using \(Self.gb(use.memory)) of memory",
                      body: "For ten minutes. Quitting and opening it again gives the memory back.")
            }
        }
        return alerts
    }

    /// Drops what the watch keeps for devices or apps no longer there, once
    /// their quiet time is over, so names seen once do not pile up.
    private mutating func forget(_ prefix: String, except present: Set<String>, now: Date) {
        let gone = { (key: String) in key.hasPrefix(prefix) && !present.contains(String(key.dropFirst(prefix.count))) }
        streaks = streaks.filter { !gone($0.key) }
        posted = posted.filter { !gone($0.key) || now.timeIntervalSince($0.value) < Self.quiet($0.key) }
    }

    /// The low-space alert naming the folders that grew most by Space
    /// Lens's last scan, since `since`; clicking it opens Space Lens.
    public static func naming(_ growers: [Grower], since: Date, in alert: Alert, home: String) -> Alert {
        guard alert.id == "vitals disk", !growers.isEmpty else { return alert }
        let day = since.formatted(date: .abbreviated, time: .omitted)
        let names = growers.prefix(3).map { grower in
            let path = grower.path.hasPrefix(home + "/") ? "~" + grower.path.dropFirst(home.count) : grower.path
            return "\(shown(path)) +\(gb(grower.grew))"
        }
        return Alert(id: "vitals disk growth", title: alert.title,
                     body: alert.body.replacingOccurrences(of: " Cleanup can free space.", with: "")
                         + " Grew most since \(day): " + names.joined(separator: ", ") + ".")
    }

    /// A path fit for a notification: one line, its control characters
    /// dropped, and a long one cut in the middle, where its start and its
    /// own name stay. Programs name the folders, not the user.
    static func shown(_ path: String, limit: Int = 60) -> String {
        let breaks = CharacterSet.controlCharacters.union(.newlines)
        let line = String(path.unicodeScalars.filter { !breaks.contains($0) }.map(Character.init))
        guard line.count > limit else { return line }
        let tail = (limit - 1) / 2
        return line.prefix(limit - 1 - tail) + "…" + line.suffix(tail)
    }

    private static func gb(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
