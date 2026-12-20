import Darwin
import Foundation

/// Walks a folder with getattrlistbulk: one call reads the names, types,
/// dates and sizes of a whole batch of entries, where FileManager's
/// enumerator asks for each file on its own and takes four to five times
/// as long.
///
/// Each folder is opened without following a link, and must be the folder
/// its parent listed, on the device the walk started on: one swapped for a
/// link, or a volume mounted inside, is not read, and the walk is then
/// incomplete. One descriptor is open at a time. A file with more than one
/// name counts once for each, as FileManager's sizes did.
public enum DiskWalk {
    public enum Kind: Sendable, Equatable { case file, folder, link, socket, pipe, other }

    public struct Entry: Sendable {
        public var path: String
        public var kind: Kind
        public var allocated: Int64
        public var modified: Date
        public var accessed: Date
    }

    public struct Result: Sendable, Equatable {
        public var allocated: Int64
        /// False when a folder could not be read in full, lay on another
        /// device, or the walk stopped early: what it did not read is unknown.
        public var complete: Bool
    }

    /// The bytes the file or folder takes on disk.
    public static func measure(_ path: String) -> Result {
        walk(path, visit: nil)
    }

    /// Hands each entry below `path` to `visit`, which returns false to stop
    /// the walk. The entry at `path` itself is not visited.
    public static func walk(_ path: String, visit: ((Entry) -> Bool)?) -> Result {
        var info = stat()
        guard lstat(path, &info) == 0 else { return Result(allocated: 0, complete: false) }
        guard info.st_mode & S_IFMT == S_IFDIR else { return Result(allocated: allocated(path, info), complete: true) }
        var walker = Walker(device: info.st_dev, visit: visit)
        walker.run(from: path, inode: info.st_ino)
        return Result(allocated: walker.total, complete: walker.complete)
    }

    /// All of a file's forks, as Finder counts it; the data fork's blocks
    /// when that cannot be read.
    static func allocated(_ path: String, _ info: stat) -> Int64 {
        var attrs = attrlist()
        attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attrs.fileattr = attrgroup_t(ATTR_FILE_ALLOCSIZE)
        var buffer = (UInt32(0), off_t(0))
        let read = withUnsafeMutableBytes(of: &buffer) {
            getattrlist(path, &attrs, $0.baseAddress, $0.count, UInt32(FSOPT_NOFOLLOW))
        }
        return read == 0 ? withUnsafeBytes(of: &buffer) { $0.loadUnaligned(fromByteOffset: 4, as: off_t.self) }
            : Int64(info.st_blocks) * 512
    }

    private struct Folder {
        var path: String
        var inode: UInt64
    }

    private struct Walker {
        let device: dev_t
        let visit: ((Entry) -> Bool)?
        var total: Int64 = 0
        var complete = true
        var stopped = false

        init(device: dev_t, visit: ((Entry) -> Bool)?) {
            self.device = device
            self.visit = visit
        }

        mutating func run(from root: String, inode: UInt64) {
            let buffer = Batch()
            defer { buffer.free() }
            var folders = [Folder(path: root, inode: inode)]
            while !stopped, let folder = folders.popLast() {
                if Cancellation.requested { return stop() }
                guard let fd = DiskWalk.open(folder.path, inode: folder.inode, device: device) else {
                    complete = false
                    continue
                }
                let whole = DiskWalk.list(fd, into: buffer) { entry in
                    take(entry, in: folder.path, into: &folders)
                    return !stopped
                }
                if !whole { complete = false }
                close(fd)
            }
        }

        private mutating func stop() {
            stopped = true
            complete = false
        }

        private mutating func take(_ entry: Listed?, in folder: String, into folders: inout [Folder]) {
            guard let entry else {
                complete = false
                return
            }
            total += entry.allocated
            // Only folders and visited entries need their path: making one
            // for every file costs more than reading it.
            guard entry.kind == .folder || visit != nil else { return }
            let path = folder + "/" + String(cString: entry.name)
            if entry.kind == .folder {
                guard let inode = entry.inode else {
                    complete = false
                    return
                }
                folders.append(Folder(path: path, inode: inode))
            }
            if let visit, !visit(Entry(path: path, kind: entry.kind, allocated: entry.allocated,
                                       modified: DiskWalk.date(entry.modified), accessed: DiskWalk.date(entry.accessed))) {
                stop()
            }
        }
    }

    /// A buffer getattrlistbulk fills with a batch of entries.
    final class Batch {
        static let size = 128 * 1024
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)

        func free() { bytes.deallocate() }
    }

    /// One entry of a batch, read in place: its name points into the batch.
    struct Listed {
        var name: UnsafePointer<CChar>
        var kind: Kind
        var inode: UInt64?
        var links: UInt32
        /// A volume is mounted on this folder.
        var mountPoint: Bool
        var allocated: Int64
        /// The bytes of `allocated` no other file shares, as clones do:
        /// all of it where the volume does not say.
        var owned: Int64
        var modified: timespec
        var accessed: timespec
    }

    /// Opens the folder its parent listed, refusing a link, and only when
    /// it is still that folder on the walk's device. An app's container can
    /// be interrupted while macOS checks access to it, now and then when
    /// several threads open them at once: that is tried again.
    static func open(_ path: String, inode: UInt64, device: dev_t) -> Int32? {
        var fd = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        for _ in 0..<3 where fd < 0 && errno == EINTR {
            fd = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_dev == device, info.st_ino == inode else {
            close(fd)
            return nil
        }
        return fd
    }

    /// Hands each entry of the open folder to `take`, nil for one that could
    /// not be read, until `take` returns false. False when the folder was not
    /// read to its end: it could not be, `take` stopped, or the walk was
    /// cancelled, which is checked once a batch.
    static func list(_ fd: Int32, into batch: Batch, _ take: (Listed?) -> Bool) -> Bool {
        var attrs = attrlist()
        attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attrs.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_ERROR)
            | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_ACCTIME)
            | attrgroup_t(ATTR_CMN_FILEID)
        attrs.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        attrs.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)
        attrs.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)
        while true {
            let count = getattrlistbulk(fd, &attrs, batch.bytes, Batch.size, UInt64(FSOPT_ATTR_CMN_EXTENDED))
            if count == 0 { return true }
            guard count > 0 else { return false }
            var entry = UnsafeRawPointer(batch.bytes)
            for _ in 0..<count {
                guard take(listed(entry)) else { return false }
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
            if Cancellation.requested { return false }
        }
    }

    /// Reads one packed entry. Each attribute is there only when its bit
    /// is set in the returned set, in the order of the bits, but for the
    /// error, which comes right after the set.
    static func listed(_ entry: UnsafeRawPointer) -> Listed? {
        var field = entry + 4
        let returned = field.loadUnaligned(as: attribute_set_t.self)
        field += MemoryLayout<attribute_set_t>.size
        func has(_ bit: Int32) -> Bool { returned.commonattr & attrgroup_t(bit) != 0 }
        func hasFile(_ bit: Int32) -> Bool { returned.fileattr & attrgroup_t(bit) != 0 }
        if has(ATTR_CMN_ERROR) {
            guard field.loadUnaligned(as: UInt32.self) == 0 else { return nil }
            field += 4
        }
        var name: UnsafePointer<CChar>?
        if has(ATTR_CMN_NAME) {
            let reference = field.loadUnaligned(as: attrreference_t.self)
            name = (field + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
            field += MemoryLayout<attrreference_t>.size
        }
        var type: UInt32?
        if has(ATTR_CMN_OBJTYPE) {
            type = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var modified = timespec(), accessed = timespec()
        if has(ATTR_CMN_MODTIME) {
            modified = field.loadUnaligned(as: timespec.self)
            field += MemoryLayout<timespec>.size
        }
        if has(ATTR_CMN_ACCTIME) {
            accessed = field.loadUnaligned(as: timespec.self)
            field += MemoryLayout<timespec>.size
        }
        var inode: UInt64?
        if has(ATTR_CMN_FILEID) {
            inode = field.loadUnaligned(as: UInt64.self)
            field += 8
        }
        var mountPoint = false
        if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 {
            mountPoint = field.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
            field += 4
        }
        var links: UInt32 = 1
        if hasFile(ATTR_FILE_LINKCOUNT) {
            links = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var allocated: Int64 = 0
        if hasFile(ATTR_FILE_ALLOCSIZE) {
            allocated = field.loadUnaligned(as: off_t.self)
            field += MemoryLayout<off_t>.size
        }
        // The extended common attributes come last, in the fork group.
        var owned = allocated
        if returned.forkattr & attrgroup_t(ATTR_CMNEXT_PRIVATESIZE) != 0 {
            owned = min(max(field.loadUnaligned(as: off_t.self), 0), allocated)
        }
        guard let name, let type else { return nil }
        return Listed(name: name, kind: kind(type), inode: inode, links: links, mountPoint: mountPoint, allocated: allocated,
                      owned: owned, modified: modified, accessed: accessed)
    }

    static func kind(_ type: UInt32) -> Kind {
        switch type {
        case VREG.rawValue: .file
        case VDIR.rawValue: .folder
        case VLNK.rawValue: .link
        case VSOCK.rawValue: .socket
        case VFIFO.rawValue: .pipe
        default: .other
        }
    }

    static func date(_ time: timespec) -> Date {
        Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
    }
}

extension DiskWalk {
    /// Folder sizes down to `depth` folders below a root, each holding
    /// everything below it.
    public struct FolderSizes: Sendable, Equatable {
        public var sizes: [String: Int64]
        /// What deleting each folder frees at least: its files' blocks that
        /// no file shares. Clones of each other inside the folder count
        /// nothing here, though deleting the folder frees them too.
        public var owned: [String: Int64] = [:]
        /// Folders holding something that could not be read, and every
        /// folder above them: their sizes are at least what they show.
        public var unread: Set<String>
        /// Optional file detail for the requested levels only. These bytes already count toward sizes.
        public var files: [String: Int64] = [:]
    }

    // The unified root already exposes the Data volume via firmlinks.
    // Never descend into its second view, external disks or device nodes.
    static func inStartupTree(_ path: String) -> Bool {
        !["/System/Volumes", "/Volumes", "/dev"].contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    // getattrlistbulk returns the backing directory's ID at these boundaries.
    // Use the visible ID only at OS-declared firmlinks. open still verifies
    // both device and inode and refuses symlinks.
    private static let firmlinks: Set<String> = {
        let table = (try? String(contentsOfFile: "/usr/share/firmlinks", encoding: .utf8)) ?? ""
        return Set(table.split(separator: "\n").compactMap { $0.split(separator: "\t").first.map(String.init) })
    }()

    static func startupInode(_ path: String, listed: UInt64, device: dev_t) -> UInt64 {
        guard firmlinks.contains(path) else { return listed }
        var info = stat()
        guard lstat(path, &info) == 0, info.st_dev == device, info.st_mode & S_IFMT == S_IFDIR else { return listed }
        return info.st_ino
    }

    /// Measures the folders down to `depth` below `root` on `width` threads
    /// that share the folders still to read, so one big folder does not
    /// leave the others idle. Like `du -x`, it stays on the root's device,
    /// passing over a volume mounted inside without opening it, and follows
    /// no link; folders whose name ends in one of `skipped` are not read at all. Nil when the root is not a folder or the walk was
    /// cancelled: a part of the tree must not pass for all of it.
    ///
    /// A file with more than one name counts once, as du counts it, under
    /// the first by path of the folders it appears in: then which thread met
    /// it first does not move it from one folder to another between scans.
    /// Only files with more than one name are remembered for that.
    public static func folderSizes(_ root: String, depth: Int, skipping skipped: [String] = [], width: Int,
                                   includeFiles: Bool = false, startup: Bool = false, stallLimit: TimeInterval? = nil,
                                   visiting: (@Sendable (String) -> Void)? = nil) -> FolderSizes? {
        var info = stat()
        guard lstat(root, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        let device = info.st_dev
        let frontier = Frontier(Job(path: root, inode: info.st_ino, depth: 0, shown: root))
        var template = Tally(device: device, depth: depth, skipped: skipped)
        template.includeFiles = includeFiles
        template.startup = startup
        template.visiting = visiting
        if let stallLimit {
            guard let measured = frontier.map(template, width: width, stallLimit: stallLimit) else { return nil }
            return merged([measured], root: root)
        }
        let tallies = parallelMap(Array(0..<max(width, 1)), width: width) { [template] _ in
            var tally = template
            tally.run(frontier)
            return tally
        }
        guard !frontier.stopped, !Cancellation.requested else { return nil }
        let all = tallies.compactMap { $0 }
        guard all.count == tallies.count else { return nil }
        return merged(all, root: root)
    }

    /// The tallies' sizes, each linked file in the folder that owns it, and
    /// each folder holding all below it.
    private static func merged(_ tallies: [Tally], root: String) -> FolderSizes {
        var own: [String: Int64] = [:]
        var files: [String: Int64] = [:]
        var ownUnshared: [String: Int64] = [:]
        var unreadHere: Set<String> = []
        var links: [UInt64: Linked] = [:]
        for tally in tallies {
            files.merge(tally.files, uniquingKeysWith: +)
            own.merge(tally.sizes, uniquingKeysWith: +)
            ownUnshared.merge(tally.owned, uniquingKeysWith: +)
            unreadHere.formUnion(tally.unread)
            links.merge(tally.links) { $0.folder <= $1.folder ? $0 : $1 }
        }
        for linked in links.values {
            if let name = linked.path { files[name] = linked.bytes }
            own[linked.folder, default: 0] += linked.bytes
            ownUnshared[linked.folder, default: 0] += linked.owned
        }
        return FolderSizes(sizes: rolledUp(own, root: root), owned: rolledUp(ownUnshared, root: root),
                           unread: Set(unreadHere.flatMap { lineage($0, root: root) }), files: files)
    }

    /// Each folder's bytes plus those of every folder below it.
    private static func rolledUp(_ own: [String: Int64], root: String) -> [String: Int64] {
        var sizes: [String: Int64] = [:]
        for (path, bytes) in own {
            for folder in lineage(path, root: root) { sizes[folder, default: 0] += bytes }
        }
        return sizes
    }

    /// The folder and those above it, up to the root.
    private static func lineage(_ path: String, root: String) -> [String] {
        var folders = [path]
        var folder = path
        while folder != root, folder.count > root.count {
            folder = (folder as NSString).deletingLastPathComponent
            folders.append(folder)
        }
        return folders
    }

    /// A folder to read, and the shown folder its files count toward: itself
    /// down to the depth shown, the one it lies in below that.
    private struct Job {
        var path: String
        var inode: UInt64
        var depth: Int
        var shown: String
    }

    private struct Linked {
        var path: String?
        var folder: String
        var bytes: Int64
        var owned: Int64
    }

    /// The folders still to read, shared by the threads. A thread finds the
    /// walk over when none is left and no other thread is reading one, which
    /// could still find more.
    private final class Frontier: @unchecked Sendable {
        private let condition = NSCondition()
        private var jobs: [Job]
        private var reading = 0
        private var cancelled = false

        init(_ root: Job) { jobs = [root] }

        var stopped: Bool {
            condition.lock()
            defer { condition.unlock() }
            return cancelled
        }

        // A provider may block inside open(2) even after cancellation. Publish
        // completed directories under the frontier lock. On a prolonged stall
        // seal the map, marking every outstanding branch as a lower bound.
        // The pool bounds blocked calls across repeated scans.
        private static let readers: OperationQueue = {
            let pool = OperationQueue()
            pool.maxConcurrentOperationCount = 16
            pool.qualityOfService = .utility
            return pool
        }()
        private var active: [Int: String] = [:]
        private var partial: Tally?
        private var lastProgress = SuspendingClock.now

        func map(_ template: Tally, width: Int, stallLimit: TimeInterval) -> Tally? {
            condition.lock()
            defer { partial = nil; condition.unlock() }
            partial = template
            for worker in 0..<max(width, 1) {
                Self.readers.addOperation { [self] in
                    var tally = template
                    tally.run(self, worker: worker)
                }
            }
            while reading > 0 || !jobs.isEmpty {
                if Cancellation.requested { cancelled = true; condition.broadcast(); return nil }
                if lastProgress.duration(to: .now) >= .seconds(stallLimit) {
                    cancelled = true
                    condition.broadcast()
                    guard partial?.sizes.isEmpty == false else { return nil }
                    for path in Set(active.values).union(jobs.map(\.shown)) {
                        partial?.unread.insert(path)
                        partial?.sizes[path, default: 0] += 0
                    }
                    jobs.removeAll()
                    break
                }
                condition.wait(until: Date(timeIntervalSinceNow: 0.1))
            }
            return partial
        }

        func next(worker: Int? = nil) -> Job? {
            condition.lock()
            defer { condition.unlock() }
            while true {
                if Cancellation.requested { cancelled = true }
                if !cancelled, let job = jobs.popLast() {
                    reading += 1
                    if let worker { active[worker] = job.shown }
                    return job
                }
                if cancelled || reading == 0 {
                    condition.broadcast()
                    return nil
                }
                // A thread waiting here sees a cancellation within the tick.
                condition.wait(until: Date(timeIntervalSinceNow: 0.05))
            }
        }

        func finish(adding found: [Job], worker: Int? = nil, result: Tally? = nil) {
            condition.lock()
            defer { condition.unlock() }
            guard !cancelled else { return }
            if let worker, let result {
                partial?.collect(result)
                active[worker] = nil
                lastProgress = .now
            }
            jobs += found
            reading -= 1
            condition.broadcast()
        }
    }

    /// What one thread measured.
    private struct Tally {
        var includeFiles = false
        var startup = false
        var files: [String: Int64] = [:]
        var visiting: (@Sendable (String) -> Void)?
        let device: dev_t
        let depth: Int
        let skipped: [String]
        var sizes: [String: Int64] = [:]
        var owned: [String: Int64] = [:]
        var unread: Set<String> = []
        var links: [UInt64: Linked] = [:]

        init(device: dev_t, depth: Int, skipped: [String]) {
            self.device = device
            self.depth = depth
            self.skipped = skipped
        }

        mutating func collect(_ other: Tally) {
            files.merge(other.files, uniquingKeysWith: +)
            sizes.merge(other.sizes, uniquingKeysWith: +)
            owned.merge(other.owned, uniquingKeysWith: +)
            unread.formUnion(other.unread)
            links.merge(other.links) {
                ($0.folder, $0.path ?? "") <= ($1.folder, $1.path ?? "") ? $0 : $1
            }
        }

        mutating func run(_ frontier: Frontier, worker: Int? = nil) {
            let batch = Batch()
            defer { batch.free() }
            var count = 0
            while let job = frontier.next(worker: worker) {
                count += 1
                if job.depth < 6 || count.isMultiple(of: 128) { visiting?(job.path) }
                var found: [Job] = []
                if let worker {
                    var directory = self
                    directory.read(job, batch, into: &found)
                    frontier.finish(adding: found, worker: worker, result: directory)
                } else {
                    read(job, batch, into: &found)
                    frontier.finish(adding: found)
                }
            }
        }

        private mutating func read(_ job: Job, _ batch: Batch, into found: inout [Job]) {
            guard let fd = DiskWalk.open(job.path, inode: job.inode, device: device) else {
                unread.insert(job.shown)
                if sizes[job.shown] == nil { sizes[job.shown] = 0 }
                return
            }
            defer { close(fd) }
            var bytes: Int64 = 0, unshared: Int64 = 0
            // Keep the same three levels inside each home as a Home scan.
            let limit = startup && depth == 3 && job.depth < 6 && job.path.hasPrefix("/Users/") ? 5 : depth
            let whole = DiskWalk.list(fd, into: batch) { entry in
                guard let entry else {
                    unread.insert(job.shown)
                    return true
                }
                if take(entry, in: job, into: &found, limit: limit) {
                    bytes += entry.allocated
                    unshared += entry.owned
                }
                return true
            }
            if !whole { unread.insert(job.shown) }
            sizes[job.shown, default: 0] += bytes
            owned[job.shown, default: 0] += unshared
        }

        /// Whether the entry's bytes count toward its folder now: not for a
        /// folder, which is read on its own, nor for a file with more than
        /// one name, counted once all are known.
        private mutating func take(_ entry: Listed, in job: Job, into found: inout [Job], limit: Int) -> Bool {
            if entry.kind == .folder {
                guard !entry.mountPoint else { return false }
                let name = String(cString: entry.name)
                guard !skipped.contains(where: { name.hasSuffix($0) }) else { return false }
                guard let inode = entry.inode else {
                    unread.insert(job.shown)
                    return false
                }
                let path = job.path == "/" ? "/" + name : job.path + "/" + name
                if startup && (job.path == "/" || job.path == "/System") && !DiskWalk.inStartupTree(path) { return false }
                let visible = startup && (job.path == "/" || path.hasPrefix("/System/") || path.hasPrefix("/usr/"))
                    ? DiskWalk.startupInode(path, listed: inode, device: device) : inode
                let depth = job.depth + 1
                found.append(Job(path: path, inode: visible, depth: depth, shown: depth <= limit ? path : job.shown))
                return false
            }
            let path = includeFiles && job.depth < limit && entry.kind == .file
                ? (job.path == "/" ? "/" : job.path + "/") + String(cString: entry.name) : nil
            if let path { files[path] = entry.links > 1 ? 0 : entry.allocated }
            guard entry.links > 1, let inode = entry.inode else { return true }
            if links[inode].map({ (job.shown, path ?? "") < ($0.folder, $0.path ?? "") }) ?? true {
                links[inode] = Linked(path: path, folder: job.shown, bytes: entry.allocated, owned: entry.owned)
            }
            return false
        }
    }
}
