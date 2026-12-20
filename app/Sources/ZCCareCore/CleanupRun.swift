/// A receipt is built only from finished work. Starting or cancelling
/// a confirmation never contributes the size shown in the review.
public struct CleanupRun: Equatable, Sendable {
    public struct Result: Equatable, Sendable {
        public let name: String
        public let bytes: Int64
        public let count: Int
        public let failures: Int

        public init(name: String, bytes: Int64, count: Int, failures: Int = 0) {
            self.name = name
            self.bytes = bytes
            self.count = count
            self.failures = failures
        }
    }

    public enum Event: Sendable {
        case started(String)
        case completed(Result)
        case packages(Int)
    }

    public let permanent: Bool
    public let total: Int
    public private(set) var results: [Result] = []
    public private(set) var current = ""
    public private(set) var finished = false
    public private(set) var stopped = false
    public private(set) var pendingPackages: Int?
    public var bytes: Int64 { results.reduce(0) { $0 + $1.bytes } }
    public var count: Int { results.reduce(0) { $0 + $1.count } }
    public var failures: Int { results.reduce(0) { $0 + $1.failures } }
    public var fraction: Double { total > 0 ? min(1, Double(results.count) / Double(total)) : 0 }
    public var succeeded: Bool {
        finished && !stopped && results.count == total && failures == 0 && count > 0
    }

    public init(permanent: Bool, groupCount: Int) {
        self.permanent = permanent
        total = groupCount
    }

    public init(permanent: Bool, stages: [SmartSelection.Stage]) {
        self.permanent = permanent
        total = stages.reduce(0) { n, stage in
            switch stage {
            case .junk(let spots): n + spots.count
            case .ai: n + 1
            case .packages: n
            }
        }
    }

    public mutating func receive(_ event: Event) {
        guard !finished else { return }
        switch event {
        case .started(let label): current = label
        case .completed(let result): results.append(result)
        case .packages(let count): pendingPackages = count
        }
    }

    public mutating func finish(stopped: Bool) {
        pendingPackages = nil
        self.stopped = stopped
        finished = true
    }
}
