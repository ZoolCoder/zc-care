/// The window keeps the user's choices across navigation and rescans.
/// An unavailable group is never included, even when its switch is on.
public struct SmartSelection: Sendable {
    public var cleanup = true
    public var packages = true

    public init() {}

    public enum Stage: Sendable, Equatable {
        case junk([String: Int64])
        case ai([AIJunk])
        case packages([Item])
    }

    public func stages(junk: [String: Int64], ai: [AIJunk], packages items: [Item]?) -> [Stage] {
        var work: [Stage] = []
        if cleanup {
            if !junk.isEmpty { work.append(.junk(junk)) }
            if !ai.isEmpty { work.append(.ai(ai)) }
        }
        if packages, let items, !items.isEmpty { work.append(.packages(items)) }
        return work
    }

    /// A completed stage can change its own inputs. Compare only the stage
    /// we are about to show. Never advance after a cancelled or failed step.
    @MainActor @discardableResult
    public func review(current: () -> [Stage], perform: (Stage) async -> Bool) async -> Bool {
        for stage in current() {
            guard !Task.isCancelled, current().contains(stage) else { return false }
            if !(await perform(stage)) { return false }
        }
        return true
    }
}

extension Snapshot {
    /// Only the packages represented by the upgrade plan. Separate app
    /// feeds are reviewed individually in Applications.
    public var reviewablePackages: [Item]? {
        updatesUnknown || statusError != nil ? nil : outdated
    }
}
