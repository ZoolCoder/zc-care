import Foundation

/// Synchronized rates from a single device. Never join a new interface to
/// an earlier graph or invent readings while the sampler is asleep.
public struct RateHistory: Sendable, Equatable {
    public private(set) var incoming = Recent(capacity: 30)
    public private(set) var outgoing = Recent(capacity: 30)
    private var interface: String?

    public init() {}

    public mutating func record(_ network: Throughput?, at time: Date) {
        guard let network else { self = Self(); return }
        if network.interface != interface {
            // The first read is the byte counter baseline, not zero traffic.
            self = Self()
            interface = network.interface
            return
        }
        append(network.down, network.up, at: time)
    }

    public mutating func recordDisk(_ io: DiskIO, at time: Date) {
        append(io.read, io.write, at: time)
    }

    private mutating func append(_ input: Double, _ output: Double, at time: Date) {
        guard input.isFinite, output.isFinite, input >= 0, output >= 0 else { return }
        incoming.append(input, at: time)
        outgoing.append(output, at: time)
    }
}

/// The chart uses physical APFS free space. The Finder estimate also
/// includes purgeable files, so it must never be added to this breakdown.
extension ContainerSpace {
    public var breakdown: (data: Int64, system: Int64, other: Int64, free: Int64)? {
        guard size > 0, (0...size).contains(free) else { return nil }
        var remainder = size - free
        var data: Int64 = 0, system: Int64 = 0
        for volume in volumes where volume.role == "Data" || volume.role == "System" {
            guard (0...remainder).contains(volume.used) else { return nil }
            if volume.role == "Data" { data += volume.used } else { system += volume.used }
            remainder -= volume.used
        }
        return (data, system, remainder, free)
    }
}

public struct StartupStorage: Sendable {
    public var health: DiskHealth?
    public var space: ContainerSpace?

    public static func read(using runner: any Runner) async -> Self? {
        let tool = "/usr/sbin/diskutil"
        guard let root = try? await runner.run(tool, ["info", "-plist", "/"], env: [:]),
              root.status == 0, let startup = DiskInfo.startup(root.stdout), !Task.isCancelled else { return nil }
        let info = try? await runner.run(tool, ["info", "-plist", startup.physical], env: [:])
        guard !Task.isCancelled else { return nil }
        let list = try? await runner.run(tool, ["apfs", "list", "-plist", startup.container], env: [:])
        return Self(health: info.flatMap { $0.status == 0 ? DiskHealth(diskInfo: $0.stdout) : nil },
                    space: list.flatMap { $0.status == 0 ? ContainerSpace(apfsList: $0.stdout, container: startup.container) : nil })
    }
}

/// Cumulative Mach counters. Nice time belongs to user space. A delta
/// requires two valid samples from the same run of the monitor.
public struct CPUTicks: Sendable {
    private let user, system, idle: UInt64

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = UInt64(user) + UInt64(nice)
        self.system = UInt64(system)
        self.idle = UInt64(idle)
    }

    public func change(from previous: Self) -> (user: Double, system: Double)? {
        guard user >= previous.user, system >= previous.system, idle >= previous.idle else { return nil }
        let u = user - previous.user, s = system - previous.system
        let total = Double(u + s + (idle - previous.idle))
        guard total > 0 else { return nil }
        return (Double(u) / total, Double(s) / total)
    }
}

public struct CPUHistory: Sendable, Equatable {
    public private(set) var user = Recent(capacity: 150)
    public private(set) var system = Recent(capacity: 150)
    public private(set) var total = Recent(capacity: 150)

    public init() {}

    public mutating func append(_ load: (user: Double, system: Double), at time: Date) {
        user.append(load.user, at: time)
        system.append(load.system, at: time)
        total.append(load.user + load.system, at: time)
    }
}

extension Memory {
    /// Cached files are reclaimable and already part of available memory.
    /// Missing VM statistics must not show up as a completely empty Mac.
    public var availableForApps: Int64? {
        guard total > 0, used > 0, used <= total, app + wired + compressed == used else { return nil }
        return total - used
    }
}
