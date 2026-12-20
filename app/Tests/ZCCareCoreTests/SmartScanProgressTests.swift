import Testing
import ZCCareCore

@Test func scanHighlightsOutstandingWorkAndSkipsFinishedCards() {
    var progress = SmartScanProgress()
    #expect(progress.current == .caches)
    #expect(progress.fraction == 0)
    progress.finish(.system)
    progress.finish(.system)
    #expect(progress.finished.count == 1)
    #expect(progress.isFinished(.protection))
    #expect(progress.current == .caches)
    progress.finish(.disk)
    progress.finish(.caches)
    #expect(!progress.isFinished(.cleanup))
    #expect(progress.current == .ai)
    progress.finish(.ai)
    #expect(progress.isFinished(.cleanup))
    #expect(progress.current == .agents)
}

@Test func scanCompletionWaitsForTheLastReadInAnyOrder() {
    for last in SmartScanProgress.Read.allCases {
        var progress = SmartScanProgress()
        for read in SmartScanProgress.Read.allCases.reversed() where read != last {
            progress.finish(read)
        }
        #expect(progress.current == last)
        #expect(progress.fraction < 1)
        #expect(!progress.isFinished(last.group))
        progress.finish(last)
        #expect(progress.current == nil)
        #expect(progress.fraction == 1)
        #expect(SmartScanProgress.Group.allCases.allSatisfy(progress.isFinished))
    }
}
