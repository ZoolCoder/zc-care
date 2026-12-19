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
        private var attrs = attrlist()

        init(device: dev_t, visit: ((Entry) -> Bool)?) {
            self.device = device
            self.visit = visit
            attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            attrs.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_ERROR)
                | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_ACCTIME)
                | attrgroup_t(ATTR_CMN_FILEID)
            attrs.fileattr = attrgroup_t(ATTR_FILE_ALLOCSIZE)
        }

        mutating func run(from root: String, inode: UInt64) {
            let size = 128 * 1024
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
            defer { buffer.deallocate() }
            var folders = [Folder(path: root, inode: inode)]
            while !stopped, let folder = folders.popLast() {
                if Cancellation.requested { return stop() }
                guard let fd = open(folder) else {
                    complete = false
                    continue
                }
                read(fd, folder.path, buffer, size, into: &folders)
                close(fd)
            }
        }

        private mutating func stop() {
            stopped = true
            complete = false
        }

        /// Opens the folder its parent listed, refusing a link, and only when
        /// it is still that folder on the walk's device.
        private func open(_ folder: Folder) -> Int32? {
            let fd = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { return nil }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_dev == device, info.st_ino == folder.inode else {
                close(fd)
                return nil
            }
            return fd
        }

        private mutating func read(_ fd: Int32, _ path: String, _ buffer: UnsafeMutableRawPointer, _ size: Int,
                                   into folders: inout [Folder]) {
            while !stopped {
                let count = getattrlistbulk(fd, &attrs, buffer, size, 0)
                if count == 0 { return }
                guard count > 0 else {
                    complete = false
                    return
                }
                var entry = buffer
                for _ in 0..<count where !stopped {
                    take(entry, in: path, into: &folders)
                    entry += Int(entry.loadUnaligned(as: UInt32.self))
                }
                if Cancellation.requested { stop() }
            }
        }

        /// Reads one packed entry. Each attribute is there only when its bit
        /// is set in the returned set, in the order of the bits, but for the
        /// error, which comes right after the set.
        private mutating func take(_ entry: UnsafeMutableRawPointer, in folder: String, into folders: inout [Folder]) {
            var field = UnsafeRawPointer(entry) + 4
            let returned = field.loadUnaligned(as: attribute_set_t.self)
            field += MemoryLayout<attribute_set_t>.size
            func has(_ bit: Int32) -> Bool { returned.commonattr & attrgroup_t(bit) != 0 }
            var error: UInt32 = 0
            if has(ATTR_CMN_ERROR) {
                error = field.loadUnaligned(as: UInt32.self)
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
            var allocated: Int64 = 0
            if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
                allocated = field.loadUnaligned(as: off_t.self)
            }
            guard error == 0, let name, let type else {
                complete = false
                return
            }
            let kind = Self.kind(type)
            total += allocated
            // Only folders and visited entries need their path: making one
            // for every file costs more than reading it.
            guard kind == .folder || visit != nil else { return }
            let path = folder + "/" + String(cString: name)
            if kind == .folder {
                guard let inode else {
                    complete = false
                    return
                }
                folders.append(Folder(path: path, inode: inode))
            }
            if let visit, !visit(Entry(path: path, kind: kind, allocated: allocated,
                                       modified: Self.date(modified), accessed: Self.date(accessed))) {
                stop()
            }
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
}
