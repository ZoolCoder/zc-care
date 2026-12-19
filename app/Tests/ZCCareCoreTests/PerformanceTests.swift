import Foundation
import os
import Testing
@testable import ZCCareCore

private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-perf-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ url: URL, bytes: Int) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }).write(to: url)
}

private func allocated(_ url: URL) -> Int64 {
    Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
}

/// How FileManager counted before the walker: every entry it lists, each
/// name of a hard-linked file once, links not followed.
private func enumeratorTotal(_ url: URL) -> Int64 {
    let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
    return (files?.allObjects as? [URL] ?? []).reduce(0) { $0 + allocated($1) }
}

// MARK: Walker

@Test func walkerCountsATreeAsFileManagerDidWithoutFollowingLinks() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appendingPathComponent("tree")
    let a = folder.appendingPathComponent("a.bin"), b = folder.appendingPathComponent("deep/er/b.bin")
    let outside = root.appendingPathComponent("outside.bin")
    try write(a, bytes: 10_000)
    try write(b, bytes: 70_000)
    try write(outside, bytes: 500_000)
    try FileManager.default.linkItem(at: a, to: folder.appendingPathComponent("deep/hard.bin"))
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("file-link"), withDestinationURL: outside)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("folder-link"), withDestinationURL: root)

    let result = DiskWalk.measure(folder.path)
    #expect(result.complete)
    #expect(result.allocated == enumeratorTotal(folder))
    // Both names of the hard link count; nothing a link leads to does.
    #expect(result.allocated >= 2 * allocated(a) + allocated(b))
    #expect(result.allocated < allocated(outside))
    #expect(DiskUsage.allocated(folder) == result.allocated)
}

@Test func walkerMeasuresASingleFileAndCallsAMissingOneIncomplete() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("one.bin")
    try write(file, bytes: 30_000)
    #expect(DiskWalk.measure(file.path) == DiskWalk.Result(allocated: allocated(file), complete: true))
    #expect(DiskWalk.measure(root.appendingPathComponent("gone").path) == DiskWalk.Result(allocated: 0, complete: false))
}

@Test func walkerCallsAFolderItCannotReadIncomplete() throws {
    let root = try tempDir()
    let locked = root.appendingPathComponent("locked")
    defer {
        chmod(locked.path, 0o755)
        try? FileManager.default.removeItem(at: root)
    }
    try write(root.appendingPathComponent("open.bin"), bytes: 20_000)
    try write(locked.appendingPathComponent("hidden.bin"), bytes: 20_000)
    #expect(chmod(locked.path, 0) == 0)

    let result = DiskWalk.measure(root.path)
    #expect(!result.complete)
    #expect(result.allocated == allocated(root.appendingPathComponent("open.bin")))
}

@Test func walkerTellsKindsAndStopsWhenTheVisitorSaysSo() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("sub/f.bin"), bytes: 100)
    #expect(mkfifo(root.appendingPathComponent("sub/pipe").path, 0o600) == 0)
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("link").path, withDestinationPath: "sub")

    var kinds: [String: DiskWalk.Kind] = [:]
    #expect(DiskWalk.walk(root.path) { kinds[String($0.path.dropFirst(root.path.count))] = $0.kind; return true }.complete)
    #expect(kinds == ["/sub": .folder, "/sub/f.bin": .file, "/sub/pipe": .pipe, "/link": .link])

    var seen = 0
    #expect(!DiskWalk.walk(root.path) { _ in seen += 1; return false }.complete)
    #expect(seen == 1)
}

@Test func walkerStopsIncompleteOnceItsTaskIsCancelled() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("a/f.bin"), bytes: 100)
    let task = Task.detached { () -> DiskWalk.Result in
        while !Task.isCancelled { await Task.yield() }
        return DiskWalk.measure(root.path)
    }
    task.cancel()
    #expect(await !task.value.complete)
}

// MARK: Concurrency

/// Counts how many run at once.
private final class Gauge: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (now: 0, most: 0))

    func during<T>(_ work: () -> T) -> T {
        state.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
        defer { state.withLock { $0.now -= 1 } }
        return work()
    }

    var most: Int { state.withLock { $0.most } }
}

@Test func walksRunAtMostTheirWidthAtOnce() async {
    let gauge = Gauge()
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<(Walks.width * 3) {
            group.addTask { await Walks.run { gauge.during { _ = usleep(20_000) } } }
        }
    }
    #expect(gauge.most <= Walks.width)
    #expect(gauge.most > 1)
}

@Test func parallelMapKeepsOrderWithinItsWidth() {
    let gauge = Gauge()
    let out = parallelMap(Array(0..<24), width: 3) { n in gauge.during { usleep(5_000); return n * 2 } }
    #expect(out == (0..<24).map { $0 * 2 })
    #expect(gauge.most <= 3)
    #expect(gauge.most > 1)
}

@Test func cancellingTheWaitingTaskReachesWorkOnOtherThreads() async {
    let walk = Task {
        await Walks.run { () -> Bool in
            let deadline = Date.now.addingTimeInterval(5)
            while !Cancellation.requested, Date.now < deadline { usleep(1_000) }
            return Cancellation.requested
        }
    }
    walk.cancel()
    #expect(await walk.value)

    let mapped = Task.detached { () -> [Int?] in
        while !Task.isCancelled { await Task.yield() }
        return parallelMap([1, 2, 3]) { $0 }
    }
    mapped.cancel()
    #expect(await mapped.value == [nil, nil, nil])
}

// MARK: Dependency sizes

private func project(_ root: URL, marker: String? = ".package-lock.json") throws -> URL {
    let folder = root.appendingPathComponent("app/node_modules")
    try write(folder.appendingPathComponent("pkg/index.js"), bytes: 40_000)
    if let marker { try write(folder.appendingPathComponent(marker), bytes: 100) }
    return folder
}

@Test func keptDependencySizeHoldsUntilAnInstallMovesTheMarker() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try project(root)
    let real = DiskUsage.allocated(folder)

    let (first, entry) = DependencySizes().size(of: folder)
    #expect(first == real)
    var kept = DependencySizes()
    kept.entries[folder.path] = entry.map { var e = $0; e.size = 1; return e }
    #expect(kept.size(of: folder).0 == 1)

    let marker = folder.appendingPathComponent(".package-lock.json")
    try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: marker.path)
    #expect(kept.size(of: folder).0 == real)
}

@Test func keptDependencySizeGoesWhenTheFolderChanges() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try project(root)
    var kept = DependencySizes()
    kept.entries[folder.path] = DependencySizes().size(of: folder).1.map { var e = $0; e.size = 1; return e }
    try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: folder.path)
    #expect(kept.size(of: folder).0 == DiskUsage.allocated(folder))
}

@Test func dependencyFolderWithoutAMarkerIsAlwaysRead() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try project(root, marker: nil)
    let (size, entry) = DependencySizes().size(of: folder)
    #expect(size == DiskUsage.allocated(folder))
    #expect(entry == nil)
}

@Test func dependencyScanKeepsSizesInAPrivateFileAndSurvivesAGarbledOne() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try project(root)
    let cache = root.appendingPathComponent("cache/sizes.json")
    try write(cache, bytes: 64)

    let first = ProjectDependencies.all(roots: [root], cache: cache)
    #expect(first.map(\.size) == [DiskUsage.allocated(folder)])
    #expect((try FileManager.default.attributesOfItem(atPath: cache.path)[.posixPermissions] as? Int) == 0o600)
    var kept = DependencySizes.load(from: cache)
    // Kept under the path the walk spelled, which may start with /private.
    let key = try #require(kept.entries.keys.first)
    #expect(kept.entries.count == 1 && key.hasSuffix("/app/node_modules"))

    // A size kept from the last scan shows again while the install stands.
    kept.entries[key]?.size = 7
    try kept.save(to: cache)
    #expect(ProjectDependencies.all(roots: [root], cache: cache).map(\.size) == [7])
}

// MARK: Put Back

@Test func putBackRescansOnlyWhereTheItemsCameFrom() {
    #expect(ActivityEntry.Kind.developer.rescans == [.developer])
    #expect(ActivityEntry.Kind.junk.rescans == [.junk])
    #expect(ActivityEntry.Kind.ai.rescans == [.ai, .junk])
    #expect(ActivityEntry.Kind.files.rescans == [.files, .cleanup])
    #expect(ActivityEntry.Kind.apps.rescans == [.apps])
    #expect(ActivityEntry.Kind.cloud.rescans.isEmpty)
    #expect(ActivityEntry.Kind.allCases.allSatisfy { !$0.rescans.contains(.developer) || $0 == .developer })
}

// MARK: Cleanup

@Test func clearedCountsWhatMovedAndWhatAFailureLost() {
    let folder = URL(fileURLWithPath: "/cache")
    let a = folder.appendingPathComponent("a"), b = folder.appendingPathComponent("b")
    let stuck = folder.appendingPathComponent("stuck"), vanished = folder.appendingPathComponent("vanished")
    var removal = Removal()
    removal.trashed = [a, b].map { Trashed(original: $0, inTrash: URL(fileURLWithPath: "/t/" + $0.lastPathComponent), identity: nil) }
    removal.failures = [Removal.Failure(name: "stuck", reason: .inUse)]
    let measured = [(a, Int64(100)), (b, Int64(200)), (stuck, Int64(500)), (vanished, Int64(50))]

    let trashed = Cleared(measured: measured, removal: removal, permanently: false) { $0 == stuck ? 300 : 0 }
    #expect(trashed.freed == 100 + 200 + (500 - 300))
    #expect(trashed.left == 300)

    var deleted = removal
    deleted.trashed = []
    let gone = Cleared(measured: measured, removal: deleted, permanently: true) { $0 == stuck ? 500 : 0 }
    #expect(gone.freed == 100 + 200 + 50)
    #expect(gone.left == 500)
}

@Test func clearingMeasuresEachEntryOnceAndFreesWhatWent() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("a/x.bin"), bytes: 50_000)
    try write(root.appendingPathComponent("b.bin"), bytes: 10_000)
    try write(root.appendingPathComponent("kept/y.bin"), bytes: 10_000)
    let spot = Junk(id: "t", title: "T", detail: "", path: root.path, keep: ["kept"])
    let before = spot.size()
    let bin = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-trash")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: bin) }

    // To a stand-in for the Trash, so the run leaves the user's alone.
    var measured: [String] = []
    let cleared = spot.clear(permanently: false, measure: { url in
        measured.append(url.lastPathComponent)
        return DiskUsage.allocated(url)
    }) { urls, permanently in
        #expect(!permanently)
        var removal = Removal()
        removal.trashed = urls.compactMap { url in
            let binned = bin.appendingPathComponent(url.lastPathComponent)
            return (try? FileManager.default.moveItem(at: url, to: binned)).map { Trashed(original: url, inTrash: binned, identity: nil) }
        }
        return removal
    }
    #expect(measured.sorted() == ["a", "b.bin"])
    #expect(cleared.freed == before)
    #expect(cleared.left == 0)
    #expect(spot.size() == 0)

    try write(root.appendingPathComponent("c.bin"), bytes: 10_000)
    let gone = spot.clear(permanently: true)
    #expect(gone.freed > 0 && spot.size() == 0)
}

// MARK: Shared copies

@Test func copiesSharingTheirFirstBlockAreNotRead() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = root.appendingPathComponent("a"), clone = root.appendingPathComponent("clone"), copy = root.appendingPathComponent("copy")
    try write(a, bytes: 40_000)
    #expect(clonefile(a.path, clone.path, 0) == 0)
    // Written out, not copied: a copy on APFS is itself a clone.
    try Data(contentsOf: a).write(to: copy)
    let file = { (url: URL) in CloneFile(path: url.path, stamp: []) }

    // The clone drops out with its source, which stays the source; the
    // separate copy is read.
    let read = CloneDedupe.unread([a, clone, copy].map(file))
    #expect(read.files.map(\.path) == [a.path, copy.path])
    #expect(read.source?.path == a.path)
    // All sharing one block: nothing to free, nothing to read.
    #expect(CloneDedupe.unread([a, clone].map(file)).files.isEmpty)
}

@Test func copiesGatherOntoTheBiggestSharedSetAndStaySettled() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let later = Date.now.addingTimeInterval(3600)
    func file(_ project: String) -> URL { root.appendingPathComponent("\(project)/node_modules/pkg/index.js") }
    func project(_ path: String) -> String { URL(fileURLWithPath: path).pathComponents.suffix(4).first ?? "" }
    // Three clones of one file, and two written copies whose paths sort first.
    try write(file("m1"), bytes: 40_000)
    let data = try Data(contentsOf: file("m1"))
    for name in ["m2", "m3", "a", "b"] {
        try FileManager.default.createDirectory(at: file(name).deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    #expect(clonefile(file("m1").path, file("m2").path, 0) == 0)
    #expect(clonefile(file("m1").path, file("m3").path, 0) == 0)
    try data.write(to: file("a"))
    try data.write(to: file("b"))

    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.groups.count == 1)
    let files = try #require(scan.groups.first?.files)
    #expect(["m1", "m2", "m3"].contains(project(files[0].path)))
    #expect(files.dropFirst().map { project($0.path) } == ["a", "b"])
    #expect(CloneDedupe.share(scan, roots: [root], now: later).replaced == 2)
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
}

@Test func aWalkWithinALimitGivesItsValueWhenItFinishes() async {
    #expect(await Walks.run(within: .seconds(5)) { 42 } == 42)
    // Work that finds nothing is not work that was given up on.
    let found = await Walks.run(within: .seconds(5)) { nil as Int? }
    #expect(found == .some(nil))
}

@Test func aWalkWithinALimitStopsWaitingForWorkThatNeverReturns() async {
    let release = OSAllocatedUnfairLock(initialState: false)
    let sawCancel = OSAllocatedUnfairLock(initialState: false)
    // Ignores cancellation, as a listing stuck in the kernel would.
    let value = await Walks.run(within: .milliseconds(100)) { () -> Int in
        while !release.withLock({ $0 }) {
            if Cancellation.requested { sawCancel.withLock { $0 = true } }
            usleep(1_000)
        }
        return 1
    }
    #expect(value == nil)
    let deadline = Date.now.addingTimeInterval(5)
    while !sawCancel.withLock({ $0 }), Date.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(sawCancel.withLock { $0 })
    release.withLock { $0 = true }
}

@Test func cancellingAWalkWithinALimitStopsWaitingAndCancelsTheWork() async {
    let sawCancel = OSAllocatedUnfairLock(initialState: false)
    let walk = Task {
        await Walks.run(within: .seconds(30)) { () -> Int in
            let deadline = Date.now.addingTimeInterval(5)
            while !Cancellation.requested, Date.now < deadline { usleep(1_000) }
            sawCancel.withLock { $0 = Cancellation.requested }
            return 1
        }
    }
    try? await Task.sleep(for: .milliseconds(50))
    walk.cancel()
    #expect(await walk.value == nil)
    let deadline = Date.now.addingTimeInterval(5)
    while !sawCancel.withLock({ $0 }), Date.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(sawCancel.withLock { $0 })
}
