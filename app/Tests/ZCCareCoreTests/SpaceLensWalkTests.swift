import Foundation
import os
import Testing
@testable import ZCCareCore

private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-lens-\(UUID().uuidString)")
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

private func sizes(_ root: URL, width: Int = 4) -> DiskWalk.FolderSizes? {
    DiskWalk.folderSizes(root.path, depth: 3, skipping: LargeFiles.appLibraries, width: width)
}

@Test func folderSizesRollDeepFilesUpAndCountAHardLinkOnce() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let one = root.appendingPathComponent("a/one.bin"), deep = root.appendingPathComponent("a/x/y/z/deep.bin")
    try write(one, bytes: 64_000)
    try write(deep, bytes: 32_000)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("b"), withIntermediateDirectories: true)
    try FileManager.default.linkItem(at: one, to: root.appendingPathComponent("b/link.bin"))
    try FileManager.default.linkItem(at: one, to: root.appendingPathComponent("a/x/again.bin"))

    for width in [1, 4] {
        let measured = try #require(sizes(root, width: width))
        let path = { (rest: String) in root.path + rest }
        #expect(measured.sizes[root.path] == allocated(one) + allocated(deep))
        // The hard link counts in the first of its folders by path.
        #expect(measured.sizes[path("/a")] == allocated(one) + allocated(deep))
        #expect(measured.sizes[path("/a/x")] == allocated(deep))
        #expect(measured.sizes[path("/b")] == 0)
        // Below three folders down, files count toward the folder shown.
        #expect(measured.sizes[path("/a/x/y")] == allocated(deep))
        #expect(measured.sizes[path("/a/x/y/z")] == nil)
        #expect(measured.unread.isEmpty)
    }
}

@Test func folderSizesFollowNoLinkAndSkipMediaLibraries() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let tree = root.appendingPathComponent("tree"), outside = root.appendingPathComponent("outside/big.bin")
    try write(outside, bytes: 500_000)
    try write(tree.appendingPathComponent("Photos Library.photoslibrary/originals/p.bin"), bytes: 500_000)
    try write(tree.appendingPathComponent("small.bin"), bytes: 1_000)
    try FileManager.default.createSymbolicLink(at: tree.appendingPathComponent("folder-link"),
                                               withDestinationURL: outside.deletingLastPathComponent())
    try FileManager.default.createSymbolicLink(at: tree.appendingPathComponent("file-link"), withDestinationURL: outside)

    let measured = try #require(sizes(tree))
    #expect(measured.sizes[tree.path]! < allocated(outside))
    #expect(measured.sizes[tree.path + "/folder-link"] == nil)
    #expect(measured.sizes[tree.path + "/Photos Library.photoslibrary"] == nil)
    #expect(measured.unread.isEmpty)
}

@Test func aFolderThatCannotBeReadIsMarkedWithTheFoldersAbove() throws {
    let root = try tempDir()
    let locked = root.appendingPathComponent("a/locked")
    defer {
        chmod(locked.path, 0o755)
        try? FileManager.default.removeItem(at: root)
    }
    let open = root.appendingPathComponent("b/open.bin"), beside = root.appendingPathComponent("a/beside.bin")
    try write(open, bytes: 20_000)
    try write(beside, bytes: 20_000)
    try write(locked.appendingPathComponent("hidden.bin"), bytes: 20_000)
    #expect(chmod(locked.path, 0) == 0)

    let measured = try #require(sizes(root))
    #expect(measured.unread == [locked.path, root.appendingPathComponent("a").path, root.path])
    #expect(measured.sizes[root.path] == allocated(open) + allocated(beside))
    #expect(measured.sizes[locked.path] == 0)
    // Too small to show itself, it marks the folder it lies in.
    let tree = try #require(SpaceLens.tree(measured, root: root.path))
    #expect(tree.find(root.appendingPathComponent("a").path)?.unread == true)
    #expect(tree.find(root.appendingPathComponent("b").path)?.unread == nil)
}

@Test func aCancelledMeasureGivesNothing() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("a/f.bin"), bytes: 100)
    let task = Task.detached { () -> DiskWalk.FolderSizes? in
        withUnsafeCurrentTask { $0?.cancel() }
        return sizes(root)
    }
    #expect(await task.value == nil)
    // On the walk threads, it is the waiting task's cancellation that stops it.
    let walked = Task.detached { () -> SpaceNode? in
        withUnsafeCurrentTask { $0?.cancel() }
        return await Walks.run { SpaceLens.measure(root.path) }
    }
    #expect(await walked.value == nil)
    #expect(SpaceLens.measure(root.path) != nil)
}

@Test func aMeasureCancelledMidwayGivesNothing() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    for i in 0..<40 { try write(root.appendingPathComponent("d\(i)/e/f/g/h.bin"), bytes: 100) }
    for width in [1, 4, 8] {
        // The walk sees the cancellation after it has read some folders.
        let checks = OSAllocatedUnfairLock(initialState: 0)
        let cancellation = Cancellation(watched: { checks.withLock { $0 += 1; return $0 > 20 } })
        let measured = Cancellation.$current.withValue(cancellation) { sizes(root, width: width) }
        #expect(measured == nil)
        #expect(checks.withLock { $0 } > 20)
    }
}

@Test func aFolderReadInFullOnlyNowDoesNotCountAsGrowth() {
    let GB: Int64 = 1_000_000_000
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func tree(_ mail: Int64, unread: Bool?) -> SpaceNode {
        SpaceNode(path: "/h", size: mail, children: [SpaceNode(path: "/h/Mail", size: mail, children: [], unread: unread)])
    }
    let granted = SpaceScan(scannedAt: t0, root: tree(1, unread: true)).followed(by: tree(5 * GB, unread: nil), at: t0 + 2 * 86400)
    #expect(granted.growth(of: "/h/Mail") == nil)
    #expect(granted.growers().isEmpty)
    let stillPartial = SpaceScan(scannedAt: t0, root: tree(GB, unread: true)).followed(by: tree(2 * GB, unread: true), at: t0 + 2 * 86400)
    #expect(stillPartial.growth(of: "/h/Mail") == GB)
}

@Test func spaceLensMeasuresATree() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    try write(root.appendingPathComponent("big/f.bin"), bytes: 200_000)
    try write(root.appendingPathComponent("small/f.bin"), bytes: 10_000)
    let tree = try #require(SpaceLens.measure(root.path))
    #expect(tree.children.map(\.name) == ["big", "small"])
    #expect(tree.size == tree.children.reduce(0) { $0 + $1.size })
    #expect(SpaceLens.measure(root.appendingPathComponent("gone").path) == nil)
}

@Test func aScanAfterOneDuMeasuredStartsANewBaseline() throws {
    let json = #"""
    {"scannedAt":0,"root":{"path":"/h","size":100,"children":[{"path":"/h/a","size":100,"children":[]}]},
     "previousAt":-86400,"previousRoot":{"path":"/h","size":1,"children":[{"path":"/h/a","size":1,"children":[]}]}}
    """#
    let old = try JSONDecoder().decode(SpaceScan.self, from: Data(json.utf8))
    #expect(old.version == nil)
    // Saved again, as after a trash, it stays du's.
    #expect(try JSONDecoder().decode(SpaceScan.self, from: JSONEncoder().encode(old)).version == nil)

    let big = SpaceNode(path: "/h", size: 5_000_000_000, children: [SpaceNode(path: "/h/a", size: 5_000_000_000, children: [])])
    let first = old.followed(by: big, at: Date(timeIntervalSince1970: 3 * 86400))
    #expect(first.version == SpaceScan.version)
    #expect(first.previousRoot == nil && first.previousAt == nil)
    #expect(first.growth(of: "/h/a") == nil)
    #expect(first.growers().isEmpty)

    let bigger = SpaceNode(path: "/h", size: 6_000_000_000, children: [SpaceNode(path: "/h/a", size: 6_000_000_000, children: [])])
    let second = first.followed(by: bigger, at: Date(timeIntervalSince1970: 5 * 86400))
    #expect(second.growers() == [Grower(path: "/h/a", grew: 1_000_000_000)])
}

@Test func folderSizesTellWhatOnlyAFolderHoldsFromClonesKeptElsewhere() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let original = root.appendingPathComponent("a/original.bin"), clone = root.appendingPathComponent("b/clone.bin")
    try write(original, bytes: 4_000_000)
    try FileManager.default.createDirectory(at: clone.deletingLastPathComponent(), withIntermediateDirectories: true)
    #expect(copyfile(original.path, clone.path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0)
    // Rewriting the start of the clone gives it blocks of its own.
    let handle = try FileHandle(forWritingTo: clone)
    try handle.write(contentsOf: Data(repeating: 7, count: 1_000_000))
    try handle.close()

    let measured = try #require(sizes(root))
    let path = { (rest: String) in root.path + rest }
    #expect(measured.sizes[path("/b")] == allocated(clone))
    let owned = try #require(measured.owned[path("/b")])
    #expect(owned >= 1_000_000 && owned < 2_000_000)
    #expect(measured.owned[path("/a")] ?? 0 < 2_000_000)
    #expect(measured.owned[root.path] == (measured.owned[path("/a")] ?? 0) + owned)
    // A plain file shares nothing.
    try write(root.appendingPathComponent("c/plain.bin"), bytes: 500_000)
    let again = try #require(sizes(root))
    #expect(again.owned[path("/c")] == again.sizes[path("/c")])
}

@Test func aFolderOfClonesSaysWhatDeletingItFreesAndRemovingItTakesThatOff() {
    let big: Int64 = 2_000_000_000
    let clones = SpaceNode(path: "/h/apps", size: big, children: [], owned: 50_000_000)
    let own = SpaceNode(path: "/h/own", size: big, children: [], owned: big - 1_000_000)
    let home = SpaceNode(path: "/h", size: 2 * big, children: [clones, own], owned: big + 49_000_000)
    #expect(clones.freesAtLeast == 50_000_000)
    #expect(own.freesAtLeast == nil)
    #expect(SpaceNode(path: "/h/old", size: big, children: []).freesAtLeast == nil)
    let left = home.removing("/h/apps")
    #expect(left.size == big)
    #expect(left.owned == big - 1_000_000)
    let older = SpaceNode(path: "/h/older", size: big, children: [])
    #expect(SpaceNode(path: "/h", size: 2 * big, children: [older, own], owned: big).removing("/h/older").owned == nil)
}
