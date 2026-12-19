import Foundation
import Testing
@testable import ZCCareCore

private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ url: URL, _ data: Data) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}

private func randomBytes(_ count: Int = 40_000) -> Data {
    Data((0..<count).map { _ in UInt8.random(in: 0...255) })
}

/// Fresh test files count as settled an hour from now.
private let later = Date.now.addingTimeInterval(3600)

private func info(_ url: URL) -> stat {
    var info = stat()
    lstat(url.path, &info)
    return info
}

/// The same bytes in two projects' node_modules.
private func twoCopies(_ root: URL, _ data: Data = randomBytes()) throws -> (URL, URL) {
    let a = root.appendingPathComponent("one/node_modules/pkg/dist/index.js")
    let b = root.appendingPathComponent("two/docs/node_modules/pkg/dist/index.js")
    try write(a, data)
    try write(b, data)
    return (a, b)
}

@Test func duplicatesBecomeClonesThatEditSeparately() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let data = randomBytes()
    let (a, b) = try twoCopies(root, data)
    try write(root.appendingPathComponent("one/node_modules/pkg/other.js"), randomBytes())
    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.groups.count == 1)
    #expect(scan.groups.first?.files.count == 2)
    let report = CloneDedupe.share(scan, roots: [root], now: later)
    #expect(report == CloneReport(replaced: 1, saved: Int64(data.count), kept: 0))
    #expect(try Data(contentsOf: a) == data && Data(contentsOf: b) == data)
    #expect(info(a).st_ino != info(b).st_ino && info(a).st_nlink == 1 && info(b).st_nlink == 1)
    #expect(CloneDedupe.firstBlock(a.path) != nil && CloneDedupe.firstBlock(a.path) == CloneDedupe.firstBlock(b.path))
    // A clone keeps its own copy of what is written to it; a hard link would not.
    let handle = try FileHandle(forWritingTo: b)
    try handle.write(contentsOf: Data("edited".utf8))
    try handle.close()
    #expect(try Data(contentsOf: a) == data)
    #expect(try Data(contentsOf: b) != data)
    #expect(try !FileManager.default.contentsOfDirectory(atPath: b.deletingLastPathComponent().path).contains { $0.hasPrefix(".zccare-clone-") })
}

@Test func clonesAreNotFoundAgain() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try twoCopies(root)
    _ = CloneDedupe.share(CloneDedupe.scan(roots: [root], now: later), roots: [root], now: later)
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
}

@Test func cloneKeepsTheTargetsMetadata() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (a, b) = try twoCopies(root)
    chmod(a.path, 0o644)
    chmod(b.path, 0o750)
    #expect(setxattr(a.path, "com.example.tag", "source", 6, 0, XATTR_NOFOLLOW) == 0)
    #expect(setxattr(b.path, "com.example.tag", "target", 6, 0, XATTR_NOFOLLOW) == 0)
    var times = [timespec(tv_sec: 1_600_000_000, tv_nsec: 0), timespec(tv_sec: 1_600_000_123, tv_nsec: 456_789_000)]
    #expect(utimensat(AT_FDCWD, b.path, &times, AT_SYMLINK_NOFOLLOW) == 0)
    let before = info(b)
    let report = CloneDedupe.share(CloneDedupe.scan(roots: [root], now: later), roots: [root], now: later)
    #expect(report.replaced == 1)
    let after = info(b)
    #expect(after.st_ino != before.st_ino)
    #expect(after.st_mode == before.st_mode && after.st_uid == before.st_uid)
    #expect(after.st_mtimespec.tv_sec == 1_600_000_123 && after.st_mtimespec.tv_nsec == 456_789_000)
    var value = [CChar](repeating: 0, count: 6)
    #expect(getxattr(b.path, "com.example.tag", &value, 6, 0, XATTR_NOFOLLOW) == 6)
    #expect(String(decoding: value.map { UInt8(bitPattern: $0) }, as: UTF8.self) == "target")
}

@Test func hardLinkedCopiesAreSkipped() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    try FileManager.default.linkItem(at: b, to: root.appendingPathComponent("two/linked.js"))
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
}

@Test func anotherOwnersCopiesAreSkipped() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    let other = getuid() + 1
    #expect(CloneDedupe.scan(roots: [root], now: later, owner: other).groups.isEmpty)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    let before = info(b).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later, owner: other) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == before)
}

@Test func recentCopiesAreSkipped() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try twoCopies(root)
    #expect(CloneDedupe.scan(roots: [root]).groups.isEmpty)
}

@Test func copiesOutsideNodeModulesAreIgnored() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let data = randomBytes()
    try write(root.appendingPathComponent("one/lib/index.js"), data)
    try write(root.appendingPathComponent("two/lib/index.js"), data)
    try write(root.appendingPathComponent("three/node_modules_old/index.js"), data)
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
}

@Test func linksAreNeverFollowed() throws {
    let root = try tempDir()
    let outside = try tempDir()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    let data = randomBytes()
    try write(root.appendingPathComponent("one/node_modules/pkg/index.js"), data)
    try write(outside.appendingPathComponent("node_modules/pkg/index.js"), data)
    // A linked project and a linked file lead to copies outside the root.
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: outside)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("one/node_modules/pkg/copy.js"),
                                               withDestinationURL: outside.appendingPathComponent("node_modules/pkg/index.js"))
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
    #expect(CloneDedupe.openFolder(of: root.appendingPathComponent("linked/node_modules/pkg/index.js").path,
                                   roots: CloneDedupe.resolved([root])) == nil)
}

/// Moves the file's folder outside the root and leaves a link to it in its place.
private func swapForLink(_ file: URL, to outside: URL) throws -> URL {
    let folder = file.deletingLastPathComponent(), moved = outside.appendingPathComponent("moved-\(UUID().uuidString)")
    try FileManager.default.moveItem(at: folder, to: moved)
    try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: moved)
    return moved.appendingPathComponent(file.lastPathComponent)
}

private func leftClones(_ folder: URL) -> [String] {
    (FileManager.default.subpaths(atPath: folder.path) ?? []).filter {
        ($0 as NSString).lastPathComponent.hasPrefix(CloneDedupe.tempPrefix)
    }
}

@Test func aTargetFolderTurnedLinkAfterTheScanChangesNothingOutside() throws {
    let root = try tempDir(), outside = try tempDir()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    let (_, b) = try twoCopies(root)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    let moved = try swapForLink(b, to: outside)
    let before = info(moved).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(moved).st_ino == before)
    #expect(leftClones(outside).isEmpty && leftClones(root).isEmpty)
}

@Test func aSourceFolderTurnedLinkAfterTheScanIsNotRead() throws {
    let root = try tempDir(), outside = try tempDir()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    let data = randomBytes()
    let (a, b) = try twoCopies(root, data)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.groups.first?.files.first?.path.hasSuffix("one/node_modules/pkg/dist/index.js") == true)
    let moved = try swapForLink(a, to: outside)
    // What the link now leads to has other bytes, as a secret would.
    try write(moved, randomBytes(data.count))
    let before = info(b).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == before)
    #expect(try Data(contentsOf: b) == data)
    #expect(leftClones(root).isEmpty)
}

@Test func aFailedStepLeavesNoClone() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    var scan = CloneDedupe.scan(roots: [root], now: later)
    // A hash the clone cannot match fails the step after the clone is made.
    scan.groups[0].hash = String(repeating: "0", count: 64)
    let before = info(b).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == before)
    #expect(leftClones(root).isEmpty)
}

@Test func differentAttributeNamesAreSkipped() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    #expect(setxattr(b.path, "com.example.only-here", "x", 1, 0, XATTR_NOFOLLOW) == 0)
    let before = info(b).st_ino
    #expect(CloneDedupe.share(CloneDedupe.scan(roots: [root], now: later), roots: [root], now: later).kept == 1)
    #expect(info(b).st_ino == before)
}

@Test func aSourceEditedAfterTheScanKeepsItsGroup() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (a, b) = try twoCopies(root)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    let edited = randomBytes()
    try write(a, edited)
    let before = info(b).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == before)
    #expect(try Data(contentsOf: a) == edited)
}

@Test func aFailedTargetDoesNotStopTheRestOfItsGroup() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let data = randomBytes()
    let (_, b) = try twoCopies(root, data)
    let c = root.appendingPathComponent("three/node_modules/pkg/dist/index.js")
    try write(c, data)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.groups.first?.files.count == 3)
    let edited = randomBytes()
    try write(b, edited)
    let report = CloneDedupe.share(scan, roots: [root], now: later)
    #expect(report == CloneReport(replaced: 1, saved: Int64(data.count), kept: 1))
    #expect(try Data(contentsOf: b) == edited && Data(contentsOf: c) == data)
}

@Test func aSourceRewrittenWithTheSameStampIsCaughtByTheCloneHash() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let data = randomBytes()
    let (a, b) = try twoCopies(root, data)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    var times = [info(a).st_atimespec, info(a).st_mtimespec]
    let handle = try FileHandle(forWritingTo: a)
    try handle.write(contentsOf: randomBytes(data.count))
    try handle.close()
    #expect(utimensat(AT_FDCWD, a.path, &times, AT_SYMLINK_NOFOLLOW) == 0)
    let before = info(b).st_ino
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == before)
    #expect(try Data(contentsOf: b) == data)
    #expect(leftClones(root).isEmpty)
}

@Test func aCopyEditedAfterTheScanStays() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    let edited = randomBytes()
    try write(b, edited)
    #expect(CloneDedupe.share(scan, roots: [root], now: later) == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(try Data(contentsOf: b) == edited)
}

@Test func smallFilesAreLeftAlone() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try twoCopies(root, randomBytes(1000))
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.isEmpty)
}

private func hasMark(_ url: URL) -> Bool {
    getxattr(url.path, CloneDedupe.mark, nil, 0, 0, XATTR_NOFOLLOW) >= 0
}

@Test func aReadOnlyTargetKeepsItsModeAndLosesTheMark() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, b) = try twoCopies(root)
    chmod(b.path, 0o444)
    #expect(CloneDedupe.share(CloneDedupe.scan(roots: [root], now: later), roots: [root], now: later).replaced == 1)
    #expect(info(b).st_mode & 0o7777 == 0o444)
    #expect(!hasMark(b))
    chmod(b.path, 0o644)
}

/// A process that, between the clone and its check, puts another file of
/// the same size at the clone's name: by a hard link or by a rename.
private func victimAtTheCloneName(linked: Bool) throws {
    let root = try tempDir(), outside = try tempDir()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    let data = randomBytes()
    let (_, b) = try twoCopies(root, data)
    let victim = outside.appendingPathComponent("victim.txt"), victimData = randomBytes(data.count)
    try write(victim, victimData)
    chmod(victim.path, 0o600)
    #expect(setxattr(victim.path, "com.example.victim", "keep", 4, 0, XATTR_NOFOLLOW) == 0)
    let before = info(victim), target = info(b).st_ino
    var placed: URL?
    let report = CloneDedupe.share(CloneDedupe.scan(roots: [root], now: later), roots: [root], now: later, owner: getuid()) { folder, temp in
        unlinkat(folder, temp, 0)
        if linked {
            linkat(AT_FDCWD, victim.path, folder, temp, 0)
        } else {
            renameat(AT_FDCWD, victim.path, folder, temp)
        }
        placed = b.deletingLastPathComponent().appendingPathComponent(temp)
    }
    #expect(report == CloneReport(replaced: 0, saved: 0, kept: 1))
    #expect(info(b).st_ino == target)
    // The victim, wherever its name now is, is untouched and still there.
    let now = try #require(placed)
    #expect(try Data(contentsOf: now) == victimData)
    let after = info(now)
    #expect(after.st_ino == before.st_ino && after.st_mode == before.st_mode)
    #expect(after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec && after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec)
    #expect(!hasMark(now))
    #expect(getxattr(now.path, "com.example.victim", nil, 0, 0, XATTR_NOFOLLOW) == 4)
}

@Test func aHardLinkedVictimAtTheCloneNameIsNeverModified() throws {
    try victimAtTheCloneName(linked: true)
}

@Test func aVictimRenamedToTheCloneNameIsNeverModifiedOrRemoved() throws {
    try victimAtTheCloneName(linked: false)
}

@Test func onlyMarkedClonesAreSweptAndOnlyOnceAsked() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let (a, _) = try twoCopies(root)
    let folder = a.deletingLastPathComponent()
    let marked = folder.appendingPathComponent(CloneDedupe.tempPrefix + "left")
    let linked = folder.appendingPathComponent(CloneDedupe.tempPrefix + "linked")
    let unmarked = folder.appendingPathComponent(CloneDedupe.tempPrefix + "mine")
    for clone in [marked, linked] {
        #expect(clonefile(a.path, clone.path, 0) == 0)
        #expect(setxattr(clone.path, CloneDedupe.mark, "1", 1, 0, XATTR_NOFOLLOW) == 0)
    }
    try FileManager.default.linkItem(at: linked, to: folder.appendingPathComponent("other-name.js"))
    try write(unmarked, randomBytes())
    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.leftovers.count == 3)
    // Looking removes nothing, and a clone changed within the day stays.
    _ = CloneDedupe.share(scan, roots: [root], now: later)
    #expect([marked, linked, unmarked].allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    _ = CloneDedupe.share(scan, roots: [root], now: .now.addingTimeInterval(2 * 86400))
    #expect(!FileManager.default.fileExists(atPath: marked.path))
    #expect(FileManager.default.fileExists(atPath: linked.path))
    #expect(FileManager.default.fileExists(atPath: unmarked.path))
}

@Test func aPipeIsSkippedWithoutHanging() throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try twoCopies(root)
    let pipe = root.appendingPathComponent("one/node_modules/pkg/pipe.js").path
    #expect(mkfifo(pipe, 0o644) == 0)
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        if CloneDedupe.read(pipe) == nil, CloneDedupe.firstBlock(pipe) == nil,
           CloneDedupe.openRegular(AT_FDCWD, pipe, O_RDONLY) == nil {
            done.signal()
        }
    }
    #expect(done.wait(timeout: .now() + 5) == .success)
    #expect(CloneDedupe.scan(roots: [root], now: later).groups.count == 1)
}

@Test func aCancelledRunReportsWhatItDid() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let data = randomBytes()
    _ = try twoCopies(root, data)
    try write(root.appendingPathComponent("three/node_modules/pkg/dist/index.js"), data)
    let scan = CloneDedupe.scan(roots: [root], now: later)
    #expect(scan.groups.first?.files.count == 3)
    // Cancelled while the first copy is being replaced: that one finishes,
    // the next is not started.
    let report = await Task.detached {
        CloneDedupe.share(scan, roots: [root], now: later, owner: getuid()) { _, _ in withUnsafeCurrentTask { $0?.cancel() } }
    }.value
    #expect(report == CloneReport(replaced: 1, saved: Int64(data.count), kept: 1))
}
