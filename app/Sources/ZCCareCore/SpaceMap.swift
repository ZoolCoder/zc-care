import Foundation

/// Directory components, including the POSIX root without a second slash.
public enum SpacePath {
    public static func contains(_ path: String, below root: String) -> Bool {
        guard root.hasPrefix("/"), path == root || path.hasPrefix(root == "/" ? "/" : root + "/") else { return false }
        if path == "/" { return true }
        let components = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        return !components.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    public static func breadcrumbs(to path: String, from root: String) -> [String] {
        guard contains(path, below: root) else { return [] }
        var trail = [path]
        var item = path
        while item != root {
            item = (item as NSString).deletingLastPathComponent
            trail.append(item)
        }
        return trail.reversed()
    }

    public static func child(toward path: String, from parent: String) -> String? {
        breadcrumbs(to: path, from: parent).dropFirst().first
    }
}

/// The size-sorted list and bubble map share one partition. The disclosure
/// is a summary only and never a filesystem path or a cleanup target.
public struct SpaceRemainder: Sendable {
    public static let featuredCount = 7
    public let items: ArraySlice<SpaceNode>
    public let size: Int64
    public let partial: Bool

    public init?(_ ranked: [SpaceNode]) {
        guard ranked.count > Self.featuredCount + 1 else { return nil }
        items = ranked.dropFirst(Self.featuredCount)
        size = items.reduce(0) { $0 + $1.size }
        partial = items.contains { $0.unread == true }
    }
}

/// A full directory listing stays in memory. Only the compact folder tree
/// goes to the growth history, never a list of the user's individual files.
public struct SpacePage: Sendable {
    public let folder: SpaceNode
    public let items: [SpaceNode]
    public let remainder: SpaceRemainder?
    public let files: Set<String>
    public let overview: Bool
    /// Opening a measured child should not trigger another recursive walk.
    public var prefetched: [String: SpacePage] = [:]

    public init(saved folder: SpaceNode) {
        self.folder = folder
        items = folder.children
        remainder = SpaceRemainder(folder.children)
        files = []
        overview = true
    }

    private init(folder: SpaceNode, items: [SpaceNode], files: Set<String>) {
        self.folder = folder
        self.items = items
        remainder = SpaceRemainder(items)
        self.files = files
        overview = false
    }

    public static func read(_ path: String, below root: String,
                            visiting: (@Sendable (String) -> Void)? = nil) -> Self? {
        guard SpacePath.contains(path, below: root),
              !path.split(separator: "/").contains(where: { part in LargeFiles.appLibraries.contains(where: { part.hasSuffix($0) }) }),
              root != "/" || DiskWalk.inStartupTree(path),
              !SpaceLens.passesLink(path, home: root),
              let sizes = DiskWalk.folderSizes(path, depth: path == root ? 3 : 1,
                                               skipping: LargeFiles.appLibraries, width: SpaceLens.width,
                                               includeFiles: true, startup: root == "/",
                                               stallLimit: root == "/" ? (path == root ? 12 : 5) : nil,
                                               visiting: visiting),
              let folder = SpaceLens.tree(sizes, root: path) else { return nil }
        var children: [String: [SpaceNode]] = [:]
        var files: [String: Set<String>] = [:]
        for (key, bytes) in sizes.sizes where key != path {
            let parent = (key as NSString).deletingLastPathComponent
            children[parent, default: []].append(SpaceNode(path: key, size: bytes, children: [],
                unread: sizes.unread.contains(key) ? true : nil, owned: sizes.owned[key]))
        }
        for (key, bytes) in sizes.files {
            let parent = (key as NSString).deletingLastPathComponent
            children[parent, default: []].append(SpaceNode(path: key, size: bytes, children: []))
            files[parent, default: []].insert(key)
        }
        func page(_ directory: SpaceNode) -> Self {
            let rows = (children[directory.path] ?? []).sorted(by: Self.larger)
            return Self(folder: directory, items: rows, files: files[directory.path] ?? [])
        }
        var result = page(folder)
        if root == path {
            for key in children.keys where key != path {
                guard let bytes = sizes.sizes[key] else { continue }
                let node = SpaceNode(path: key, size: bytes, children: [],
                                     unread: sizes.unread.contains(key) ? true : nil, owned: sizes.owned[key])
                result.prefetched[key] = page(node)
            }
        }
        return result
    }

    public func removing(_ removed: SpaceNode) -> Self? {
        guard folder.path != removed.path, !folder.path.hasPrefix(removed.path + "/") else { return nil }
        guard SpacePath.contains(removed.path, below: folder.path) else { return self }
        func subtract(_ node: SpaceNode) -> SpaceNode {
            guard SpacePath.contains(removed.path, below: node.path) else { return node }
            if node.find(removed.path) != nil { return node.removing(removed.path) }
            var result = node
            result.size = max(0, node.size - removed.size)
            result.owned = nil
            result.children = node.children.map(subtract)
            return result
        }
        let updated = subtract(folder)
        if overview { return Self(saved: updated) }
        return Self(folder: updated, items: items.filter { $0.path != removed.path }.map(subtract),
                    files: files.subtracting([removed.path]))
    }

    private static func larger(_ a: SpaceNode, _ b: SpaceNode) -> Bool {
        a.size == b.size ? a.path < b.path : a.size > b.size
    }

    /// Measure just what came back, including files inside a returned folder.
    public struct Return: Sendable {
        public let item: Trashed
        let node: SpaceNode
        let file: Bool

        public init?(_ item: Trashed) {
            var info = stat()
            let path = item.original
            guard item.matchesOriginal, lstat(path, &info) == 0,
                  [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT) else { return nil }
            let size = DiskWalk.measure(path)
            guard item.matchesOriginal else { return nil }
            self.item = item
            file = info.st_mode & S_IFMT == S_IFREG
            node = SpaceNode(path: path, size: size.allocated, children: [], unread: size.complete ? nil : true)
        }
    }

    /// A parent listing is the source of truth for whether to add the bytes.
    /// A rescan may already have included some or all of these items.
    public static func restore(_ returns: [Return], in pages: inout [String: Self]) {
        var changes: [String: [Return]] = [:]
        var seen = Set<String>()
        for entry in returns {
            let path = entry.node.path
            let parent = (path as NSString).deletingLastPathComponent
            guard let listing = pages[parent], !listing.overview, seen.insert(path).inserted,
                  !listing.items.contains(where: { $0.path == path }) else { continue }
            for ancestor in SpacePath.breadcrumbs(to: parent, from: "/") where pages[ancestor] != nil {
                changes[ancestor, default: []].append(entry)
            }
        }
        for (path, additions) in changes {
            if let page = pages[path] { pages[path] = page.adding(additions) }
        }
    }

    private func adding(_ additions: [Return]) -> Self {
        var delta: [String: Int64] = [:]
        var direct: [String: [Return]] = [:]
        for entry in additions {
            let parent = (entry.node.path as NSString).deletingLastPathComponent
            direct[parent, default: []].append(entry)
            for path in SpacePath.breadcrumbs(to: parent, from: folder.path) {
                delta[path, default: 0] += entry.node.size
            }
        }
        func update(_ node: SpaceNode) -> SpaceNode {
            guard let bytes = delta[node.path] else { return node }
            var copy = node
            copy.size += bytes
            copy.owned = nil
            // The saved summary only contains folders, never file names.
            let folders = (direct[node.path] ?? []).filter { !$0.file }.map(\.node)
            copy.children = (node.children.map(update) + folders).sorted(by: Self.larger)
            return copy
        }
        let updated = update(folder)
        if overview { return Self(saved: updated) }
        let rows = direct[folder.path] ?? []
        return Self(folder: updated, items: (items.map(update) + rows.map(\.node)).sorted(by: Self.larger),
                    files: files.union(rows.filter(\.file).map(\.node.path)))
    }

    public func matching(_ query: String, byName: Bool) -> [SpaceNode] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = term.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(term) }
        return byName ? shown.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : shown
    }
}

/// Back and Forward replay the actual visited sequence. A breadcrumb jump
/// can skip any number of ancestors without losing the way back.
public struct SpaceHistory: Sendable {
    public private(set) var current: String
    public private(set) var back: [String] = []
    public private(set) var forward: [String] = []
    public init(root: String) { current = root }

    public mutating func visit(_ path: String) {
        guard current != path else { return }
        back.append(current)
        forward.removeAll()
        current = path
    }
    public mutating func discard(_ path: String, root: String) {
        func invalid(_ item: String) -> Bool { item == path || item.hasPrefix(path + "/") }
        back.removeAll(where: invalid)
        forward.removeAll(where: invalid)
        if invalid(current) { current = back.popLast() ?? root }
    }

    public mutating func previous() {
        guard let path = back.popLast() else { return }
        forward.append(current)
        current = path
    }
    public mutating func next() {
        guard let path = forward.popLast() else { return }
        back.append(current)
        current = path
    }
}

/// Pack large items first. A gently compressed scale keeps small folders
/// clickable even when a single directory accounts for most of a volume.
public enum SpaceBubbles {
    public static func frames(sizes: [Int64], in area: CGSize) -> [CGRect] {
        guard let largest = sizes.max(), area.width > 0, area.height > 0 else { return [] }
        let aspect = area.width / area.height
        var circles: [CGRect] = []
        var bounds = CGRect.null
        for bytes in sizes.prefix(12) {
            let r = max(0.19, pow(Double(max(0, bytes)) / Double(max(1, largest)), 0.315))
            var best = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
            var score = Double.infinity
            for neighbor in circles {
                for step in 0..<48 {
                    let angle = .pi * Double(step) / 24
                    let d = neighbor.width / 2 + r + 0.095
                    let x = neighbor.midX + cos(angle) * d, y = neighbor.midY + sin(angle) * d
                    guard !circles.contains(where: {
                        hypot($0.midX - x, $0.midY - y) < $0.width / 2 + r + 0.09
                    }) else { continue }
                    let frame = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    let box = bounds.union(frame)
                    let cost = max(box.width / aspect, box.height) + 0.16 * hypot(x, y) + 0.04 * (box.width + box.height)
                    if cost < score { score = cost; best = frame }
                }
            }
            circles.append(best)
            bounds = bounds.union(best)
        }
        let scale = min(area.width / bounds.width, area.height / bounds.height, min(area.width, area.height) * (circles.count <= 3 ? 0.415 : 0.32))
        return circles.map { rect in
            CGRect(x: (rect.minX - bounds.midX) * scale + area.width / 2,
                   y: (rect.minY - bounds.midY) * scale + area.height / 2,
                   width: rect.width * scale, height: rect.height * scale)
        }
    }
}
