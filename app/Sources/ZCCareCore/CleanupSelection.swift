import Foundation

/// A standalone review always starts empty. Even "all" records the
/// specific files on screen, never permission to clear a whole folder.
public struct CleanupSelection: Equatable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case system = "System Junk", ai = "AI Clutter", mail = "Mail Attachments", trash = "Trash Bins"
    }

    public enum Group: Hashable, Sendable {
        case folder(String), tool(String), preferences, temporary, attachments, bin(String)

        public var category: Category {
            switch self {
            case .folder("mail"), .attachments: .mail
            case .folder, .preferences, .temporary: .system
            case .tool: .ai
            case .bin: .trash
            }
        }
    }

    private var items: [Group: [String: LargeFile]] = [:]
    public init() {}

    public func selected(in group: Group, from files: [LargeFile]) -> [LargeFile] {
        guard let selection = items[group] else { return [] }
        return files.filter { selection[$0.id] == $0 }
    }

    public mutating func set(_ files: [LargeFile], in group: Group, selected: Bool) {
        for file in files {
            if selected {
                items[group, default: [:]][file.id] = file
            } else {
                items[group]?[file.id] = nil
            }
        }
        if items[group]?.isEmpty == true { items[group] = nil }
    }

    public mutating func clear(trash: Bool) {
        items = items.filter { ($0.key.category == .trash) != trash }
    }

    public mutating func selectOnly(_ file: LargeFile, in group: Group) {
        clear(trash: group.category == .trash)
        set([file], in: group, selected: true)
    }

    public mutating func forget(_ group: Group) { items[group] = nil }

    public static func visible(_ files: [LargeFile], matching query: String, byName: Bool) -> [LargeFile] {
        files.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }.sorted {
            if !byName && $0.size != $1.size { return $0.size > $1.size }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}
