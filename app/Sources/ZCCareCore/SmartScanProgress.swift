/// The eight independent reads behind Smart Care. The spotlight follows
/// outstanding work, regardless of the order in which the reads finish.
public struct SmartScanProgress: Equatable, Sendable {
    public enum Group: CaseIterable, Sendable {
        case cleanup, protection, performance, applications, clutter
    }
    public enum Read: CaseIterable, Sendable {
        case caches, ai, disk, system, agents, apps, files, developer

        public var group: Group {
            switch self {
            case .caches, .ai, .disk: .cleanup
            case .system: .protection
            case .agents: .performance
            case .apps: .applications
            case .files, .developer: .clutter
            }
        }
    }

    public init() {}
    public private(set) var finished: Set<Read> = []
    public mutating func finish(_ read: Read) { finished.insert(read) }
    public var total: Int { Read.allCases.count }
    public var fraction: Double { Double(finished.count) / Double(total) }
    public var current: Read? { Read.allCases.first { !finished.contains($0) } }

    public func isFinished(_ group: Group) -> Bool {
        Read.allCases.allSatisfy { $0.group != group || finished.contains($0) }
    }
}
