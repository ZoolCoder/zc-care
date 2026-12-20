import Foundation
import Testing
@testable import ZCCareCore

@Test func cleanupMeasuresFinishedWorkOnly() {
    var run = CleanupRun(permanent: false, stages: [.junk(["cache": 1_000_000, "logs": 49]), .packages([])])
    run.receive(.started("Cache"))
    #expect(run.fraction == 0 && run.bytes == 0)
    run.receive(.completed(.init(name: "cache", bytes: 65_536, count: 1)))
    #expect(run.fraction == 0.5 && run.bytes == 65_536 && !run.succeeded)
    run.receive(.completed(.init(name: "logs", bytes: 32, count: 3)))
    run.finish(stopped: false)
    #expect(run.succeeded && run.bytes == 65_568 && run.count == 4 && run.fraction == 1)
    run.receive(.started("Too late"))
    #expect(run.current == "Cache")
}

@Test func stoppedCleanupRetainsItsReceiptWithoutClaimingSuccess() {
    var run = CleanupRun(permanent: true, stages: [.junk(["logs": 18]), .ai([])])
    run.receive(.completed(.init(name: "logs", bytes: 18, count: 1)))
    run.finish(stopped: true)
    #expect(run.stopped && run.bytes == 18 && !run.succeeded)
}

@Test func skippedAndFailedRemovalsAreNotSuccesses() {
    for failures in [0, 1] {
        var run = CleanupRun(permanent: false, stages: [.junk(["cache": 52])])
        run.receive(.completed(.init(name: "cache", bytes: 0, count: 0, failures: failures)))
        run.finish(stopped: false)
        #expect(!run.succeeded && run.failures == failures)
    }
}

@Test func countsOnlyItemsReportedInTrash() {
    let gone = URL(fileURLWithPath: "/example/gone")
    let moved = URL(fileURLWithPath: "/example/moved")
    var removal = Removal()
    removal.trashed = [Trashed(original: moved, inTrash: URL(fileURLWithPath: "/example/Trash/moved"), identity: nil)]
    let cleared = Cleared(measured: [(gone, 1024), (moved, 64)], removal: removal, permanently: false, remeasure: { _ in 0 })
    #expect(cleared.removedCount == 1 && cleared.freed == 64)
}

@Test func isolatedReviewDropsAllOtherGroupsAndUpdates() {
    var choices = SmartSelection()
    let all: Set<SmartSelection.CleanupID> = [.junk("cache"), .junk("logs")]
    choices.clearAll()
    #expect(!choices.packages && !choices.cleanup)
    let sample = JunkEntry(name: "preview.cache", size: 65_536)
    choices.setEntries([sample], in: "cache", available: all)
    #expect(choices.entries == ["cache": [sample]])
    #expect(!choices.packages && !choices.includes(.junk("logs")))
    #expect(choices.stages(junk: ["cache": 500_000, "logs": 800_000], ai: [], packages: []) == [.junk(["cache": 500_000])])
}

@Test func missingFileIsNeverCountedAsRemoved() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let result = Removal.delete([url])
    let cleared = Cleared(measured: [(url, 64)], removal: result, permanently: true) { _ in 0 }
    #expect(cleared.removedCount == 0 && cleared.freed == 0)
}

@Test func isolatedCacheMoveReportsOnlyTheReviewedFile() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let cache = root.appendingPathComponent("Caches")
    try fm.createDirectory(at: cache, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let sample = cache.appendingPathComponent("preview.cache")
    let sibling = cache.appendingPathComponent("keep.cache")
    let destination = root.appendingPathComponent("moved.cache")
    let payload = Data(repeating: 83, count: 65_536)
    try payload.write(to: sample)
    try Data([42]).write(to: sibling)
    let spot = Junk(id: "test", title: "Test", detail: "", path: cache.path)
    let result = spot.clear(only: [sample.lastPathComponent], measure: { _ in 65_536 }) { urls, permanent in
        var removal = Removal()
        #expect(!permanent)
        #expect(urls.map(\.lastPathComponent) == ["preview.cache"])
        guard !permanent, urls.count == 1, let source = urls.first,
              source.resolvingSymlinksInPath().path == sample.resolvingSymlinksInPath().path else { return removal }
        do {
            try fm.moveItem(at: source, to: destination)
            removal.trashed = [Trashed(original: source, inTrash: destination, identity: nil)]
        } catch { Issue.record(error) }
        return removal
    }
    #expect(result.removedCount == 1 && result.removedBytes == 65_536)
    #expect(!fm.fileExists(atPath: sample.path))
    #expect(try Data(contentsOf: destination) == payload)
    #expect(try Data(contentsOf: sibling) == Data([42]))
}

@Test func packageWorkIsSeparateFromTheFinishedCleanup() {
    var run = CleanupRun(permanent: false, stages: [.junk(["logs": 128]), .packages([])])
    run.receive(.completed(.init(name: "Logs", bytes: 128, count: 1)))
    run.receive(.packages(43))
    #expect(run.pendingPackages == 43 && !run.finished)
    #expect(run.count == 1 && run.bytes == 128)
    run.finish(stopped: false)
    #expect(run.pendingPackages == nil && run.succeeded)
}
