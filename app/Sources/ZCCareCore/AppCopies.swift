import Foundation

/// One copy of an app installed more than once.
public struct AppCopy: Sendable, Equatable, Identifiable {
    public var url: URL
    public var bundleID: String
    public var version: String?
    public var modified: Date?
    public var running = false
    public var size: Int64 = 0

    public var id: String { url.path }
    public var name: String { url.deletingPathExtension().lastPathComponent }
}

/// The copies of one app, the one to keep first.
public struct AppCopies: Sendable, Equatable, Identifiable {
    public var copies: [AppCopy]

    public var id: String { keep.bundleID }
    public var keep: AppCopy { copies[0] }
    public var others: [AppCopy] { Array(copies.dropFirst()) }
}

public enum DuplicateApps {
    /// Apps in the folders, and a level down as in /Applications/Utilities,
    /// that share a bundle id with another; Apple's own are left out.
    /// `running` holds the bundle paths of the apps open now.
    public static func find(in folders: [String], running: Set<String>) -> [AppCopies] {
        let found = folders.flatMap(bundles).compactMap { read($0, running: running) }
        return group(found).map { group in
            var group = group
            for i in group.copies.indices {
                group.copies[i].size = DiskUsage.allocated(group.copies[i].url)
            }
            return group
        }
    }

    /// The .app bundles in the folder and in its subfolders; links are
    /// passed over, as they lead to a copy counted where it lies.
    static func bundles(in folder: String) -> [String] {
        entries(folder).flatMap { path -> [String] in
            if path.hasSuffix(".app") { return [path] }
            return isFolder(path) ? entries(path).filter { $0.hasSuffix(".app") } : []
        }
    }

    private static func entries(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .map { folder + "/" + $0 }
            .filter { !isLink($0) }
    }

    private static func isLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }

    private static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Read from Info.plist itself: Bundle caches what it read once, so an
    /// update in place would show the old version.
    static func read(_ path: String, running: Set<String>) -> AppCopy? {
        let url = URL(fileURLWithPath: path)
        guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let id = info["CFBundleIdentifier"] as? String, !id.isEmpty, !Leftovers.isApple(id) else { return nil }
        let version = (info["CFBundleShortVersionString"] ?? info["CFBundleVersion"]) as? String
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return AppCopy(url: url, bundleID: id, version: version, modified: modified,
                       running: running.contains(url.standardizedFileURL.path))
    }

    /// The bundle ids found more than once, each with its copies in the
    /// order `keepsBefore` puts them.
    static func group(_ copies: [AppCopy]) -> [AppCopies] {
        Dictionary(grouping: copies, by: \.bundleID).values
            .filter { $0.count > 1 }
            .map { AppCopies(copies: $0.sorted(by: keepsBefore)) }
            .sorted { $0.keep.name.localizedCaseInsensitiveCompare($1.keep.name) == .orderedAscending }
    }

    /// The highest version first; on a tie the one running, then the one
    /// changed last.
    static func keepsBefore(_ a: AppCopy, _ b: AppCopy) -> Bool {
        let order = compareVersions(a.version ?? "", b.version ?? "")
        if order != .orderedSame { return order == .orderedDescending }
        if a.running != b.running { return a.running }
        if a.modified != b.modified { return (a.modified ?? .distantPast) > (b.modified ?? .distantPast) }
        return a.id < b.id
    }

    /// Part by part, so 5.10 is above 5.9; a pre-release such as 2.0-beta,
    /// 2.0b1 or 2.0rc1 is below the 2.0 it leads to.
    static func compareVersions(_ a: String, _ b: String) -> ComparisonResult {
        let (releaseA, tagA) = split(a), (releaseB, tagB) = split(b)
        let release = releaseA.compare(releaseB, options: .numeric)
        guard release == .orderedSame else { return release }
        let preA = isPreRelease(tagA), preB = isPreRelease(tagB)
        if preA != preB { return preA ? .orderedAscending : .orderedDescending }
        return tagA.compare(tagB, options: .numeric)
    }

    /// The numbers and dots a version starts with, and the rest.
    private static func split(_ version: String) -> (String, String) {
        let release = version.prefix { $0.isNumber || $0 == "." }
        return (String(release), String(version.dropFirst(release.count)))
    }

    private static func isPreRelease(_ tag: String) -> Bool {
        let word = tag.lowercased().drop { "-._ ".contains($0) }
        return word.range(of: #"^(alpha|beta|preview|pre|rc|dev|a|b)(\d|\.|\s|$)"#, options: .regularExpression) != nil
    }
}
