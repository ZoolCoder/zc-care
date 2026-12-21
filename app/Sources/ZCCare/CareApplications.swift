import AppKit
import SwiftUI
import ZCCareCore

// MARK: Applications

struct ApplicationsView: View {
    @Bindable var care: Care
    @State private var filter = Filter.all
    @State private var sort = AppSort.size
    @State private var reversed = false
    @State private var expanded: String?
    @State private var query = ""
    @State private var picked: Set<String> = []

    enum Filter: String, CaseIterable { case all = "All", updates = "Updates", undeclared = "Not in Brewfile", unused = "Unused", intel = "Intel Only", leftovers = "Leftovers" }

    private var subtitle: String {
        if care.loadingApps { return care.appScanStatus }
        let apps = "\(Store.counted(care.apps.count, "app")) · \(Store.bytes(total))"
        let updates = care.smartPackages.map { Store.counted($0.count, "package update") }
        return apps + " · " + (updates ?? "Package updates not checked")
    }

    var body: some View {
        let copies = care.copies
        return VStack(spacing: 0) {
            CareHeader(module: .apps, subtitle: subtitle,
                   busy: care.loadingApps, search: filter == .leftovers ? nil : $query,
                   action: ("Rescan", { care.orphans = nil; care.receipts = nil; care.appCopies = nil; Task { await care.loadApps() } }))
            filters
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 12)
            if filter == .leftovers {
                LeftoverList(care: care)
            } else if filter == .updates {
                UpdateList(care: care, query: query)
            } else {
            columnTitles
            ScrollView {
                CareSection {
                    if shown.isEmpty {
                        Text(!query.isEmpty ? "No app matches \u{201C}\(query)\u{201D}."
                                : filter == .undeclared && care.declaredUnknown ? "Your config could not be fully read."
                                : "No app here.")
                            .foregroundStyle(.secondary).padding(10)
                    }
                    ForEach(shown) { app in
                        VStack(alignment: .leading, spacing: 0) {
                            AppRow(care: care, app: app, detail: detail(app), twice: copies.contains(app.id), picked: $picked, expanded: $expanded) {
                                icon(app)
                            }
                            if expanded == app.id { AppFiles(care: care, app: app) }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 70)
            }
            .safeAreaInset(edge: .bottom) { if !picked.isEmpty { selectionBar } }
            }
        }
        .onChange(of: care.apps.map(\.id)) { _, ids in picked.formIntersection(ids) }
        .onAppear(perform: takeRequest)
        .onChange(of: care.showUpdates) { takeRequest() }
        .onChange(of: care.showLeftovers) { takeRequest() }
    }

    /// Each as wide as its words: a segmented control gives all six the
    /// widest one's width, which no longer fits a narrow window.
    private var filters: some View {
        HStack(spacing: 2) {
            ForEach(Filter.allCases, id: \.self) { f in
                Button { filter = f } label: {
                    HStack(spacing: 4) {
                        Text(f.rawValue)
                        if let n = count(f) {
                            Text("\(n)")
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .foregroundStyle(filter == f ? Color.white : Color.primary.opacity(0.76))
                        }
                    }
                    .font(.callout)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .foregroundStyle(filter == f ? Color.white : Color.primary.opacity(0.82))
                    .background(RoundedRectangle(cornerRadius: 7).fill(filter == f ? Theme.selected : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(filter == f ? .isSelected : [])
            }
        }
        .padding(3)
        .modifier(Card())
        .fixedSize()
    }

    /// Stay in view while the list scrolls; a click sorts by that column,
    /// and a second click turns the order round.
    private var columnTitles: some View {
        HStack(spacing: 12) {
            columnTitle("Application", .name)
            Spacer()
            columnTitle("Size", .size).frame(width: AppColumn.size, alignment: .trailing)
            columnTitle("Last Used", .lastUsed).frame(width: AppColumn.used, alignment: .trailing)
            Spacer().frame(width: AppColumn.actions)
        }
        .padding(.leading, 79)
        .padding(.trailing, 44)
        .padding(.bottom, 6)
    }

    private func columnTitle(_ title: String, _ column: AppSort) -> some View {
        Button {
            reversed = sort == column && !reversed
            sort = column
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if sort == column {
                    Image(systemName: reversed ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                }
            }
            .font(.caption.weight(sort == column ? .semibold : .regular))
            .foregroundStyle(sort == column ? Color.primary.opacity(0.85) : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sort == column ? .isSelected : [])
        .accessibilityValue(sort == column && reversed ? "Reversed" : "")
        .help("Sort by \(title.lowercased())")
    }

    /// What is ticked, and one button that uninstalls it app by app: each
    /// still shows what goes and asks, and No stops the rest.
    private var selectionBar: some View {
        // Only what is on screen goes: a tick the filter or search hides stays put.
        let chosen = shown.filter { picked.contains($0.id) }
        let hidden = picked.count - chosen.count
        return HStack(spacing: 12) {
            Text("\(Store.counted(chosen.count, "app")) selected · \(Store.bytes(chosen.reduce(0) { $0 + ($1.size ?? 0) }))"
                 + (hidden > 0 ? " · \(hidden) hidden" : ""))
                .font(.callout.weight(.semibold))
            Spacer()
            Button("Deselect All") { picked = [] }.controlSize(.small)
            Button("Uninstall \(chosen.count)…") {
                Task {
                    await care.uninstall(chosen)
                    picked.formIntersection(care.apps.map(\.id))
                }
            }
            .gatedOnBusy(care.store)
            .disabled(chosen.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .modifier(Card())
        .padding(.horizontal, 28)
        .padding(.bottom, 54)
    }

    /// Opens the list a notification or recommendation asked for.
    private func takeRequest() {
        if care.showUpdates {
            care.showUpdates = false
            filter = .updates
        } else if care.showLeftovers {
            care.showLeftovers = false
            filter = .leftovers
        }
    }

    private var total: Int64 { care.apps.reduce(0) { $0 + ($1.size ?? 0) } }

    private var shown: [InstalledApp] {
        let list = switch filter {
        case .all: care.apps
        case .undeclared: care.undeclared
        case .unused: care.unused
        case .intel: care.intelOnly
        case .updates, .leftovers: [InstalledApp]()
        }
        let term = query.trimmingCharacters(in: .whitespaces)
        return sort.ordered(list.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(term) },
                            reversed: reversed)
    }

    /// How many a filter holds, once the scan has counted them.
    private func count(_ f: Filter) -> Int? {
        let n: Int? = switch f {
        case .all: care.apps.count
        case .undeclared: care.declaredUnknown ? nil : care.undeclared.count
        case .unused: care.unused.count
        case .intel: care.intelOnly.count
        case .leftovers: care.orphans?.count
        case .updates: updatesCount
        }
        return care.apps.isEmpty ? nil : n
    }

    private var updatesCount: Int? {
        care.updatesCheckedAt == nil && care.allUpdates == 0 ? nil : care.allUpdates
    }

    @ViewBuilder private func icon(_ app: InstalledApp) -> some View {
        if let image = care.icons[app.id] {
            Image(nsImage: image).resizable().frame(width: 34, height: 34)
        } else {
            SymbolTile(symbol: "app.fill", colors: Tint.gray, size: 32)
        }
    }

    private func detail(_ app: InstalledApp) -> String {
        let home = NSHomeDirectory() + "/Applications/"
        let place = app.url.path.hasPrefix(home) ? "~/Applications · " : ""
        let source = switch (app.source, app.declared) {
        case (_, let item?): "Brewfile · \(item.resource)"
        case (.cask, nil): "Homebrew cask"
        case (.appStore, nil): "App Store"
        default: "Installed by hand"
        }
        return place + source
    }
}

/// The widths the rows and their column titles share.
private enum AppColumn {
    static let size: CGFloat = 62
    static let used: CGFloat = 88
    static let actions: CGFloat = 172
}

/// One app: what it is, its size and last use in columns, and what can be
/// done to it. Uninstall shows while the pointer is on the row, so a long
/// list stays quiet; the ⋯ menu always offers it.
private struct AppRow<Icon: View>: View {
    @Bindable var care: Care
    let app: InstalledApp
    let detail: String
    let twice: Bool
    @Binding var picked: Set<String>
    @Binding var expanded: String?
    @ViewBuilder let icon: Icon
    @State private var over = false

    var body: some View {
        let open = expanded == app.id
        HStack(spacing: 10) {
            PickBox(id: app.id, picked: $picked).padding(.leading, 8)
            CareRow(icon: icon, title: app.name, detail: detail, value: "", flag: twice ? "Installed Twice" : nil) {
                Text(app.size.map { Store.bytes($0) } ?? "…")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: AppColumn.size, alignment: .trailing)
                // Spotlight keeps no use date for some apps in daily use, so
                // none is not the same as never.
                Text(app.lastUsed.map { relativeDate($0) } ?? "–")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .frame(width: AppColumn.used, alignment: .trailing)
                    .help(app.lastUsed == nil ? "Spotlight keeps no use date for this app" + (app.added.map { ". Added " + relativeDate($0) } ?? "") : "")
                HStack(spacing: 6) {
                    Button("Uninstall") { Task { await care.uninstall([app]) } }
                        .controlSize(.small)
                        .help("Uninstall (\(removalVerb(care.store)))")
                        .gatedOnBusy(care.store)
                        .opacity(over || open ? 1 : 0)
                        .allowsHitTesting(over || open)
                        .disabled(!(over || open))
                    if care.canAdopt(app), let token = care.casks[app.url.lastPathComponent] {
                        Button("Adopt") { Task { await care.adopt(app) } }
                            .controlSize(.small)
                            .help("Install as cask \(token) over this copy, and add it to the Brewfile")
                            .gatedOnBusy(care.store)
                    }
                    Button { expanded = open ? nil : app.id } label: {
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 18)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Show what uninstalling removes")
                    }
                    .buttonStyle(.plain)
                    .help("Show what uninstalling removes")
                    Menu {
                        Button("Uninstall \(app.name)…") { Task { await care.uninstall([app]) } }
                        Button("Reset \(app.name)…") { Task { await care.reset(app) } }
                        Divider()
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel("More")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Uninstall, reset (\(care.store.deletesPermanently ? "deletes" : "trashes") its settings, caches and data, and keeps the app) or show in Finder")
                    .gatedOnBusy(care.store)
                }
                .frame(width: AppColumn.actions, alignment: .trailing)
            }
        }
        .onHover { over = $0 }
    }
}

/// The app and every file of its that uninstalling moves to the Trash,
/// each with its size, as CleanMyMac's uninstaller lists them.
private struct AppFiles: View {
    @Bindable var care: Care
    let app: InstalledApp
    @State private var files: [LargeFile]?

    var body: some View {
        Group {
            if let files {
                VStack(alignment: .leading, spacing: 4) {
                    let parts = Leftovers.breakdown(files, app: app.url)
                    if parts.count > 1 {
                        Text(parts.map { "\($0.part) \(Store.bytes($0.size))" }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(files) { file in
                        HStack {
                            Text((file.url.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Store.bytes(file.size)).monospacedDigit().foregroundStyle(.secondary)
                            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                                .help("Show in Finder")
                                .accessibilityLabel("Show in Finder")
                        }
                        .contextMenu { if file.url != app.url { IgnoreMenu(store: care.store, url: file.url) } }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .font(.callout)
        .padding(.leading, 56)
        .padding(.trailing, 14)
        .padding(.bottom, 8)
        .task(id: [app.id] + care.store.ignoreList.paths) {
            let app = app, home = NSHomeDirectory(), ignore = care.store.ignoreList, installed = care.installedIDs
            let names = care.installedNames, shared = care.copies.contains(app.id)
            let found = await Task.detached(priority: .userInitiated) {
                // Another copy uses the same settings and data, so only the app goes.
                shared || Care.otherCopy(of: app) != nil ? [LargeFile(url: app.url, size: DiskUsage.allocated(app.url))]
                    : Leftovers.files(of: app, home: home, ignoring: ignore, installed: installed, names: names)
            }.value
            // A newer task owns `files` once this one is cancelled.
            guard !Task.isCancelled else { return }
            files = found
        }
    }
}

/// What removed apps left in the Library, and apps installed twice, to
/// pick and trash.
private struct LeftoverList: View {
    @Bindable var care: Care
    @State private var picked: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
            CareSection("Leftovers of Removed Apps") {
                if let orphans = care.orphans {
                    if orphans.isEmpty {
                        Text("No app left files behind.").foregroundStyle(.secondary).padding(10)
                    }
                    ForEach(orphans) { o in
                        HStack(spacing: 10) {
                            PickBox(id: o.id, picked: $picked)
                            CareRow(icon: SymbolTile(symbol: "folder.badge.questionmark", colors: Tint.gray, size: 32),
                                title: o.bundleID,
                                detail: o.paths.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: " · "),
                                value: Store.bytes(o.size)) {
                                Button { NSWorkspace.shared.activateFileViewerSelecting(o.paths.map(URL.init(fileURLWithPath:))) } label: {
                                    Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                                }
                                .controlSize(.small)
                                .help("Show in Finder")
                            }
                        }
                        .padding(.leading, 8)
                    }
                    PickBar(store: care.store, ids: orphans.map(\.id), picked: $picked,
                            size: orphans.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.size },
                            note: "Named for apps macOS no longer knows. Check before removing: a command-line tool may still use its settings.") {
                        Task { await care.trashOrphans(orphans.filter { picked.contains($0.id) }) }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking through the Library…").foregroundStyle(.secondary)
                    }
                    .padding(10)
                }
            }
            .padding(.horizontal, 28)
            CopyList(care: care)
                .padding(.horizontal, 28)
                .padding(.top, 18)
            InstallerPackages(care: care)
                .padding(.horizontal, 28)
                .padding(.top, 18)
                .padding(.bottom, 70)
            }
        }
        .task(id: care.orphans == nil) { if care.orphans == nil { await care.loadOrphans() } }
    }
}

/// Apps installed more than once, each app's copies together with the one
/// to keep first: the highest version, or on a tie the one running, then
/// the newest. Only the others can be picked.
private struct CopyList: View {
    @Bindable var care: Care
    @State private var picked: Set<String> = []

    var body: some View {
        CareSection("Apps Installed More Than Once") {
            if let groups = care.appCopies {
                if groups.isEmpty {
                    Text("Each app is installed once.").foregroundStyle(.secondary).padding(10)
                }
                ForEach(groups) { group in
                    Text(group.id).font(.caption).foregroundStyle(.secondary)
                        .padding(.leading, 10).padding(.top, 6)
                    ForEach(group.copies) { copy in row(copy, keep: copy == group.keep) }
                }
                if !groups.isEmpty {
                    let others = groups.flatMap(\.others)
                    PickBar(store: care.store, ids: others.map(\.id), picked: $picked,
                            size: others.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.size },
                            note: "Only the app goes: its settings and data are the kept copy's too.") {
                        Task { await care.trashCopies(others.filter { picked.contains($0.id) }) }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for apps installed twice…").foregroundStyle(.secondary)
                }
                .padding(10)
            }
        }
        .task(id: care.appCopies == nil) { if care.appCopies == nil { await care.loadAppCopies() } }
    }

    private func row(_ copy: AppCopy, keep: Bool) -> some View {
        HStack(spacing: 10) {
            if keep {
                Spacer().frame(width: 14)
            } else {
                PickBox(id: copy.id, picked: $picked)
            }
            CareRow(icon: Image(nsImage: NSWorkspace.shared.icon(forFile: copy.url.path)).resizable().frame(width: 32, height: 32),
                    title: copy.name, detail: detail(copy), value: Store.bytes(copy.size),
                    flag: flag(copy, keep: keep), flagColor: keep ? Theme.good : Theme.warning) {
                Button { NSWorkspace.shared.activateFileViewerSelecting([copy.url]) } label: {
                    Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                }
                .controlSize(.small)
                .help("Show in Finder")
            }
        }
        .padding(.leading, 8)
    }

    private func detail(_ copy: AppCopy) -> String {
        let folder = (copy.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return ["Version \(copy.version ?? "unknown")", folder, "modified " + relativeDate(copy.modified)].joined(separator: " · ")
    }

    private func flag(_ copy: AppCopy, keep: Bool) -> String? {
        switch (keep, copy.running) {
        case (true, true): "Keep · Running"
        case (true, false): "Keep"
        case (false, true): "Running"
        case (false, false): nil
        }
    }
}
