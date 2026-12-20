import Testing
@testable import ZCCareCore

@Suite struct SmartSelectionTests {
    let package = Item(name: "swift", kind: "brew", state: "outdated")

    @Test func onlyAvailableGroupsParticipate() {
        var selection = SmartSelection()
        let items = [package]
        func stages() -> [SmartSelection.Stage] {
            selection.stages(junk: ["logs": 5], ai: [], packages: items)
        }
        #expect(stages() == [.junk(["logs": 5]), .packages(items)])
        selection.cleanup = false
        #expect(stages() == [.packages(items)])
        selection.packages = false
        #expect(stages().isEmpty)
        selection.cleanup = true
        #expect(stages() == [.junk(["logs": 5])])
        selection.packages = true
        #expect(selection.stages(junk: [:], ai: [], packages: nil).isEmpty)
        #expect(selection.stages(junk: [:], ai: [], packages: []).isEmpty)
    }

    @Test func incompletePackageChecksNeverOfferAnUpgrade() {
        #expect(Snapshot().reviewablePackages == [])
        #expect(Snapshot(outdated: [package], errors: ["doctor: incomplete"]).reviewablePackages == [package])
        for error in ["status: unavailable", "list: packages: failed"] {
            #expect(Snapshot(outdated: [package], errors: [error]).reviewablePackages == nil)
        }
    }

    @MainActor @Test func stopAtEachDeclinedStage() async {
        let selection = SmartSelection()
        let ai = AIJunk(tool: "Tool", kind: "Logs", paths: [], size: 42)
        let work = selection.stages(junk: ["logs": 2], ai: [ai], packages: [package])
        for index in work.indices {
            var called: [SmartSelection.Stage] = []
            let finished = await selection.review(current: { work }) { stage in
                called.append(stage)
                return stage != work[index]
            }
            #expect(!finished)
            #expect(called == Array(work[...index]))
        }
    }

    @MainActor @Test func interruptAndRevalidate() async {
        let selection = SmartSelection()
        let ai = AIJunk(tool: "Tool", kind: "Logs", paths: [], size: 42)
        let work = selection.stages(junk: ["log": 2], ai: [ai], packages: [package])
        #expect(work == [.junk(["log": 2]), .ai([ai]), .packages([package])])
        var current = work
        var called: [SmartSelection.Stage] = []
        await selection.review(current: { current }) { stage in
            called.append(stage)
            return false
        }
        #expect(called == [work[0]])
        called.removeAll()
        await selection.review(current: { current }) { stage in
            called.append(stage)
            current = [.ai([ai]), .packages([])]
            return true
        }
        #expect(called == Array(work.prefix(2)))
        called.removeAll()
        await selection.review(current: { work }) { stage in
            called.append(stage)
            return true
        }
        #expect(called == work)
    }
}
