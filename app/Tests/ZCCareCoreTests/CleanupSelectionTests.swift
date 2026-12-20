import Foundation
import Testing
@testable import ZCCareCore

struct CleanupSelectionTests {
    let folder = CleanupSelection.Group.folder("caches")
    let files = (1...80).map { LargeFile(url: URL(fileURLWithPath: "/Samples/item\($0)"), size: Int64($0)) }

    @Test func filteringAndSortingPreserveHiddenChoices() {
        var selection = CleanupSelection()
        #expect(selection.selected(in: folder, from: files).isEmpty)
        let matches = CleanupSelection.visible(files, matching: "ITEM7", byName: true)
        #expect(matches.map(\.size) == [7] + Array(Int64(70)...79))
        selection.set(files, in: folder, selected: true)
        selection.set(matches, in: folder, selected: false)
        let chosen = selection.selected(in: folder, from: files)
        #expect(chosen.count == 69)
        #expect(CleanupSelection.visible(chosen, matching: "", byName: false).first == files.last)
    }

    @Test func onlyThisItemCanReachTheLastFileAcrossGroups() {
        var selection = CleanupSelection()
        selection.set(files, in: .tool("editor"), selected: true)
        selection.selectOnly(files[79], in: folder)
        #expect(selection.selected(in: folder, from: files) == [files[79]])
        #expect(selection.selected(in: .tool("editor"), from: files).isEmpty)
        selection.forget(folder)
        #expect(selection.selected(in: folder, from: files).isEmpty)
    }

    @Test func changedAndNewItemsNeverInheritASelection() {
        var selection = CleanupSelection()
        let original = files[0]
        selection.set([original], in: folder, selected: true)
        let replacements = [LargeFile(url: original.url, size: 999),
                            LargeFile(url: original.url, size: original.size, modified: .now),
                            LargeFile(url: URL(fileURLWithPath: "/Other/item1"), size: original.size)]
        #expect(selection.selected(in: folder, from: replacements).isEmpty)
    }

    @Test func finderChoicesAreIndependentOfCleanup() {
        var selection = CleanupSelection()
        let bin = CleanupSelection.Group.bin("disk")
        selection.set(files, in: .attachments, selected: true)
        selection.selectOnly(files[0], in: bin)
        #expect(selection.selected(in: .attachments, from: files) == files)
        selection.clear(trash: false)
        #expect(selection.selected(in: .attachments, from: files).isEmpty)
        #expect(selection.selected(in: bin, from: files) == [files[0]])
        selection.clear(trash: true)
        #expect(selection == CleanupSelection())
        #expect(CleanupSelection.Group.folder("mail").category == .mail)
    }

    @Test func reviewingOneGroupKeepsTheRestOfThePlan() throws {
        var selection = CleanupSelection()
        let first = URL(fileURLWithPath: "/Sample/A/cache")
        let second = URL(fileURLWithPath: "/Sample/B/cache")
        let tool = AIJunk(tool: "Example", kind: "Caches", paths: [first, second], size: 100,
                          sizes: [first: 75, second: 25])
        let entries = [LargeFile(url: first, size: 75), LargeFile(url: second, size: 25)]
        selection.set(files, in: folder, selected: true)
        selection.set([entries[1]], in: .tool(tool.id), selected: true)
        let chosen = selection.selected(in: .tool(tool.id), from: entries)
        let plan = try #require(tool.restricted(to: Set(chosen.map(\.url))))
        #expect(plan.paths == [second])
        #expect(plan.size == 25)
        selection.forget(.tool(tool.id))
        #expect(selection.selected(in: folder, from: files) == files)
    }

    @Test func standaloneProgressWaitsForTheReceipt() {
        var run = CleanupRun(permanent: false, groupCount: 1)
        run.receive(.started("App caches"))
        #expect(run.fraction == 0 && !run.finished)
        run.receive(.completed(.init(name: "App caches", bytes: 128, count: 1)))
        #expect(!run.succeeded)
        run.finish(stopped: false)
        #expect(run.succeeded && run.count == 1 && run.bytes == 128 && run.fraction == 1)
    }

    @Test func binsListIndividualEntriesAndLeaveThemInPlace() throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bin = home.appendingPathComponent(".Trash")
        try manager.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: home) }
        for name in ["one", "two", ".DS_Store"] {
            try Data(name.utf8).write(to: bin.appendingPathComponent(name))
        }
        let read = TrashBins.read(home: home.path, volumes: [])
        #expect(read.complete)
        #expect(read.bins.first?.files.map(\.name).sorted() == ["one", "two"])
        #expect(try manager.contentsOfDirectory(atPath: bin.path).count == 3)
    }
}
