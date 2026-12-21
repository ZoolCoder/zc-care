import Foundation
import Testing
@testable import ZCCareCore

struct SpaceSelectionTests {
    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Samples/Child"), withIntermediateDirectories: true)
        try Data([1, 2]).write(to: root.appendingPathComponent("Samples/test.txt"))
        return root
    }

    @Test func selectionDoesNotDoubleCountAndReviewKeepsUncheckedRows() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let page = try #require(SpacePage.read(root.path, below: root.path))
        let parent = try #require(page.items.first)
        let child = try #require(page.prefetched[parent.path])
        let picks = child.items.compactMap { SpacePick($0, directory: !child.files.contains($0.id), home: root.path) }
        #expect(picks.count == 2)
        let folder = try #require(SpacePick(parent, directory: true, home: root.path))
        var selection = SpaceSelection()
        selection.toggle(folder)
        selection.toggle(picks[0])
        #expect(selection.checked.count == 1)
        selection.toggle(folder)
        for pick in picks { selection.toggle(pick) }
        selection.toggle(folder)
        #expect(selection.checked.count == 2)
        #expect(selection.total == picks.reduce(0) { $0 + $1.node.size })
        selection.review()
        for pick in picks { selection.toggle(pick) }
        #expect(selection.confirmed.isEmpty)
        #expect(selection.reviewing && selection.rows.count == 2)
        selection.toggle(picks[0])
        #expect(selection.confirmed.map(\.id) == [picks[0].id])
        selection.close()
        #expect(!selection.reviewing && selection.checked.count == 1)
        selection.discard(parent.path)
        #expect(selection.checked.isEmpty)
    }

    @Test func changedFilesLinksAndProtectedItemsCannotBeCommitted() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Samples/test.txt")
        let file = SpaceNode(path: url.path, size: 2, children: [])
        let pick = try #require(SpacePick(file, directory: false, home: root.path))
        #expect(pick.isCurrent(home: root.path))
        let same = Trashed(original: url, inTrash: url, identity: Trashed.identity(of: url.path))
        let other = Trashed(original: url, inTrash: url, identity: Trashed.identity(of: root.path))
        #expect(!pick.isOther(same))
        #expect(pick.isOther(other))
        #expect(!pick.isOther(Trashed(original: url, inTrash: url, identity: nil)))
        #expect(pick.isStillThere())
        let linked = root.appendingPathComponent("Linked")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: root.appendingPathComponent("Samples"))
        let throughLink = SpaceNode(path: linked.path + "/test.txt", size: 2, children: [])
        #expect(SpacePick(throughLink, directory: false, home: root.path) == nil)
        #expect(SpacePick(file, directory: true, home: root.path) == nil)
        try Data([2, 3, 4]).write(to: url, options: .atomic)
        #expect(!pick.isCurrent(home: root.path))
        try FileManager.default.removeItem(at: url)
        #expect(!pick.isStillThere())
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: root)
        #expect(SpacePick(file, directory: false, home: root.path) == nil)
        for path in ["Library/App", "Developer", ".ssh/key", "Samples/.env", "OneDrive/file", "Samples/Example.app/Contents"] {
            #expect(!SpacePick.eligible(SpaceNode(path: root.path + "/" + path, size: 1, children: []), home: root.path))
        }
        #expect(!SpacePick.eligible(SpaceNode(path: root.path + "/Samples", size: 1, children: [], unread: true), home: root.path))
        #expect(!SpacePick.eligible(SpaceNode(path: "/System/file", size: 1, children: []), home: root.path))
    }
}
