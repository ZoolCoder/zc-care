import Foundation

public enum Grade: String, Sendable {
    case excellent = "Excellent", good = "Good", fair = "Fair", poor = "Needs Care"
}

/// The dashboard can show one detail at a time. Names also serve as panel deep links.
public enum MacDetail: String, Sendable {
    case summary, protection, disk, memory, cpu, battery, network, devices, updates
}

/// What the Mac tab recommends, with the button that does it.
public struct Advice: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case freeUp, memory, cpu, battery, security, updates, none

        public var detail: MacDetail? {
            switch self {
            case .freeUp: .disk
            case .memory: .memory
            case .cpu: .cpu
            case .battery: .battery
            case .security: .protection
            case .updates: .updates
            case .none: nil
            }
        }
    }

    public var title: String
    public var body: String
    public var action: Action
    public var button: String?
}

extension Vitals {
    /// What needs care, worst first; each one costs the grade a step.
    /// insecure is the security checks that fail, nil when none fails but
    /// some could not be read.
    public func concerns(insecure: Int?) -> [Advice] {
        var all: [Advice] = []
        if let disk, disk.isLow {
            let left = ByteCountFormatter.string(fromByteCount: disk.available, countStyle: .file)
            all.append(Advice(title: "Your disk is nearly full",
                              body: "Only \(left) left on \(disk.name). Review caches and build files you can remove.",
                              action: .freeUp, button: "Free Up"))
        }
        if let memory, memory.pressure >= 50 {
            all.append(Advice(title: "Memory is under pressure",
                              body: "Check which apps use the most memory before quitting any.",
                              action: .memory, button: "Top Apps"))
        }
        if let insecure {
            if insecure > 0 {
                all.append(Advice(title: "\(insecure) security check\(insecure == 1 ? " needs" : "s need") attention",
                                  body: "Review the findings and choose which ones to address.",
                                  action: .security, button: "Review"))
            }
        } else {
            all.append(Advice(title: "Not every security check could be read",
                              body: "Review the unread checks or refresh to try again.",
                              action: .security, button: "Review"))
        }
        if let sensors, sensors.cpuTemp >= 90 {
            all.append(Advice(title: "Your Mac is running hot",
                              body: "The CPU is at \(Int(sensors.cpuTemp)) °C. See what keeps it busy.",
                              action: .cpu, button: "Top Apps"))
        }
        if let battery, battery.needsService {
            all.append(Advice(title: "Your battery needs service",
                              body: "It holds \(battery.capacity.map { "\($0) %" } ?? "less") of what it held new.",
                              action: .battery, button: "View Battery"))
        }
        return all
    }

    public func grade(insecure: Int?) -> Grade {
        switch concerns(insecure: insecure).count {
        case 0: .excellent
        case 1: .good
        case 2: .fair
        default: .poor
        }
    }

    /// The worst concern, else pending updates, else updates that could not
    /// be checked, else that all is well.
    public func advice(insecure: Int?, updates: Int, updatesUnknown: Bool = false) -> Advice {
        if let worst = concerns(insecure: insecure).first { return worst }
        if updates > 0 {
            return Advice(title: "\(updates) update\(updates == 1 ? "" : "s") available",
                          body: "Keep apps, tools and runtimes patched.", action: .updates, button: "Review")
        }
        if updatesUnknown {
            return Advice(title: "Updates could not be checked",
                          body: "Nothing confirms your apps and tools are current.", action: .updates, button: "Review")
        }
        return Advice(title: "Your Mac is in great shape", body: "Nothing needs care right now.", action: .none)
    }
}

extension MacDetail {
    /// The inspector's last button describes exactly where it will land.
    public enum Destination: String, Sendable {
        case smartCare = "Open Smart Care"
        case protection = "Open Protection"
        case cleanup = "Open Cleanup"
        case memory = "View Processes by Memory"
        case cpu = "View Processes by CPU"
        case energy = "View Energy Activity"
        case network = "Open Network Settings"
        case displays = "Open Displays Settings"
        case applications = "Open Applications"
        case batterySettings = "Battery Settings"

        public var settingsPane: String? {
            switch self {
            case .network: "com.apple.Network-Settings.extension"
            case .displays: "com.apple.Displays-Settings.extension"
            case .batterySettings: "com.apple.Battery-Settings.extension"
            default: nil
            }
        }
    }

    public var destination: Destination {
        switch self {
        case .summary: .smartCare
        case .protection: .protection
        case .disk: .cleanup
        case .memory: .memory
        case .cpu: .cpu
        case .battery: .energy
        case .network: .network
        case .devices: .displays
        case .updates: .applications
        }
    }
}
