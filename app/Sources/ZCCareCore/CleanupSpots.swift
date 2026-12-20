import Foundation

/// Preference files macOS can no longer read: an app writes a fresh one
/// on its next launch, and until then it may fail to start or lose its
/// settings anyway.
public enum BrokenPreferences {
    public static func find(home: String) -> [LargeFile] {
        let root = URL(fileURLWithPath: home + "/Library/Preferences")
        let folders = [root, root.appendingPathComponent("ByHost")]
        return folders.flatMap { folder -> [LargeFile] in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            return files.filter { $0.pathExtension == "plist" && isBroken($0) }.map {
                LargeFile(url: $0, size: DiskUsage.allocated($0),
                          modified: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
            }
        }
        .sorted { $0.url.path < $1.url.path }
    }

    /// Empty, or not a property list in any format. A file that cannot be
    /// read at all is left alone: that is permissions, not damage.
    static func isBroken(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        if data.isEmpty { return true }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil
    }
}

/// Attachments Mail keeps beside each message of an online account. The
/// message on the server keeps the original, so Mail fetches one again
/// when it is opened. Mailboxes On My Mac are left alone: they have no
/// server copy.
public enum MailAttachments {
    public static func find(home: String, minimum: Int64 = 0) -> [LargeFile] {
        let mail = URL(fileURLWithPath: home + "/Library/Mail")
        let versions = ((try? FileManager.default.contentsOfDirectory(at: mail, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("V") }
        var found: [LargeFile] = []
        for version in versions {
            let accounts = ((try? FileManager.default.contentsOfDirectory(at: version, includingPropertiesForKeys: nil)) ?? [])
                .filter { !["Mailboxes", "MailData"].contains($0.lastPathComponent) }
            for account in accounts { found += attachments(under: account, minimum: minimum) }
        }
        // Years of mail can hold tens of thousands; the biggest are worth a look.
        return Array(found.sorted { $0.size > $1.size }.prefix(1000))
    }

    /// Walks by hand: Mail's .mbox folders are packages, which an
    /// enumerator would skip, and only what sits under Attachments counts.
    static func attachments(under folder: URL, minimum: Int64) -> [LargeFile] {
        var found: [LargeFile] = []
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: keys)
            if values?.isDirectory == true {
                found += attachments(under: entry, minimum: minimum)
            } else if values?.isRegularFile == true, entry.deletingLastPathComponent().path.contains("/Attachments/") {
                let size = DiskUsage.allocated(entry)
                if size >= minimum { found.append(LargeFile(url: entry, size: size, modified: values?.contentModificationDate)) }
            }
        }
        return found
    }
}

/// A Trash on one volume, and what it holds.
public struct TrashBin: Sendable, Equatable, Identifiable {
    public var name: String
    public var url: URL
    public var size: Int64

    public var files: [LargeFile] = []
    public var id: String { url.path }
}

/// The Trash of the startup disk and of each mounted volume. The Finder
/// empties them all together; this only says how big they are.
public enum TrashBins {
    public static func find(home: String, volumes: [URL], uid: uid_t = getuid()) -> [TrashBin] {
        read(home: home, volumes: volumes, uid: uid).bins
    }

    /// The bins, and whether each was read in full. A volume without a
    /// bin of this user's has nothing in its Trash; one that is there but
    /// could not be listed, or a walk inside that stopped, leaves the sizes
    /// short.
    public static func read(home: String, volumes: [URL], uid: uid_t = getuid()) -> (bins: [TrashBin], complete: Bool) {
        var complete = true
        let bins = bins(home: home, volumes: volumes, uid: uid).compactMap { bin -> TrashBin? in
            guard let entries = try? FileManager.default.contentsOfDirectory(at: bin.url, includingPropertiesForKeys: nil) else {
                var info = stat()
                if lstat(bin.url.path, &info) == 0 || errno != ENOENT { complete = false }
                return nil
            }
            var bin = bin
            for entry in entries {
                let walk = DiskWalk.measure(entry.path)
                bin.size += walk.allocated
                if entry.lastPathComponent != ".DS_Store" {
                    bin.files.append(LargeFile(url: entry, size: walk.allocated))
                }
                complete = complete && walk.complete
            }
            return bin
        }
        return (bins, complete)
    }

    /// The modified time of each bin's folder, which putting something in
    /// or taking it out moves: while none moved, the bins hold what they held.
    public static func stamps(home: String, volumes: [URL], uid: uid_t = getuid()) -> [String: [Int]] {
        var stamps: [String: [Int]] = [:]
        for bin in bins(home: home, volumes: volumes, uid: uid) {
            var info = stat()
            if lstat(bin.url.path, &info) == 0 { stamps[bin.url.path] = [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec] }
        }
        return stamps
    }

    private static func bins(home: String, volumes: [URL], uid: uid_t) -> [TrashBin] {
        [TrashBin(name: "Macintosh HD", url: URL(fileURLWithPath: home + "/.Trash"), size: 0)]
            + volumes.map { TrashBin(name: $0.lastPathComponent, url: $0.appendingPathComponent(".Trashes/\(uid)"), size: 0) }
    }

    /// The volumes under /Volumes other than the startup disk's own link.
    public static func mountedVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsRootFileSystemKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.filter { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return values?.volumeIsRootFileSystem != true && url.path.hasPrefix("/Volumes/")
        }
    }
}

/// Folders runs leave in a temp folder and never clear: agents' scratch
/// copies in /tmp, which only a restart empties, and the go-build work
/// folders a killed `go test` or `go run` leaves in the user's temp
/// folder. One is listed only when it is a real folder of this user that
/// no process uses, holding no git repository, socket or pipe, with
/// nothing in it changed for a day.
public enum TempFolders {
    static let idleFor: TimeInterval = 86400

    /// Claude Code's own folders stay: its sessions and daemon run from
    /// them, and AI Clutter clears a session's insides by its own rule.
    public static func scratch(root: String = "/private/tmp", inUse: (String) -> Bool, now: Date = .now) -> [LargeFile] {
        find(in: root, named: { $0 != "claude" && !$0.hasPrefix("claude-") && !$0.hasPrefix("cc-daemon-") }, inUse: inUse, now: now)
    }

    public static func goBuild(root: String = NSTemporaryDirectory(), inUse: (String) -> Bool, now: Date = .now) -> [LargeFile] {
        find(in: root, named: { $0.hasPrefix("go-build") }, inUse: inUse, now: now)
    }

    static func find(in root: String, named wanted: (String) -> Bool, inUse: (String) -> Bool, now: Date) -> [LargeFile] {
        // Not standardizingPath: it turns /private/tmp into /tmp, and
        // Removal refuses anything right under /tmp as a top-level folder.
        let root = root.hasSuffix("/") ? String(root.dropLast()) : root
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        return names.filter(wanted).compactMap { name in
            let path = root + "/" + name
            guard OwnFolder.check(path), !escaped(name), !inUse(path) else { return nil }
            return idle(URL(fileURLWithPath: path), since: now.addingTimeInterval(-idleFor))
        }
        .sorted { $0.size > $1.size }
    }

    /// One walk for the whole check, as the biggest of these hold copies of
    /// node_modules: the newest change anywhere inside, which the folder's
    /// own date does not show, and the space it takes. Nil at the first
    /// entry changed since `cutoff`, socket, pipe or git repository, and
    /// when the walk cannot finish: what it did not read may be in use.
    static func idle(_ folder: URL, since cutoff: Date) -> LargeFile? {
        guard let changed = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              changed < cutoff else { return nil }
        var newest = changed
        let walk = DiskWalk.walk(folder.path) { entry in
            guard entry.modified < cutoff, !isLive(entry, in: folder.path) else { return false }
            newest = max(newest, entry.modified)
            return true
        }
        return walk.complete ? LargeFile(url: folder, size: walk.allocated, modified: newest) : nil
    }

    /// lsof prints a name with bytes outside printable ASCII, or a
    /// backslash, escaped, so it would never match the folder's own path:
    /// such a folder counts as in use.
    static func escaped(_ name: String) -> Bool {
        name.utf8.contains { $0 < 0x20 || $0 > 0x7E || $0 == UInt8(ascii: "\\") }
    }

    /// A socket or pipe a server listens on, or a repository's history. A
    /// package may ship its .git in node_modules/<package> or
    /// node_modules/@scope/<package>; that is no one's work. One deeper
    /// down is someone's checkout.
    static func isLive(_ entry: DiskWalk.Entry, in folder: String) -> Bool {
        if entry.kind == .socket || entry.kind == .pipe { return true }
        let parts = Array(entry.path.dropFirst(folder.count).split(separator: "/"))
        return parts.last == ".git" && !shippedByPackage(parts)
    }

    static func shippedByPackage(_ parts: [Substring]) -> Bool {
        let n = parts.count
        if n >= 3, parts[n - 3] == "node_modules" { return !parts[n - 2].hasPrefix("@") }
        return n >= 4 && parts[n - 4] == "node_modules" && parts[n - 3].hasPrefix("@")
    }

    /// Whether a process uses the path or anything below it: as its working
    /// folder, its program or an open file, the names `lsof -Fn` prints, or
    /// in its arguments as `ps` prints them.
    public static func inUse(lsof: String, commands: [String]) -> (String) -> Bool {
        // Each open path and every folder above it, so a folder is one lookup.
        var open = Set<Substring>()
        for line in lsof.split(whereSeparator: \.isNewline) where line.hasPrefix("n/") {
            var path = line.dropFirst()
            while !path.isEmpty, open.insert(path).inserted, let slash = path.lastIndex(of: "/") {
                path = path[..<slash]
            }
        }
        return { path in
            spellings(path).contains { p in open.contains(Substring(p)) || AIClutter.used(URL(fileURLWithPath: p), by: commands) }
        }
    }

    /// The output of lsof or ps, when it can be trusted to name everything
    /// in use: the program exited by itself, with a status it uses for a
    /// complete listing, and printed something. lsof exits 1 when it could
    /// not list some files, which still lists the rest.
    public static func listing(_ result: CommandResult?, accepting statuses: Set<Int32>) -> String? {
        guard let result, result.exited, statuses.contains(result.status), !result.stdout.isEmpty else { return nil }
        return result.output
    }

    /// lsof prints /tmp and /var under /private, where they lie; ps prints
    /// a path as it was typed.
    static func spellings(_ path: String) -> [String] {
        if path.hasPrefix("/private/") { return [path, String(path.dropFirst("/private".count))] }
        if path.hasPrefix("/tmp/") || path.hasPrefix("/var/") { return [path, "/private" + path] }
        return [path]
    }
}
