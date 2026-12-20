import Foundation

/// The window keeps the user's choices across navigation and rescans.
/// An unavailable group is never included, even when its switch is on.
public struct SmartSelection: Sendable, Equatable {
    public var cleanup = true
    public var packages = true

    public init() {}

    /// Clear the entire plan, including categories hidden by a search.
    public mutating func clearAll() {
        self = SmartSelection()
        cleanup = false
        packages = false
    }

    public enum CleanupID: Hashable, Sendable {
        case junk(String)
        case ai(String)
    }

    // Once edited, remember exactly the chosen categories. A later scan
    // must not silently add a new folder to a hand-picked selection.
    private var chosen: Set<CleanupID>?

    /// A folder with a hand-edited list can never fall back to clearing
    /// everything inside it, even if its contents change before confirmation.
    public private(set) var entries: [String: [JunkEntry]] = [:]

    private var pickedAI: [String: Set<URL>] = [:]

    public func selectedAI(_ item: AIJunk) -> AIJunk? {
        guard includes(.ai(item.id)) else { return nil }
        guard let paths = pickedAI[item.id] else { return item }
        return item.restricted(to: paths)
    }

    public mutating func setAI(_ paths: Set<URL>, in item: AIJunk, available: Set<CleanupID>) {
        let id = CleanupID.ai(item.id)
        guard available.contains(id) else { return }
        let valid = paths.intersection(item.paths)
        set([id], selected: !valid.isEmpty, available: available)
        if !valid.isEmpty { pickedAI[item.id] = valid }
    }

    public mutating func setEntries(_ picked: [JunkEntry], in folder: String, available: Set<CleanupID>) {
        let id = CleanupID.junk(folder)
        guard available.contains(id) else { return }
        set([id], selected: !picked.isEmpty, available: available)
        if !picked.isEmpty { entries[folder] = picked }
    }

    /// An explicit rescan invalidates old file names and sizes. Keep the
    /// affected folders unchecked until the user chooses them again.
    public mutating func forgetEntries() {
        forgetFolderEntries()
        for id in pickedAI.keys { chosen?.remove(.ai(id)) }
        pickedAI.removeAll()
    }

    public mutating func forgetFolderEntries() {
        for folder in entries.keys { chosen?.remove(.junk(folder)) }
        entries.removeAll()
    }

    public func includes(_ id: CleanupID) -> Bool {
        cleanup && (chosen?.contains(id) ?? true)
    }

    public mutating func set(_ ids: Set<CleanupID>, selected: Bool, available: Set<CleanupID>) {
        for id in ids {
            switch id {
            case .junk(let key): entries[key] = nil
            case .ai(let key): pickedAI[key] = nil
            }
        }
        var next = available.filter { includes($0) }
        if selected { next.formUnion(ids.intersection(available)) }
        else { next.subtract(ids) }
        chosen = next
        cleanup = !next.isEmpty
    }

    public mutating func toggleCleanup(available: Set<CleanupID>) {
        if available.contains(where: includes) {
            cleanup = false
        } else {
            cleanup = true
            if let chosen, chosen.isDisjoint(with: available) { self.chosen = available }
        }
    }

    private var pickedPackages: Set<PackageKey>?

    public func includes(_ item: Item) -> Bool {
        packages && (pickedPackages?.contains(PackageKey(item)) ?? true)
    }

    public mutating func setPackages(_ items: [Item], selected: Bool, available: [Item]) {
        var next = Set(available.filter { includes($0) }.map(PackageKey.init))
        if selected { next.formUnion(items.map(PackageKey.init)) }
        else { next.subtract(items.map(PackageKey.init)) }
        pickedPackages = next
        packages = !next.isEmpty
    }

    public mutating func togglePackages(available: [Item]) {
        if available.contains(where: includes) {
            packages = false
        } else {
            packages = true
            if let pickedPackages, pickedPackages.isDisjoint(with: available.map(PackageKey.init)) {
                self.pickedPackages = Set(available.map(PackageKey.init))
            }
        }
    }

    public enum Stage: Sendable, Equatable {
        case junk([String: Int64])
        case ai([AIJunk])
        case packages([Item])
    }

    public func stages(junk: [String: Int64], ai: [AIJunk], packages items: [Item]?) -> [Stage] {
        var work: [Stage] = []
        if cleanup {
            let folders = junk.filter { $0.value > 0 && includes(.junk($0.key)) }
            let tools = ai.compactMap { selectedAI($0) }.filter { $0.size > 0 }
            if !folders.isEmpty { work.append(.junk(folders)) }
            if !tools.isEmpty { work.append(.ai(tools)) }
        }
        if let updates = items?.filter({ includes($0) }), !updates.isEmpty { work.append(.packages(updates)) }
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

/// Upgrade resources are kind:name for packages and name@request for mise.
/// Match both the target and resource, since -only is shared across targets.
private struct PackageKey: Hashable, Sendable {
    let target: String
    let resource: String

    init(_ item: Item) {
        target = item.target ?? ""
        if item.kind == "runtime", let desc = item.desc, desc.hasPrefix("requested ") {
            resource = item.name + "@" + desc.dropFirst("requested ".count)
        } else {
            resource = item.resource
        }
    }

    init(_ action: PlanAction) {
        target = action.target
        resource = action.resource
    }
}

public struct PackageUpgrade: Sendable {
    private let selected: Set<PackageKey>
    public var targets: [String] { Set(selected.map(\.target)).sorted() }
    public var resources: [String] { Set(selected.map(\.resource)).sorted() }

    public init?(_ items: [Item]) {
        selected = Set(items.map(PackageKey.init))
        guard !items.isEmpty, items.allSatisfy({ $0.state == "outdated" && !$0.name.isEmpty }),
              selected.count == items.count, !targets.contains("") else { return nil }
    }

    public func matches(_ plan: PlanDoc) -> Bool {
        let actions = plan.actions.filter { $0.manual != true }
        return actions.count == selected.count && plan.changes == selected.count
            && actions.allSatisfy { $0.op == "UPDATE" && $0.destructive != true }
            && Set(actions.map(PackageKey.init)) == selected
    }
}
