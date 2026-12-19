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

private func age(_ url: URL, days: Double) throws {
    try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-days * 86400)], ofItemAtPath: url.path)
}

@Test func leftoversSkipAgentsOfAnotherInstalledApp() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(at: home) }
    try write(home.appendingPathComponent("Library/LaunchAgents/com.google.Chrome.helper.plist"))
    try write(home.appendingPathComponent("Library/LaunchAgents/com.google.Chrome.canary.plist"))
    try write(home.appendingPathComponent("Library/LaunchAgents/com.google.Chrome.canary.update.plist"))
    let found = Leftovers.paths(bundleID: "com.google.Chrome", name: "Chrome", home: home.path,
                                installed: ["com.google.Chrome", "com.google.Chrome.canary"])
    #expect(found.map { ($0 as NSString).lastPathComponent } == ["com.google.Chrome.helper.plist"])
}

@Test func leftoversListNothingInsideAnIgnoredChild() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(at: home) }
    let support = home.appendingPathComponent("Library/Application Support/Gone")
    try write(support.appendingPathComponent("keep/me.db"))
    try write(support.appendingPathComponent("other.db"))
    let app = InstalledApp(name: "Gone", url: home.appendingPathComponent("Gone.app"), bundleID: nil, source: .other)
    let files = Leftovers.files(of: app, home: home.path, ignoring: IgnoreList([support.appendingPathComponent("keep").path]))
    #expect(!files.contains { $0.url.lastPathComponent == "Gone" })
}

@Test func claudeTempStaysWhileNestedFilesChange() throws {
    let temp = try tempDir()
    defer { try? FileManager.default.removeItem(at: temp) }
    let busy = temp.appendingPathComponent("session-busy"), idle = temp.appendingPathComponent("session-idle")
    try write(busy.appendingPathComponent("a/b/log.txt"))
    try write(idle.appendingPathComponent("a/b/log.txt"))
    for url in [busy, idle] { try age(url, days: 3) }
    try age(idle.appendingPathComponent("a/b/log.txt"), days: 3)
    try age(idle.appendingPathComponent("a/b"), days: 3)
    try age(idle.appendingPathComponent("a"), days: 3)
    #expect(!AIClutter.untouched(busy, for: 1, now: .now, deep: true))
    #expect(AIClutter.untouched(idle, for: 1, now: .now, deep: true))
}

@Test func usedReadsAnyNonPathCharacterAsBoundary() {
    let url = URL(fileURLWithPath: "/tmp/claude-501/s1")
    for tail in ["\"", "'", "\t", "=x", " --flag", "/inner", ""] {
        #expect(AIClutter.used(url, by: ["node " + url.path + tail]))
    }
    #expect(!AIClutter.used(url, by: ["node " + url.path + "2"]))
}

@Test func dockerMaintenanceRunsThroughDockerRun() {
    let docker = Maintenance.tasks(brew: nil, docker: "/d", xcode: false).first { $0.id == "docker" }
    #expect(docker?.docker == true)
}

@Test func busyProjectBeyondTheEntryCapIsNotIdle() throws {
    let project = try tempDir()
    defer { try? FileManager.default.removeItem(at: project) }
    for i in 0...ProjectDependencies.touchedEntryCap { try write(project.appendingPathComponent("src/f\(i).txt")) }
    try age(project.appendingPathComponent("src"), days: 400)
    let touched = ProjectDependencies.lastTouched(project: project, skipping: "node_modules")
    #expect(Date.now.timeIntervalSince(touched) < 60)
}

@Test func undecodableOllamaManifestListsNoModels() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let digest = "sha256:" + String(repeating: "a", count: 64)
    try write(root.appendingPathComponent("manifests/r/library/fine/latest"), #"{"layers":[{"digest":"\#(digest)","size":5}]}"#)
    #expect(AIModels.ollama(root: root).count == 1)
    try write(root.appendingPathComponent("manifests/r/library/broken/latest"), "not json")
    #expect(AIModels.ollama(root: root).isEmpty)
}

@Test func whatNamesTheUsersFilesIsPrivate() throws {
    let folder = try tempDir()
    defer { try? FileManager.default.removeItem(at: folder) }
    func mode(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
    let sightings = folder.appendingPathComponent("sightings.json")
    try Sightings().save(to: sightings)
    #expect(try mode(sightings) == 0o600)

    let log = folder.appendingPathComponent("activity.json")
    try Data("not json".utf8).write(to: log)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path)
    _ = ActivityLog.load(from: log)
    let aside = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .first { $0.lastPathComponent.contains("broken-") })
    #expect(try mode(aside) == 0o600)
}

@Test func activityLogIsPrivateAndReplacesLinks() throws {
    let folder = try tempDir()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("deep/activity.json")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

    // What an earlier version left, readable by everyone.
    try Data("{}".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    try ActivityLog().save(to: file)
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)

    let target = folder.appendingPathComponent("target")
    try Data("mine".utf8).write(to: target)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
    try ActivityLog().save(to: file)
    #expect(try String(contentsOf: target, encoding: .utf8) == "mine")
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["activity.json"])
}

@Test func corruptActivityLogIsMovedAside() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("activity.json")
    try write(file, "{broken")
    #expect(ActivityLog.load(from: file).entries.isEmpty)
    let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    #expect(names.contains { $0.hasPrefix("activity.json.broken-") })
    #expect(!names.contains("activity.json"))
}

@Test func putBackCreatesMissingFoldersPrivately() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let binned = dir.appendingPathComponent(".Trash/a.txt")
    try write(binned)
    let original = dir.appendingPathComponent("gone/deeper/a.txt")
    let item = trashedRecord(original, at: binned)
    #expect(Trashed.putBack([item], home: dir.path).isEmpty)
    let mode = try FileManager.default.attributesOfItem(atPath: original.deletingLastPathComponent().path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
}

@Test func cloudStorageFilesAreNeverListedForRemoval() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(at: home) }
    let drive = home.appendingPathComponent("Library/CloudStorage/GoogleDrive-me")
    try write(drive.appendingPathComponent("big.bin"), String(repeating: "x", count: 50_000))
    let result = CloudDrives.downloaded(in: drive, minimum: 1)
    #expect(result.total > 0)
    #expect(result.files.isEmpty)
}

@Test func externalAppsCountAsInstalled() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("Setapp/Thing.app/Contents")
    try write(app.appendingPathComponent("Info.plist"),
              #"<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.setapp.thing</string></dict></plist>"#)
    let volumeApp = root.appendingPathComponent("Volumes/Disk/Applications/Other.app/Contents")
    try write(volumeApp.appendingPathComponent("Info.plist"),
              #"<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.disk.other</string></dict></plist>"#)
    let ids = Leftovers.externalAppIDs(setapp: root.path + "/Setapp", volumes: root.path + "/Volumes")
    #expect(ids == ["com.setapp.thing", "com.disk.other"])
}

@Test func runningCommandWithSpacesKeepsItsCache() throws {
    let folder = try tempDir()
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(folder.appendingPathComponent("My Tool/bin/run"))
    let junk = Junk(id: "x", title: "x", detail: "", path: folder.path)
    #expect(junk.inUse(commands: ["\(folder.path)/My Tool/bin/run --x"]) == ["My Tool"])
    #expect(junk.inUse(commands: ["node \(folder.path)/My Tool"]) == ["My Tool"])
}

@Test func growersOfAnUnknownPathIsEmpty() {
    let before = SpaceNode(path: "/r", size: 0, children: [SpaceNode(path: "/r/a", size: 0, children: [])])
    let after = SpaceNode(path: "/r", size: 900_000_000, children: [SpaceNode(path: "/r/a", size: 900_000_000, children: [])])
    let scan = SpaceScan(scannedAt: .now, root: after, previousAt: .now, previousRoot: before)
    #expect(!scan.growers().isEmpty)
    #expect(scan.growers(under: "/nowhere").isEmpty)
}

@Test func ollamaIgnoresDSStoreNextToManifest() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let digest = "sha256:" + String(repeating: "a", count: 64)
    try write(root.appendingPathComponent("manifests/registry.ollama.ai/library/llama/latest"),
              #"{"layers":[{"digest":"\#(digest)","size":5}]}"#)
    try write(root.appendingPathComponent("manifests/.DS_Store"), "junk")
    try write(root.appendingPathComponent("manifests/registry.ollama.ai/.DS_Store"), "junk")
    #expect(AIModels.ollama(root: root).map(\.name) == ["llama:latest"])
}

@Test func ollamaStillStopsOnBrokenManifest() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("manifests/registry.ollama.ai/library/llama/latest"), "not json")
    #expect(AIModels.ollama(root: root).isEmpty)
}

@Test func corruptActivityLogMovedAsideThenSaves() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("activity.json")
    try write(file, "{broken")
    let log = ActivityLog.load(from: file)
    #expect(!log.readOnly)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    try log.save(to: file)
    #expect(FileManager.default.fileExists(atPath: file.path))
}

@Test func unmovableCorruptActivityLogRefusesSave() throws {
    let dir = try tempDir()
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }
    let file = dir.appendingPathComponent("activity.json")
    try write(file, "{broken")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
    let log = ActivityLog.load(from: file)
    #expect(log.readOnly)
    #expect(throws: (any Error).self) { try log.save(to: file) }
    #expect((try? String(contentsOf: file, encoding: .utf8)) == "{broken")
}

@Test func deepUntouchedTreatsHugeFolderAsTouched() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    for i in 0...ProjectDependencies.touchedEntryCap {
        try write(dir.appendingPathComponent("f\(i)"))
    }
    try age(dir, days: 10)
    for i in 0...ProjectDependencies.touchedEntryCap { try age(dir.appendingPathComponent("f\(i)"), days: 10) }
    #expect(!AIClutter.untouched(dir, for: 1, now: .now, deep: true))
}

@Test func aModelTrashesOnlyWhatItStillOwnsAlone() {
    let manifest = URL(fileURLWithPath: "/m/library/llama/latest")
    let a = URL(fileURLWithPath: "/b/sha256-a"), b = URL(fileURLWithPath: "/b/sha256-b"), c = URL(fileURLWithPath: "/b/sha256-c")
    let listed = AIModel(name: "llama:latest", source: .ollama, size: 3, modified: nil, paths: [manifest, a, b])
    var shared = listed
    shared.paths = [manifest, a]
    #expect(AIModels.stillOwned(listed, in: [shared]) == [manifest, a])
    var pulledAgain = listed
    pulledAgain.paths = [manifest, c]
    #expect(AIModels.stillOwned(listed, in: [pulledAgain]) == nil)
    #expect(AIModels.stillOwned(listed, in: []) == nil)
}

@Test func ollamaPullsAndCreatesAreWrites() {
    #expect(AIModels.isOllamaWriting("/opt/homebrew/bin/ollama pull llama3"))
    #expect(AIModels.isOllamaWriting("ollama create mine -f Modelfile"))
    #expect(!AIModels.isOllamaWriting("/Applications/Ollama.app/Contents/Resources/ollama serve"))
    #expect(!AIModels.isOllamaWriting("vim notes-on-ollama pull"))
}

@Test func leftoversKeepAFolderASiblingAppShares() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(at: home) }
    try write(home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default/prefs.js"))
    try write(home.appendingPathComponent("Library/Preferences/org.mozilla.firefox.plist"))

    func names(_ found: [String]) -> [String] { found.map { ($0 as NSString).lastPathComponent } }
    #expect(names(Leftovers.paths(bundleID: "org.mozilla.firefox", name: "Firefox", home: home.path)) == ["Firefox", "org.mozilla.firefox.plist"])
    // Developer Edition keeps its profiles in Firefox's folder, by name or by id.
    #expect(names(Leftovers.paths(bundleID: "org.mozilla.firefox", name: "Firefox", home: home.path,
                                  names: ["Firefox", "Firefox Developer Edition"])) == ["org.mozilla.firefox.plist"])
    #expect(names(Leftovers.paths(bundleID: "org.mozilla.firefox", name: "Firefox", home: home.path,
                                  installed: ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition"])) == ["org.mozilla.firefox.plist"])
    // The sibling's own uninstall still finds nothing of Firefox's to take.
    #expect(Leftovers.paths(bundleID: "org.mozilla.firefoxdeveloperedition", name: "Firefox Developer Edition", home: home.path,
                            installed: ["org.mozilla.firefox"], names: ["Firefox"]).isEmpty)
}

@Test func bundledAgentsAreTheBundlesOwnLabels() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let app = dir.appendingPathComponent("Foo.app")
    let agents = app.appendingPathComponent("Contents/Library/LaunchAgents")
    func plist(_ name: String, label: String, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["Label": label], format: .xml, options: 0)
            .write(to: folder.appendingPathComponent(name))
    }
    try plist("com.foo.agent.plist", label: "com.foo.agent", in: agents)
    // Another app's label, or a plist reached through a link out of the bundle, is not the app's to stop.
    try plist("other.plist", label: "com.vendor.firewall", in: agents)
    try plist("outside.plist", label: "com.foo.outside", in: dir)
    try FileManager.default.createSymbolicLink(at: agents.appendingPathComponent("link.plist"), withDestinationURL: dir.appendingPathComponent("outside.plist"))
    try write(agents.appendingPathComponent("README"))

    #expect(Leftovers.bundledAgents(in: app, bundleID: "com.foo") == ["com.foo.agent"])
    #expect(Leftovers.bundledAgents(in: app, bundleID: nil).isEmpty)
    #expect(Leftovers.bundledAgents(in: app, bundleID: "../x").isEmpty)
}

@Test func firefoxTracesNameEveryChannel() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(at: home) }
    try write(home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default/cookies.sqlite"), String(repeating: "x", count: 9000))

    let cookies = try #require(BrowserPrivacy.find(home: home.path).first { $0.kind == BrowserPrivacy.cookies })
    #expect(cookies.bundleIDs == ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"])
}

@Test func cargoSweepKeepsEachPackagesNewestRunAndItsCompiledUnits() throws {
    let root = try tempDir()
    let build = root.appendingPathComponent("app/target/debug/build")
    try write(root.appendingPathComponent("app/Cargo.toml"))
    let run = "fingerprint/run-build-script-build-script-build"
    let units: [(String, String, Double)] = [
        ("duck/00000000000000a1", run, 30), ("duck/00000000000000a2", run, 20), ("duck/00000000000000a3", run, 2),
        ("duck/00000000000000a4", run, 1), ("duck/00000000000000a5", "fingerprint/lib-duck", 30),
        ("duck/00000000000000a6", "fingerprint/build-script-build-script-build", 30),
        ("lone/00000000000000b1", run, 40), ("duck/out", run, 50),
    ]
    for (path, file, _) in units { try write(build.appendingPathComponent(path + "/" + file)) }
    for (path, _, days) in units { try age(build.appendingPathComponent(path), days: days) }
    for name in ["plain/target", "mixed/node_modules"] {
        try write(root.appendingPathComponent(name + "/debug/build/duck/00000000000000c1/" + run))
        try write(root.appendingPathComponent(name + "/debug/build/duck/00000000000000c2/" + run))
        try age(root.appendingPathComponent(name + "/debug/build/duck/00000000000000c1"), days: 30)
    }
    try write(root.appendingPathComponent("mixed/Cargo.toml"))
    let linked = root.appendingPathComponent("linked/target/debug")
    try write(root.appendingPathComponent("linked/Cargo.toml"))
    try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linked.appendingPathComponent("build"), withDestinationURL: build)

    let found = CargoBuilds.find(roots: [root])
    #expect(found.map(\.project.lastPathComponent) == ["app"])
    #expect(Set(found.first?.folders.map(\.lastPathComponent) ?? []) == ["00000000000000a1", "00000000000000a2"])
    #expect((found.first?.size ?? 0) > 0)

    #expect(CargoBuilds.building(["/bin/zsh -l", "/Users/x/.cargo/bin/cargo build --release"]))
    #expect(CargoBuilds.building(["rustc --crate-name app src/main.rs"]))
    #expect(!CargoBuilds.building(["/usr/bin/vim Cargo.toml", "/opt/homebrew/bin/cargo-watch -x check"]))
}

@Test func removalRefusesTheFoldersEverythingLivesIn() throws {
    let home = "/Users/someone"
    for path in ["/", "/Users", "/Users/someone", "/Users/other", "/Volumes/Disk", "/Applications", "/Library/Caches",
                 "/System/Library/Fonts/a.ttf", "/usr/bin/true", "/opt/homebrew", "relative/path",
                 home + "/Documents", home + "/Developer", home + "/Library", home + "/Library/Caches",
                 home + "/Library/Application Support", home + "/Documents/../Desktop", home + "/./Documents",
                 home + "/documents", home + "/LIBRARY/caches", "/system/x/y", "/usr/local", home + "/.ssh",
                 home + "/Pictures/Photos Library.photoslibrary", home + "/Library/Mobile Documents/com~apple~CloudDocs",
                 "/opt/homebrew/Cellar", "/.vol/1/2"] {
        #expect(Removal.isProtected(path, home: home), "\(path)")
    }
    for path in ["/Applications/Some.app", "/usr/local/bin/tool", "/Library/LaunchDaemons/a.plist", "/private/tmp/claude/x",
                 home + "/.npm", home + "/Library/Caches/com.some.app", home + "/Documents/old.zip",
                 home + "/Developer/project/target", home + "/Applications/Some.app", "/Volumes/Disk/file",
                 home + "/Library/Developer/Xcode", home + "/.ssh/known_hosts.old", "/opt/homebrew/Cellar/old/1.0"] {
        #expect(!Removal.isProtected(path, home: home), "\(path)")
    }
    #expect(Removal.isProtected(home + "/Documents", home: home + "/"))
}

@Test func removalFollowsALinkedParentToAProtectedFolder() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let home = root.appendingPathComponent("home")
    let caches = home.appendingPathComponent("Library/Caches")
    try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
    let link = home.appendingPathComponent(".tool")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.appendingPathComponent("Library"))
    defer { try? FileManager.default.removeItem(at: root) }

    #expect(Removal.isProtected(link.appendingPathComponent("Caches").path, home: home.path))
    #expect(!Removal.isProtected(link.path, home: home.path))
    #expect(!Removal.isProtected(caches.appendingPathComponent("com.some.app").path, home: home.path))

    let kept = Removal.delete([caches, link.appendingPathComponent("Caches")], home: home.path)
    #expect(kept.failures.map(\.reason) == [.protected, .protected])
    #expect(FileManager.default.fileExists(atPath: caches.path))
}

/// Ages the folder and everything in it, as a run that ended days ago leaves it.
private func ageAll(_ folder: URL, days: Double = 2) throws {
    let inside = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    for url in inside + [folder] { try age(url, days: days) }
}

private func nobodyUses(_ path: String) -> Bool { false }

@Test func tempFolderIsListedOnlyWhenNothingInsideChangedForADay() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("done/shots/before.png"))
    try write(root.appendingPathComponent("busy/build/out/deep.log"))
    try ageAll(root.appendingPathComponent("done"))
    try ageAll(root.appendingPathComponent("busy"))
    // A run still writing deep inside leaves the folder's own date alone.
    try write(root.appendingPathComponent("busy/build/out/deep.log"), "new")
    let found = TempFolders.scratch(root: root.path, inUse: nobodyUses)
    #expect(found.map(\.name) == ["done"])
    #expect(found[0].size > 0)
}

@Test func tempFolderHoldingAGitRepositoryIsNeverListed() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("repo/app/.git/HEAD"))
    try write(root.appendingPathComponent("worktree/app/.git"), "gitdir: /elsewhere")
    try write(root.appendingPathComponent("export/node_modules/pkg/.git/HEAD"))
    try write(root.appendingPathComponent("scoped/node_modules/@org/pkg/.git/HEAD"))
    try write(root.appendingPathComponent("vendored/node_modules/pkg/src/app/.git/HEAD"))
    try write(root.appendingPathComponent("bare/node_modules/@org/.git/HEAD"))
    for name in ["repo", "worktree", "export", "scoped", "vendored", "bare"] { try ageAll(root.appendingPathComponent(name)) }
    #expect(TempFolders.scratch(root: root.path, inUse: nobodyUses).map(\.name).sorted() == ["export", "scoped"])
}

@Test func tempFolderInUseOrHoldingAPipeIsNotListed() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("served/index.html"))
    try FileManager.default.createDirectory(at: root.appendingPathComponent("db"), withIntermediateDirectories: true)
    #expect(mkfifo(root.appendingPathComponent("db/.s.PGSQL.5432").path, 0o600) == 0)
    for name in ["served", "db"] { try ageAll(root.appendingPathComponent(name)) }
    let served = root.appendingPathComponent("served").path
    #expect(TempFolders.scratch(root: root.path, inUse: { $0 == served }).isEmpty)
}

@Test func tempFoldersSkipClaudesOwnLinksAndOtherNames() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["claude", "claude-501", "cc-daemon-501", "go-build123", "scratch", "caf\u{e9}", "back\\slash", "tab\tname"] {
        try write(root.appendingPathComponent(name + "/f"))
        try ageAll(root.appendingPathComponent(name))
    }
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("link").path, withDestinationPath: root.appendingPathComponent("scratch").path)
    #expect(TempFolders.scratch(root: root.path, inUse: nobodyUses).map(\.name).sorted() == ["go-build123", "scratch"])
    #expect(TempFolders.goBuild(root: root.path + "/", inUse: nobodyUses).map(\.name) == ["go-build123"])
}

@Test func tempFolderUseIsReadFromLsofAndPsInEitherSpelling() {
    let lsof = "p12\nfcwd\nn/private/tmp/served/app\np13\nftxt\nn/private/var/folders/x/T/go-build1/b001/exe/main\n"
    let inUse = TempFolders.inUse(lsof: lsof, commands: ["node /tmp/dev/server.js --port 3000"])
    #expect(inUse("/private/tmp/served"))
    #expect(inUse("/var/folders/x/T/go-build1"))
    #expect(inUse("/private/tmp/dev"))
    #expect(!inUse("/private/tmp/serv"))
    #expect(!inUse("/private/tmp/de"))
    #expect(!inUse("/private/tmp/idle"))
}

@Test func listingIsTrustedOnlyFromACompleteRun() {
    let out = Data("p1\nn/private/tmp/x\n".utf8)
    #expect(TempFolders.listing(CommandResult(status: 0, stdout: out), accepting: [0, 1]) != nil)
    #expect(TempFolders.listing(CommandResult(status: 1, stdout: out), accepting: [0, 1]) != nil)
    #expect(TempFolders.listing(CommandResult(status: 1, stdout: out), accepting: [0]) == nil)
    #expect(TempFolders.listing(CommandResult(status: 2, stdout: out), accepting: [0, 1]) == nil)
    // SIGHUP's number is 1 too: a killed lsof may have stopped halfway.
    #expect(TempFolders.listing(CommandResult(status: 1, stdout: out, exited: false), accepting: [0, 1]) == nil)
    #expect(TempFolders.listing(CommandResult(status: 0), accepting: [0, 1]) == nil)
    #expect(TempFolders.listing(nil, accepting: [0, 1]) == nil)
}

@Test func processRunnerSaysWhenASignalEndedTheRun() async throws {
    let killed = try await ProcessRunner(timeout: 10).run("/bin/sh", ["-c", "kill -HUP $$"], env: [:])
    #expect(!killed.exited)
    #expect(try await ProcessRunner(timeout: 10).run("/bin/sh", ["-c", "exit 1"], env: [:]).exited)
}
