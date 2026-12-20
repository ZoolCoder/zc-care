import SwiftUI
import ZCCareCore

enum SmartSection: String {
    case system = "System Junk", ai = "AI Clutter", packages = "Package Updates"
    case performance = "Performance", clutter = "My Clutter"

    var manager: String {
        switch self {
        case .system, .ai: "Cleanup Manager"
        case .packages: "Update Manager"
        case .performance: "Performance Manager"
        case .clutter: "Clutter Manager"
        }
    }

    var searchPrompt: String {
        switch self {
        case .system, .ai: "Search groups and files"
        case .packages: "Search packages"
        case .performance: "Search tasks and startup items"
        case .clutter: "Search files"
        }
    }

    var isFinding: Bool { self == .performance || self == .clutter }
}

/// Both the results cards and the detail view use the same selection.
struct SmartResults {
    struct Row: Identifiable {
        let id: SmartSelection.CleanupID
        let title: String
        let detail: String
        let paths: [URL]
        let size: Int64
        let selected: Bool
        var spot: Junk?
        var picked: [JunkEntry]?
        var contents: [JunkEntry]?
        var tool: AIJunk?
        var pickedTool: AIJunk?
        var amount: Int64 {
            guard selected else { return 0 }
            return pickedTool?.size ?? picked?.reduce(0) { $0 + $1.size } ?? size
        }
        var count: Int? {
            guard selected else { return 0 }
            return pickedTool?.paths.count ?? picked?.count ?? contents?.count
        }
        var name: String { tool.map { "\($0.tool) · \($0.kind)" } ?? title }
        var art: Artwork {
            switch spot?.id {
            case nil: .intelligence
            case "caches": .apps
            case "logs", "devicelogs": .activity
            case "mail": .mail
            case "go", "gomod", "gradle", "xcode": .developer
            case "npm", "npx", "homebrew", "pip": .package
            default: .clutter
            }
        }
    }

    let system: [Row]
    let ai: [Row]
    let packages: [Item]
    let updateCount: Int
    var update: Bool { updateCount > 0 }
    var folders: [Row] { system + ai }
    var available: Set<SmartSelection.CleanupID> { Set(folders.map(\.id)) }
    var selectedBytes: Int64 { folders.reduce(0) { $0 + $1.amount } }
    var firstCleanup: SmartSection { system.isEmpty ? .ai : .system }
    var firstSelected: SmartSection {
        if system.contains(where: \.selected) { return .system }
        if ai.contains(where: \.selected) { return .ai }
        if update || folders.isEmpty { return .packages }
        return firstCleanup
    }

    @MainActor init(_ care: Care) {
        let selection = care.selection
        system = care.store.spotsToCleanAll.map { spot in
            Row(id: .junk(spot.id), title: spot.title, detail: spot.detail,
                paths: [URL(fileURLWithPath: spot.path)], size: care.monitor.junk[spot.id] ?? 0,
                selected: selection.includes(.junk(spot.id)), spot: spot, picked: selection.entries[spot.id],
                contents: care.monitor.junkEntries[spot.id])
        }.sorted { $0.size > $1.size }
        ai = care.aiOutsideJunk.filter { $0.size > 0 }.map { item in
            let picked = selection.selectedAI(item)
            return Row(id: .ai(item.id), title: item.tool, detail: item.kind, paths: item.paths,
                       size: item.size, selected: picked != nil, tool: item, pickedTool: picked)
        }
        packages = care.smartPackages ?? []
        updateCount = packages.filter { selection.includes($0) }.count
    }
}

private let reviewAccent = Theme.hex(0xBC218F)
private let reviewHighlight = Theme.hex(0xECE9F3)

/// Browsing a group only moves focus. Only a selection control changes the plan.
struct SmartReviewView: View {
    let care: Care
    let section: SmartSection
    @State private var focused: [SmartSection: SmartSelection.CleanupID] = [:]
    @State private var query = ""
    @State private var byName = false
    @State private var searching = false
    @FocusState private var searchFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let results = SmartResults(care)
        VStack(spacing: 0) {
            header
            Divider()
            if section.isFinding {
                SmartFindingsView(care: care, section: section, query: query, byName: byName)
            } else {
                GeometryReader { g in
                    HStack(spacing: 0) {
                        categories().frame(width: min(230, max(155, g.size.width * 0.195)))
                        Divider()
                        if section == .packages {
                            packages(results)
                        } else {
                            cleanup(results, width: min(330, max(245, g.size.width * 0.295)))
                        }
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.18), value: section)
                }
            }
            Divider()
            footer(results)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .background(.white)
        .tint(reviewAccent)
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding([.top, .bottom, .trailing], 9)
        .disabled(care.reviewing)
    }

    private var header: some View {
        ZStack {
            if !searching {
                Text(section.manager)
                    .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 18) {
                Button { care.smartSection = nil } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").foregroundStyle(reviewAccent)
                        Text("Back")
                    }
                }.keyboardShortcut("[", modifiers: .command)
                Spacer()
                if searching {
                    TextField(section.searchPrompt, text: $query)
                        .textFieldStyle(.roundedBorder).focused($searchFocus).frame(maxWidth: 310)
                        .onAppear { searchFocus = true }
                }
                Button {
                    searching.toggle()
                    if !searching { query = "" }
                } label: {
                    Image(systemName: searching ? "xmark.circle.fill" : "magnifyingglass")
                        .foregroundStyle(reviewAccent).frame(width: 22, height: 24)
                }
                .accessibilityLabel(searching ? "Close Search" : "Search")
                .keyboardShortcut("f")
                if section != .packages && section != .performance {
                    HStack(spacing: 4) {
                        Text("Sort by")
                        Menu(byName ? "Name" : "Size") {
                            Button("Size") { byName = false }
                            Button("Name") { byName = true }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        .foregroundStyle(reviewAccent)
                    }
                }
            }
            .font(.system(size: 14, weight: .medium))
        }
        .padding(.horizontal, 22).frame(height: 56)
        .onExitCommand {
            if searching { searching = false; query = "" } else { care.smartSection = nil }
        }
    }

    private func categories() -> some View {
        VStack(spacing: 5) {
            ForEach([SmartSection.system, .ai, .packages], id: \.self) { tab in
                let active = tab == section
                Button {
                    query = ""
                    care.smartSection = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).frame(height: 41)
                        .background(active ? reviewHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 11))
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
        }.padding(.horizontal, 10).padding(.top, 23)
    }

    private func matches(_ name: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query)
    }

    private func cleanup(_ results: SmartResults, width: CGFloat) -> some View {
        let rows = section == .system ? results.system : results.ai
        let matching = rows.filter { row in
            matches(row.name) || row.contents?.contains { matches($0.name) } == true ||
                row.paths.contains { matches($0.lastPathComponent) }
        }
        let visible = byName ? matching.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : matching
        let active = visible.first { $0.id == focused[section] } ?? visible.first
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(section.rawValue).font(.system(size: 17, weight: .bold))
                    Text(section == .system ? "Review caches, downloads and logs by folder." : "Review temporary files, caches and older versions by tool.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if query.isEmpty && !rows.isEmpty {
                        let all = rows.allSatisfy { $0.selected && $0.amount == $0.size }
                        Button(all ? "Deselect All Groups" : "Select All Groups") {
                            care.selection.set(Set(rows.map(\.id)), selected: !all, available: results.available)
                        }.foregroundStyle(reviewAccent).font(.callout.weight(.medium))
                    }
                }.padding(.horizontal, 18).padding(.vertical, 19)
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(visible) { row in
                            group(row, active: row.id == active?.id)
                        }
                    }.padding(.horizontal, 10).padding(.bottom, 10)
                }
            }.frame(width: width)
            Divider()
            if let active {
                let filter = matches(active.name) ? "" : query
                ReviewFiles(care: care, row: active, available: results.available, filter: filter, byName: byName)
                    .id(active.id)
                    .transition(.opacity)
            } else {
                Text(rows.isEmpty ? "Nothing to review here." : "No matches")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func group(_ row: SmartResults.Row, active: Bool) -> some View {
        Button { focused[section] = row.id } label: {
            HStack(spacing: 8) {
                GlassIcon(row.art, size: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.name).font(.system(size: 13, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.87)
                    Text(Store.bytes(row.size)).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if row.selected {
                    Text(Store.bytes(row.amount)).font(.system(size: 11, weight: .bold)).fixedSize()
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .foregroundStyle(.white).background(reviewAccent, in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .padding(.horizontal, 9).frame(minHeight: 63)
            .background(active ? reviewHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(row.name)
        .accessibilityValue(row.selected ? "\(Store.bytes(row.amount)) selected" : "None selected")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func packages(_ results: SmartResults) -> some View {
        let items = results.packages.filter { matches($0.name + " " + $0.kind) }
        let all = !items.isEmpty && items.allSatisfy { care.selection.includes($0) }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Package Updates").font(.system(size: 17, weight: .bold))
            Text("Check the installed and available versions. You’ll see the plan before applying it.")
                .foregroundStyle(.secondary)
            Button(all ? "Deselect All" : "Select All") {
                care.selection.setPackages(items, selected: !all, available: results.packages)
            }.foregroundStyle(reviewAccent).disabled(items.isEmpty)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { index in
                        let item = items[index]
                        Toggle(isOn: Binding(get: { care.selection.includes(item) }, set: {
                            care.selection.setPackages([item], selected: $0, available: results.packages)
                        })) {
                            HStack(spacing: 12) {
                                GlassIcon(.package, size: 29)
                                Text(item.name).font(.body.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text([item.version, item.latest].compactMap { $0 }.joined(separator: " → "))
                                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                        }.toggleStyle(ReviewCheck()).frame(height: 48)
                    }
                }
            }.overlay {
                if items.isEmpty {
                    Text(!query.isEmpty ? "No matches" : care.smartPackages == nil ? "Updates couldn’t be checked." : "Up to date")
                        .foregroundStyle(.secondary)
                }
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func footer(_ results: SmartResults) -> some View {
        let selected = results.folders.filter(\.selected)
        let counts = selected.compactMap(\.count)
        let caption = counts.count == selected.count ? Store.counted(counts.reduce(0, +), "item") : Store.counted(selected.count, "group")
        return ZStack {
            HStack(spacing: 12) {
                if section.isFinding {
                    Text(section == .performance ? "Tasks run separately" : "Files are for review only").foregroundStyle(.secondary)
                } else if !selected.isEmpty {
                    Text(caption + " selected")
                    Divider().frame(height: 19)
                    Text(Store.bytes(results.selectedBytes)).foregroundStyle(.secondary)
                }
                if !section.isFinding && results.update {
                    if !selected.isEmpty { Divider().frame(height: 19) }
                    Text(Store.counted(results.updateCount, "update"))
                }
                if !section.isFinding && selected.isEmpty && !results.update { Text("Nothing selected").foregroundStyle(.secondary) }
            }
            .font(.system(size: 15, weight: .semibold).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, section.isFinding ? 155 : 112)
            HStack {
                if section.isFinding {
                    Button("Open \(section.rawValue)") {
                        care.smartSection = nil
                        care.open(section == .performance ? .performance : .clutter)
                    }
                    .foregroundStyle(reviewAccent)
                } else {
                    Button("Deselect All") { care.selection.clearAll() }
                        .foregroundStyle(reviewAccent)
                        .disabled(selected.isEmpty && !results.update)
                        .help("Clear all files and package updates, including hidden selections")
                }
                Spacer()
                Button("Done") { care.smartSection = nil }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 39)
                    .background(LinearGradient(colors: [Theme.hex(0xD728B6), reviewAccent], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 11))
                    .keyboardShortcut(.defaultAction)
                    .help("Return to scan results with these choices")
            }
        }
        .padding(.horizontal, 18).frame(height: 66)
        .background(Theme.hex(0xF8F7FB))
    }
}


private struct ReviewFiles: View {
    let care: Care
    let row: SmartResults.Row
    let available: Set<SmartSelection.CleanupID>
    let filter: String
    let byName: Bool

    private struct Entry: Identifiable {
        let url: URL
        let size: Int64
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    private var entries: [Entry]? {
        if let tool = row.tool {
            return tool.paths.map { Entry(url: $0, size: tool.sizes[$0] ?? 0) }
        }
        guard let root = row.paths.first, let contents = row.contents else { return nil }
        return contents.map { Entry(url: root.appendingPathComponent($0.name, isDirectory: false), size: $0.size) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(row.name).font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(row.tool == nil ? row.detail : "Choose which files to remove. Chats, settings and active sessions stay.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let entries {
                files(entries)
            } else if let spot = row.spot {
                ProgressView("Measuring folder contents…")
                    .controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task(id: spot.id) {
                        // Saved scan summaries intentionally omit file names.
                        let monitor = care.monitor
                        let keep = await monitor.keep(spot, open: monitor.runningApps())
                        let found = await Walks.run { spot.contents(keeping: keep).filter { $0.size > 0 } }
                        guard !Task.isCancelled, !monitor.scanning, monitor.junkEntries[spot.id] == nil else { return }
                        monitor.junkEntries[spot.id] = found
                        monitor.junk[spot.id] = found.reduce(0) { $0 + $1.size }
                    }
            }
        }
        .padding(.horizontal, 22).padding(.top, 23)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func files(_ entries: [Entry]) -> some View {
        let matching = entries.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
        let visible = matching.sorted {
            if !byName && $0.size != $1.size { return $0.size > $1.size }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let on = selected(entries)
        let ids = Set(visible.map(\.url))
        let count = on.intersection(ids).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Select").fontWeight(.medium)
                Menu {
                    Button(filter.isEmpty ? "All" : "All Matches") { change(on.union(ids)) }
                    Button(filter.isEmpty ? "None" : "No Matches") { change(on.subtracting(ids)) }
                } label: {
                    Text(count == 0 ? "None" : count == visible.count ? "All" : "Custom")
                        .foregroundStyle(reviewAccent)
                }
                .menuStyle(.borderlessButton).fixedSize()
                .disabled(visible.isEmpty)
                Spacer()
                Text("\(count) of \(visible.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(visible) { item in
                        ReviewFileLine(url: item.url, size: item.size, checked: on.contains(item.url)) { checked in
                            change(checked ? on.union([item.url]) : on.subtracting([item.url]))
                        }
                        .contextMenu {
                            Button("Select Only This Item") {
                                care.selection.clearAll()
                                change([item.url])
                            }
                        }
                    }
                }.padding(.bottom, 8)
            }
            .overlay {
                if visible.isEmpty { Text(filter.isEmpty ? "No files available" : "No matches").foregroundStyle(.secondary) }
            }
        }
    }

    private func selected(_ entries: [Entry]) -> Set<URL> {
        guard row.selected else { return [] }
        if let picked = row.pickedTool { return Set(picked.paths) }
        if let picked = row.picked, let root = row.paths.first {
            return Set(picked.map { root.appendingPathComponent($0.name, isDirectory: false) })
        }
        return Set(entries.map(\.url))
    }

    private func change(_ urls: Set<URL>) {
        if let tool = row.tool {
            care.selection.setAI(urls, in: tool, available: available)
        } else if let spot = row.spot, let contents = row.contents {
            let names = Set(urls.map(\.lastPathComponent))
            care.selection.setEntries(contents.filter { names.contains($0.name) }, in: spot.id, available: available)
        }
    }
}

struct ReviewFileLine: View {
    let url: URL
    let size: Int64
    let checked: Bool
    let change: @MainActor (Bool) -> Void
    @State private var details = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                Toggle(isOn: Binding(get: { checked }, set: { change($0) })) {
                    HStack(spacing: 11) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().frame(width: 32, height: 32)
                        Text(url.lastPathComponent).font(.system(size: 14, weight: .medium))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 3)
                        Text(Store.bytes(size)).monospacedDigit().fixedSize().foregroundStyle(.secondary)
                    }.padding(.leading, 5).contentShape(Rectangle())
                }.toggleStyle(ReviewCheck())
                Button { details.toggle() } label: {
                    Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(reviewAccent)
                        .rotationEffect(.degrees(details ? 90 : 0)).frame(width: 20, height: 28)
                }.accessibilityLabel("Location of \(url.lastPathComponent)")
            }.frame(height: 57)
            if details {
                HStack {
                    Text((url.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        .font(.caption.weight(.medium)).foregroundStyle(reviewAccent)
                }.padding(.leading, 26).padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 6)
        .background(hovering ? reviewHighlight.opacity(0.65) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovering = $0 }
    }
}

/// Make the entire line selectable while keeping a native checkbox for VoiceOver.
private struct ReviewCheck: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(configuration.isOn ? Color.white : Color.clear)
                    .frame(width: 16, height: 16)
                    .background(configuration.isOn ? reviewAccent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(configuration.isOn ? .clear : Color.secondary.opacity(0.5)))
                configuration.label
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}
