import Foundation

/// A one-off job that tidies macOS: CleanMyMac's maintenance scripts.
public struct MaintenanceTask: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var symbol: String
    /// Run in order; the first that fails stops the rest.
    public var steps: [[String]]
    /// Needs an administrator: runs through osascript, which asks for the password.
    public var admin = false
    /// Steps run through Docker.run, which pins them to this Mac's own daemon.
    public var docker = false
    /// How often Smart Care suggests it; nil for a task run only when
    /// something is wrong.
    public var every: TimeInterval?
    /// May run with nobody there to ask. Not when what it deletes for good
    /// depends on a passing state, as simulators do on the Xcode selected.
    public var unattended = true
    /// Set over the login environment for each step.
    public var env: [String: String] = [:]
    /// Before the steps, Launch Services forgets the apps that are gone or
    /// that builds, caches and the Trash left.
    public var unregistersJunk = false
    /// Instead of steps, removes the old versions this cache keeps.
    public var prunes: CachePrune?
}

public enum Maintenance {
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// Every task this Mac can run: Homebrew, Docker and Xcode ones only
    /// when the tool is there, and a cache's pruning only when it is in `caches`.
    public static func tasks(brew: String?, docker: String?, xcode: Bool, caches: [CachePrune] = []) -> [MaintenanceTask] {
        var tasks = [
            MaintenanceTask(id: "ram", title: "Free Up RAM", detail: "Purges the disk cache from memory.",
                            symbol: "memorychip.fill", steps: [["/usr/sbin/purge"]], admin: true),
            MaintenanceTask(id: "dns", title: "Flush DNS Cache", detail: "Fixes sites that moved but still resolve to the old address.",
                            symbol: "network", steps: [["/usr/bin/dscacheutil", "-flushcache"], ["/usr/bin/killall", "-HUP", "mDNSResponder"]],
                            admin: true),
            MaintenanceTask(id: "snapshots", title: "Thin Time Machine Snapshots",
                            detail: "Deletes local snapshots of the startup disk; backups on the backup disk stay.",
                            symbol: "clock.arrow.circlepath", steps: [["/usr/bin/tmutil", "thinlocalsnapshots", "/", "9999999999999", "4"]], admin: true),
            MaintenanceTask(id: "spotlight", title: "Reindex Spotlight",
                            detail: "Rebuilds the search index; search is slow for a while after.",
                            symbol: "magnifyingglass", steps: [["/usr/bin/mdutil", "-E", "/"]], admin: true),
            // Read-only: First Aid repairs, and only from Disk Utility.
            MaintenanceTask(id: "verify", title: "Verify Startup Disk",
                            detail: "Checks the startup disk's file system for damage; nothing is changed. Takes a few minutes.",
                            symbol: "internaldrive.fill", steps: [["/usr/sbin/diskutil", "verifyVolume", "/"]]),
            MaintenanceTask(id: "launchservices", title: "Repair Open With Menus",
                            detail: "Drops apps that are gone or that builds, caches and the Trash left, and registers those in /Applications again. No file is touched.",
                            symbol: "contextualmenu.and.cursorarrow",
                            steps: [[lsregister, "-gc"], [lsregister, "-r", "/Applications"]], every: 30 * day,
                            unregistersJunk: true),
            MaintenanceTask(id: "quicklook", title: "Reset Quick Look",
                            detail: "Clears stale thumbnails and previews, and reloads preview plug-ins.",
                            symbol: "eye.fill", steps: [["/usr/bin/qlmanage", "-r", "cache"], ["/usr/bin/qlmanage", "-r"]]),
            // Only this user's caches: the system ones need a restart in Safe Mode.
            MaintenanceTask(id: "fonts", title: "Clear Font Caches",
                            detail: "Fixes garbled or missing fonts; apps rebuild the caches as they open.",
                            symbol: "textformat", steps: [["/usr/bin/atsutil", "databases", "-removeUser"]]),
        ]
        if let brew {
            tasks.append(MaintenanceTask(id: "brew", title: "Clean Up Homebrew", detail: "Removes old versions and every cached download.",
                                         symbol: "mug.fill", steps: [[brew, "cleanup", "--prune=all"]], every: 14 * day,
                                         env: Homebrew.quiet))
        }
        if xcode {
            tasks.append(MaintenanceTask(id: "simulators", title: "Delete Unavailable Simulators",
                                         detail: "Simulators whose runtime Xcode no longer has.",
                                         symbol: "iphone", steps: [["/usr/bin/xcrun", "simctl", "delete", "unavailable"]],
                                         every: 30 * day, unattended: false))
        }
        // Stopped containers stay: one may hold a dev database's only copy.
        // Those Testcontainers started are test fixtures left by a run that
        // was killed; volume prune takes only unnamed volumes no container uses.
        if let docker {
            tasks.append(MaintenanceTask(id: "docker", title: "Prune Docker",
                                         detail: "Dangling images, unused networks, stopped Testcontainers containers and unnamed volumes no container uses; other containers stay.",
                                         symbol: "shippingbox.fill",
                                         steps: [[docker, "container", "prune", "-f", "--filter", Docker.testcontainers],
                                                 [docker, "volume", "prune", "-f", "--filter", Docker.anonymousVolumes],
                                                 [docker, "image", "prune", "-f"], [docker, "network", "prune", "-f", "--filter", "until=1h"]],
                                         docker: true, every: 14 * day))
            // Daily on its own: builds fill the cache within days, and the
            // cap keeps what they reuse, so it cannot be too often.
            tasks.append(MaintenanceTask(id: "dockercache", title: "Cap Docker Build Cache",
                                         detail: "Prunes the oldest unused build cache until at most 10 GB of it is left.",
                                         symbol: "square.stack.3d.down.right.fill", steps: [[docker] + Docker.capBuildCache],
                                         docker: true, every: day))
        }
        // Weekly: a version goes only after a month unused, so more often
        // would find nothing new.
        if caches.contains(.goToolchains) {
            tasks.append(MaintenanceTask(id: "gotoolchains", title: "Remove Old Go Toolchains",
                                         detail: "Toolchains Go fetched that are not the newest patch of their version and have not run for a month.",
                                         symbol: "chevron.left.forwardslash.chevron.right", steps: [], every: 7 * day,
                                         prunes: .goToolchains))
        }
        if caches.contains(.browsers) {
            tasks.append(MaintenanceTask(id: "testbrowsers", title: "Remove Old Test Browsers",
                                         detail: "Playwright and Puppeteer browsers replaced by a newer build that have not run for a month; the newest of each stays.",
                                         symbol: "globe", steps: [], every: 7 * day, prunes: .browsers))
        }
        return tasks
    }

    static let day: TimeInterval = 86400

    /// Smart Care's tune-up: the routine tasks the log has not seen run
    /// for their interval. Tasks that need a password are never routine.
    public static func due(_ tasks: [MaintenanceTask], log: ActivityLog, now: Date = .now) -> [MaintenanceTask] {
        tasks.filter { task in
            guard let every = task.every, !task.admin else { return false }
            let last = log.entries.last { $0.kind == .maintenance && $0.title == task.title }?.date
            return last.map { now.timeIntervalSince($0) >= every } ?? true
        }
    }

    /// What may run by itself now: due, safe with nobody there, and not
    /// tried within a day, so a task that keeps failing does not run every hour.
    public static func unattended(_ tasks: [MaintenanceTask], log: ActivityLog, tried: [String: Date] = [:],
                                  now: Date = .now) -> [MaintenanceTask] {
        due(tasks, log: log, now: now).filter { task in
            task.unattended && tried[task.id].map { now.timeIntervalSince($0) >= day } ?? true
        }
    }

    /// The AppleScript that runs the steps as root after asking for the
    /// password: each argument single-quoted for the shell, then the whole
    /// command escaped for an AppleScript string.
    public static func adminScript(_ steps: [[String]]) -> String {
        let command = steps.map { $0.map(shellQuote).joined(separator: " ") }.joined(separator: " && ")
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Installer files left in Downloads and on the Desktop once the app is in.
public enum DiskImages {
    static let kinds: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]

    public static func files(in folders: [URL]) -> [LargeFile] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .addedToDirectoryDateKey]
        return folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                           options: [.skipsHiddenFiles])) ?? [])
                .filter { kinds.contains($0.pathExtension.lowercased()) }
                .map { url in
                    let v = try? url.resourceValues(forKeys: Set(keys))
                    return LargeFile(url: url, size: DiskUsage.allocated(url), modified: v?.addedToDirectoryDate ?? v?.contentModificationDate)
                }
        }
        .sorted { $0.size > $1.size }
    }
}

/// What an app left in the Library after it went without its uninstaller.
public struct Orphan: Codable, Sendable, Equatable, Identifiable {
    public var bundleID: String
    public var paths: [String]
    public var size: Int64

    public var id: String { bundleID }
}

extension Leftovers {
    /// The Library folders apps name after their bundle id.
    static let folders = ["Application Support", "Caches", "Containers", "HTTPStorages", "WebKit", "Logs",
                          "Preferences", "Saved Application State"]

    /// Entries named for a bundle id that no installed app, nor any app it
    /// could be a helper of, answers to. Apple's own are left out, and so is
    /// what a vendor with an app still installed shares between its apps,
    /// such as com.microsoft.shared: `vendors` holds those apps' vendors.
    /// An id in `removed` belongs to an app seen leaving the Applications
    /// folders, so it is listed whatever its vendor, unless it is installed.
    public static func orphans(home: String, vendors: Set<String> = [], removed: Set<String> = [],
                               isInstalled: (String) -> Bool) -> [Orphan] {
        var byID: [String: [String]] = [:]
        for folder in folders {
            let path = home + "/Library/" + folder
            for name in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] {
                guard let id = bundleID(name), !isApple(id),
                      isLeftover(id, vendors: vendors, removed: removed, isInstalled: isInstalled) else { continue }
                byID[id, default: []].append(path + "/" + name)
            }
        }
        return byID.map { id, paths in
            Orphan(bundleID: id, paths: paths.sorted(),
                   size: paths.reduce(0) { $0 + DiskUsage.allocated(URL(fileURLWithPath: $1)) })
        }
        .sorted { $0.size > $1.size }
    }

    /// What one app left in the folders `orphans` reads, the same entries it
    /// would list for that id; nothing for Apple's own.
    public static func orphanPaths(of id: String, home: String) -> [String] {
        guard !isApple(id) else { return [] }
        return folders.flatMap { folder in
            let path = home + "/Library/" + folder
            return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
                .filter { bundleID($0) == id }.map { path + "/" + $0 }
        }
    }

    /// The picked leftovers `orphans` would still list, each with only those
    /// of its reviewed paths still there.
    public static func stillOrphaned(_ picked: [Orphan], vendors: Set<String> = [], removed: Set<String> = [],
                                     isInstalled: (String) -> Bool) -> [Orphan] {
        picked.filter { isLeftover($0.bundleID, vendors: vendors, removed: removed, isInstalled: isInstalled) }.compactMap { orphan in
            var orphan = orphan
            orphan.paths = orphan.paths.filter { FileManager.default.fileExists(atPath: $0) }
            return orphan.paths.isEmpty ? nil : orphan
        }
    }

    /// No app owns the id, and no installed app of its vendor may share it,
    /// unless that app was just removed.
    static func isLeftover(_ id: String, vendors: Set<String>, removed: Set<String>, isInstalled: (String) -> Bool) -> Bool {
        !owned(id, isInstalled) && (removed.contains(id) || !vendors.contains(vendor(id)))
    }

    /// Whether a path lies in a Trash: the home folder's or a volume's.
    public static func inTrash(_ path: String) -> Bool {
        let parts = (path as NSString).pathComponents
        return parts.contains(".Trash") || parts.contains(".Trashes")
    }

    /// Bundle ids of the apps Launch Services may not know: Setapp's and
    /// those on other volumes.
    public static func externalAppIDs(setapp: String = "/Applications/Setapp", volumes: String = "/Volumes") -> Set<String> {
        let fm = FileManager.default
        let folders = [setapp] + ((try? fm.contentsOfDirectory(atPath: volumes)) ?? []).map { volumes + "/" + $0 + "/Applications" }
        let bundles = folders.flatMap { folder in
            ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".app") }.map { folder + "/" + $0 }
        }
        return Set(bundles.compactMap { Bundle(path: $0)?.bundleIdentifier })
    }

    /// Apple's ids, also inside group ids such as
    /// systemgroup.com.apple.icloud.
    static func isApple(_ id: String) -> Bool {
        let id = id.lowercased()
        return id.hasPrefix("com.apple.") || id.contains(".com.apple.")
    }

    /// The first two parts of a bundle id, com.microsoft of com.microsoft.teams2.
    public static func vendor(_ id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// The bundle id an entry is named for: reverse DNS, three parts or more.
    static func bundleID(_ name: String) -> String? {
        var id = name
        for suffix in [".plist", ".savedState", ".binarycookies"] where id.hasSuffix(suffix) {
            id = String(id.dropLast(suffix.count))
        }
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }),
              parts[0].allSatisfy(\.isLowercase) else { return nil }
        return id
    }

    /// An app owns the id, or an id it extends: com.foo.app.helper belongs
    /// to com.foo.app.
    static func owned(_ id: String, _ isInstalled: (String) -> Bool) -> Bool {
        var parts = id.split(separator: ".")
        while parts.count >= 2 {
            if isInstalled(parts.joined(separator: ".")) { return true }
            parts.removeLast()
        }
        return false
    }
}
