import SwiftUI
import os
import ZCCareCore

/// Workers publish just the latest folder. The scan view samples it twice
/// per second instead of enqueuing UI work for every directory.
final class LensProgress: Sendable {
    private let latest = OSAllocatedUnfairLock(initialState: (path: "", changed: SuspendingClock.now))
    func record(_ path: String) { latest.withLock { $0 = (path, .now) } }
    var status: (path: String, waiting: Bool) {
        latest.withLock { ($0.path, $0.changed.duration(to: .now) >= .seconds(4)) }
    }
}

@MainActor @Observable
final class LensBrowser {
    static let startup = "/"
    private static let volume = FileManager.default.displayName(atPath: startup)
    var target = "/"
    var browseOnly: Bool {
        current?.overview != false || !SpacePath.contains(history.current, below: NSHomeDirectory())
    }
    var opening: String?
    var expanded = false
    var remainder: SpaceRemainder? {
        !reviewing && !byName && query.isEmpty ? current?.remainder : nil
    }
    @ObservationIgnored private var positions: [String: (query: String, focus: String?, expanded: Bool)] = [:]
    private(set) var root = NSHomeDirectory()
    private(set) var history = SpaceHistory(root: NSHomeDirectory())
    private var pages: [String: SpacePage] = [:]
    func folder(at path: String) -> SpaceNode? { pages[path]?.folder }
    var current: SpacePage? { pages[history.current] }
    var reading: String?
    var progress = LensProgress()
    var diskDetails = false
    var query = ""
    var byName = false
    var focus: String?
    var selection = SpaceSelection()
    var reviewing: Bool { selection.reviewing }
    var moving = false
    var status: String?
    var movingPath: String?
    var stopRequested = false
    var finishedPaths: Set<String> = []
    var receipt: RunLog?
    var selectionError: String?

    func name(_ path: String) -> String {
        if path == Self.startup { return Self.volume == "/" ? "Startup Disk" : Self.volume }
        if path == NSHomeDirectory() { return "Home Folder" }
        return (path as NSString).lastPathComponent
    }

    var crumbs: [String] { SpacePath.breadcrumbs(to: history.current, from: root) }

    func accept(_ page: SpacePage, newRoot: Bool) {
        let path = page.folder.path
        if newRoot {
            root = path
            history = SpaceHistory(root: path)
            pages = [:]
            positions = [:]
            expanded = false
            query = ""
            focus = nil
            selection = SpaceSelection()
            receipt = nil
            selectionError = nil
            diskDetails = false
        }
        var current = page
        current.prefetched = [:]
        pages.merge(page.prefetched) { _, fresh in fresh }
        pages[path] = current
        _ = revisit(path)
    }

    func revisit(_ path: String) -> Bool {
        guard pages[path] != nil else { return false }
        navigate { $0.visit(path) }
        return true
    }

    func back() { navigate { $0.previous() } }
    func forward() { navigate { $0.next() } }
    func up() {
        if let parent = crumbs.dropLast().last { _ = revisit(parent) }
    }

    private func navigate(_ move: (inout SpaceHistory) -> Void) {
        let from = history.current
        if !reviewing { positions[from] = (query, focus, expanded) }
        move(&history)
        selection.close()
        let saved = positions[history.current]
        query = saved?.query ?? ""
        expanded = saved?.expanded ?? false
        let candidate = SpacePath.child(toward: from, from: history.current) ?? saved?.focus
        focus = candidate.flatMap { path in
            current?.items.contains { $0.path == path && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) } == true ? path : nil
        }
        if let focus, current?.remainder?.items.contains(where: { $0.path == focus }) == true {
            expanded = true
        }
    }

    func canPick(_ item: SpaceNode) -> Bool {
        !browseOnly && !SpacePick.overlaps(item.path, selected: selection.checked.keys)
            && SpacePick.eligible(item, home: NSHomeDirectory())
    }

    func toggle(_ item: SpaceNode) {
        guard !moving else { return }
        if let existing = selection.checked[item.path] {
            selection.toggle(existing)
            return
        }
        guard canPick(item), let page = current, page.items.contains(where: { $0.path == item.path }),
              let pick = SpacePick(item, directory: !page.files.contains(item.path), home: NSHomeDirectory()) else {
            selectionError = "This item changed or is protected. Rescan before selecting it."
            return
        }
        selection.toggle(pick)
    }

    func location(of entry: ActivityEntry) -> String? {
        guard entry.putBack != nil, entry.kind == .files else { return nil }
        for item in entry.trashed ?? [] {
            let parent = (item.original as NSString).deletingLastPathComponent
            if pages[parent]?.items.contains(where: { $0.path == item.original }) == true { return parent }
        }
        return nil
    }

    func restore(_ restored: [SpacePage.Return]) {
        let paths = Set(restored.map(\.item.original))
        if receipt?.done.contains(where: { paths.contains($0.path) }) == true { receipt = nil }
        SpacePage.restore(restored, in: &pages)
    }

    func invalidate(_ paths: Set<String>) {
        guard !pages.isEmpty else { return }
        for path in paths {
            guard SpacePath.contains(path, below: root) else { continue }
            selection.discard(path)
            let parent = (path as NSString).deletingLastPathComponent
            guard let removed = pages[parent]?.items.first(where: { $0.path == path }) else { continue }
            pages = pages.compactMapValues { $0.removing(removed) }
            history.discard(path, root: root)
            if focus == path { focus = nil }
        }

    }
}

struct LensTarget: View {
    let care: Care

    var body: some View {
        let lens = care.lens
        Menu {
            Button("Home Folder") { lens.target = NSHomeDirectory() }
            Button("Startup Disk") { lens.target = LensBrowser.startup }
            Divider()
            Button("Choose Folder…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.allowsMultipleSelection = false
                panel.prompt = "Choose"
                if panel.runModal() == .OK, let url = panel.url {
                    lens.target = url.path
                }
            }
        } label: {
            Label(lens.name(lens.target), systemImage: lens.target == LensBrowser.startup ? "internaldrive.fill" : "folder.fill")
                .lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton).font(.system(size: 14, weight: .semibold))
        .padding(.horizontal, 14).frame(maxWidth: 258, minHeight: 42)
        .background(GlassSurface(radius: 11, tint: Theme.accent))
        .accessibilityLabel("Scan location, \(lens.name(lens.target))")
    }
}
