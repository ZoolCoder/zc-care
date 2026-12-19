import Foundation
import Testing
@testable import ZCCareCore

private func tempDir() throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-housekeeping-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.path
}

private func folder(_ path: String) throws {
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
}

private func file(_ path: String) throws {
    try folder((path as NSString).deletingLastPathComponent)
    try Data("x".utf8).write(to: URL(fileURLWithPath: path))
}

private let separator = String(repeating: "-", count: 80)

private func bundleRecord(_ path: String, id: String?, hex: String = "0x645c") -> String {
    """
    \(separator)
    bundle id:                  Test (0x1)
    container:                  / (0x4)
    path:                       \(path) (\(hex))
    directory:                  /Applications
    \(id.map { "identifier:                 \($0)" } ?? "")
        CFBundleIdentifier = "nested.not.read";
    """
}

// MARK: Dump

@Test func dumpReadsPathAndIdentifierOfEachBundle() {
    let dump = "Checking data integrity......done.\n"
        + bundleRecord("/Applications/CleanMyMac_5.app", id: "com.macpaw.CleanMyMac5") + "\n"
        + bundleRecord("/Users/me/Developer/My App/build/Runner.app", id: "com.example.runner", hex: "0x30A8") + "\n"
        + bundleRecord("/Users/me/repo/containerd.service", id: nil) + "\n"
        + "\(separator)\ncontainer id:               Installer (0x5230)\npath:                       /Volumes/Installer (0x5230)\n"
        + "\(separator)\nplugin id:                  Ext (0x10)\npath:                       /Applications/A.app/Contents/PlugIns/E.appex (0x10)\n"
    let records = LaunchServices.records(dump: dump)
    #expect(records == [
        .init(path: "/Applications/CleanMyMac_5.app", identifier: "com.macpaw.CleanMyMac5"),
        .init(path: "/Users/me/Developer/My App/build/Runner.app", identifier: "com.example.runner"),
        .init(path: "/Users/me/repo/containerd.service", identifier: nil),
    ])
}

@Test func dumpReadsAPathWithANewlineInIt() {
    let dump = "\(separator)\nbundle id:                  Odd (0x2)\npath:                       /Users/me/Odd\nName (0x99).app (0x7a)\n"
        + "directory:                  /Users/me\nidentifier:                 com.example.odd\n"
    #expect(LaunchServices.records(dump: dump) == [.init(path: "/Users/me/Odd\nName (0x99).app", identifier: "com.example.odd")])
}

@Test func dumpDropsAPathWithoutItsHexID() {
    let dump = "\(separator)\nbundle id:                  Cut (0x2)\npath:                       /Users/me/Cut.app\n"
        + "directory:                  /Users/me (0x5)\nidentifier:                 com.example.cut\n"
    #expect(LaunchServices.records(dump: dump).isEmpty)
}

// MARK: Junk

@Test func junkTakesWhatIsGoneOrLeftByBuildsCachesAndTheTrash() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let installed = home + "/Applications/Fine.app"
    let flutter = home + "/Developer/app/build/ios/Debug-iphonesimulator/Runner.app"
    let derived = home + "/Library/Developer/Xcode/DerivedData/X-abc/Build/Products/Debug/X.app"
    let noindex = home + "/Developer/Index.noindex/Y.app"
    let puppeteer = home + "/.cache/puppeteer/chrome/Google Chrome for Testing.app"
    let sparkle = home + "/Library/Caches/com.example.app/org.sparkle-project.Sparkle/Launcher/a1/Updater.app"
    let trashed = home + "/.Trash/Sourcetree.app.1792027617"
    let appleInCache = home + "/Library/Caches/com.apple.helper/Helper.app"
    let installedInBuild = home + "/Applications/build/Tool.app"
    for path in [installed, flutter, derived, noindex, puppeteer, sparkle, trashed, appleInCache, installedInBuild] { try folder(path) }
    let gone = home + "/Applications/Gone.app"
    // On a disk not plugged in: it may come back.
    let unmounted = "/Volumes/zccare-not-mounted-\(UUID().uuidString)/App.app"
    let runTogether = home + "/Applications/Gone.app\n/Applications/Other.app"
    let steppingBack = home + "/Developer/../Applications/Fine.app"
    let system = "/System/zccare-not-there/App.app"
    let records: [LaunchServices.Record] = [
        .init(path: installed, identifier: "com.example.fine"),
        .init(path: gone, identifier: "com.example.gone"),
        .init(path: gone, identifier: "com.example.gone"),
        .init(path: unmounted, identifier: "com.example.dmg"),
        .init(path: system, identifier: "com.apple.gone"),
        .init(path: flutter, identifier: "com.example.runner"),
        .init(path: derived, identifier: "com.example.x"),
        .init(path: noindex, identifier: "com.example.y"),
        .init(path: puppeteer, identifier: "com.google.chrome.for.testing"),
        .init(path: sparkle, identifier: "org.sparkle-project.Sparkle.Updater"),
        .init(path: trashed, identifier: "com.torusknot.SourceTreeNotMAS"),
        .init(path: appleInCache, identifier: "com.apple.helper"),
        .init(path: installedInBuild, identifier: "com.example.tool"),
        .init(path: runTogether, identifier: "com.example.odd"),
        .init(path: steppingBack, identifier: "com.example.fine"),
    ]
    #expect(LaunchServices.junk(records, home: home) == [gone, flutter, derived, noindex, puppeteer, sparkle, trashed])
    #expect(!LaunchServices.isBuildOutput("/Applications/build/Tool.app") && !LaunchServices.isBuildOutput("/build/Tool.app"))
}

@Test func junkKeepsOnlyTheNewestClaudeCodeVersion() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let root = LaunchServices.claudeCodeFolder(home)
    let paths = ["2.1.9", "2.1.10", "2.0.77"].map { root + $0 + "/claude.app" }
    for path in paths { try folder(path) }
    let gone = root + "2.2.0/claude.app"
    let records = (paths + [gone]).map { LaunchServices.Record(path: $0, identifier: "com.anthropic.claude-code") }
    #expect(LaunchServices.junk(records, home: home) == [paths[0], paths[2], gone])
}

@Test func junkTakesServiceFilesButNotServicesBundles() throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let unit = home + "/Developer/infra/systemd/app.service"
    let bundle = home + "/Library/Services/Real.service"
    try file(unit)
    try folder(bundle)
    let records = [LaunchServices.Record(path: unit, identifier: nil), .init(path: bundle, identifier: "com.example.real")]
    #expect(LaunchServices.junk(records, home: home) == [unit])
}

private final class LSRecorder: Runner, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var recorded: [[String]] { lock.withLock { calls } }
    private let dump: CommandResult

    init(dump: CommandResult) { self.dump = dump }

    func run(_ executable: String, _ args: [String], env: [String: String]) async throws -> CommandResult {
        lock.withLock { calls.append(args) }
        return args == ["-dump"] ? dump : CommandResult(status: 0)
    }
}

@Test func unregisterJunkPassesEachPathAsOneArgument() async throws {
    let home = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: home) }
    let kept = home + "/Applications/Kept App.app"
    try folder(kept)
    let gone = home + "/.Trash/Old App.app"
    let dump = bundleRecord(kept, id: "com.example.kept") + "\n" + bundleRecord(gone, id: "com.example.old") + "\n"
    let recorder = LSRecorder(dump: CommandResult(status: 0, stdout: Data(dump.utf8)))
    let paths = try await LaunchServices.unregisterJunk(home: home, env: [:], runner: recorder)
    #expect(paths == [gone])
    #expect(recorder.recorded == [["-dump"], ["-u", gone]])

    let failing = LSRecorder(dump: CommandResult(status: 1, stderr: "no"))
    #expect(try await LaunchServices.unregisterJunk(home: home, env: [:], runner: failing).isEmpty)
    #expect(failing.recorded == [["-dump"]])
}

@Test func launchServicesTaskUnregistersJunkBeforeItsSteps() throws {
    let task = try #require(Maintenance.tasks(brew: nil, docker: nil, xcode: false).first { $0.id == "launchservices" })
    #expect(task.unregistersJunk)
    #expect(task.unattended && !task.admin)
    #expect(task.steps.first == [Maintenance.lsregister, "-gc"])
}

// MARK: Duplicate apps

private func copy(_ path: String, _ version: String?, running: Bool = false, modified: TimeInterval = 0) -> AppCopy {
    AppCopy(url: URL(fileURLWithPath: path), bundleID: "com.example.app", version: version,
            modified: Date(timeIntervalSince1970: modified), running: running)
}

@Test func copiesKeepTheHighestVersion() {
    let old = copy("/Applications/CleanMyMac.app", "5.7.1", modified: 200)
    let new = copy("/Applications/CleanMyMac_5.app", "5.7.10", modified: 100)
    let groups = DuplicateApps.group([old, new])
    #expect(groups.count == 1)
    #expect(groups[0].keep == new)
    #expect(groups[0].others == [old])
}

@Test func aPreReleaseRanksBelowItsRelease() {
    for pre in ["2.0-beta", "2.0b1", "2.0rc2", "2.0 RC 1", "2.0a"] {
        #expect(DuplicateApps.compareVersions(pre, "2.0") == .orderedAscending, "\(pre)")
        #expect(DuplicateApps.compareVersions(pre, "1.9") == .orderedDescending, "\(pre)")
    }
    #expect(DuplicateApps.compareVersions("2.0b2", "2.0b10") == .orderedAscending)
    #expect(DuplicateApps.compareVersions("2.0 build 5", "2.0") == .orderedDescending)
    let beta = copy("/Applications/A Beta.app", "2.0-beta", modified: 300)
    let release = copy("/Applications/A.app", "2.0", modified: 100)
    #expect(DuplicateApps.group([beta, release])[0].keep == release)
}

@Test func copiesOnTheSameVersionKeepTheRunningThenTheNewest() {
    let older = copy("/Applications/A.app", "1.0", modified: 100)
    let newer = copy("/Applications/Utilities/A.app", "1.0", modified: 300)
    let running = copy("/Users/me/Applications/A.app", "1.0", running: true, modified: 50)
    #expect(DuplicateApps.group([older, newer, running])[0].copies == [running, newer, older])
    #expect(DuplicateApps.group([older, newer])[0].copies == [newer, older])
}

@Test func anAppInstalledOnceIsNoCopy() {
    var other = copy("/Applications/B.app", "1.0")
    other.bundleID = "com.example.other"
    #expect(DuplicateApps.group([copy("/Applications/A.app", "1.0"), other]).isEmpty)
}

@Test func findLooksOneFolderDownAndSkipsLinksAndApple() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: root) }
    func app(_ path: String, id: String, version: String) throws {
        try folder(path + "/Contents")
        let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version]
        try info.write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
    }
    let system = root + "/Applications", user = root + "/home/Applications"
    try app(system + "/Tool.app", id: "com.example.tool", version: "1.2")
    try app(system + "/Utilities/Tool.app", id: "com.example.tool", version: "1.10")
    try app(user + "/Tool.app", id: "com.example.tool", version: "1.0")
    try app(system + "/Deep/Deeper/Tool.app", id: "com.example.tool", version: "9.0")
    try app(system + "/Safari.app", id: "com.apple.Safari", version: "1")
    try app(user + "/Safari.app", id: "com.apple.Safari", version: "2")
    try app(system + "/Solo.app", id: "com.example.solo", version: "1")
    try FileManager.default.createSymbolicLink(atPath: user + "/Solo.app", withDestinationPath: system + "/Solo.app")
    let running = Set([URL(fileURLWithPath: user + "/Tool.app").standardizedFileURL.path])
    let groups = DuplicateApps.find(in: [system, user], running: running)
    #expect(groups.map(\.id) == ["com.example.tool"])
    #expect(groups[0].copies.map(\.id) == [system + "/Utilities/Tool.app", system + "/Tool.app", user + "/Tool.app"])
    #expect(groups[0].copies.map(\.running) == [false, false, true])
    #expect(groups[0].copies.allSatisfy { $0.size > 0 })
}
