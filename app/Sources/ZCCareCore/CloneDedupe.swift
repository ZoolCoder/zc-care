import Foundation

/// A file in a node_modules folder as the scan read it.
public struct CloneFile: Sendable, Equatable {
    public var path: String
    /// Device, inode, size, modified time and changed time: what must still
    /// hold when the file is replaced.
    var stamp: [UInt64]
}

/// Files under node_modules with the same bytes. The first is the source
/// the others become clones of.
public struct CloneGroup: Sendable, Equatable {
    public var size: Int64
    var hash: String
    public var files: [CloneFile]

    public var saving: Int64 { size * Int64(max(files.count - 1, 0)) }
}

/// What a scan found: the groups to share, and the clones a stopped run
/// may have left, for the run to remove once it is asked to.
public struct CloneScan: Sendable, Equatable {
    public var groups: [CloneGroup]
    var leftovers: [String]

    public var copies: Int { groups.reduce(0) { $0 + $1.files.count - 1 } }
    public var saving: Int64 { groups.reduce(0) { $0 + $1.saving } }
}

public struct CloneReport: Sendable, Equatable {
    /// The copies now sharing their source's blocks.
    public var replaced = 0
    /// Their sizes added up: copies already sharing blocks some other way
    /// free less, so this is the most it can be.
    public var saved: Int64 = 0
    /// Copies left as they were because a check or a step failed, or the
    /// run was cancelled before them.
    public var kept = 0
    /// Copies whose swap took another file and could not be undone: the
    /// clone holds the name, and what the swap took sits beside it under
    /// the clone's temporary name.
    public var stranded: [String] = []

    public init(replaced: Int = 0, saved: Int64 = 0, kept: Int = 0, stranded: [String] = []) {
        self.replaced = replaced
        self.saved = saved
        self.kept = kept
        self.stranded = stranded
    }
}

/// Shares the blocks of identical files across node_modules folders: each
/// copy is replaced by an APFS clone of one of them. A clone reads the same,
/// and writing to it copies the block it writes, so no project sees another's
/// edits. A hard link would, which is why there is none here.
///
/// Every change goes through descriptors: a folder is opened from its root
/// one name at a time, refusing links, and the files are opened in it. A
/// folder renamed or swapped for a link after the scan then cannot steer a
/// clone, a rename or a removal outside the root.
public enum CloneDedupe {
    /// Below this a clone saves too little to be worth the rename.
    public static let minimum: Int64 = 16 * 1024
    /// A file changed this recently may be in the middle of an install.
    static let settle: TimeInterval = 600
    /// A marked clone left by a run that stopped halfway is removed once
    /// it has not changed for this long.
    static let staleAfter: TimeInterval = 86400
    /// Flags that block the rename or that a metadata copy must not touch:
    /// clearing UF_COMPRESSED on a compressed clone would empty it.
    static let untouchable = UInt32(UF_IMMUTABLE | UF_APPEND | UF_COMPRESSED | SF_IMMUTABLE | SF_APPEND)
    static let tempPrefix = ".zccare-clone-"
    /// The attribute a clone carries until it has taken the target's place,
    /// so only clones this code made are ever swept.
    static let mark = "dev.zoolcoder.zccare.clone"
    private static let prefix = 4096

    /// What happens between making a clone and checking it; tests stand in
    /// for a process that meddles with the folder there.
    typealias Meddle = (_ folder: Int32, _ temp: String) -> Void

    /// Same-size files on one volume first, then their first bytes, then
    /// their SHA-256. Biggest saving first. It reads and changes nothing.
    /// Folders are read, and same-size sets hashed, a few at a time.
    public static func scan(roots: [URL], now: Date = .now, owner: uid_t = getuid(), depth: Int = 6) -> CloneScan {
        var folders: [String] = []
        for root in resolved(roots) {
            ProjectDependencies.walk(URL(fileURLWithPath: root), depth: depth) { folder in
                if folder.lastPathComponent == "node_modules" { folders.append(folder.path) }
            }
        }
        let cutoff = now.addingTimeInterval(-settle)
        var bySize: [[UInt64]: [CloneFile]] = [:]
        var leftovers: [String] = []
        for found in parallelMap(folders, width: workers, { candidates(in: $0, owner: owner, before: cutoff) }).compactMap({ $0 }) {
            leftovers += found.leftovers
            for file in found.files { bySize[[file.stamp[0], file.stamp[2]], default: []].append(file) }
        }
        let sets = bySize.filter { $0.value.count > 1 }.map { (size: Int64($0.key[1]), files: $0.value) }
        let groups = parallelMap(sets, width: workers) { groups(among: $0.files, size: $0.size) }.compactMap { $0 }.flatMap { $0 }
        return CloneScan(groups: groups.sorted { $0.saving > $1.saving }, leftovers: leftovers)
    }

    /// How many folders are read, or same-size sets hashed, at once. The
    /// threads are parallelMap's own, outside the walk threads' limit: this
    /// runs from its own button, not alongside the Care scan's walks.
    static let workers = 6

    /// The groups of identical files among files of one size on one volume.
    /// The one file read of the biggest set already sharing a block is the
    /// source of its group, as `unshared` would pick that set had all of it
    /// been read: every run then gathers copies onto the same blocks.
    static func groups(among files: [CloneFile], size: Int64) -> [CloneGroup] {
        let (read, source) = unread(files)
        return sameContent(read).compactMap { hash, same in
            let sorted = same.sorted { $0.path < $1.path }
            let files = source.flatMap { source in sorted.contains(source) ? [source] + sorted.filter { $0 != source } : nil }
                ?? unshared(sorted)
            return files.count > 1 ? CloneGroup(size: size, hash: hash, files: files) : nil
        }
    }

    /// The files worth reading: copies sharing their first block are clones
    /// of one another. When all share one there is nothing to free, and of
    /// the biggest such set one is read, the source for copies of its bytes,
    /// as the rest would drop out as its clones anyway. Only files read and
    /// found the same ever join a group.
    static func unread(_ files: [CloneFile]) -> (files: [CloneFile], source: CloneFile?) {
        let blocks = files.map { firstBlock($0.path) }
        var counts: [Int64: Int] = [:]
        for block in blocks.compactMap({ $0 }) { counts[block, default: 0] += 1 }
        guard let shared = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              shared.value > 1 else { return (files, nil) }
        guard shared.value < files.count, let kept = blocks.firstIndex(where: { $0 == shared.key }) else { return ([], nil) }
        return (files.indices.filter { $0 == kept || blocks[$0] != shared.key }.map { files[$0] }, files[kept])
    }

    /// Removes the clones a stopped run left, then replaces each group's
    /// copies with clones of its source. A copy that fails a check stays as
    /// it is; a source that changed keeps its whole group.
    public static func share(_ scan: CloneScan, roots: [URL], now: Date = .now, owner: uid_t = getuid()) -> CloneReport {
        share(scan, roots: roots, now: now, owner: owner, meddle: { _, _ in })
    }

    static func share(_ scan: CloneScan, roots: [URL], now: Date, owner: uid_t, meddle: Meddle) -> CloneReport {
        let roots = resolved(roots)
        for path in scan.leftovers { removeStale(path, roots: roots, owner: owner, now: now) }
        let cutoff = now.addingTimeInterval(-settle)
        var report = CloneReport()
        for group in scan.groups {
            share(group, roots: roots, before: cutoff, owner: owner, meddle: meddle, into: &report)
        }
        return report
    }

    static func share(_ group: CloneGroup, roots: [String], before cutoff: Date, owner: uid_t, meddle: Meddle,
                      into report: inout CloneReport) {
        let targets = group.files.dropFirst()
        guard !Task.isCancelled, let first = group.files.first,
              let source = openFile(first, roots: roots, owner: owner, before: cutoff) else {
            report.kept += targets.count
            return
        }
        defer { close(source.file); close(source.folder) }
        for (index, target) in targets.enumerated() {
            // The source is held open, so a rename cannot swap it; an edit
            // through another name would show in its stamp.
            guard !Task.isCancelled, intact(source.file, as: first, owner: owner, before: cutoff) else {
                report.kept += targets.count - index
                return
            }
            switch replace(target, from: source.file, group: group, roots: roots, before: cutoff, owner: owner, meddle: meddle) {
            case .replaced:
                report.replaced += 1
                report.saved += group.size
            case .kept:
                report.kept += 1
            case .stranded:
                report.stranded.append(target.path)
            }
        }
    }

    // MARK: Finding

    /// The files in a node_modules folder that may be replaced: regular,
    /// the user's own, no other name, settled, big enough, flags clear. And
    /// the names a clone in the middle of a run has.
    static func candidates(in folder: String, owner: uid_t, before cutoff: Date) -> (files: [CloneFile], leftovers: [String]) {
        guard let walk = FileManager.default.enumerator(atPath: folder) else { return ([], []) }
        var found: [CloneFile] = [], leftovers: [String] = []
        // The pool goes round each step, not the loop: the enumerator's
        // names would otherwise pile up, 135 MB for 150,000 of them.
        while let relative = autoreleasepool(invoking: { walk.nextObject() as? String }) {
            if Cancellation.requested { break }
            let path = folder + "/" + relative
            if (relative as NSString).lastPathComponent.hasPrefix(tempPrefix) {
                leftovers.append(path)
            } else if let info = lstatInfo(path), replaceable(info, owner: owner, before: cutoff) {
                found.append(CloneFile(path: path, stamp: stamp(info)))
            }
        }
        return (found, leftovers)
    }

    static func replaceable(_ info: stat, owner: uid_t, before cutoff: Date) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_nlink == 1 && info.st_uid == owner
            && Int64(info.st_size) >= minimum && info.st_flags & untouchable == 0
            && Double(info.st_mtimespec.tv_sec) < cutoff.timeIntervalSince1970
    }

    /// Groups by the first bytes, then by the whole file, so files that
    /// differ early are read only that far.
    static func sameContent(_ files: [CloneFile]) -> [String: [CloneFile]] {
        var byStart: [String: [CloneFile]] = [:]
        for file in files {
            if let start = read(file.path, limit: prefix) { byStart[start.hash, default: []].append(file) }
        }
        var byHash: [String: [CloneFile]] = [:]
        for rivals in byStart.values where rivals.count > 1 {
            for file in rivals {
                if Cancellation.requested { return [:] }
                if let whole = read(file.path), whole.stamp == file.stamp { byHash[whole.hash, default: []].append(file) }
            }
        }
        return byHash.filter { $0.value.count > 1 }
    }

    /// Copies that already share their first block are clones of one
    /// another, and replacing one with a clone of the other frees nothing.
    /// The source comes from the biggest such set, whose other members drop out.
    static func unshared(_ files: [CloneFile]) -> [CloneFile] {
        let blocks = files.map { firstBlock($0.path) }
        var counts: [Int64: Int] = [:]
        for block in blocks.compactMap({ $0 }) { counts[block, default: 0] += 1 }
        let shared = counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }.flatMap { $0.value > 1 ? $0.key : nil }
        let source = blocks.firstIndex { $0 != nil && $0 == shared } ?? 0
        let others = files.indices.filter { $0 != source && (blocks[$0] == nil || blocks[$0] != blocks[source]) }
        return [files[source]] + others.map { files[$0] }
    }

    /// Where on the device the file's first block sits; nil when it cannot
    /// be told.
    static func firstBlock(_ path: String) -> Int64? {
        guard let fd = openRegular(AT_FDCWD, path, O_RDONLY) else { return nil }
        defer { close(fd) }
        return firstBlock(fd)
    }

    static func firstBlock(_ fd: Int32) -> Int64? {
        var map = log2phys()
        map.l2p_contigbytes = 1
        return fcntl(fd, F_LOG2PHYS_EXT, &map) == 0 ? map.l2p_devoffset : nil
    }

    // MARK: Replacing

    enum Outcome { case replaced, kept, stranded }

    /// Clones the source beside the target and proves the clone is the file
    /// it made before writing to it. Then gives it the target's metadata and
    /// swaps it in once the target still holds the bytes the scan hashed.
    /// The swap is checked to have taken the target itself, and undone if
    /// not. The clone goes on any failure, but only once proven to be it.
    static func replace(_ target: CloneFile, from source: Int32, group: CloneGroup, roots: [String],
                        before cutoff: Date, owner: uid_t, meddle: Meddle) -> Outcome {
        guard let opened = openFile(target, roots: roots, owner: owner, before: cutoff) else { return .kept }
        let (folder, file) = opened
        defer { close(file); close(folder) }
        guard let names = xattrNames(source), names == xattrNames(file) else { return .kept }
        let name = (target.path as NSString).lastPathComponent
        let temp = tempPrefix + UUID().uuidString
        guard fclonefileat(source, folder, temp, UInt32(CLONE_NOFOLLOW)) == 0 else { return .kept }
        meddle(folder, temp)
        guard let clone = openClone(temp, in: folder, of: source, size: group.size, owner: owner) else { return .kept }
        // From here the clone is proven: it is removed while the name still
        // leads to it, and anything else there is left alone.
        defer {
            if same(folder, temp, as: clone) { unlinkat(folder, temp, 0) }
            close(clone)
        }
        // Copying attributes replaces the clone's own, so the mark goes on
        // after them, and before the mode, which may forbid writing it.
        guard hashOf(clone) == group.hash,
              fcopyfile(file, clone, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL)) == 0, setMark(clone),
              fcopyfile(file, clone, nil, copyfile_flags_t(COPYFILE_STAT)) == 0,
              hashOf(file) == group.hash, intact(file, as: target, owner: owner, before: cutoff),
              renameatx_np(folder, temp, folder, name, UInt32(RENAME_SWAP)) == 0 else { return .kept }
        // The name may have been pointed elsewhere since the file was opened.
        // A rename may move the changed time, so it is left out here.
        if same(folder, temp, as: file), unmoved(file, as: target) {
            clearMark(clone)
            if same(folder, temp, as: file) { unlinkat(folder, temp, 0) }
            return .replaced
        }
        return renameatx_np(folder, temp, folder, name, UInt32(RENAME_SWAP)) == 0 ? .kept : .stranded
    }

    /// Opens the clone just made and holds it to be that clone: a regular
    /// file of the group's size on the folder's volume, the user's own, with
    /// no other name, the inode the name had right after cloning, and the
    /// source's first block. A file put there in its place fails one of these.
    static func openClone(_ temp: String, in folder: Int32, of source: Int32, size: Int64, owner: uid_t) -> Int32? {
        var named = stat(), place = stat()
        guard fstatat(folder, temp, &named, AT_SYMLINK_NOFOLLOW) == 0, fstat(folder, &place) == 0,
              let clone = openRegular(folder, temp, O_RDWR) else { return nil }
        var info = stat()
        guard fstat(clone, &info) == 0, info.st_nlink == 1, info.st_uid == owner, Int64(info.st_size) == size,
              info.st_dev == place.st_dev, info.st_dev == named.st_dev, info.st_ino == named.st_ino,
              let block = firstBlock(clone), block == firstBlock(source) else {
            close(clone)
            return nil
        }
        return clone
    }

    /// Opens the file in its folder, both reached without a link, and only
    /// if it is still the file the scan read and may be replaced.
    static func openFile(_ scanned: CloneFile, roots: [String], owner: uid_t, before cutoff: Date) -> (folder: Int32, file: Int32)? {
        guard let folder = openFolder(of: scanned.path, roots: roots) else { return nil }
        guard let file = openRegular(folder, (scanned.path as NSString).lastPathComponent, O_RDONLY),
              intact(file, as: scanned, owner: owner, before: cutoff) else {
            close(folder)
            return nil
        }
        return (folder, file)
    }

    /// Whether the open file is still the one the scan read and still may be replaced.
    static func intact(_ fd: Int32, as scanned: CloneFile, owner: uid_t, before cutoff: Date) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && replaceable(info, owner: owner, before: cutoff) && stamp(info) == scanned.stamp
    }

    /// Whether the open file still has the scan's device, inode, size and
    /// modified time and no other name.
    static func unmoved(_ fd: Int32, as scanned: CloneFile) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && info.st_nlink == 1 && stamp(info).prefix(5) == scanned.stamp.prefix(5)
    }

    /// Whether the name in the folder leads to the open file itself.
    static func same(_ folder: Int32, _ name: String, as fd: Int32) -> Bool {
        var named = stat(), opened = stat()
        return fstatat(folder, name, &named, AT_SYMLINK_NOFOLLOW) == 0 && fstat(fd, &opened) == 0
            && named.st_dev == opened.st_dev && named.st_ino == opened.st_ino
    }

    static func setMark(_ fd: Int32) -> Bool {
        fsetxattr(fd, mark, "1", 1, 0, 0) == 0
    }

    /// Takes the mark off, lending the owner write access for the moment
    /// when the target's mode withholds it. Neither touches the modified time.
    static func clearMark(_ fd: Int32) {
        guard fremovexattr(fd, mark, 0) != 0, errno == EACCES else { return }
        var info = stat()
        guard fstat(fd, &info) == 0, fchmod(fd, (info.st_mode & 0o7777) | S_IWUSR) == 0 else { return }
        fremovexattr(fd, mark, 0)
        fchmod(fd, info.st_mode & 0o7777)
    }

    static func marked(_ fd: Int32) -> Bool {
        fgetxattr(fd, mark, nil, 0, 0, 0) >= 0
    }

    /// Removes a clone a stopped run left behind: marked as one, a regular
    /// file of the user's with no other name, unchanged for a day. Its
    /// folder is reached the same way as for a replacement.
    static func removeStale(_ path: String, roots: [String], owner: uid_t, now: Date) {
        guard let folder = openFolder(of: path, roots: roots) else { return }
        defer { close(folder) }
        let name = (path as NSString).lastPathComponent
        guard let fd = openRegular(folder, name, O_RDONLY) else { return }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_nlink == 1, info.st_uid == owner, marked(fd),
              Double(info.st_ctimespec.tv_sec) < now.timeIntervalSince1970 - staleAfter,
              same(folder, name, as: fd) else { return }
        unlinkat(folder, name, 0)
    }

    // MARK: Paths and files

    /// The roots with every link in them resolved, so the folders below them
    /// can be opened one name at a time.
    static func resolved(_ roots: [URL]) -> [String] {
        var seen = Set<String>()
        return roots.compactMap { realPath($0.path) }.filter { seen.insert($0).inserted }
    }

    /// Opens the folder holding the path, walking down from its root one
    /// name at a time and refusing any link. Nil unless the way passes
    /// through a node_modules folder.
    static func openFolder(of path: String, roots: [String]) -> Int32? {
        guard let root = roots.first(where: { path.hasPrefix($0 + "/") }) else { return nil }
        let names = path.dropFirst(root.count + 1).split(separator: "/").dropLast().map(String.init)
        guard names.contains("node_modules"), !names.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        var fd = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        for name in names where fd >= 0 {
            let next = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            close(fd)
            fd = next
        }
        return fd >= 0 ? fd : nil
    }

    /// Opens a name that must be a regular file, refusing a link. Opening
    /// does not wait, so a pipe put there cannot hang the run, and anything
    /// but a regular file is closed again.
    static func openRegular(_ folder: Int32, _ name: String, _ mode: Int32) -> Int32? {
        let fd = openat(folder, name, mode | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func lstatInfo(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    static func stamp(_ info: stat) -> [UInt64] {
        [UInt64(truncatingIfNeeded: info.st_dev), info.st_ino, UInt64(truncatingIfNeeded: info.st_size),
         UInt64(truncatingIfNeeded: info.st_mtimespec.tv_sec), UInt64(truncatingIfNeeded: info.st_mtimespec.tv_nsec),
         UInt64(truncatingIfNeeded: info.st_ctimespec.tv_sec), UInt64(truncatingIfNeeded: info.st_ctimespec.tv_nsec)]
    }

    /// The file's SHA-256, or its first `limit` bytes', and its stamp, read
    /// through one descriptor that refuses a link. The scan reads this way;
    /// nothing it reads is changed without being opened again from the root.
    static func read(_ path: String, limit: Int = .max) -> (hash: String, stamp: [UInt64])? {
        guard let fd = openRegular(AT_FDCWD, path, O_RDONLY) else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, let hash = hashOf(fd, limit: limit) else { return nil }
        return (hash, stamp(info))
    }

    /// The SHA-256 of what the open file holds from its start.
    static func hashOf(_ fd: Int32, limit: Int = .max) -> String? {
        guard lseek(fd, 0, SEEK_SET) == 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        return Duplicates.sha256(limit: limit) { try handle.read(upToCount: $0) }
    }

    /// The names of the open file's extended attributes, sorted. A clone
    /// starts with the source's; requiring the target's to have the same
    /// names means none can linger that the target never had.
    static func xattrNames(_ fd: Int32) -> [String]? {
        let length = flistxattr(fd, nil, 0, 0)
        guard length >= 0 else { return nil }
        guard length > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: length)
        guard flistxattr(fd, &buffer, length, 0) == length else { return nil }
        return buffer.split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }.sorted()
    }
}
