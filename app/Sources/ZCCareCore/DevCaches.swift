import Foundation

/// Tool caches that keep every version they ever fetched: Go's toolchains
/// in the module cache, and the browsers Playwright and Puppeteer download
/// for each release. A maintenance task prunes each.
public enum CachePrune: String, Sendable, Equatable {
    case goToolchains, browsers
}

/// One version of a tool in a cache, and the kind it replaces older ones of.
struct CachedVersion: Equatable {
    var url: URL
    var kind: String
    var version: [Int]
}

public enum DevCaches {
    /// An older version stays until nothing has run from it for this long.
    static let idleFor: TimeInterval = 30 * 86400

    /// Every version but the newest of its kind, compared number by number.
    static func allButNewest(_ versions: [CachedVersion]) -> [URL] {
        Dictionary(grouping: versions, by: \.kind).values.flatMap { group in
            group.sorted { $0.version.lexicographicallyPrecedes($1.version) }.dropLast().map(\.url)
        }
        .sorted { $0.path < $1.path }
    }

    /// Whether nothing in the folder ran or changed since `cutoff`, and it
    /// was put there before. Reading a file leaves its access date alone on
    /// macOS, but running one moves it, which is what a toolchain or browser
    /// does. A folder's own dates say nothing: walking it, as this does,
    /// moves its access date. False when the walk cannot finish.
    static func idle(_ folder: URL, since cutoff: Date) -> Bool {
        guard let made = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate, made < cutoff else { return false }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentAccessDateKey, .contentModificationDateKey]
        var unreadable = false
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                                                         errorHandler: { _, _ in unreadable = true; return false }) else { return false }
        for case let entry as URL in walk {
            guard !Task.isCancelled, let v = try? entry.resourceValues(forKeys: keys) else { return false }
            guard v.isRegularFile == true else { continue }
            guard let changed = v.contentModificationDate, changed < cutoff,
                  (v.contentAccessDate ?? .distantPast) < cutoff else { return false }
        }
        return !unreadable
    }

    /// The older versions, of real folders of this user only, that no
    /// process uses and nothing ran from for a month. A link stands for no
    /// version, and the folder one leads to stays: Playwright's own links
    /// share one build between two revisions.
    static func stale(_ versions: [CachedVersion], linkedTo linked: Set<String>, now: Date,
                      inUse: (String) -> Bool) -> [URL] {
        let real = versions.filter { OwnFolder.check($0.url.path) }
        let cutoff = now.addingTimeInterval(-idleFor)
        return allButNewest(real).filter { !linked.contains($0.path) && !inUse($0.path) && idle($0, since: cutoff) }
    }

    /// The real paths the links in a folder lead to.
    static func linkTargets(in folder: String) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return Set(names.compactMap { name -> String? in
            let path = folder + "/" + name
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return nil }
            let full = target.hasPrefix("/") ? target : folder + "/" + target
            return URL(fileURLWithPath: full).standardizedFileURL.path
        })
    }

    static func entries(in folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix(".") }
    }

    /// Gives the user write access to the folder and everything in it, so
    /// it can be moved and the Trash emptied: Go makes its module cache
    /// read-only. Links are left as they are and never followed. False when
    /// the folder is not a real one of this user, or an entry inside could
    /// not be changed.
    public static func makeWritable(_ folder: URL) -> Bool {
        guard OwnFolder.check(folder.path), addWrite(folder.path) else { return false }
        var failed = false
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { return false }
        for case let relative as String in walk where !addWrite(folder.path + "/" + relative) {
            failed = true
        }
        return !failed
    }

    private static func addWrite(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG, info.st_uid == getuid() else { return type == S_IFLNK }
        guard info.st_mode & S_IWUSR == 0 else { return true }
        return fchmodat(AT_FDCWD, path, (info.st_mode & 0o7777) | S_IWUSR, AT_SYMLINK_NOFOLLOW) == 0
    }
}

/// The Go toolchains `GOTOOLCHAIN` fetched into the module cache, one
/// folder of about 240 MB per version, never removed by Go.
public enum GoToolchains {
    static let prefix = "toolchain@"

    /// GOMODCACHE as `go env` printed it, when that is an absolute folder
    /// of this user; ~/go/pkg/mod otherwise.
    public static func modCache(printed: String?, home: String) -> String {
        let path = printed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let plain = path.hasPrefix("/") && (path as NSString).standardizingPath == path
        return plain && OwnFolder.check(path) ? path : home + "/go/pkg/mod"
    }

    /// A release such as toolchain@v0.0.1-go1.22.3.darwin-arm64: its kind
    /// is the platform and minor version, so each minor keeps its newest
    /// patch. A release candidate or beta is not read, and stays.
    static func version(_ name: String, in folder: URL) -> CachedVersion? {
        guard name.hasPrefix(prefix + "v0.0.1-go") else { return nil }
        let parts = name.dropFirst((prefix + "v0.0.1-go").count).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 || parts.count == 4, let platform = parts.last, platform.contains("-") else { return nil }
        let numbers = parts.dropLast().compactMap { Int($0) }
        guard numbers.count == parts.count - 1 else { return nil }
        return CachedVersion(url: folder.appendingPathComponent(name), kind: "\(platform) \(numbers[0]).\(numbers[1])",
                             version: [numbers.count == 3 ? numbers[2] : 0])
    }

    /// The toolchain folders to remove, and the downloads they came from.
    public static func stale(modCache: String, now: Date = .now, inUse: (String) -> Bool) -> [URL] {
        let parent = URL(fileURLWithPath: modCache + "/golang.org")
        let versions = DevCaches.entries(in: parent.path).compactMap { version($0, in: parent) }
        let folders = DevCaches.stale(versions, linkedTo: DevCaches.linkTargets(in: parent.path), now: now, inUse: inUse)
        return folders + downloads(of: folders, modCache: modCache)
    }

    /// cache/download/golang.org/toolchain/@v/v0.0.1-go1.22.3.darwin-arm64.zip
    /// and its .mod, .info and .ziphash: plain files of this user only.
    static func downloads(of folders: [URL], modCache: String) -> [URL] {
        let at = modCache + "/cache/download/golang.org/toolchain/@v"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: at)) ?? []
        let stems = folders.map { String($0.lastPathComponent.dropFirst(prefix.count)) + "." }
        return names.filter { name in stems.contains { name.hasPrefix($0) } && ownFile(at + "/" + name) }
            .sorted().map { URL(fileURLWithPath: at + "/" + $0) }
    }

    private static func ownFile(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_uid == getuid()
    }
}

/// The browsers test tools download for each of their releases and keep
/// when a newer one replaces them.
public enum BrowserBuilds {
    static let playwrightKinds: Set<String> = ["chromium", "chromium_headless_shell", "webkit", "firefox"]

    public static func stale(home: String, now: Date = .now, inUse: (String) -> Bool) -> [URL] {
        playwright(root: home + "/Library/Caches/ms-playwright", now: now, inUse: inUse)
            + puppeteer(root: home + "/.cache/puppeteer", now: now, inUse: inUse)
    }

    /// ms-playwright/chromium-1259: a folder per browser and revision.
    static func playwright(root: String, now: Date = .now, inUse: (String) -> Bool) -> [URL] {
        let versions = DevCaches.entries(in: root).compactMap { name -> CachedVersion? in
            guard let dash = name.lastIndex(of: "-"), let revision = Int(name[name.index(after: dash)...]),
                  playwrightKinds.contains(String(name[..<dash])) else { return nil }
            return CachedVersion(url: URL(fileURLWithPath: root + "/" + name), kind: String(name[..<dash]), version: [revision])
        }
        return DevCaches.stale(versions, linkedTo: DevCaches.linkTargets(in: root), now: now, inUse: inUse)
    }

    /// .cache/puppeteer/chrome/mac_arm-131.0.6778.85: a folder per browser,
    /// then one per platform and build, whose numbers order the builds.
    static func puppeteer(root: String, now: Date = .now, inUse: (String) -> Bool) -> [URL] {
        DevCaches.entries(in: root).filter { OwnFolder.check(root + "/" + $0) }.flatMap { browser in
            let folder = root + "/" + browser
            let versions = DevCaches.entries(in: folder).compactMap { name -> CachedVersion? in
                guard let dash = name.firstIndex(of: "-") else { return nil }
                let numbers = name[name.index(after: dash)...].split { !$0.isNumber }.compactMap { Int($0) }
                guard !numbers.isEmpty else { return nil }
                return CachedVersion(url: URL(fileURLWithPath: folder + "/" + name),
                                     kind: browser + "/" + name[..<dash], version: numbers)
            }
            return DevCaches.stale(versions, linkedTo: DevCaches.linkTargets(in: folder), now: now, inUse: inUse)
        }
    }
}
