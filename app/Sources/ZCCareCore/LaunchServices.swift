import Foundation

/// Entries in the Launch Services database that are not installed apps:
/// bundles gone from disk, and those builds, caches, test browsers and
/// the Trash left. Spotlight and Open With list them as apps. Unregistering
/// one drops its database entry; the file stays.
public enum LaunchServices {
    struct Record: Equatable {
        var path: String
        var identifier: String?
    }

    /// Unregisters what `junk` finds, one path at a time, and returns those
    /// paths. Best effort: an entry that stays does no harm, so a failed
    /// dump or unregister is passed over.
    @discardableResult
    public static func unregisterJunk(home: String, env: [String: String], runner: Runner) async throws -> [String] {
        let dump = try await runner.run(Maintenance.lsregister, ["-dump"], env: env)
        guard dump.status == 0 else { return [] }
        let paths = junk(records(dump: String(decoding: dump.stdout, as: UTF8.self)), home: home)
        for path in paths {
            try Task.checkCancellation()
            _ = try? await runner.run(Maintenance.lsregister, ["-u", path], env: env)
        }
        return paths
    }

    /// The bundle records of `lsregister -dump`: dashed lines separate the
    /// records, and the first line of each names its kind. Containers and
    /// plug-ins carry a path too, but only bundles are apps.
    static func records(dump: String) -> [Record] {
        let lines = dump.components(separatedBy: "\n")
        var records: [Record] = []
        var current: Record?
        var isBundle = false
        var i = 0
        while i < lines.count {
            let line = lines[i]
            i += 1
            if isSeparator(line) {
                if let current { records.append(current) }
                current = nil
                isBundle = i < lines.count && lines[i].hasPrefix("bundle id:")
            } else if isBundle, line.hasPrefix("path:") {
                // A path with a newline in it runs on over the next lines,
                // up to the one that ends with the record's hex id.
                var path = String(line.dropFirst("path:".count).drop { $0 == " " })
                while !endsWithID(path), i < lines.count, !isSeparator(lines[i]), !isField(lines[i]) {
                    path += "\n" + lines[i]
                    i += 1
                }
                if let id = path.range(of: idSuffix, options: .regularExpression) {
                    current = Record(path: String(path[..<id.lowerBound]), identifier: current?.identifier)
                }
            } else if isBundle, line.hasPrefix("identifier:") {
                let id = line.dropFirst("identifier:".count).trimmingCharacters(in: .whitespaces)
                current = Record(path: current?.path ?? "", identifier: id)
            }
        }
        if let current { records.append(current) }
        return records.filter { !$0.path.isEmpty }
    }

    /// lsregister prints each path with its record's id after it, " (0x645c)".
    private static let idSuffix = #" \(0x[0-9a-fA-F]+\)$"#

    private static func endsWithID(_ s: String) -> Bool {
        s.range(of: idSuffix, options: .regularExpression) != nil
    }

    /// A line that starts the next field, such as "directory:  /Applications".
    private static func isField(_ line: String) -> Bool {
        line.range(of: #"^[A-Za-z][A-Za-z0-9 ]*: "#, options: .regularExpression) != nil
    }

    private static func isSeparator(_ line: String) -> Bool {
        line.count >= 20 && line.allSatisfy { $0 == "-" }
    }

    /// The paths to unregister, each once: gone from disk, or in a place
    /// that holds no installed app. The system's own stay.
    static func junk(_ records: [Record], home: String) -> [String] {
        let newest = newestClaudeCode(records.map(\.path), home: home)
        var seen = Set<String>()
        return records.filter { record in
            let path = record.path
            guard path.hasPrefix("/"), !path.hasPrefix("/System/"), isPlain(path) else { return false }
            if isMissing(path) { return true }
            if record.identifier.map(Leftovers.isApple) == true { return false }
            return isBuildOutput(path) || isCache(path, home: home) || Leftovers.inTrash(path)
                || isOldClaudeCode(path, home: home, newest: newest) || isStrayService(path)
        }
        .map(\.path)
        .filter { seen.insert($0).inserted }
    }

    /// A path the dump may have run together from two lines, or that steps
    /// back up, does not name what it seems to: it stays registered.
    static func isPlain(_ path: String) -> Bool {
        !path.contains("\n") && !path.contains("\r") && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    /// Only when the disk says so: a folder privacy settings close, as the
    /// Desktop's can be, does not make what is in it gone, and nor does a
    /// disk that is not plugged in, which may come back.
    static func isMissing(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) != 0, errno == ENOENT else { return false }
        let parts = path.split(separator: "/")
        guard parts.count > 2, parts[0] == "Volumes" else { return true }
        return lstat("/Volumes/" + parts[1], &info) == 0
    }

    /// What Xcode, Flutter and other builds put out, and folders Spotlight
    /// is told to skip. A build or DerivedData folder counts inside a
    /// project, not right in an Applications folder, where it holds apps
    /// the user installed.
    static func isBuildOutput(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        return parts.indices.contains { i in
            parts[i].hasSuffix(".noindex")
                || (parts[i] == "build" || parts[i] == "DerivedData") && i > 0 && parts[i - 1] != "Applications"
        }
    }

    /// Caches hold test browsers and Sparkle's updater copies.
    static func isCache(_ path: String, home: String) -> Bool {
        path.hasPrefix(home + "/Library/Caches/") || path.hasPrefix(home + "/.cache/")
    }

    static func claudeCodeFolder(_ home: String) -> String {
        home + "/Library/Application Support/Claude/claude-code/"
    }

    /// The version folder a path lies in under Claude's claude-code folder.
    static func claudeCodeVersion(_ path: String, home: String) -> String? {
        let folder = claudeCodeFolder(home)
        guard path.hasPrefix(folder) else { return nil }
        return path.dropFirst(folder.count).split(separator: "/").first.map(String.init)
    }

    /// Of the versions still on disk: a newer one gone must not cost the
    /// one there its entry.
    static func newestClaudeCode(_ paths: [String], home: String) -> String? {
        paths.filter { !isMissing($0) }.compactMap { claudeCodeVersion($0, home: home) }
            .max { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    /// Claude keeps each Claude Code version it fetched; only the newest runs.
    static func isOldClaudeCode(_ path: String, home: String, newest: String?) -> Bool {
        claudeCodeVersion(path, home: home).map { $0 != newest } ?? false
    }

    /// macOS takes any .service for a Services bundle, so a systemd unit
    /// file in a project shows as an app. A real one is a folder.
    static func isStrayService(_ path: String) -> Bool {
        var info = stat()
        return path.hasSuffix(".service") && lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }
}
