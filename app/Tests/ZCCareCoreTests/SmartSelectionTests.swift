import Foundation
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

    @Test func pickedCategoriesAreTheOnlyOnesInThePlan() {
        let ai = AIJunk(tool: "Editor", kind: "Logs", paths: [], size: 3)
        let ids: Set<SmartSelection.CleanupID> = [.junk("logs"), .junk("go"), .ai(ai.id)]
        var selection = SmartSelection()
        func plan() -> [SmartSelection.Stage] {
            selection.stages(junk: ["logs": 5, "go": 90, "new": 1], ai: [ai], packages: [package])
        }
        selection.set([.junk("go")], selected: false, available: ids)
        #expect(plan() == [.junk(["logs": 5]), .ai([ai]), .packages([package])])
        selection.toggleCleanup(available: ids)
        #expect(plan() == [.packages([package])])
        selection.toggleCleanup(available: ids)
        selection.set([.ai(ai.id)], selected: false, available: ids)
        #expect(plan() == [.junk(["logs": 5]), .packages([package])])
        selection.set(ids, selected: false, available: ids)
        selection.packages = false
        #expect(plan().isEmpty)
        selection.set([.junk("go")], selected: true, available: ids)
        #expect(plan() == [.junk(["go": 90])])
    }

    @Test func enablingOneCategoryFromOffDoesNotSelectItsSiblings() {
        var selection = SmartSelection()
        selection.cleanup = false
        let ids: Set<SmartSelection.CleanupID> = [.junk("logs"), .junk("cache")]
        selection.set([.junk("logs")], selected: true, available: ids)
        #expect(selection.stages(junk: ["logs": 8, "cache": 4], ai: [], packages: nil) == [.junk(["logs": 8])])
        selection.set(ids, selected: false, available: ids)
        selection.toggleCleanup(available: ids)
        #expect(selection.stages(junk: ["logs": 8, "cache": 4], ai: [], packages: nil) == [.junk(["logs": 8, "cache": 4])])
    }

    @Test func sharedAICachesAreExcludedBeforeCombiningLocations() {
        let inside = AIJunk(tool: "Editor", kind: "Caches", paths: [URL(fileURLWithPath: "/Library/Caches/App")], size: 10)
        let other = AIJunk(tool: "Editor", kind: "Caches", paths: [URL(fileURLWithPath: "/Library/Caches2/App")], size: 5)
        #expect(AIClutter.merged([inside, other]).first?.size == 15)
        #expect(AIClutter.merged([inside, other], excluding: ["/Library/Caches"]) == [other])
    }

    @Test func partialFolderNeverTurnsIntoAFullCleanOnRefresh() {
        let log = JunkEntry(name: "one.log", size: 20)
        let ids: Set<SmartSelection.CleanupID> = [.junk("logs"), .junk("go")]
        var selection = SmartSelection()
        selection.setEntries([log], in: "logs", available: ids)
        selection.set([.junk("go")], selected: false, available: ids)
        selection.toggleCleanup(available: ids)
        selection.toggleCleanup(available: ids)
        #expect(selection.entries["logs"] == [log])
        #expect(selection.includes(.junk("logs")))
        selection.forgetEntries()
        #expect(selection.entries.isEmpty)
        #expect(selection.stages(junk: ["logs": 82, "go": 4], ai: [], packages: nil).isEmpty)
    }

    @Test func lastEntryTurnsOffTheFolderAndExplicitSelectAllResetsIt() {
        let ids: Set<SmartSelection.CleanupID> = [.junk("logs")]
        var selection = SmartSelection()
        let entry = JunkEntry(name: "one.log", size: 20)
        selection.setEntries([entry], in: "logs", available: ids)
        selection.setEntries([], in: "logs", available: ids)
        #expect(!selection.includes(.junk("logs")))
        selection.setEntries([entry], in: "logs", available: ids)
        selection.set(ids, selected: true, available: ids)
        #expect(selection.includes(.junk("logs")))
        #expect(selection.entries.isEmpty)
    }

    @Test func packagePlanMustMatchEveryReviewedTargetAndResource() throws {
        var item = package
        item.target = "packages"
        let scope = try #require(PackageUpgrade([item]))
        #expect(scope.targets == ["packages"])
        #expect(scope.resources == ["brew:swift"])
        let upgrade = PlanAction(op: "UPDATE", target: "packages", resource: "brew:swift")
        let unrelated = PlanAction(op: "UPDATE", target: "macos", resource: "com.apple.finder FXPreferredViewStyle")
        func accepts(_ actions: [PlanAction]) -> Bool {
            scope.matches(PlanDoc(changes: actions.count, manual: 0, actions: actions))
        }
        #expect(accepts([upgrade]))
        #expect(!accepts([upgrade, unrelated]))
        #expect(!accepts([unrelated]))
        #expect(!accepts([]))
        #expect(!accepts([PlanAction(op: "UPDATE", target: "other", resource: "brew:swift")]))
        #expect(!accepts([PlanAction(op: "DELETE", target: "packages", resource: "brew:swift")]))
        #expect(!accepts([PlanAction(op: "UPDATE", target: "packages", resource: "brew:swift", destructive: true)]))
        #expect(PackageUpgrade([]) == nil)
        #expect(PackageUpgrade([package]) == nil)
    }

    @Test func packageFilterKeepsOnlySelectedRuntimesAndPackages() throws {
        var runtime = Item(name: "node", kind: "runtime", state: "outdated")
        runtime.target = "tools"
        runtime.desc = "requested lts"
        var brew = package
        brew.target = "packages"
        let items = [runtime, brew]
        var selection = SmartSelection()
        selection.setPackages([brew], selected: false, available: items)
        selection.togglePackages(available: items)
        #expect(selection.stages(junk: [:], ai: [], packages: items).isEmpty)
        selection.togglePackages(available: items)
        #expect(selection.stages(junk: [:], ai: [], packages: items) == [.packages([runtime])])
        let scope = try #require(PackageUpgrade([runtime]))
        #expect(scope.targets == ["tools"])
        #expect(scope.resources == ["node@lts"])
    }

    @Test func choosingOneAILocationKeepsOnlyItsExactPathAndBytes() throws {
        let a = URL(fileURLWithPath: "/one/Cache")
        let b = URL(fileURLWithPath: "/two/Cache")
        let item = AIJunk(tool: "Editor", kind: "Caches", paths: [a,b], size: 52, sizes: [a: 34, b: 18])
        var selection = SmartSelection()
        selection.setAI([b], in: item, available: [.ai(item.id), .junk("logs")])
        let subset = try #require(selection.selectedAI(item))
        #expect(subset.paths == [b])
        #expect(subset.size == 18)
        #expect(selection.stages(junk: ["logs": 2], ai: [item], packages: []) == [.junk(["logs": 2]), .ai([subset])])
        selection.forgetFolderEntries()
        #expect(selection.selectedAI(item) == subset)
        selection.forgetEntries()
        #expect(selection.selectedAI(item) == nil)
    }

    @Test func anUnavailableAIFileNeverWidensToASibling() {
        let a = URL(fileURLWithPath: "/one/file")
        let b = URL(fileURLWithPath: "/other/file")
        let old = AIJunk(tool: "Editor", kind: "Logs", paths: [a], size: 12, sizes: [a: 12])
        let new = AIJunk(tool: "Editor", kind: "Logs", paths: [b], size: 12, sizes: [b: 12])
        var selection = SmartSelection()
        selection.setAI([a], in: old, available: [.ai(old.id)])
        #expect(selection.stages(junk: [:], ai: [new], packages: nil).isEmpty)
    }
}
