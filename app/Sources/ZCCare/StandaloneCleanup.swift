import AppKit
import ZCCareCore

typealias CleanupCategory = CleanupSelection.Category

struct CleanupGroup: Identifiable {
    let id: CleanupSelection.Group
    let title: String
    let detail: String
    let art: Artwork
    let files: [LargeFile]
    var spot: Junk?
    var tool: AIJunk?

    var category: CleanupCategory { id.category }
    var bytes: Int64 { files.reduce(0) { $0 + $1.size } }

    func picked(_ selection: CleanupSelection) -> Self? {
        let chosen = selection.selected(in: id, from: files)
        guard !chosen.isEmpty else { return nil }
        return Self(id: id, title: title, detail: detail, art: art, files: chosen, spot: spot, tool: tool)
    }
}

extension Care {
    /// Build rows once per scan. An AI cache nested in a system folder
    /// belongs to the AI review alone, so it cannot be counted twice.
    func buildCleanupGroups() -> [CleanupGroup] {
        let tools = aiJunk
        let ignore = store.ignoreList
        var owners = Set<String>()
        for url in tools.flatMap(\.paths) {
            var path = url.path
            while path != "/" && !path.isEmpty && owners.insert(path).inserted {
                path = (path as NSString).deletingLastPathComponent
            }
        }
        var groups: [CleanupGroup] = []
        for spot in Junk.spots(home: NSHomeDirectory()) {
            let root = URL(fileURLWithPath: spot.path, isDirectory: true)
            let files = (monitor.junkEntries[spot.id] ?? []).compactMap { entry -> LargeFile? in
                let url = root.appendingPathComponent(entry.name, isDirectory: false)
                guard !owners.contains(url.path), ignore.paths.isEmpty || !ignore.touches(url) else { return nil }
                return LargeFile(url: url, size: entry.size)
            }
            if files.isEmpty { continue }
            let art: Artwork = switch spot.id {
            case "mail": .mail
            case "caches": .apps
            case "logs": .activity
            case "iosbackups": .workstation
            default: .developer
            }
            groups.append(CleanupGroup(id: .folder(spot.id), title: spot.title,
                                       detail: spot.optional ? "Optional. Excluded from the scan total. \(spot.detail)" : spot.detail,
                                       art: art, files: files, spot: spot))
        }
        for tool in tools {
            let files = tool.paths.compactMap { url in tool.sizes[url].map { LargeFile(url: url, size: $0) } }
            if !files.isEmpty {
                groups.append(CleanupGroup(id: .tool(tool.id), title: "\(tool.tool) · \(tool.kind)",
                    detail: "Choose files to remove. Chats, settings and active sessions stay.",
                    art: .intelligence, files: files, tool: tool))
            }
        }
        if !brokenPrefs.isEmpty {
            groups.append(CleanupGroup(id: .preferences, title: "Broken Preferences",
                detail: "These preferences can’t be read. The app creates a fresh file when you open it again.",
                art: .tools, files: brokenPrefs))
        }
        if !tempFolders.isEmpty {
            groups.append(CleanupGroup(id: .temporary, title: "Temporary Folders",
                detail: "Idle temporary folders are checked again for activity before removal.",
                art: .clutter, files: tempFolders))
        }
        if !mailAttachments.isEmpty {
            groups.append(CleanupGroup(id: .attachments, title: "Message Attachments",
                detail: "Local copies from online accounts. Mail can download these again. On My Mac mailboxes stay untouched.",
                art: .mail, files: mailAttachments))
        }
        for bin in trashBins where !bin.files.isEmpty {
            groups.append(CleanupGroup(id: .bin(bin.id), title: bin.name,
                detail: "Select items to show in Finder. They never enter a cleanup plan.",
                art: .cleanup, files: bin.files))
        }
        return groups.sorted { $0.bytes > $1.bytes }
    }

    /// Each reviewed group retains its existing safety checks and confirmation.
    /// Re-read the choice after crossing into the action task. No nil scope.
    func cleanReviewed(_ group: CleanupGroup) async {
        guard !cleanupBusy, group.category != .trash, standaloneRun == nil, completed == nil else { return }
        guard let current = buildCleanupGroups().first(where: { $0.id == group.id })?.picked(cleanupSelection),
              current.files == group.files, !current.files.isEmpty,
              !current.files.contains(where: { store.ignoreList.touches($0.url) }) else {
            store.message = .init(text: "The selection changed. Review it again before cleaning.", failed: true)
            return
        }
        handlingCleanup = true
        defer { handlingCleanup = false }
        store.message = nil
        let permanent = store.deletesPermanently
        let report: @MainActor (CleanupRun.Event) -> Void = { event in
            if self.standaloneRun == nil {
                self.standaloneRun = CleanupRun(permanent: permanent, groupCount: 1)
            }
            self.standaloneRun?.receive(event)
        }
        var ran = false
        switch current.id {
        case .folder(let id):
            guard let spot = current.spot, let contents = monitor.junkEntries[id] else { return }
            let selected = Set(current.files.map(\.name))
            let entries = contents.filter { selected.contains($0.name) }
            guard entries.count == current.files.count,
                  entries.map(\.size) == current.files.map(\.size) else {
                store.message = .init(text: "The folder has changed. Rescan before cleaning.", failed: true)
                return
            }
            if spot.optional || id == "mail" {
                await store.clean(spot, only: entries)
                ran = monitor.junkEntries[id] == nil
            } else if let amount = monitor.junk[id] {
                _ = await store.cleanSelected([id: amount], entries: [id: entries], progress: report)
                ran = standaloneRun != nil
            }
        case .tool:
            guard let item = current.tool?.restricted(to: Set(current.files.map(\.url))),
                  item.paths.count == current.files.count else { return }
            _ = await cleanAI([item], progress: report)
            ran = standaloneRun != nil
            if store.message?.failed == false { store.message = nil }
        case .temporary:
            await trashTempFolders(current.files)
            ran = completed != nil
        case .preferences:
            await trashFiles(current.files, title: current.title)
            ran = completed != nil
        case .attachments:
            await trashMailAttachments(current.files)
            ran = completed != nil
        case .bin: return
        }
        guard ran else { return }
        cleanupSelection.forget(group.id)
        cleanupCategory = nil
        // Re-measure the folder after a partial clear, including skipped files.
        if let spot = current.spot {
            let keep = await monitor.keep(spot, open: monitor.runningApps())
            let remaining = await Walks.run { spot.contents(keeping: keep).filter { $0.size > 0 } }
            monitor.junkEntries[spot.id] = remaining
            monitor.junk[spot.id] = remaining.reduce(0) { $0 + $1.size }
        }
        if !permanent {
            let home = NSHomeDirectory()
            let bins = await Walks.run { TrashBins.read(home: home, volumes: TrashBins.mountedVolumes()) }
            trashBins = bins.bins
            trashComplete = bins.complete
        }
        cleanupGroups = buildCleanupGroups()
        standaloneRun?.finish(stopped: false)
    }
}
