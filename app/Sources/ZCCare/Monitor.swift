import AppKit
import Observation
import ZCCareCore

/// Samples the Mac's vitals every two seconds while the Mac tab or the menu
/// bar's readings show: rates from the kernel each time and the disk every
/// ten seconds. For the Mac tab only, sensors every ten seconds, and devices
/// and battery health, which system_profiler is slow to give, each minute,
/// and the connection's addresses each time.
/// Each sample lands as one change, and only when something moved, so the
/// panel redraws at most once a tick.
@MainActor @Observable
final class Monitor {
    var vitals = Vitals()
    /// Set by the Store; what it names stays in the Free Up folders.
    var ignore = IgnoreList()
    var model = "Mac"
    /// The busiest processes, while the memory, CPU or battery detail is open.
    var top: [Proc] = []
    /// Rows readTop keeps for the panel's tiles.
    private let topCount = 6
    var order: Order? {
        didSet {
            guard order != oldValue else { return }
            top = []
            Task { await readTop() }
        }
    }
    /// Performance's own list, apart from the panel's, so each keeps its
    /// order when both show.
    var performanceTop: [Proc] = []
    /// What Performance shows, while it does: the order and how many rows.
    var performance: (order: Order, count: Int)?
    /// External drives, disk images and shares, while the panel shows.
    var volumes: [Volume] = []
    /// Volumes being ejected, by path.
    var ejecting: Set<String> = []
    private(set) var speed: SpeedTest?
    /// The primary service's addresses, router and DNS, for the Network
    /// detail.
    var connection: Connection?
    /// Paired sparklines use the last thirty readings of each sampler.
    var networkRates = RateHistory()
    var diskRates = RateHistory()
    /// CPU load and the share of memory used over the last five minutes,
    /// one reading a tick, for the CPU and Memory details.
    var cpuHistory = CPUHistory()
    var memoryHistory = Recent(capacity: 150)
    /// False until the panel's first read, when no connection still means
    /// unknown rather than offline.
    var connectionRead = false
    private var speedTask: Task<Void, Never>?
    private(set) var speedMeasuredAt: Date?
    private(set) var speedIssue: String?
    var testingSpeed: Bool { speedTask != nil }

    /// Keep the test alive while the user inspects another card. Cancelling
    /// propagates to ProcessRunner, which stops the networkQuality process.
    func startSpeedTest() {
        guard !testingSpeed else { return }
        speedIssue = nil
        speedTask = Task {
            defer { speedTask = nil }
            let result = await SpeedTest.measure(using: ProcessRunner(timeout: 120))
            guard !Task.isCancelled else { return }
            guard let result else {
                speedIssue = "Test failed. Check your connection and try again."
                return
            }
            speed = result
            speedMeasuredAt = .now
        }
    }

    func cancelSpeedTest() {
        speedTask?.cancel()
    }

    /// What each Free Up folder takes, once scanned.
    var junk: [String: Int64] = [:]
    // Reuse the scan's measurements for review. File names stay in memory.
    var junkEntries: [String: [JunkEntry]] = [:]
    var scanning = false
    private(set) var lastMeasuredCache: String?

    enum Order { case memory, cpu }

    /// Who reads the samples: the Mac tab wants them all, the menu bar only
    /// the cheap ones.
    enum Reader { case panel, bar }

    private var sampler = Sampler()
    private var loop: Task<Void, Never>?
    private(set) var readers: Set<Reader> = []
    /// While the Mac or its displays sleep nothing samples, as no one sees
    /// the readings; waking starts again afresh. Two flags, as the Mac can
    /// wake for upkeep with its displays still off.
    private var systemAsleep = false
    private var screensAsleep = false
    private var tick = 0
    /// The Trash's size at the last walk, and its folders' modified times then.
    private var trashRead: (stamps: [String: [Int]], size: Int64)?
    private let macmon = ["/opt/homebrew/bin/macmon", "/usr/local/bin/macmon"].first(where: FileManager.default.isExecutableFile)

    init() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let name = note.name
                MainActor.assumeIsolated { self?.power(name) }
            }
        }
    }

    func start(_ reader: Reader = .panel) {
        guard readers.insert(reader).inserted else { return }
        if reader == .panel {
            // The menu bar's loop does not read the disk: its last count is
            // from when the tab last showed.
            sampler.forgetDisk()
            diskRates = RateHistory()
            vitals.diskIO = nil
            // The tab opening reads the slow parts at once, and the
            // connection before them, so the Network detail never shows the
            // last one.
            tick = 0
            connection = sampler.connection()
            connectionRead = true
        }
        run()
    }

    func stop(_ reader: Reader = .panel) {
        if reader == .panel {
            connectionRead = false
        }
        readers.remove(reader)
        guard readers.isEmpty else { return }
        halt()
    }

    private func run() {
        guard loop == nil, !systemAsleep, !screensAsleep, !readers.isEmpty else { return }
        // Rates are differences from the last read: one from before a stop
        // would average over the whole gap.
        sampler.forgetRates()
        vitals.diskIO = nil
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func halt() {
        loop?.cancel()
        loop = nil
        // A gap would join two times as one line.
        cpuHistory = CPUHistory()
        memoryHistory.clear()
        networkRates = RateHistory()
        diskRates = RateHistory()
    }

    private func power(_ name: NSNotification.Name) {
        switch name {
        case NSWorkspace.willSleepNotification: systemAsleep = true
        case NSWorkspace.didWakeNotification: systemAsleep = false
        case NSWorkspace.screensDidSleepNotification: screensAsleep = true
        default: screensAsleep = false
        }
        if systemAsleep || screensAsleep {
            halt()
        } else if loop == nil {
            tick = 0
            run()
        }
    }

    private func sample() async {
        var v = vitals
        let now = Date.now
        var cpu = cpuHistory, memoryUsed = memoryHistory
        if let load = sampler.cpuLoad() {
            v.cpuLoad = load.user + load.system
            cpu.append(load, at: now)
        }
        v.memory = sampler.memory()
        if let memory = v.memory, memory.total > 0, memory.used > 0 {
            memoryUsed.append(Double(memory.used) / Double(memory.total), at: now)
        }
        v.network = sampler.network()
        var battery = sampler.battery()
        battery?.health = v.battery?.health
        battery?.capacity = v.battery?.capacity
        battery?.cycles = v.battery?.cycles
        v.battery = battery
        let panel = readers.contains(.panel)
        // Keeps the last rate through a read that gives none, so the row
        // does not blink.
        let diskSample = panel ? sampler.diskIO() : nil
        v.diskIO = panel ? diskSample ?? v.diskIO : nil
        if panel, case let now = sampler.connection(), now != connection { connection = now }
        if tick % 5 == 0 {
            v.disk = sampler.disk()
            if panel, let macmon, let r = try? await ProcessRunner(timeout: 15).run(macmon, ["pipe", "-s", "1", "-i", "200"], env: [:]) {
                v.sensors = Sensors.parse(macmon: r.stdout) ?? v.sensors
            }
        }
        if panel, tick % 30 == 0 { await readSystemProfile(into: &v) }
        // A stop while it waited cleared the history: writing the copies
        // back would bring it back, or overwrite a newer loop's readings.
        guard !Task.isCancelled else { return }
        // Written beside the vitals, so a tick stays one redraw.
        cpuHistory = cpu
        memoryHistory = memoryUsed
        networkRates.record(v.network, at: now)
        if let diskSample, readers.contains(.panel) { diskRates.recordDisk(diskSample, at: now) }
        if v != vitals { vitals = v }
        // Apart from the copy above, which would bring back a drive ejected
        // while it waited.
        if panel, tick % 5 == 0 { await readVolumes() }
        if panel, order != nil, tick % 2 == 1 { await readTop() }
        // A loop started since counts from 0; this one must not move it on.
        guard !Task.isCancelled else { return }
        tick += 1
    }

    /// The model name never changes, so the hardware is read only once.
    private func readSystemProfile(into v: inout Vitals) async {
        let hardware = model == "Mac" ? ["SPHardwareDataType"] : []
        let args = ["-json"] + hardware + ["SPPowerDataType", "SPBluetoothDataType"]
        guard let r = try? await ProcessRunner(timeout: 60).run("/usr/sbin/system_profiler", args, env: [:]) else { return }
        v.devices = Device.parse(systemProfiler: r.stdout)
        v.battery?.read(systemProfiler: r.stdout)
        guard !hardware.isEmpty else { return }
        let root = try? JSONSerialization.jsonObject(with: r.stdout) as? [String: Any]
        if let name = ((root?["SPHardwareDataType"] as? [[String: Any]])?.first?["machine_name"] as? String) {
            model = name
        }
    }

    func readVolumes() async {
        let next = await Task.detached { Sampler.volumes() }.value
        if next != volumes { volumes = next }
    }

    func readTop() async {
        guard let order, let next = await Self.busiest(order, count: topCount), self.order == order else { return }
        if next != top { top = next }
    }

    func readPerformanceTop() async {
        guard let wanted = performance,
              let next = await Self.busiest(wanted.order, count: wanted.count),
              performance?.order == wanted.order else { return }
        if next != performanceTop { performanceTop = next }
    }

    private static func busiest(_ order: Order, count: Int) async -> [Proc]? {
        let args = ["-Aceo", "pid=,pcpu=,rss=,uid=,ppid=,stat=,comm=", order == .memory ? "-m" : "-r"]
        guard let r = try? await ProcessRunner(timeout: 15).run("/bin/ps", args, env: [:]) else { return nil }
        return Array(Proc.parse(ps: r.output, detailed: true).prefix(count))
    }

    /// Sizes the Free Up folders on the walk threads, a few at a time:
    /// caches run to gigabytes in many small files.
    func scan() async {
        guard !scanning else { return }
        lastMeasuredCache = nil
        scanning = true
        defer { scanning = false }
        let open = runningApps()
        var spots: [(Junk, Set<String>)] = []
        for spot in Junk.spots(home: NSHomeDirectory()) { spots.append((spot, await keep(spot, open: open))) }
        await forEachConcurrently(spots, limit: Walks.width) { spot, keep in
            await Walks.run {
                let entries = spot.contents(keeping: keep).filter { $0.size > 0 }
                return (spot.id, spot.title, entries, entries.reduce(Int64(0)) { $0 + $1.size })
            }
        } each: { id, title, entries, size in
            junkEntries[id] = entries
            junk[id] = size
            lastMeasuredCache = title
        }
    }

    /// What clearing a folder leaves: open apps' caches, what running
    /// commands use, and what the ignore list names in it.
    func keep(_ spot: Junk, open: Set<String>) async -> Set<String> {
        let running = spot.id == "npx" ? spot.inUse(commands: await Self.commands()) : []
        return (spot.id == "caches" ? open : []).union(ignore.names(in: spot.path)).union(running)
    }

    /// Every running process's command line, from ps.
    nonisolated static func commands() async -> [String] {
        guard let r = try? await ProcessRunner(timeout: 15).run("/bin/ps", ["-Ao", "command"], env: [:]) else { return [] }
        return r.output.split(separator: "\n").map(String.init)
    }

    /// Open apps' bundle ids, names and vendors: their caches stay while
    /// they run. Chrome keeps its cache in Caches/Google, not its bundle id.
    func runningApps() -> Set<String> {
        var names = Set<String>()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let name = app.localizedName { names.insert(name) }
            if let id = app.bundleIdentifier {
                let parts = id.split(separator: ".")
                if parts.count > 2 { names.insert(String(parts[1])) }
            }
        }
        return names.union(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    func readDisk() { vitals.disk = sampler.disk() }

    /// What the health grade reads, for the Care window while the panel,
    /// which samples it all, is shut.
    func readHealth() async {
        let v = await watchSample(battery: vitals.battery?.capacity == nil)
        vitals.disk = v.disk
        vitals.memory = v.memory
        vitals.sensors = v.sensors ?? vitals.sensors
        if let battery = v.battery { vitals.battery = battery }
    }

    /// The vitals the background alerts need, read apart from the panel's
    /// loop; battery health, Bluetooth devices, the Trash and running apps
    /// only when asked, as the first three are slow.
    func watchSample(battery: Bool, trash: Bool = false, devices: Bool = false, apps: Bool = false) async -> Vitals {
        var v = Vitals()
        v.disk = sampler.disk()
        v.memory = sampler.memory()
        if let macmon, let r = try? await ProcessRunner(timeout: 15).run(macmon, ["pipe", "-s", "1", "-i", "200"], env: [:]) {
            v.sensors = Sensors.parse(macmon: r.stdout)
        }
        if battery, var b = sampler.battery(),
           let r = try? await ProcessRunner(timeout: 60).run("/usr/sbin/system_profiler", ["-json", "SPPowerDataType"], env: [:]) {
            b.read(systemProfiler: r.stdout)
            v.battery = b
        }
        let args = ["-Aceo", "pid=,pcpu=,rss=,uid=,ppid=,stat=,comm="]
        if apps, let r = try? await ProcessRunner(timeout: 15).run("/bin/ps", args, env: [:]) {
            let user = getuid()
            v.processes = Proc.parse(ps: r.output, detailed: true).filter { $0.uid == user }
        }
        if devices, let r = try? await ProcessRunner(timeout: 60).run("/usr/sbin/system_profiler", ["-json", "SPBluetoothDataType"], env: [:]) {
            v.devices = Device.parse(systemProfiler: r.stdout)
        }
        if trash { v.trash = await trashSize() }
        return v
    }

    /// What the Trash bins hold, walked again only once one of their folders
    /// changed since the last walk. A walk cancelled or cut short is not
    /// kept: its size would stand until the Trash next changed.
    private func trashSize() async -> Int64 {
        let home = NSHomeDirectory()
        let (volumes, stamps) = await Task.detached(priority: .utility) {
            let volumes = TrashBins.mountedVolumes()
            return (volumes, TrashBins.stamps(home: home, volumes: volumes))
        }.value
        if let last = trashRead, last.stamps == stamps { return last.size }
        let read = await Walks.run { TrashBins.read(home: home, volumes: volumes) }
        let size = read.bins.reduce(0) { $0 + $1.size }
        if read.complete, !Task.isCancelled { trashRead = (stamps, size) }
        return size
    }
}

// MARK: Actions

extension Store {
    /// Unmounts a volume and, for a drive, ejects it; Finder's own call,
    /// off the main thread as it waits for the disk.
    func eject(_ volume: Volume) async {
        guard !monitor.ejecting.contains(volume.path) else { return }
        monitor.ejecting.insert(volume.path)
        defer { monitor.ejecting.remove(volume.path) }
        let url = URL(fileURLWithPath: volume.path)
        let failure = await Task.detached { () -> NSError? in
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                return nil
            } catch {
                return error as NSError
            }
        }.value
        if let failure {
            let busy = failure.code == fBsyErr ? " An app is still using it." : ""
            message = Message(text: "“\(volume.name)” was not ejected: \(failure.localizedDescription)\(busy)", failed: true)
        }
        // A drive's other volumes go with it.
        await monitor.readVolumes()
    }

    /// Outside Caches: clearing caches must not clear the record of it.
    static let activityFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("dev.zoolcoder.zccare/activity.json")

    func record(_ kind: ActivityEntry.Kind, _ title: String, freed bytes: Int64 = 0, trashed: [Trashed]? = nil) {
        activity.add(ActivityEntry(kind: kind, title: title, bytes: bytes, trashed: trashed?.isEmpty == true ? nil : trashed))
        do {
            try activity.save(to: Self.activityFile)
        } catch {
            message = Message(text: "\(title) is done, but Put Back could not be saved: \(error.localizedDescription)", failed: true)
        }
    }

    /// Moves an entry's items out of the Trash to where they were. The
    /// entry stays, marked, and stops counting toward space freed. Found by
    /// value: the log can move under a row while an alert is up.
    func putBack(_ entry: ActivityEntry) {
        guard busy == nil, activity.entries.contains(entry), entry.putBack == nil,
              let items = entry.trashed, !items.isEmpty else { return }
        // Without Full Disk Access the Trash cannot be looked into, so ask first.
        guard Access.fullDisk else {
            switch Alerts.trashClosed(items) {
            case .finder:
                guard activity.entries.contains(entry) else { return }
                NSWorkspace.shared.activateFileViewerSelecting(items.map { URL(fileURLWithPath: $0.inTrash) })
                finderReturns.insert(entry.date)
                watchFinderReturns()
            case .grant: Access.openFullDiskSettings()
            case nil: break
            }
            return
        }
        guard entry.canPutBack else {
            message = Message(text: "\(entry.title) is no longer in the Trash, or something took its place.", failed: true)
            return
        }
        // What stays in the Trash keeps its Put Back for another try.
        var updated = entry
        let stuck = updated.putBackFromTrash()
        let remaining = Set(updated.putBack == nil ? updated.trashed ?? [] : [])
        let returned = items.filter { !remaining.contains($0) }
        finishReturn(entry, updated, returned, failed: stuck)
    }

    /// Watch only the receipts opened in Finder. Check again on activation
    /// if the user left Finder open past the short observation window.
    func watchFinderReturns() {
        guard !finderReturns.isEmpty, finderCheck == nil else { return }
        finderCheck = Task { [weak self] in
            defer { self?.finderCheck = nil }
            for _ in 0..<120 {
                guard let self, !finderReturns.isEmpty else { return }
                let pending = activity.entries.filter { finderReturns.contains($0.date) && $0.putBack == nil && $0.trashed != nil }
                finderReturns.formIntersection(pending.map(\.date))
                for entry in pending {
                    let (updated, returned) = await Walks.run {
                        var updated = entry
                        let returned = updated.reconcileFinderReturn()
                        return (updated, returned)
                    }
                    guard !returned.isEmpty, activity.entries.contains(entry) else { continue }
                    finishReturn(entry, updated, returned, failed: [])
                    for item in returned where item.matchesOriginal { Trashed.untag(item.original) }
                }
                guard !finderReturns.isEmpty else { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func finishReturn(_ entry: ActivityEntry, _ updated: ActivityEntry, _ restored: [Trashed], failed: [String]) {
        guard let index = activity.entries.firstIndex(of: entry) else { return }
        if !failed.isEmpty {
            message = Message(text: "Could not put back \(failed.joined(separator: ", ")).", failed: true)
        }
        guard !restored.isEmpty else { return }
        activity.entries[index] = updated
        if updated.putBack != nil { finderReturns.remove(entry.date) }
        if failed.isEmpty {
            let count = Self.counted(restored.count, "item")
            let location = restored.count == 1 ? "its original location" : "their original locations"
            message = Message(text: "Restored \(count) to \(location).", failed: false)
        }
        do { try activity.save(to: Self.activityFile) }
        catch { message = Message(text: "Items restored, but My Activity could not be saved. \(error.localizedDescription)", failed: true) }
        monitor.readDisk()
        putBackDone?(entry.kind, restored)
    }

    /// Whether an entry offers Put Back. Without Full Disk Access the Trash
    /// cannot be looked into: anything trashed offers it, and the click asks.
    static func mayPutBack(_ entry: ActivityEntry, fullDisk: Bool) -> Bool {
        fullDisk ? entry.canPutBack : entry.putBack == nil && !(entry.trashed ?? []).isEmpty
    }

    private func busyScanning() {
        message = Message(text: "A scan is still running. Clean up once it finishes.", failed: true)
    }

    /// Clears the folder, or only the entries picked in Cleanup's preview,
    /// whose sizes `picked` gives.
    func clean(_ spot: Junk, only picked: [JunkEntry]? = nil) async {
        guard !monitor.scanning else { return busyScanning() }
        if let user = await Self.user(of: spot) {
            message = Message(text: "\(spot.title) stays while \(user) is using it. Clear it once \(user) is done.", failed: true)
            return
        }
        let size = monitor.junk[spot.id] ?? 0
        let verb = deletesPermanently ? "permanently deletes" : "moves to the Trash"
        let what = picked.map {
            "This \(verb) " + Self.counted($0.count, "item") + ", \(Self.bytes($0.reduce(0) { $0 + $1.size })), in \(spot.path):\n"
                + Alerts.lines($0.map { "\($0.name) (\(Self.bytes($0.size)))" })
        } ?? "This \(verb) \(Self.bytes(size)) in \(spot.path)."
        let aftermath = deletesPermanently ? "It does not go to the Trash." : "My Activity can put it back until the Trash is emptied."
        guard busy == nil, Alerts.confirm("Clear \(spot.title)?", what + "\n\(aftermath)\n\n\(spot.detail)", button: "Clear"), busy == nil, !monitor.scanning else { return }
        busy = "Clearing \(spot.title)"
        defer { busy = nil }
        let keep = await monitor.keep(spot, open: monitor.runningApps())
        let only = picked.map { Set($0.map(\.name)) }
        let permanently = deletesPermanently
        // Each entry is measured as it goes, with the same keep set: the
        // scan's figure may count what an app opened since or the ignore
        // list now keeps.
        let cleared = await Task.detached { spot.clear(keeping: keep, only: only, permanently: permanently) }.value
        // Entries left out of the pick stay, and were not measured again.
        monitor.junkEntries[spot.id] = nil
        monitor.junk[spot.id] = only == nil ? cleared.left : max((monitor.junk[spot.id] ?? 0) - cleared.freed, 0)
        monitor.readDisk()
        record(.junk, spot.title, freed: cleared.freed, trashed: cleared.removal.trashed)
        message = Message(text: "\(spot.title): freed \(Self.bytes(cleared.freed))"
                          + cleared.removal.ending, failed: !cleared.removal.failures.isEmpty)
    }

    /// The Free Up folders Clean All clears: those with something in them,
    /// less the ones cleared by hand only.
    var spotsToCleanAll: [Junk] {
        Junk.spots(home: NSHomeDirectory()).filter { !$0.optional && (monitor.junk[$0.id] ?? 0) > 0 }
    }

    /// The confirmation and cleaner receive the same reviewed folders.
    func cleanSelected(_ amounts: [String: Int64], entries: [String: [JunkEntry]],
                       progress: @MainActor (CleanupRun.Event) -> Void) async -> Bool {
        guard !monitor.scanning else { busyScanning(); return false }
        let spots = spotsToCleanAll.filter { amounts[$0.id] != nil }
        guard spots.count == amounts.count, spots.allSatisfy({ monitor.junk[$0.id] == amounts[$0.id] }) else { return false }
        let permanent = deletesPermanently
        func amount(_ spot: Junk) -> Int64 {
            entries[spot.id]?.reduce(0) { $0 + $1.size } ?? amounts[spot.id] ?? 0
        }
        let total = spots.reduce(Int64(0)) { $0 + amount($1) }
        let list = spots.map { spot in
            let scope = entries[spot.id].map { " (\(Self.counted($0.count, "item")))" } ?? ""
            let name = entries[spot.id].flatMap { $0.count == 1 ? $0.first?.name : nil }
            return "\(spot.title)\(scope) · \(Self.bytes(amount(spot)))" + (name.map { "\n" + $0 } ?? "")
        }.joined(separator: "\n")
        guard busy == nil, !spots.isEmpty,
              Alerts.confirm("Clean up \(Self.bytes(total)) of system junk?", list + "\n\n" + (permanent
                                 ? "These files will be deleted permanently."
                                 : "You can restore files from My Activity until the Trash is emptied."),
                             button: permanent ? "Delete Permanently" : "Move to Trash"),
              busy == nil, !monitor.scanning, permanent == deletesPermanently,
              spots.allSatisfy({ monitor.junk[$0.id] == amounts[$0.id] }) else { return false }
        busy = "Cleaning up"
        defer { busy = nil }
        let (log, trashed) = await clean(spots, title: "System Junk", entries: entries, progress: progress)
        monitor.readDisk()
        message = nil
        record(.junk, "System Junk", freed: log.freed, trashed: trashed)
        return log.allDone
    }

    /// Clears the folders one after another and logs each: a line for what
    /// a folder freed, and one per entry that stayed, with why.
    func clean(_ spots: [Junk], title: String, entries: [String: [JunkEntry]] = [:],
               progress: @MainActor (CleanupRun.Event) -> Void = { _ in }) async -> (log: RunLog, trashed: [Trashed]) {
        let open = monitor.runningApps()
        var log = RunLog(title: title, permanent: deletesPermanently)
        var trashed: [Trashed] = []
        let permanently = deletesPermanently
        progress(.started("Checking open apps"))
        let commands = await Monitor.commands()
        for spot in spots {
            let name = entries[spot.id].flatMap { $0.count == 1 ? $0.first?.name : nil } ?? spot.title
            progress(.started(name))
            if let user = Self.user(of: spot, commands: commands) {
                progress(.completed(.init(name: name, bytes: 0, count: 0, failures: 1)))
                log.add(RunLog.Line(name: spot.title, detail: spot.path, size: 0, failure: "\(user) is using it"))
                continue
            }
            let keep = await monitor.keep(spot, open: open)
            let only = entries[spot.id].map { Set($0.map(\.name)) }
            let cleared = await Task.detached { spot.clear(keeping: keep, only: only, permanently: permanently) }.value
            monitor.junkEntries[spot.id] = nil
            monitor.junk[spot.id] = only == nil ? cleared.left : max((monitor.junk[spot.id] ?? 0) - cleared.freed, 0)
            let missed = max((only?.count ?? 0) - cleared.removedCount, cleared.removal.stayed)
            progress(.completed(.init(name: name, bytes: permanently ? cleared.freed : cleared.removedBytes,
                                      count: cleared.removedCount, failures: missed)))
            trashed += cleared.removal.trashed
            log.add(RunLog.Line(name: spot.title, detail: spot.path, size: cleared.freed))
            for failure in cleared.removal.failures {
                log.add(RunLog.Line(name: failure.name, detail: spot.path, size: 0, failure: failure.reason.label))
            }
        }
        return (log, trashed)
    }

    /// Who is using a folder now, when clearing it would pull files out
    /// from under a build, a simulator or an open attachment.
    nonisolated static func user(of spot: Junk, commands: [String]) -> String? {
        let running = { (id: String) in !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
        switch spot.id {
        case "xcode", "devicesupport", "simulators", "testdevices":
            if running("com.apple.dt.Xcode") { return "Xcode" }
            if running("com.apple.iphonesimulator") { return "Simulator" }
        case "mail":
            if running("com.apple.mail") { return "Mail" }
        case "gradle", "gradlewrapper":
            if commands.contains(where: { $0.contains("GradleDaemon") }) { return "A Gradle daemon" }
        default: break
        }
        return nil
    }

    nonisolated static func user(of spot: Junk) async -> String? {
        user(of: spot, commands: spot.id.hasPrefix("gradle") ? await Monitor.commands() : [])
    }

    /// The Finder empties the Trash: the app cannot read it without Full
    /// Disk Access. macOS asks once to let ZC Care control the Finder.
    func emptyTrash() async {
        let fullDisk = Access.fullDisk
        let undoable = activity.entries.filter { Self.mayPutBack($0, fullDisk: fullDisk) }
        let lost = undoable.isEmpty ? "" : "\n\n\(Self.counted(undoable.count, "cleanup")) in My Activity can no longer be put back."
        guard busy == nil, Alerts.confirm("Empty the Trash?", "What is in the Trash is deleted for good." + lost,
                                          button: "Empty Trash"), busy == nil else { return }
        busy = "Emptying the Trash"
        defer { busy = nil }
        let before = monitor.vitals.disk?.available ?? 0
        let failure = await self.failure("Finder refused") {
            try await ProcessRunner().run("/usr/bin/osascript", ["-e", #"tell application "Finder" to empty trash"#], env: [:])
        }
        monitor.readDisk()
        if failure == nil {
            // What those cleanups trashed already counts as freed; nothing is left to put back.
            let counted = undoable.reduce(Int64(0)) { $0 + $1.bytes }
            for index in activity.entries.indices where activity.entries[index].putBack == nil {
                activity.entries[index].trashed = nil
            }
            try? activity.save(to: Self.activityFile)
            record(.junk, "Trash Bins", freed: max((monitor.vitals.disk?.available ?? 0) - before - counted, 0))
        }
        message = failure.map { Message(text: "Trash not emptied. \($0)", failed: true) }
            ?? Message(text: "The Trash is empty.", failed: false)
    }

    func quit(_ app: NSRunningApplication) {
        guard busy == nil, Alerts.confirmQuit(app), !app.isTerminated else { return }
        guard app.terminate() else {
            message = Message(text: "Couldn’t quit \(app.localizedName ?? "the app").", failed: true)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            await monitor.readTop()
        }
    }

    /// "1 app", "2 apps"; `many` for words that do not just take an s.
    static func counted(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n) " + (n == 1 ? one : many ?? one + "s")
    }

    /// A size or rate in the fewest characters, for the menu bar: 155G,
    /// 3.2M, 7K.
    static func compact(_ n: Double) -> String {
        let units = ["B", "K", "M", "G", "T"]
        var value = max(n, 0), unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = value < 9.95 && unit > 0 ? String(format: "%.1f", value) : String(Int(value.rounded()))
        return digits + units[unit]
    }

    static func bytes(_ n: Int64, _ style: ByteCountFormatter.CountStyle = .file) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: style)
    }

    /// A transfer rate in KB and up, as Activity Monitor shows it: a quiet
    /// link reads 0 KB/s, not 481 bytes/s.
    static func rate(_ n: Int64) -> String {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: n) + "/s"
    }
}
