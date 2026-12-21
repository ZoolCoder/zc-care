import Foundation
import Testing
import ZCCareCore

@Test func cpuSharesIncludeNiceAndExcludeEarlierTicks() throws {
    let base = CPUTicks(user: 88, system: 24, idle: 300, nice: 20)
    let next = CPUTicks(user: 108, system: 39, idle: 360, nice: 25)
    let delta = try #require(next.change(from: base))
    #expect(delta.user == 0.25 && delta.system == 0.15)
    #expect(base.change(from: next) == nil)
    #expect(base.change(from: base) == nil)
}

@Test func cpuHistoryKeepsItsChannelsAndExportAlignedAcrossSleep() {
    var history = CPUHistory()
    let start = Date.now
    for tick in 0...151 {
        history.append((0.25, 0.15), at: start.addingTimeInterval(Double(tick)))
    }
    #expect(history.user.values.count == 150 && history.system.values.count == 150)
    #expect(history.total.values.last == 0.4)
    history.append((0.5, 0.25), at: start.addingTimeInterval(180))
    #expect(history.user.values == [0.5] && history.system.values == [0.25])
    #expect(history.total.values == [0.75])
    #expect(history.total.table(column: "CPU Load").hasSuffix("\t75.0\n"))
}

@Test func memoryRingDoesNotDoubleCountCachedFilesOrSwap() {
    let pages = MemoryPages(internal: 40, purgeable: 5, wired: 15, compressed: 10, external: 20)
    var mem = ZCCareCore.Memory(pressure: 25, total: 100, pages: pages, pageSize: 1)
    mem.swapUsed = 16
    #expect(mem.availableForApps == 40)
    #expect(mem.availableForApps == mem.free + mem.cached)
    mem.total = 59
    #expect(mem.availableForApps == nil)
    #expect(ZCCareCore.Memory(pressure: 20, used: 0, total: 100).availableForApps == nil)
}
