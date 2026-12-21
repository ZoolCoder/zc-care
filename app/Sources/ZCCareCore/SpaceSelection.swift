import Foundation

/// Bind a review row to the file the user actually checked, not just its path.
public struct SpacePick: Identifiable, Sendable {
    public let node: SpaceNode
    public let directory: Bool
    public var id: String { node.path }
    public var url: URL { URL(fileURLWithPath: id, isDirectory: directory) }
    private let device: dev_t
    private let inode: ino_t
    private let changed: timespec

    public static func eligible(_ item: SpaceNode, home: String) -> Bool {
        guard item.unread != true, item.path.hasPrefix(home + "/") else { return false }
        let parts = item.path.dropFirst(home.count + 1).lowercased().split(separator: "/")
        guard let first = parts.first, first != "library", first != "applications",
              !["dropbox", "google drive", "onedrive", "icloud", "box", "creative cloud files", "pcloud"]
                .contains(where: { first.hasPrefix($0) }),
              !parts.contains(where: { part in
                  part.hasPrefix(".") || part.hasSuffix(".app") || LargeFiles.appLibraries.contains(where: { part.hasSuffix($0) })
              }) else { return false }
        return SpaceLens.canTrash(item.path, home: home) && !Removal.isProtected(item.path, home: home)
    }

    public init?(_ item: SpaceNode, directory: Bool, home: String) {
        var info = stat()
        var root = stat()
        guard Self.eligible(item, home: home),
              lstat(home, &root) == 0, root.st_mode & S_IFMT == S_IFDIR,
              Self.pin(item.path, home: home, &info), info.st_dev == root.st_dev, info.st_uid == geteuid(),
              info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else { return nil }
        self.node = item
        self.directory = directory
        device = info.st_dev
        inode = info.st_ino
        changed = info.st_ctimespec
    }

    /// Reads the item from home with no link followed on the way, so a
    /// folder swapped for a link between checks cannot lend another item's
    /// numbers. A stat, not an open: a FIFO cannot block it.
    private static func pin(_ path: String, home: String, _ info: inout stat) -> Bool {
        let relative = String(path.dropFirst(home.count + 1))
        guard !relative.hasPrefix("/"), !relative.contains("//") else { return false }
        let folder = open(home, O_EVTONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { return false }
        defer { close(folder) }
        return fstatat(folder, relative, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0
    }

    /// The checked item is still at its path: a move that reported success
    /// took something else.
    public func isStillThere() -> Bool {
        var info = stat()
        return lstat(id, &info) == 0 && info.st_dev == device && info.st_ino == inode
    }

    public func isCurrent(home: String) -> Bool {
        guard let fresh = Self(node, directory: directory, home: home) else { return false }
        return device == fresh.device && inode == fresh.inode &&
            changed.tv_sec == fresh.changed.tv_sec && changed.tv_nsec == fresh.changed.tv_nsec
    }

    /// A Trash record of another item: a parent folder swapped for a link
    /// after the last check sends something else. A record with no numbers
    /// never moves back, so it needs no match.
    public func isOther(_ trashed: Trashed) -> Bool {
        guard let inode = trashed.inode, let device = trashed.device else { return false }
        return inode != UInt64(self.inode) || device != Int64(self.device)
    }

    /// Reject overlaps in either order. A folder includes everything under it.
    public static func overlaps(_ path: String, selected: Dictionary<String, SpacePick>.Keys) -> Bool {
        selected.contains { other in path == other || path.hasPrefix(other + "/") || other.hasPrefix(path + "/") }
    }
}

/// Keep unchecked rows while the review is open. Only checked rows are committed.
public struct SpaceSelection: Sendable {
    public private(set) var checked: [String: SpacePick] = [:]
    public private(set) var rows: [SpacePick] = []
    public var reviewing: Bool { !rows.isEmpty }
    public var total: Int64 { checked.values.reduce(0) { $0 + $1.node.size } }
    public var confirmed: [SpacePick] { rows.filter { checked[$0.id] != nil } }
    public init() {}

    public mutating func toggle(_ pick: SpacePick) {
        if checked.removeValue(forKey: pick.id) != nil { return }
        guard !SpacePick.overlaps(pick.id, selected: checked.keys) else { return }
        if reviewing {
            guard let original = rows.first(where: { $0.id == pick.id }) else { return }
            checked[pick.id] = original
        } else {
            checked[pick.id] = pick
        }
    }

    public mutating func review() {
        rows = checked.values.sorted {
            $0.node.size == $1.node.size ? $0.id < $1.id : $0.node.size > $1.node.size
        }
    }

    public mutating func close() { rows = [] }

    public mutating func discard(_ path: String) {
        func related(_ other: String) -> Bool {
            other == path || other.hasPrefix(path + "/") || path.hasPrefix(other + "/")
        }
        checked = checked.filter { !related($0.key) }
        rows.removeAll { related($0.id) }
    }
}
