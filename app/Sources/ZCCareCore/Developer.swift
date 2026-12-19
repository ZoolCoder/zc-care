import Foundation

/// Dependency folders a package manager fills inside a project: they come
/// back with the next install, so a project left alone does not need them.
public enum ProjectDependencies {
    /// Each kind and the file beside it that proves it is one: a folder
    /// called target is only Rust's or Maven's when a manifest sits next to it.
    static let kinds: [String: [String]] = [
        "node_modules": [],
        ".venv": ["pyvenv.cfg"],
        "venv": ["pyvenv.cfg"],
        "target": ["../Cargo.toml", "../pom.xml"],
    ]

    /// The folders where code usually lives, those that exist.
    public static func roots(home: String) -> [URL] {
        ["Developer", "Projects", "Code", "code", "src", "dev", "workspace", "git", "repos", "Documents/GitHub"]
            .map { URL(fileURLWithPath: home + "/" + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Dependency folders of projects not touched for `days`, biggest first;
    /// `modified` is when the project itself last changed.
    public static func find(roots: [URL], olderThan days: Int = 90, now: Date = .now, depth: Int = 6) -> [LargeFile] {
        idle(all(roots: roots, depth: depth), olderThan: days, now: now)
    }

    /// Every dependency folder under the roots with its size, biggest first.
    /// A few folders are read at once. With `cache`, a folder whose install
    /// left it as the last scan saw it keeps the size read then, and the
    /// file is written again with what this scan read.
    public static func all(roots: [URL], depth: Int = 6, cache: URL? = nil) -> [LargeFile] {
        var folders: [URL] = []
        for root in roots { walk(root, depth: depth) { folders.append($0) } }
        let known = cache.map(DependencySizes.load) ?? DependencySizes()
        let read = parallelMap(folders, width: sizers) { folder in
            let touched = lastTouched(project: folder.deletingLastPathComponent(), skipping: folder.lastPathComponent)
            let (size, entry) = known.size(of: folder)
            return (LargeFile(url: folder, size: size, modified: touched), entry)
        }
        var seen = DependencySizes()
        for case let (file, entry)? in read { seen.entries[file.url.path] = entry }
        if let cache { try? seen.save(to: cache) }
        return read.compactMap { $0?.0 }.sorted { $0.size > $1.size }
    }

    /// How many dependency folders are read at once. The threads are
    /// parallelMap's own, outside the walk threads' limit, so they are no
    /// more than those: the disk serves this scan as it would one walk each.
    static let sizers = Walks.width

    public static func idle(_ folders: [LargeFile], olderThan days: Int = 90, now: Date = .now) -> [LargeFile] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        return folders.filter { $0.modified.map { $0 < cutoff } ?? false }
    }

    /// The biggest folders of projects in use. They are listed to be seen,
    /// not removed: work there needs them, and a build tool's own clean is
    /// the way to shrink one.
    public static func active(_ folders: [LargeFile], within days: Int = 90, now: Date = .now,
                              atLeast size: Int64 = 1_000_000_000, limit: Int = 8) -> [LargeFile] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        return Array(folders.filter { ($0.modified.map { $0 >= cutoff } ?? false) && $0.size >= size }.prefix(limit))
    }

    /// The folders whose project changed within `days` since the list was
    /// read: work resumed there needs its dependencies.
    public static func touched(_ folders: [LargeFile], within days: Int = 90, now: Date = .now) -> [LargeFile] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        return folders.filter {
            lastTouched(project: $0.url.deletingLastPathComponent(), skipping: $0.url.lastPathComponent) >= cutoff
        }
    }

    /// The folders whose project a running command points into: a dev
    /// server or a script there still loads its dependencies.
    public static func running(_ folders: [LargeFile], commands: [String]) -> [LargeFile] {
        folders.filter { AIClutter.used($0.url.deletingLastPathComponent(), by: commands) }
    }

    /// Calls `hit` for each folder of the kinds, dependency folders by
    /// default, and does not go into one.
    static func walk(_ folder: URL, depth: Int, kinds: [String: [String]] = kinds, hit: (URL) -> Void) {
        guard depth > 0 else { return }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        for child in children {
            if Cancellation.requested { return }
            let v = try? child.resourceValues(forKeys: Set(keys))
            guard v?.isDirectory == true, v?.isSymbolicLink != true, v?.isPackage != true else { continue }
            let name = child.lastPathComponent
            if let proofs = kinds[name] {
                if proofs.isEmpty || proofs.contains(where: { FileManager.default.fileExists(atPath: child.appendingPathComponent($0).path) }) {
                    hit(child)
                }
                continue
            }
            guard !name.hasPrefix(".") else { continue }
            walk(child, depth: depth - 1, kinds: kinds, hit: hit)
        }
    }

    /// How many entries lastTouched reads before it settles for what it has.
    static let touchedEntryCap = 2000

    /// The newest change among the project's own entries and those in its
    /// folders three levels down: editing src/app/main.ts changes none of
    /// the folders above it. A commit or a pull is work too, and moves
    /// .git/index or .git/HEAD. A project too big to read in full counts as
    /// touched now: its idleness cannot be shown.
    static func lastTouched(project: URL, skipping: String) -> Date {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey]
        var newest = Date.distantPast
        var seen = 0
        var capped = false
        func visit(_ folder: URL, depth: Int) {
            let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
            for entry in entries where entry.lastPathComponent != ".DS_Store" {
                guard seen < touchedEntryCap, !Cancellation.requested else { capped = true; return }
                seen += 1
                let name = entry.lastPathComponent
                if folder == project, name == skipping { continue }
                let v = try? entry.resourceValues(forKeys: keys)
                newest = max(newest, v?.contentModificationDate ?? .distantPast)
                if v?.isDirectory == true, depth > 1, !name.hasPrefix("."), kinds[name] == nil {
                    visit(entry, depth: depth - 1)
                }
            }
        }
        visit(project, depth: 3)
        if capped { return .now }
        for name in ["index", "HEAD"] {
            let url = project.appendingPathComponent(".git/" + name)
            newest = max(newest, (try? url.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast)
        }
        return newest
    }
}

/// The sizes of dependency folders as a scan read them, kept to show the
/// next scan without reading each folder again. A package manager rewrites
/// its install marker on every install, and adding or removing a package
/// changes the folder itself, so a folder whose marker and own modified time
/// are as they were holds what it held. A folder with no marker is always
/// read. Only for showing: what a removal frees is measured when it runs.
public struct DependencySizes: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        var folder: [Int]
        var marker: [Int]
        var size: Int64
    }

    var entries: [String: Entry] = [:]

    /// The files npm, pnpm and Yarn write into node_modules at each install.
    static let markers = [".package-lock.json", ".modules.yaml", ".yarn-state.yml"]

    /// What was kept, or nothing when the file is missing or unreadable.
    public static func load(from url: URL) -> DependencySizes {
        guard let data = try? Data(contentsOf: url) else { return DependencySizes() }
        return (try? JSONDecoder().decode(DependencySizes.self, from: data)) ?? DependencySizes()
    }

    public func save(to url: URL) throws {
        try PrivateFile.write(JSONEncoder().encode(self), to: url)
    }

    /// The folder's size, the kept one when its stamps match, and what to
    /// keep of it: nothing when it has no marker or could not be read in full.
    /// The stamps are read before the folder, so an install running meanwhile
    /// leaves them out of date and the next scan reads it again.
    func size(of folder: URL) -> (Int64, Entry?) {
        guard let stamps = Self.stamps(folder.path) else { return (DiskUsage.allocated(folder), nil) }
        if let kept = entries[folder.path], kept.folder == stamps.folder, kept.marker == stamps.marker {
            return (kept.size, kept)
        }
        let read = DiskWalk.measure(folder.path)
        return (read.allocated, read.complete ? Entry(folder: stamps.folder, marker: stamps.marker, size: read.allocated) : nil)
    }

    /// The modified times of a real folder and of the first marker in it.
    static func stamps(_ folder: String) -> (folder: [Int], marker: [Int])? {
        func modified(_ path: String, _ type: mode_t) -> [Int]? {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == type else { return nil }
            return [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec]
        }
        guard let own = modified(folder, S_IFDIR),
              let marker = markers.lazy.compactMap({ modified(folder + "/" + $0, S_IFREG) }).first else { return nil }
        return (own, marker)
    }
}

/// Build output git ignores in a project: Flutter's and Gradle's build
/// folders, Dart's tool folder and Cargo's target. The next build makes it
/// again without a download, so a project idle for two weeks may lose it.
public enum BuildOutputs {
    /// Each kind and the files beside it, one of which proves it is one.
    static let kinds: [String: [String]] = [
        "build": ["../pubspec.yaml", "../build.gradle", "../build.gradle.kts"],
        ".dart_tool": ["../pubspec.yaml"],
        "target": ["../Cargo.toml"],
    ]
    static let idleDays = 14

    /// Every build output folder under the roots. The walk stops at
    /// dependency folders too: packages in node_modules have build folders.
    public static func candidates(roots: [URL], depth: Int = 6) -> [URL] {
        let stops = ProjectDependencies.kinds.merging(kinds) { $0 + $1 }
        var found: [URL] = []
        for root in roots {
            ProjectDependencies.walk(root, depth: depth, kinds: stops) { folder in
                if isOutput(folder) { found.append(folder) }
            }
        }
        return found
    }

    static func isOutput(_ folder: URL) -> Bool {
        (kinds[folder.lastPathComponent] ?? []).contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    /// The folders whose project nothing changed in for two weeks, read
    /// first as it is cheap, and that `untracked` clears, biggest first.
    public static func idle(_ folders: [URL], git: Git, now: Date = .now) async -> [LargeFile] {
        let cutoff = now.addingTimeInterval(-Double(idleDays) * 86400)
        var found: [LargeFile] = []
        for folder in folders where isOutput(folder) {
            let touched = ProjectDependencies.lastTouched(project: folder.deletingLastPathComponent(), skipping: folder.lastPathComponent)
            guard touched < cutoff, await untracked(folder, git: git, cutoff: cutoff) else { continue }
            found.append(LargeFile(url: folder, size: DiskUsage.allocated(folder), modified: touched))
        }
        return found.sorted { $0.size > $1.size }
    }

    /// Whether git ignores the folder and tracks no file in it, and the
    /// repository shows no work since `cutoff`: no commit, and no change
    /// to a file it tracks or would track, however deep, nor to its index.
    /// Any answer git cannot give, outside a repository or before its
    /// first commit, is a no, and so is a project that is not a repository
    /// of its own: one inside another's work tree, one whose .git leads
    /// elsewhere, as a worktree's or a submodule's does, or one whose
    /// config moves the work tree. What git then reads is not the project.
    static func untracked(_ folder: URL, git: Git, cutoff: Date) async -> Bool {
        let path = folder.deletingLastPathComponent().path
        let project = ["-C", path]
        guard let real = Git.realPath(path),
              let dirs = await git.output(project + ["rev-parse", "--show-toplevel", "--absolute-git-dir"]),
              case let lines = dirs.output.split(separator: "\n").map(String.init), lines.count == 2,
              Git.realPath(lines[0]) == real, Git.realPath(lines[1])?.hasPrefix(real + "/") == true,
              (try? await git.run(project + ["config", "--get", "core.worktree"]))?.status == 1,
              await git.output(project + ["check-ignore", "-q", "--", folder.lastPathComponent]) != nil,
              let tracked = await git.output(project + ["ls-files", "--", folder.lastPathComponent]), tracked.stdout.isEmpty,
              let head = await git.output(project + ["cat-file", "commit", "HEAD"]),
              let committed = committerDate(head.output), committed < cutoff,
              let all = await git.output(project + ["ls-files", "-z", "--full-name", ":/"]),
              let new = await git.output(project + ["ls-files", "-o", "--exclude-standard", "-z", "--full-name", ":/"]) else { return false }
        // A checkout or a pull rewrites the index; HEAD moves with a switch.
        let marks = ["index", "HEAD"].map { lines[1] + "/" + $0 }
            .filter { FileManager.default.fileExists(atPath: $0) }
        // Dates, not contents: git would hash a file whose date moved, and a
        // filter the repository names would run then. A tracked file gone
        // cannot be dated, so it counts as changed.
        let paths = (all.output + new.output).split(separator: "\0").map { lines[0] + "/" + $0 }
        return (marks + paths).allSatisfy { modified($0).map { $0 < cutoff } ?? false }
    }

    /// The committer's time in a commit as `git cat-file commit` prints it:
    /// "committer Name <mail> 1700000000 +0100", in the header before the
    /// first empty line.
    static func committerDate(_ commit: String) -> Date? {
        for line in commit.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty { return nil }
            guard line.hasPrefix("committer ") else { continue }
            let fields = line.split(separator: " ")
            return fields.count >= 3 ? TimeInterval(fields[fields.count - 2]).map(Date.init(timeIntervalSince1970:)) : nil
        }
        return nil
    }

    private static func modified(_ path: String) -> Date? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
    }
}

/// Old build-script output in one Rust project.
public struct StaleBuilds: Sendable, Equatable, Identifiable {
    public var project: URL
    public var folders: [URL]
    public var size: Int64

    public var id: String { project.path }
}

/// Cargo keeps a build script's output in target/<profile>/build/<package>/<hash>,
/// starts a new hash when features, flags or the toolchain change, and never
/// removes the old one. A crate that compiles a C++ library leaves gigabytes
/// in each.
public enum CargoBuilds {
    /// Each project's old output, biggest first. A project in active
    /// work is where it piles up, so idleness is not asked for.
    public static func find(roots: [URL], olderThan days: Int = 7, now: Date = .now, depth: Int = 6) -> [StaleBuilds] {
        var found: [StaleBuilds] = []
        for root in roots {
            ProjectDependencies.walk(root, depth: depth) { target in
                let project = target.deletingLastPathComponent()
                guard target.lastPathComponent == "target", FileManager.default.fileExists(atPath: project.appendingPathComponent("Cargo.toml").path) else { return }
                let folders = stale(target: target, olderThan: days, now: now)
                guard !folders.isEmpty else { return }
                found.append(StaleBuilds(project: project, folders: folders, size: folders.reduce(0) { $0 + DiskUsage.allocated($1) }))
            }
        }
        return found.sorted { $0.size > $1.size }
    }

    /// Where a build script ran, older than `days`, except each package's
    /// newest. Only those: a package's other hash folders are its compiled
    /// units, all in use at once. Two runs can be in use too, for other
    /// features or a host build, so an older one may be rebuilt.
    public static func stale(target: URL, olderThan days: Int = 7, now: Date = .now) -> [URL] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        var stale: [URL] = []
        for profile in folders(in: target) {
            for package in folders(in: profile).filter({ $0.lastPathComponent == "build" }).flatMap(folders) {
                let hashes = folders(in: package).filter { isHash($0.lastPathComponent) && ranBuildScript($0) }
                    .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now) }
                    .sorted { $0.1 > $1.1 }
                stale += hashes.dropFirst().filter { $0.1 < cutoff }.map(\.0)
            }
        }
        return stale
    }

    /// A build in progress may be reading any of it.
    public static func building(_ commands: [String]) -> Bool {
        commands.contains { ["cargo", "rustc"].contains(($0.prefix { $0 != " " } as NSString).lastPathComponent) }
    }

    private static func ranBuildScript(_ folder: URL) -> Bool {
        let fingerprints = (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("fingerprint").path)) ?? []
        return fingerprints.contains { $0.hasPrefix("run-build-script-") }
    }

    static func isHash(_ name: String) -> Bool {
        name.count == 16 && name.allSatisfy(\.isHexDigit)
    }

    private static func folders(in url: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys)) ?? []
        return all.filter {
            let v = try? $0.resourceValues(forKeys: Set(keys))
            return v?.isDirectory == true && v?.isSymbolicLink != true
        }
    }
}

/// A local AI model on disk: what Ollama, LM Studio and Hugging Face keep.
public struct AIModel: Codable, Sendable, Equatable, Identifiable {
    public enum Source: String, Codable, Sendable { case ollama = "Ollama", lmStudio = "LM Studio", huggingFace = "Hugging Face" }

    public var name: String
    public var source: Source
    public var size: Int64
    public var modified: Date?
    /// What removing it trashes: the model's folder, or an Ollama manifest
    /// and the blobs no other model shares.
    public var paths: [URL]

    public var id: String { source.rawValue + " " + name }
}

public enum AIModels {
    public static func find(home: String) -> [AIModel] {
        (ollama(root: URL(fileURLWithPath: home + "/.ollama/models"))
            + huggingFace(hub: URL(fileURLWithPath: home + "/.cache/huggingface/hub"))
            + lmStudio(folders: [home + "/.lmstudio/models", home + "/.cache/lm-studio/models"].map(URL.init(fileURLWithPath:))))
            .sorted { $0.size > $1.size }
    }

    /// What removing a model listed earlier may trash now: its reviewed
    /// paths it still owns alone. Nil when it is gone, or was pulled again
    /// and owns paths no one reviewed: removing part would strand the rest.
    public static func stillOwned(_ model: AIModel, in fresh: [AIModel]) -> [URL]? {
        guard let now = fresh.first(where: { $0.id == model.id }) else { return nil }
        let reviewed = Set(model.paths)
        guard now.paths.allSatisfy(reviewed.contains), !now.paths.isEmpty else { return nil }
        return now.paths
    }

    /// An `ollama pull` or `ollama create`: either may reuse a blob on disk.
    public static func isOllamaWriting(_ command: String) -> Bool {
        let words = command.split(separator: " ")
        guard let at = words.firstIndex(where: { $0 == "ollama" || $0.hasSuffix("/ollama") }), at + 1 < words.count else { return false }
        return ["pull", "create", "cp"].contains(words[at + 1])
    }

    private struct Manifest: Decodable {
        struct Layer: Decodable { var digest: String; var size: Int64 }
        var config: Layer?
        var layers: [Layer]
        var all: [Layer] { (config.map { [$0] } ?? []) + layers }
    }

    /// A manifest comes from a registry: only a plain sha256 digest may name a blob file.
    static func isBlobDigest(_ digest: String) -> Bool {
        digest.range(of: "^sha256:[0-9a-f]{64}$", options: .regularExpression) != nil
    }

    /// manifests/<registry>/<namespace>/<model>/<tag>, each naming its
    /// blobs by digest; blobs/sha256-<hex> holds them. A blob two models
    /// share stays until the last one goes.
    static func ollama(root: URL) -> [AIModel] {
        guard let files = FileManager.default.enumerator(at: root.appendingPathComponent("manifests"), includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var read: [(url: URL, manifest: Manifest)] = []
        var users: [String: Int] = [:]
        let base = root.appendingPathComponent("manifests").resolvingSymlinksInPath().pathComponents.count
        for case let url as URL in files where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            // Only registry/namespace/model/tag files are manifests: a .DS_Store is not one.
            guard !url.lastPathComponent.hasPrefix("."), url.resolvingSymlinksInPath().pathComponents.count == base + 4 else { continue }
            // A manifest that does not decode may share any blob, so no blob is safe to remove.
            guard let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(Manifest.self, from: data) else { return [] }
            for d in Set(m.all.map(\.digest)) { users[d, default: 0] += 1 }
            if m.all.allSatisfy({ isBlobDigest($0.digest) }) { read.append((url, m)) }
        }
        return read.map { url, m in
            // The enumerator may answer with /private/var for /var: count from the end.
            let parts = url.pathComponents.suffix(3)
            let name = (parts.first == "library" ? "" : parts.first! + "/") + parts.dropFirst().joined(separator: ":")
            let own = Set(m.all.map(\.digest)).filter { users[$0] == 1 }
                .map { root.appendingPathComponent("blobs/" + $0.replacingOccurrences(of: ":", with: "-")) }
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return AIModel(name: name, source: .ollama, size: m.all.reduce(0) { $0 + $1.size },
                           modified: modified, paths: [url] + own.sorted { $0.path < $1.path })
        }
    }

    /// hub/models--<org>--<name>, a folder per model.
    static func huggingFace(hub: URL) -> [AIModel] {
        folders(in: hub).compactMap { url in
            let folder = url.lastPathComponent
            guard folder.hasPrefix("models--") else { return nil }
            let name = folder.dropFirst("models--".count).replacingOccurrences(of: "--", with: "/")
            return model(name, .huggingFace, url)
        }
    }

    /// models/<publisher>/<model>, a folder per model.
    static func lmStudio(folders roots: [URL]) -> [AIModel] {
        roots.flatMap { root in
            folders(in: root).flatMap { publisher in
                folders(in: publisher).map { model(publisher.lastPathComponent + "/" + $0.lastPathComponent, .lmStudio, $0) }
            }
        }
    }

    private static func model(_ name: String, _ source: AIModel.Source, _ url: URL) -> AIModel {
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return AIModel(name: name, source: source, size: DiskUsage.allocated(url), modified: modified, paths: [url])
    }

    private static func folders(in url: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                                options: [.skipsHiddenFiles])) ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }
}
