import Foundation
import Testing
import ZCCareCore

@Test func recommendationsOpenTheMatchingMonitor() {
    #expect(Advice.Action.freeUp.detail == .disk)
    #expect(Advice.Action.memory.detail == .memory)
    #expect(Advice.Action.cpu.detail == .cpu)
    #expect(Advice.Action.battery.detail == .battery)
    #expect(Advice.Action.security.detail == .protection)
    #expect(Advice.Action.updates.detail == .updates)
    #expect(Advice.Action.none.detail == nil)
}

@Test func unreadSecurityChecksKeepTheirReviewDestination() {
    let vitals = Vitals()
    #expect(vitals.advice(insecure: nil, updates: 7).action.detail == .protection)
    #expect(vitals.advice(insecure: 1, updates: 7).action.detail == .protection)
    #expect(vitals.advice(insecure: 0, updates: 7).action.detail == .updates)
    #expect(vitals.advice(insecure: 0, updates: 0).action.detail == nil)
}

private struct SpeedRunner: Runner {
    let result: CommandResult
    func run(_ executable: String, _ args: [String], env: [String: String]) async throws -> CommandResult {
        #expect(executable == "/usr/bin/networkQuality")
        #expect(args == ["-c"])
        return result
    }
}

@Test func speedTestUsesOnlyCompleteSuccessfulResults() async {
    let data = Data(#"{"dl_throughput":12000000,"ul_throughput":4500000,"base_rtt":12}"#.utf8)
    let result = await SpeedTest.measure(using: SpeedRunner(result: CommandResult(status: 0, stdout: data)))
    #expect(result?.up == 4500000)
    #expect(result?.latency == 12)
    for invalid in [CommandResult(status: 1, stdout: data), CommandResult(status: 0, stdout: data, exited: false),
                    CommandResult(status: 0, stdout: Data("{}".utf8))] {
        let measured = await SpeedTest.measure(using: SpeedRunner(result: invalid))
        #expect(measured == nil)
    }
}

@Test func cancelledSpeedTestDoesNotPublishResults() async {
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        let data = Data(#"{"dl_throughput":10,"ul_throughput":5}"#.utf8)
        return await SpeedTest.measure(using: SpeedRunner(result: CommandResult(status: 0, stdout: data)))
    }
    #expect(await task.value == nil)
}
