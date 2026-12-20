import Foundation
import Testing
@testable import ZCCareCore

struct SpaceMapTests {
    private func folder() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }

    @Test func finderReturnRefreshesFileFolderAndAncestorOnce() throws {
        let root = try folder()
        let trash = try folder()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: trash)
        }
        let fm = FileManager.default
        let parent = root.appendingPathComponent("Map")
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent("File")
        let dir = parent.appendingPathComponent("Folder")
        let binnedFile = trash.appendingPathComponent("File")
        let binnedDir = trash.appendingPathComponent("Folder")
        try Data(repeating: 1, count: 4096).write(to: binnedFile)
        try fm.createDirectory(at: binnedDir, withIntermediateDirectories: true)
        try Data(repeating: 2, count: 16384).write(to: binnedDir.appendingPathComponent("Inside"))
        for i in 0..<7 { try Data(repeating: 3, count: 4096).write(to: parent.appendingPathComponent("Control\(i)")) }
        let fileRecord = trashedRecord(file, at: binnedFile)
        let dirRecord = trashedRecord(dir, at: binnedDir)
        var entry = ActivityEntry(kind: .files, title: "Space Lens", bytes: 0, trashed: [fileRecord, dirRecord])
        let initial = try #require(SpacePage.read(root.path, below: root.path))
        var pages = initial.prefetched
        pages[root.path] = initial

        try Data("replacement".utf8).write(to: file)
        Trashed.tag(file.path, origin: file.path)
        #expect(entry.reconcileFinderReturn().isEmpty)
        try fm.removeItem(at: file)
        try fm.moveItem(at: binnedDir, to: dir)
        let first = entry.reconcileFinderReturn()
        #expect(first == [dirRecord])
        #expect(entry.putBack == nil && entry.trashed == [fileRecord])
        SpacePage.restore(first.compactMap(SpacePage.Return.init), in: &pages)
        #expect(pages[parent.path]?.items.first?.path == dir.path)
        #expect(pages[parent.path]?.files.contains(dir.path) == false)

        try fm.moveItem(at: binnedFile, to: file)
        Trashed.untag(file.path)
        #expect(entry.reconcileFinderReturn().isEmpty)
        Trashed.tag(file.path, origin: file.path)
        let second = entry.reconcileFinderReturn()
        #expect(second == [fileRecord])
        #expect(entry.putBack != nil && entry.reconcileFinderReturn().isEmpty)
        let both = (first + second).compactMap(SpacePage.Return.init)
        SpacePage.restore(both + both, in: &pages)
        SpacePage.restore(both, in: &pages)
        let fresh = try #require(SpacePage.read(root.path, below: root.path))
        let expected = try #require(fresh.prefetched[parent.path])
        let actual = try #require(pages[parent.path])
        #expect(actual.items.map(\.path) == expected.items.map(\.path))
        #expect(actual.files == expected.files)
        #expect(actual.remainder?.size == expected.remainder?.size)
        #expect(actual.folder.size == expected.folder.size)
        #expect(pages[root.path]?.folder.size == fresh.folder.size)
        #expect(pages[root.path]?.items.first?.size == expected.folder.size)
        #expect(pages[root.path]?.folder.find(file.path) == nil)
    }

    @Test func startupDiskPathsAndBoundaries() throws {
        let user = SpaceNode(path: "/Users", size: 12, children: [])
        let disk = SpaceNode(path: "/", size: 12, children: [user])
        #expect(disk.find("/Users")?.size == 12)
        #expect(SpacePath.breadcrumbs(to: "/Users/me/Library", from: "/") == ["/", "/Users", "/Users/me", "/Users/me/Library"])
        #expect(SpacePath.child(toward: "/Users/me/Library", from: "/") == "/Users")
        #expect(SpacePath.child(toward: "/Users/me", from: "/Users/me") == nil)
        #expect(SpacePath.child(toward: "/Users/me2", from: "/Users/me") == nil)
        for invalid in ["//Users", "/Users/..", "/Users/./Library", "/Users/", "Users"] {
            #expect(!SpacePath.contains(invalid, below: "/"))
        }
        for excluded in ["/Volumes", "/Volumes/USB", "/System/Volumes/Data/Users", "/dev"] {
            #expect(!DiskWalk.inStartupTree(excluded))
        }
        #expect(DiskWalk.inStartupTree("/System/Library"))
        #expect(DiskWalk.inStartupTree("/Users/me/Volumes"))
        var info = stat()
        try #require(lstat("/Users", &info) == 0)
        #expect(DiskWalk.startupInode("/Users", listed: 0, device: info.st_dev) == info.st_ino)
        #expect(DiskWalk.startupInode("/Users", listed: 0, device: -1) == 0)
        #expect(DiskWalk.startupInode("/System", listed: 123, device: info.st_dev) == 123)
    }

    @Test func stalledDirectoryKeepsCompletedSiblingsAndMarksAncestors() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let stuck = root.appendingPathComponent("slow")
        try FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("available")
        try Data(repeating: 8, count: 16384).write(to: file)
        let resume = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        defer { resume.signal(); _ = finished.wait(timeout: .now() + 2) }
        let result = try #require(DiskWalk.folderSizes(root.path, depth: 2, width: 2, includeFiles: true, stallLimit: 0.4) { path in
            if path == stuck.path {
                _ = resume.wait(timeout: .now() + 5)
                finished.signal()
            }
        })
        #expect(result.unread == [root.path, stuck.path])
        #expect(result.sizes[stuck.path] == 0)
        #expect(result.sizes[root.path] == result.files[file.path])
        #expect((result.files[file.path] ?? 0) > 0)
        let complete = DiskWalk.folderSizes(root.path, depth: 2, width: 2, includeFiles: true)
        let incremental = DiskWalk.folderSizes(root.path, depth: 2, width: 2, includeFiles: true, stallLimit: 2)
        #expect(complete == incremental)
    }

    @Test func historyRespectsBranchesAndDeletedSubtrees() {
        var history = SpaceHistory(root: "/Home")
        history.visit("/Home/Library")
        history.visit("/Home/Library/Caches")
        history.visit("/Home")
        history.previous()
        #expect(history.current == "/Home/Library/Caches")
        history.next()
        #expect(history.current == "/Home")
        history.previous()
        history.visit("/Home/Downloads")
        #expect(history.forward.isEmpty)
        history.discard("/Home/Library", root: "/Home")
        history.previous()
        #expect(history.current == "/Home")
    }

    @Test func otherItemsAccountForEveryByteAndCarryPartialSizes() throws {
        let rows = (1...14).map { n in
            SpaceNode(path: "/row\(n)", size: Int64(14 - n), children: [], unread: n == 12)
        }
        #expect(SpaceRemainder(Array(rows.prefix(8))) == nil)
        let group = try #require(SpaceRemainder(rows))
        #expect(group.items.count == 7)
        #expect(group.partial)
        #expect(group.items.first?.name == "row8")
        #expect(rows.prefix(SpaceRemainder.featuredCount).reduce(group.size) { $0 + $1.size } == 91)
        #expect(SpaceRemainder(Array(rows.prefix(9)))?.partial == false)
    }

    @Test func bubblesStayInBoundsAndDoNotOverlap() {
        for area in [CGSize(width: 420, height: 490), CGSize(width: 890, height: 405),
                     CGSize(width: 435, height: 830)] {
            for sizes: [Int64] in [[1], [0,0], [999999, 5, 4, 2, 1, 0], Array(repeating: 100, count: 12),
                                   [700, 280, 190, 188, 131, 92, 67, 59, 32, 10, 9, 1]] {
                let frames = SpaceBubbles.frames(sizes: sizes, in: area)
                #expect(frames.count == sizes.count)
                for (index, frame) in frames.enumerated() {
                    #expect(CGRect(origin: .zero, size: area).insetBy(dx: -0.01, dy: -0.01).contains(frame))
                    for other in frames.prefix(index) {
                        #expect(hypot(frame.midX - other.midX, frame.midY - other.midY) > (frame.width + other.width) / 2)
                        #expect(other.width >= frame.width)
                    }
                }
            }
        }
    }

    @Test func hiddenAndSmallItemsRemainBrowsableBelowTheSummaryDepth() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent(".config/one/two/three/four")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        for n in 0..<22 {
            try Data(repeating: 7, count: 9000).write(to: nested.appendingPathComponent("file\(n)"))
        }
        try Data([7]).write(to: root.appendingPathComponent(".config/one/test"))
        let top = try #require(SpacePage.read(root.path, below: root.path))
        #expect(top.items.first?.name == ".config")
        let cached = try #require(top.prefetched[root.path + "/.config/one"])
        #expect(cached.files == [root.path + "/.config/one/test"])
        #expect(top.files.isEmpty)
        #expect(top.prefetched[root.path + "/.config/one/two"] == nil)
        let page = try #require(SpacePage.read(nested.path, below: root.path))
        #expect(page.files.count == 22)
        #expect(page.items.reduce(0) { $0 + $1.size } == page.folder.size)
        #expect(page.matching("FILE2", byName: true).map(\.name) == ["file2","file20","file21"])
        #expect(page.folder.children.isEmpty)
        let file = try #require(page.items.first)
        let after = try #require(page.removing(file))
        #expect(after.folder.size == page.folder.size - file.size)
        #expect(!after.files.contains(file.path))
    }

    @Test func mapRejectsEscapesLinksAndMediaLibraries() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
        let photos = root.appendingPathComponent("Photos.photoslibrary")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        #expect(SpacePage.read(alias.path, below: root.path) == nil)
        #expect(SpacePage.read(photos.path, below: root.path) == nil)
        #expect(SpacePage.read(root.path + "/..", below: root.path) == nil)
        #expect(SpacePage.read(root.deletingLastPathComponent().path, below: root.path) == nil)
        #expect(SpacePage.read(root.path, below: root.path)?.items.isEmpty == true)
    }

    @Test func hardLinksDoNotDoubleCountBytesInTheOpenFolder() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("first")
        try Data(repeating: 9, count: 16000).write(to: first)
        try FileManager.default.linkItem(at: first, to: root.appendingPathComponent("second"))
        let page = try #require(SpacePage.read(root.path, below: root.path))
        #expect(page.items.count == 2)
        #expect(page.folder.size == page.items.reduce(0) { $0 + $1.size })
        #expect(page.items.last?.size == 0)
    }
}
