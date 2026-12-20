import Foundation

/// Files may appear in multiple scans. Use the same identity as the overview.
public enum SmartClutter {
    public static func files(large: [LargeFile], downloads: [LargeFile], installers: [LargeFile],
                             query: String, byName: Bool) -> [LargeFile] {
        var seen = Set<String>()
        return (large + downloads + installers).filter {
            seen.insert($0.id).inserted && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }.sorted {
            if !byName && $0.size != $1.size { return $0.size > $1.size }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}
