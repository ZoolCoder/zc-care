import Foundation
import Testing
@testable import ZCCareCore

private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ url: URL, _ text: String = "x") throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

/// Dates the item as made, changed and last run `days` ago.
private func backdate(_ url: URL, days: Double) throws {
    let date = Date.now.addingTimeInterval(-days * 86400)
    try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
    var values = URLResourceValues()
    values.contentAccessDate = date
    var url = url
    try url.setResourceValues(values)
}

/// A folder with a program and a file inside, all of it `days` old.
private func version(_ url: URL, days: Double = 60) throws {
    try write(url.appendingPathComponent("bin/run"))
    try write(url.appendingPathComponent("VERSION"))
    for path in ["bin/run", "VERSION", "bin", ""] { try backdate(url.appendingPathComponent(path), days: days) }
}

private let unused: @Sendable (String) -> Bool = { _ in false }

// MARK: Go toolchains

@Test func goToolchainsKeepTheNewestPatchOfEachMinorAndPlatform() throws {
    let cache = try tempDir()
    defer { try? FileManager.default.removeItem(at: cache) }
    let parent = cache.appendingPathComponent("golang.org")
    for v in ["1.22.1.darwin-arm64", "1.22.3.darwin-arm64", "1.22.12.darwin-arm64", "1.23.0.darwin-arm64",
              "1.23rc1.darwin-arm64", "1.22.1.linux-amd64"] {
        try version(parent.appendingPathComponent("toolchain@v0.0.1-go" + v))
    }
    let stale = GoToolchains.stale(modCache: cache.path, inUse: unused).map(\.lastPathComponent)
    #expect(stale == ["toolchain@v0.0.1-go1.22.1.darwin-arm64", "toolchain@v0.0.1-go1.22.3.darwin-arm64"])
}

@Test func goToolchainReadsReleasesOnly() {
    let parent = URL(fileURLWithPath: "/m/golang.org")
    #expect(GoToolchains.version("toolchain@v0.0.1-go1.22.12.darwin-arm64", in: parent)?.kind == "darwin-arm64 1.22")
    #expect(GoToolchains.version("toolchain@v0.0.1-go1.22.12.darwin-arm64", in: parent)?.version == [12])
    #expect(GoToolchains.version("toolchain@v0.0.1-go1.21.darwin-arm64", in: parent)?.version == [0])
    for name in ["toolchain@v0.0.1-go1.23rc1.darwin-arm64", "toolchain@v0.0.1-go1.24beta2.darwin-arm64", "toolchain@v0.0.1-go1.22.3",
                 "tools@v0.1.0", "toolchain@v0.0.2-go1.22.3.darwin-arm64"] {
        #expect(GoToolchains.version(name, in: parent) == nil, "\(name)")
    }
}

@Test func goToolchainStaysWhileUsedRecentlyOrInUse() throws {
    let cache = try tempDir()
    defer { try? FileManager.default.removeItem(at: cache) }
    let parent = cache.appendingPathComponent("golang.org")
    let ran = parent.appendingPathComponent("toolchain@v0.0.1-go1.22.1.darwin-arm64")
    let fetched = parent.appendingPathComponent("toolchain@v0.0.1-go1.22.2.darwin-arm64")
    let busy = parent.appendingPathComponent("toolchain@v0.0.1-go1.22.3.darwin-arm64")
    for url in [ran, fetched, busy] { try version(url) }
    try version(parent.appendingPathComponent("toolchain@v0.0.1-go1.22.9.darwin-arm64"))
    // Run 10 days ago: its program's access date moved; its folder's
    // dates say nothing either way.
    var values = URLResourceValues()
    values.contentAccessDate = Date.now.addingTimeInterval(-10 * 86400)
    var program = ran.appendingPathComponent("bin/run")
    try program.setResourceValues(values)
    // Fetched a week ago with files dated by the release.
    try FileManager.default.setAttributes([.creationDate: Date.now.addingTimeInterval(-7 * 86400)], ofItemAtPath: fetched.path)
    let stale = GoToolchains.stale(modCache: cache.path, inUse: { $0 == busy.path })
    #expect(stale.isEmpty)
}

@Test func goToolchainDownloadsGoWithTheirFolderOnly() throws {
    let cache = try tempDir()
    defer { try? FileManager.default.removeItem(at: cache) }
    let parent = cache.appendingPathComponent("golang.org")
    try version(parent.appendingPathComponent("toolchain@v0.0.1-go1.22.1.darwin-arm64"))
    try version(parent.appendingPathComponent("toolchain@v0.0.1-go1.22.10.darwin-arm64"))
    let at = cache.appendingPathComponent("cache/download/golang.org/toolchain/@v")
    for name in ["v0.0.1-go1.22.1.darwin-arm64.zip", "v0.0.1-go1.22.1.darwin-arm64.mod", "v0.0.1-go1.22.10.darwin-arm64.zip", "list"] {
        try write(at.appendingPathComponent(name))
    }
    let stale = GoToolchains.stale(modCache: cache.path, inUse: unused).map(\.lastPathComponent)
    #expect(stale == ["toolchain@v0.0.1-go1.22.1.darwin-arm64", "v0.0.1-go1.22.1.darwin-arm64.mod", "v0.0.1-go1.22.1.darwin-arm64.zip"])
}

@Test func goModCacheTakesOnlyAPlainFolderOfThisUser() throws {
    let cache = try tempDir()
    defer { try? FileManager.default.removeItem(at: cache) }
    #expect(GoToolchains.modCache(printed: cache.path + "\n", home: "/h") == cache.path)
    for printed in [nil, "", "go/pkg/mod", cache.path + "/../x", "/no/such/folder"] {
        #expect(GoToolchains.modCache(printed: printed, home: "/h") == "/h/go/pkg/mod", "\(printed ?? "nil")")
    }
}

@Test func makeWritableOpensAReadOnlyTreeButNotWhereALinkLeads() throws {
    let root = try tempDir()
    let outside = root.appendingPathComponent("outside")
    let tree = root.appendingPathComponent("cache/toolchain")
    try write(outside.appendingPathComponent("keep"))
    try write(tree.appendingPathComponent("src/a.go"))
    try FileManager.default.createSymbolicLink(at: tree.appendingPathComponent("src/link"), withDestinationURL: outside)
    let readOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o555]
    for url in [outside, tree.appendingPathComponent("src"), tree] { try FileManager.default.setAttributes(readOnly, ofItemAtPath: url.path) }
    try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: tree.appendingPathComponent("src/a.go").path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outside.path)
        try? FileManager.default.removeItem(at: root)
    }
    // A folder swapped for a link is refused, and where it leads is left alone.
    let swapped = root.appendingPathComponent("swapped")
    try FileManager.default.createSymbolicLink(at: swapped, withDestinationURL: outside)
    #expect(!DevCaches.makeWritable(swapped))
    #expect(DevCaches.makeWritable(tree))
    let mode = { (url: URL) in (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0 }
    #expect(mode(tree) & 0o200 != 0 && mode(tree.appendingPathComponent("src")) & 0o200 != 0)
    #expect(mode(tree.appendingPathComponent("src/a.go")) & 0o200 != 0)
    #expect(mode(outside) == 0o555)
    // Moved out of its folder, as the Trash does, and deleted.
    let moved = root.appendingPathComponent("moved")
    try FileManager.default.moveItem(at: tree, to: moved)
    try FileManager.default.removeItem(at: moved)
    #expect(FileManager.default.fileExists(atPath: outside.appendingPathComponent("keep").path))
    #expect(!DevCaches.makeWritable(root.appendingPathComponent("missing")))
}

// MARK: Test browsers

@Test func playwrightKeepsTheNewestRevisionOfEachBrowser() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["chromium-1100", "chromium-1150", "chromium-1259", "chromium_headless_shell-1200", "chromium_headless_shell-1259",
                 "webkit-2000", "webkit-2100", "ffmpeg-1000", "ffmpeg-1011", "chromium-beta"] {
        try version(root.appendingPathComponent(name))
    }
    // Playwright's own links: 1255 shares 1259's build; 1300 leads to 1150, which stays.
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("chromium-1255").path, withDestinationPath: "chromium-1259")
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("chromium-1300").path,
                                               withDestinationPath: root.appendingPathComponent("chromium-1150").path)
    let stale = BrowserBuilds.playwright(root: root.path, inUse: unused).map(\.lastPathComponent)
    #expect(stale == ["chromium-1100", "chromium_headless_shell-1200", "webkit-2000"])
}

@Test func playwrightBrowserStaysWhileItRunsOrRanThisMonth() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["webkit-1900", "webkit-2000", "webkit-2100", "firefox-1400", "firefox-1500"] { try version(root.appendingPathComponent(name)) }
    var values = URLResourceValues()
    values.contentAccessDate = Date.now.addingTimeInterval(-29 * 86400)
    var program = root.appendingPathComponent("webkit-1900/bin/run")
    try program.setResourceValues(values)
    let running = root.appendingPathComponent("firefox-1400").path
    let stale = BrowserBuilds.playwright(root: root.path, inUse: { $0 == running }).map(\.lastPathComponent)
    #expect(stale == ["webkit-2000"])
}

@Test func puppeteerKeepsTheNewestBuildOfEachBrowserAndPlatform() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for path in ["chrome/mac_arm-9.0.1", "chrome/mac_arm-120.0.6099.109", "chrome/mac_arm-131.0.6778.85", "chrome/mac-120.0.6099.109",
                 "chrome-headless-shell/mac_arm-120.0.6099.109", "firefox/mac_arm-stable_133.0", "firefox/mac_arm-stable_134.0"] {
        try version(root.appendingPathComponent(path))
    }
    let stale = BrowserBuilds.puppeteer(root: root.path, inUse: unused).map { $0.deletingLastPathComponent().lastPathComponent + "/" + $0.lastPathComponent }
    #expect(stale.sorted() == ["chrome/mac_arm-120.0.6099.109", "chrome/mac_arm-9.0.1", "firefox/mac_arm-stable_133.0"])
}

@Test func cachePruningTasksRunWeeklyAndUnattendedOnlyWhereTheCacheIs() {
    #expect(!Maintenance.tasks(brew: nil, docker: nil, xcode: false).contains { $0.prunes != nil })
    let tasks = Maintenance.tasks(brew: nil, docker: nil, xcode: false, caches: [.goToolchains, .browsers]).filter { $0.prunes != nil }
    #expect(tasks.map(\.id) == ["gotoolchains", "testbrowsers"])
    #expect(tasks.allSatisfy { $0.unattended && !$0.admin && $0.every == 7 * 86400 && $0.steps.isEmpty })
    let now = Date()
    let ran = ActivityLog(entries: [ActivityEntry(date: now.addingTimeInterval(-86400), kind: .maintenance,
                                                  title: "Remove Old Go Toolchains", bytes: 0)])
    #expect(Maintenance.unattended(tasks, log: ran, now: now).map(\.id) == ["testbrowsers"])
}

// MARK: Build output

/// The arguments git itself got from a run through Git: what follows its
/// sandbox and the settings it turns off.
func gitArguments(_ executable: String, _ args: [String]) -> [String] {
    guard executable == Git.sandbox, let program = args.firstIndex(of: "GIT=/git").map({ $0 + 1 }) else { return args }
    #expect(Array(args[(program + 1)...].prefix(Git.hardening.count)) == Git.hardening)
    return Array(args.dropFirst(program + 1 + Git.hardening.count))
}

/// Answers git as a repository would: each subcommand's result by name.
private final class GitRecorder: Runner, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var recorded: [[String]] { lock.withLock { calls } }
    var results: [String: CommandResult]
    let top: URL?
    let gitDir: URL?

    /// `top` is the repository's folder and `gitDir` its git folder, the
    /// project's own by default; `tracked` and `new` what it lists as
    /// tracked and untracked, relative to `top`; `worktree` whether its
    /// config sets core.worktree.
    init(ignored: Int32 = 0, inFolder: String = "", committed: Date = .now.addingTimeInterval(-30 * 86400), head: Int32 = 0,
         top: URL? = nil, gitDir: URL? = nil, worktree: Bool = false, tracked: [String] = [], new: [String] = []) {
        self.top = top
        self.gitDir = gitDir
        let commit = "tree 1\nauthor A <a@b> 1 +0000\ncommitter A <a@b> \(Int(committed.timeIntervalSince1970)) +0100\n\nmessage\n"
        results = ["check-ignore": CommandResult(status: ignored),
                   "ls-files": CommandResult(status: 0, stdout: Data(inFolder.utf8)),
                   "cat-file": CommandResult(status: head, stdout: Data(commit.utf8)),
                   "config": worktree ? CommandResult(status: 0, stdout: Data("..\n".utf8)) : CommandResult(status: 1),
                   "tracked": CommandResult(status: 0, stdout: Data(tracked.map { $0 + "\0" }.joined().utf8)),
                   "new": CommandResult(status: 0, stdout: Data(new.map { $0 + "\0" }.joined().utf8))]
    }

    var git: Git { Git(program: "/git", home: "/h", runner: self) }

    func run(_ executable: String, _ args: [String], env: [String: String]) async throws -> CommandResult {
        let args = gitArguments(executable, args)
        lock.withLock { calls.append(args) }
        // git -C <project> <subcommand> ...
        let command = args.count > 2 ? args[2] : ""
        if command == "rev-parse" {
            let top = top?.path ?? args[1], dir = gitDir?.path ?? top + "/.git"
            return CommandResult(status: 0, stdout: Data("\(top)\n\(dir)\n".utf8))
        }
        let listing = command == "ls-files" && args.contains(":/")
        return results[listing ? (args.contains("-o") ? "new" : "tracked") : command] ?? CommandResult(status: 128)
    }
}

/// A Flutter project untouched for `days`, with its build folder.
private func flutterProject(in root: URL, days: Double = 30) throws -> URL {
    let project = root.appendingPathComponent("app")
    try write(project.appendingPathComponent("pubspec.yaml"))
    try write(project.appendingPathComponent("lib/main.dart"))
    try write(project.appendingPathComponent("build/out.bin"))
    try FileManager.default.createDirectory(at: project.appendingPathComponent(".git"), withIntermediateDirectories: true)
    for path in ["pubspec.yaml", "lib/main.dart", "lib", "build", ".git", ""] { try backdate(project.appendingPathComponent(path), days: days) }
    return project.appendingPathComponent("build")
}

@Test func buildOutputsAreFoundOnlyBesideTheirManifest() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for path in ["flutter/pubspec.yaml", "flutter/build/a", "flutter/.dart_tool/a", "gradle/build.gradle.kts", "gradle/build/a",
                 "groovy/build.gradle", "groovy/build/a", "rust/Cargo.toml", "rust/target/a", "maven/pom.xml", "maven/target/a",
                 "plain/build/a", "web/node_modules/pkg/build.gradle", "web/node_modules/pkg/build/a"] {
        try write(root.appendingPathComponent(path))
    }
    let found = BuildOutputs.candidates(roots: [root]).map { $0.deletingLastPathComponent().lastPathComponent + "/" + $0.lastPathComponent }
    #expect(Set(found) == ["flutter/build", "flutter/.dart_tool", "gradle/build", "groovy/build", "rust/target"])
}

@Test func buildOutputIsListedWhenIgnoredUntrackedAndIdle() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let build = try flutterProject(in: root)
    let git = GitRecorder()
    let found = await BuildOutputs.idle([build], git: git.git)
    #expect(found.map(\.url) == [build])
    #expect(git.recorded.first == ["-C", build.deletingLastPathComponent().path, "rev-parse", "--show-toplevel", "--absolute-git-dir"])
    #expect(git.recorded.contains(["-C", build.deletingLastPathComponent().path, "check-ignore", "-q", "--", "build"]))
}

@Test func buildOutputStaysWhenTheRepositoryIsNotTheProjectsOwn() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let build = try flutterProject(in: root)
    let elsewhere = root.appendingPathComponent("elsewhere.git")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    // Inside another repository's work tree; its git folder outside, as a
    // worktree's or a submodule's; a work tree its config moves.
    for git in [GitRecorder(top: root), GitRecorder(gitDir: elsewhere), GitRecorder(worktree: true)] {
        #expect(await BuildOutputs.idle([build], git: git.git).isEmpty)
        #expect(!git.recorded.contains { $0.contains("check-ignore") })
    }
}

@Test func buildOutputStaysWhenGitTracksOrDoesNotIgnoreIt() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let build = try flutterProject(in: root)
    for git in [GitRecorder(ignored: 1), GitRecorder(ignored: 128), GitRecorder(inFolder: "build/keep.txt\n"),
                GitRecorder(committed: .now.addingTimeInterval(-3 * 86400)), GitRecorder(head: 128)] {
        #expect(await BuildOutputs.idle([build], git: git.git).isEmpty)
    }
}

@Test func buildOutputStaysWhenAnyFileOfTheRepositoryChangedLately() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let build = try flutterProject(in: root)
    // Five levels down, out of reach of the project's own dates.
    let deep = root.appendingPathComponent("app/lib/src/features/a/b.dart")
    try write(deep)
    try backdate(deep, days: 3)
    for path in ["lib/src/features/a", "lib/src/features", "lib/src", "lib"] {
        try backdate(root.appendingPathComponent("app/" + path), days: 30)
    }
    #expect(await BuildOutputs.idle([build], git: GitRecorder().git).map(\.url) == [build])
    let edited = GitRecorder(tracked: ["lib/src/features/a/b.dart"])
    #expect(await BuildOutputs.idle([build], git: edited.git).isEmpty)
    let deleted = GitRecorder(tracked: ["gone.dart"])
    #expect(await BuildOutputs.idle([build], git: deleted.git).isEmpty)
    // A pull or a switch rewrites the index.
    let index = root.appendingPathComponent("app/.git/index")
    try write(index)
    try backdate(root.appendingPathComponent("app/.git"), days: 30)
    #expect(await BuildOutputs.idle([build], git: GitRecorder().git).isEmpty)
    try backdate(deep, days: 20)
    try backdate(index, days: 20)
    #expect(await BuildOutputs.idle([build], git: edited.git).map(\.url) == [build])
}

@Test func buildOutputOfAProjectChangedLatelyIsNotAskedOfGit() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let build = try flutterProject(in: root)
    try backdate(build.deletingLastPathComponent().appendingPathComponent("lib/main.dart"), days: 3)
    let git = GitRecorder()
    #expect(await BuildOutputs.idle([build], git: git.git).isEmpty)
    #expect(git.recorded.isEmpty)
}

// MARK: Low disk space

private let GB: Int64 = 1_000_000_000

@Test func lowDiskLimitIsTheLargerOfItsSizeAndShare() {
    let limits = VitalLimits()
    #expect(limits.diskFree(total: 2000 * GB) == 100 * GB)
    #expect(limits.diskFree(total: 1000 * GB) == 50 * GB)
    #expect(limits.diskFree(total: 200 * GB) == 30 * GB)
    var watch = VitalsWatch()
    var v = Vitals()
    v.disk = Disk(name: "Macintosh HD", total: 1000 * GB, available: 80 * GB)
    #expect(watch.alerts(for: v, now: Date(timeIntervalSince1970: 0)).isEmpty)
    // Two hours on, so the drop is not also a fall within the hour.
    v.disk?.available = 45 * GB
    #expect(watch.alerts(for: v, now: Date(timeIntervalSince1970: 7200)).map(\.id) == ["vitals disk"])
    var small = VitalsWatch()
    v.disk = Disk(name: "Macintosh HD", total: 200 * GB, available: 35 * GB)
    #expect(small.alerts(for: v, now: Date(timeIntervalSince1970: 0)).isEmpty)
    v.disk?.available = 28 * GB
    #expect(small.alerts(for: v, now: Date(timeIntervalSince1970: 60)).map(\.id) == ["vitals disk"])
}

@Test func lowDiskWarnsTwiceADayAtMostWhileItStaysLow() {
    var watch = VitalsWatch()
    var v = Vitals()
    v.disk = Disk(name: "Macintosh HD", total: 1000 * GB, available: 40 * GB)
    let now = Date(timeIntervalSince1970: 0)
    #expect(watch.alerts(for: v, now: now).map(\.id) == ["vitals disk"])
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(11 * 3600)).isEmpty)
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(12 * 3600)).map(\.id) == ["vitals disk"])
}

@Test func lowDiskWarnsAgainAfterARecoveryButNotWhileHovering() {
    var watch = VitalsWatch()
    var v = Vitals()
    let now = Date(timeIntervalSince1970: 0)
    v.disk = Disk(name: "Macintosh HD", total: 1000 * GB, available: 45 * GB)
    #expect(watch.alerts(for: v, now: now).map(\.id) == ["vitals disk"])
    // Just over the 50 GB limit and back: still the same shortage.
    v.disk?.available = 52 * GB
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(3600)).isEmpty)
    v.disk?.available = 45 * GB
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(7200)).isEmpty)
    // Space came back, and goes again.
    v.disk?.available = 60 * GB
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(10_800)).isEmpty)
    // An hour later, so the drop is not also a fall within the hour.
    v.disk?.available = 45 * GB
    #expect(watch.alerts(for: v, now: now.addingTimeInterval(18_000)).map(\.id) == ["vitals disk"])
}

@Test func aDiskSwingingAcrossTheLimitWarnsEveryTwoHoursAtMost() {
    var watch = VitalsWatch()
    var v = Vitals()
    let start = Date(timeIntervalSince1970: 0)
    var warned: [TimeInterval] = []
    // Every 20 minutes 8 GB come and go across the 50 GB limit: past the
    // re-arm level each time, never a fall of 10 GB.
    for step in 0..<18 {
        let at = Double(step) * 1200
        v.disk = Disk(name: "Macintosh HD", total: 1000 * GB, available: step.isMultiple(of: 2) ? 47 * GB : 55 * GB)
        if !watch.alerts(for: v, now: start.addingTimeInterval(at)).isEmpty { warned.append(at) }
    }
    #expect(warned == [0, 7200, 14_400])
}

@Test func lowDiskAlertNamesWhatGrewAndOpensSpaceLens() {
    let alert = Alert(id: "vitals disk", title: "Macintosh HD is almost full", body: "40 GB left. Cleanup can free space.")
    let growers = [Grower(path: "/h/Library/Caches/ms-playwright", grew: 3 * GB), Grower(path: "/private/tmp/x", grew: 2 * GB)]
    let named = VitalsWatch.naming(growers, since: Date(timeIntervalSince1970: 0), in: alert, home: "/h")
    #expect(named.id == "vitals disk growth" && named.title == alert.title)
    #expect(named.body.hasPrefix("40 GB left. Grew most since "))
    #expect(named.body.contains("~/Library/Caches/ms-playwright +3 GB, /private/tmp/x +2 GB."))
    #expect(VitalsWatch.naming([], since: .now, in: alert, home: "/h") == alert)
    let critical = Alert(id: "vitals disk critical", title: "t", body: "b")
    #expect(VitalsWatch.naming(growers, since: .now, in: critical, home: "/h") == critical)
}

@Test func vitalLimitsFromAnOlderVersionKeepWarningAtTheSizeAlone() throws {
    let old = #"{"diskFreeGB":20,"memoryPressure":90}"#
    let limits = try JSONDecoder().decode(VitalLimits.self, from: Data(old.utf8))
    #expect(limits.diskFreeGB == 20 && limits.diskFreePercent == 0)
    #expect(limits.diskFree(total: 1000 * GB) == 20 * GB)
    let saved = try JSONDecoder().decode(VitalLimits.self, from: JSONEncoder().encode(VitalLimits()))
    #expect(saved.diskFreePercent == 5)
}

@Test func lowDiskAlertShowsFolderNamesOnOneShortLine() {
    let alert = Alert(id: "vitals disk", title: "t", body: "1 GB left.")
    let long = "/h/" + String(repeating: "a", count: 80) + "/\nfake: click here\u{7}"
    let body = VitalsWatch.naming([Grower(path: long, grew: GB)], since: .now, in: alert, home: "/h").body
    #expect(!body.contains("\n") && !body.contains("\u{7}"))
    let shown = VitalsWatch.shown("~/" + String(repeating: "a", count: 80) + "/cache")
    #expect(shown.count == 60 && shown.hasPrefix("~/aaa") && shown.hasSuffix("a/cache") && shown.contains("…"))
}
