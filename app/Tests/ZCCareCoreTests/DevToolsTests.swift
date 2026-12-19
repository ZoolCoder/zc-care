import Foundation
import Testing
@testable import ZCCareCore

private let df = """
{"Active":"2","Reclaimable":"1.2GB (50%)","Size":"2.4GB","TotalCount":"5","Type":"Images"}
{"Active":"1","Reclaimable":"0B (0%)","Size":"12.5kB","TotalCount":"1","Type":"Containers"}
{"Active":"0","Reclaimable":"512MB","Size":"512MB","TotalCount":"7","Type":"Build Cache"}
"""

@Test func dockerDfParsesEachKind() {
    let usage = Docker.parse(df: df)
    #expect(usage.map(\.type) == ["Images", "Containers", "Build Cache"])
    #expect(usage[0] == DockerUsage(type: "Images", total: 5, active: 2, size: 2_400_000_000, reclaimable: 1_200_000_000))
    #expect(usage[1].size == 12_500)
    #expect(usage[1].reclaimable == 0)
    #expect(usage[2].reclaimable == 512_000_000)
}

@Test func dockerDfSkipsLinesItCannotRead() {
    #expect(Docker.parse(df: "Cannot connect to the Docker daemon\n").isEmpty)
    #expect(Docker.parse(df: "").isEmpty)
}

@Test func dockerUsageIsNilWhenTheDaemonDoesNotAnswer() async {
    let down = FakeRunner(outputs: ["--context": CommandResult(status: 1, stderr: "Cannot connect to the Docker daemon")])
    #expect(await Docker.usage(docker: "docker", env: [:], runner: down) == nil)
    let up = FakeRunner(outputs: ["--context": ok(df)])
    #expect(await Docker.usage(docker: "docker", env: [:], runner: up)?.count == 3)
}

@Test func dockerPrunesTakeNoPromptsAndTouchOnlyWhatIsUnused() {
    #expect(Docker.pruneBuildCache == ["builder", "prune", "--force"])
    #expect(Docker.pruneDanglingImages == ["image", "prune", "--force"])
}

@Test func xcodeSpotsListWhatExistsBiggestFirst() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-xcode-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    func fill(_ path: String, bytes: Int) throws {
        let folder = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: bytes).write(to: folder.appendingPathComponent("f"))
    }
    try fill("Library/Developer/Xcode/DerivedData", bytes: 10_000)
    try fill("Library/Developer/Xcode/Archives", bytes: 200_000)
    try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport"),
                                            withIntermediateDirectories: true)
    let spots = XcodeSpots.find(home: home.path)
    #expect(spots.map(\.id) == ["archives", "xcode"])
    #expect(spots[0].busyBundleIDs == ["com.apple.dt.Xcode"])
    #expect(spots[0].size > spots[1].size)
}

/// Answers a build cache prune by the flag it carries; records each prune.
private final class PruneRecorder: Runner, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var prunes: [[String]] { lock.withLock { calls } }
    let known: Set<String>

    init(knows known: Set<String>) { self.known = known }

    func run(_ executable: String, _ args: [String], env: [String: String]) async throws -> CommandResult {
        guard args.contains("prune") else { return CommandResult(status: 1) }
        lock.withLock { calls.append(Array(args.drop { $0 != "builder" })) }
        let flag = args.first { $0.hasPrefix("--") && $0 != "--force" && $0 != "--context" } ?? ""
        return known.contains(flag) ? CommandResult(status: 0) : CommandResult(status: 125, stderr: "unknown flag: \(flag)")
    }
}

@Test func anOlderDockerCapsTheBuildCacheWithTheFlagItKnows() async throws {
    let current = PruneRecorder(knows: ["--max-used-space"])
    #expect(try await Docker.step("/d", Docker.capBuildCache, env: [:], runner: current).status == 0)
    #expect(current.prunes == [Docker.capBuildCache])

    let older = PruneRecorder(knows: ["--keep-storage"])
    #expect(try await Docker.step("/d", Docker.capBuildCache, env: [:], runner: older).status == 0)
    #expect(older.prunes == [Docker.capBuildCache, Docker.capBuildCacheOlder])

    let neither = PruneRecorder(knows: [])
    let refused = try await Docker.step("/d", Docker.capBuildCache, env: [:], runner: neither)
    #expect(refused.status != 0 && refused.stderr == Docker.capRefused)

    // Other steps are not asked twice.
    #expect(try await Docker.step("/d", Docker.pruneBuildCache, env: [:], runner: neither).stderr != Docker.capRefused)
}
