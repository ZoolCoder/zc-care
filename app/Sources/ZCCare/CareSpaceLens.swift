import AppKit
import SwiftUI
import ZCCareCore

struct SpaceLensView: View {
    @Bindable var care: Care
    private var lens: LensBrowser { care.lens }
    @State private var hover: String?
    @State private var searching = false
    @FocusState private var searchFocus: Bool
    @State private var growth = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            header
            if lens.reviewing || lens.receipt != nil {
                LensReview(care: care)
                    .transition(reduced ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            } else if lens.diskDetails {
                StartupDiskView(care: care)
            } else if care.scanningSpace && lens.opening == nil {
                scanning
            } else if let page = lens.current {
                explorer(page)
            } else {
                Spacer()
                GlassIcon(.introSpaceLens, size: 174)
                Text("Choose a location to explore").font(.title2.bold())
                LensTarget(care: care).padding()
                Button("Scan") { Task { await care.scanSpace() } }.keyboardShortcut(.defaultAction)
                Spacer()
            }
        }
        .padding(.horizontal, 17).padding(.bottom, 13)
        .foregroundStyle(Color.primary)
        .animation(reduced ? nil : .smooth(duration: 0.24), value: care.scanningSpace)
        .onAppear {
            if lens.current == nil, let scan = care.space, !care.scanningSpace {
                lens.accept(SpacePage(saved: scan.root), newRoot: true)
            }
            searching = !lens.query.isEmpty
            takeDiskRequest()
        }
        .onChange(of: care.showStartupDisk) { takeDiskRequest() }
        .onChange(of: care.scanningSpace) { if care.scanningSpace { hover = nil } }
        .onChange(of: lens.history.current) { hover = nil; searching = !lens.query.isEmpty }
        .animation(reduced ? nil : .smooth(duration: 0.24), value: lens.reviewing || lens.receipt != nil)
        .onChange(of: lens.reviewing) { hover = nil }
        .alert("Space Lens", isPresented: Binding(get: { lens.selectionError != nil }, set: {
            if !$0 { lens.selectionError = nil }
        })) { Button("OK") { lens.selectionError = nil } } message: { Text(lens.selectionError ?? "") }
    }

    private func takeDiskRequest() {
        if care.showStartupDisk { lens.diskDetails = true; care.showStartupDisk = false }
    }

    private var header: some View {
        ZStack {
            Text("Space Lens").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 16) {
                if lens.diskDetails {
                    Button { lens.diskDetails = false } label: { Label("Back to Map", systemImage: "chevron.left") }
                } else if let path = lens.opening {
                    ProgressView().controlSize(.small)
                    Text("Opening \(lens.name(path))…").lineLimit(1).truncationMode(.middle).frame(maxWidth: 205, alignment: .leading)
                    Spacer()
                    Button("Cancel") { care.stopSpaceScan() }.keyboardShortcut(.cancelAction)
                } else if !care.scanningSpace && !lens.reviewing && lens.receipt == nil {
                    Button {
                        lens.target = lens.root
                        care.entered.remove(.spaceLens)
                    } label: { Label("Start Over", systemImage: "arrow.uturn.backward.circle") }
                    Spacer()
                    Button("Disk Details") { lens.diskDetails = true }
                    if lens.current != nil {
                        Button { lens.target = lens.root; Task { await care.scanSpace() } } label: {
                            Label("Rescan", systemImage: "arrow.clockwise")
                        }.keyboardShortcut("r")
                    }
                }
                if lens.diskDetails { Spacer() }
            }.buttonStyle(.plain).foregroundStyle(Color.primary.opacity(0.84))
        }.frame(height: 50)
    }

    private var scanning: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                ScanOrbit(tint: Theme.accent).frame(width: 255, height: 255)
                GlassIcon(.introSpaceLens, size: 223)
            }
            Text("Mapping your storage…").font(.system(size: 33, weight: .regular)).padding(.top, 16)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let status = lens.progress.status
                let path = status.path.isEmpty ? lens.reading ?? "" : status.path
                Text(status.waiting ? "Waiting for folders to respond…" : (path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.primary.opacity(0.76))
            }.frame(maxWidth: 540)
            Spacer()
            Button("Stop") { care.stopSpaceScan() }.keyboardShortcut(.cancelAction).padding(.bottom, 24)
        }.frame(maxWidth: .infinity)
    }

    private func explorer(_ page: SpacePage) -> some View {
        let rows = page.matching(lens.query, byName: lens.byName)
        let bubbles: [LensBubble]
        if let group = lens.remainder {
            var visible = rows.prefix(SpaceRemainder.featuredCount).map(LensBubble.item)
            let index = visible.firstIndex { $0.size < group.size } ?? visible.endIndex
            visible.insert(.others(group), at: index)
            bubbles = visible
        } else {
            let ranked = lens.byName ? rows.sorted { $0.size > $1.size } : rows
            bubbles = ranked.prefix(12).map(LensBubble.item)
        }
        return GeometryReader { proxy in
            let width = min(440, max(310, proxy.size.width * 0.36))
            VStack(spacing: 13) {
                pathBar
                HStack(spacing: 16) {
                    panel(page, rows: rows).frame(width: width)
                    LensMap(bubbles: bubbles, focus: lens.focus, hover: $hover,
                            selected: Set(lens.selection.checked.keys), canPick: lens.canPick, toggle: lens.toggle,
                            activePath: page.folder.path, select: select, open: open, toggleOthers: toggleOthers)
                        .overlay {
                            if rows.isEmpty {
                                VStack(spacing: 12) {
                                    GlassIcon(.spaceLens, size: 86)
                                    Text(!lens.query.isEmpty ? "No matches" : page.folder.unread == true ? "Limited access" : "No items to show")
                                        .font(.headline)
                                    if !lens.query.isEmpty { Button("Clear Search") { lens.query = "" } }
                                    else { Button("Show in Finder") { reveal(page.folder) } }
                                }
                            }
                        }
                }.frame(maxHeight: .infinity)
                footer(page, width: width)
            }.disabled(lens.opening != nil)
        }
    }

    private var pathBar: some View {
        return HStack(spacing: 7) {
            Button { lens.back() } label: { Image(systemName: "chevron.left").frame(width: 24, height: 24) }
                .accessibilityLabel("Back").keyboardShortcut("[").disabled(lens.history.back.isEmpty)
            Button { lens.forward() } label: { Image(systemName: "chevron.right").frame(width: 24, height: 24) }
                .accessibilityLabel("Forward").keyboardShortcut("]").disabled(lens.history.forward.isEmpty)
            Button { lens.up() } label: { Image(systemName: "chevron.up").frame(width: 24, height: 24) }
                .accessibilityLabel("Enclosing Folder").help("Enclosing Folder (⌘↑)")
                .keyboardShortcut(.upArrow, modifiers: .command).disabled(lens.history.current == lens.root)
            ScrollViewReader { reader in
                GeometryReader { area in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(lens.crumbs, id: \.self) { path in
                                if path != lens.root { Image(systemName: "chevron.right").font(.caption2).opacity(0.6) }
                                Button { _ = lens.revisit(path) } label: {
                                    HStack(spacing: 5) {
                                        if let folder = lens.folder(at: path) { LensIcon(node: folder, size: 17) }
                                        Text(lens.name(path)).lineLimit(1).truncationMode(.middle)
                                    }.fixedSize(horizontal: true, vertical: false)
                                }.opacity(path == lens.history.current ? 1 : 0.75).id(path)
                            }
                        }.frame(minWidth: area.size.width, minHeight: 28)
                    }
                    .defaultScrollAnchor(.center)
                    .onChange(of: lens.history.current) { _, path in
                        withAnimation(reduced ? nil : .smooth(duration: 0.25)) { reader.scrollTo(path, anchor: .trailing) }
                    }
                }.frame(height: 28)
            }
            if searching {
                TextField("Search this folder", text: Binding(get: { lens.query }, set: {
                    lens.query = $0; lens.focus = nil; hover = nil
                })).focused($searchFocus)
                    .textFieldStyle(.roundedBorder).frame(width: 170)
                    .task {
                        await Task.yield()
                        if !Task.isCancelled { searchFocus = true }
                    }
                    .onSubmit {
                        let matches = lens.current?.matching(lens.query, byName: lens.byName) ?? []
                        if matches.count == 1, let match = matches.first { open(match) }
                    }
                    .onExitCommand { lens.query = ""; searching = false }
            }
            Button { searching.toggle(); if !searching { lens.query = "" } } label: {
                Image(systemName: searching ? "xmark.circle.fill" : "magnifyingglass").frame(width: 26, height: 26)
            }.accessibilityLabel(searching ? "Close Search" : "Search").keyboardShortcut("f")
            Menu {
                Button("Size") { lens.byName = false }
                Button("Name") { lens.byName = true }
            } label: { Image(systemName: "arrow.up.arrow.down") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Sort by")
        }.buttonStyle(.plain).font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 14).frame(height: 46)
        .background(GlassSurface(radius: 14, tint: Theme.accent))
    }

    private func panel(_ page: SpacePage, rows: [SpaceNode]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                LensIcon(node: page.folder, size: 39)
                VStack(alignment: .leading, spacing: 4) {
                    Text(lens.name(page.folder.path))
                        .font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text("\(page.folder.unread == true ? "≥ " : "")\(Store.bytes(page.folder.size))  ·  \(Store.counted(page.items.count, "item"))")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.primary.opacity(0.78))
                }
                Spacer(minLength: 0)
                Button { reveal(page.folder) } label: { Image(systemName: "folder.badge.magnifyingglass") }
                    .help("Show current folder in Finder").accessibilityLabel("Show current folder in Finder")
            }.padding(.horizontal, 10).padding(.top, 8)
            HStack {
                if !lens.selection.checked.isEmpty {
                    Button("Deselect All") { lens.selection = SpaceSelection() }
                } else if lens.browseOnly {
                    Label("Browse only", systemImage: "eye")
                } else {
                    Text("Select files and folders")
                }
                Spacer()
                if lens.root == NSHomeDirectory(), care.space?.previousAt != nil {
                    Button("Growth") { growth.toggle() }
                        .popover(isPresented: $growth) { growthList(page.folder) }
                }
                if page.folder.unread == true {
                    Label("Partial sizes", systemImage: "exclamationmark.triangle")
                        .labelStyle(.titleAndIcon).foregroundStyle(Theme.warning)
                        .help("Some items couldn’t be read or didn’t respond. ≥ shows the minimum size.")
                        .accessibilityLabel("Partial sizes. Some items could not be read.")
                }
            }.font(.callout).padding(.horizontal, 11).foregroundStyle(Color.primary.opacity(0.82))
            if page.overview {
                Text("Saved overview · Rescan to see every item").font(.caption).padding(.horizontal, 10)
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if let group = lens.remainder {
                            ForEach(rows.prefix(SpaceRemainder.featuredCount)) { item in row(item, page: page).id(item.id) }
                            disclosure(group).id(LensBubble.groupID)
                            if lens.expanded {
                                ForEach(group.items) { item in row(item, page: page).id(item.id) }
                            }
                        } else {
                            ForEach(rows) { item in row(item, page: page).id(item.id) }
                        }
                    }
                }
                .id(page.folder.path + lens.query)
                .onAppear { if let path = lens.focus { reader.scrollTo(path) } }
                .onChange(of: lens.expanded) { _, expanded in
                    guard lens.remainder != nil else { return }
                    withAnimation(reduced ? nil : .smooth(duration: 0.24)) {
                        reader.scrollTo(LensBubble.groupID, anchor: expanded ? .top : .bottom)
                    }
                }
                .onChange(of: lens.focus) { _, path in
                    if let path { withAnimation(reduced ? nil : .smooth(duration: 0.22)) { reader.scrollTo(path) } }
                }
            }
        }.buttonStyle(.plain).padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassSurface(radius: 18, tint: Theme.accent))
    }

    private func toggleOthers() {
        guard lens.remainder != nil else { return }
        lens.focus = nil
        withAnimation(reduced ? nil : .smooth(duration: 0.22)) { lens.expanded.toggle() }
    }

    private func disclosure(_ group: SpaceRemainder) -> some View {
        let active = hover == LensBubble.groupID
        return Button(action: toggleOthers) {
            HStack(spacing: 9) {
                Image(systemName: "square.stack.3d.up.fill").symbolRenderingMode(.hierarchical)
                    .font(.system(size: 20)).frame(width: 29)
                Text("Other Items").font(.system(size: 13, weight: .medium))
                Text("\(group.items.count)").foregroundStyle(.secondary).font(.caption)
                Spacer(minLength: 0)
                Text(LensBubble.others(group).amount).font(.system(size: 12, weight: .medium).monospacedDigit())
                Image(systemName: "chevron.right").font(.caption.bold()).frame(width: 19)
                    .rotationEffect(.degrees(lens.expanded ? 90 : 0))
            }.padding(.horizontal, 9).frame(height: 43).contentShape(Rectangle())
        }
        .background(Color.primary.opacity(active ? 0.155 : 0.04), in: RoundedRectangle(cornerRadius: 9))
        .onHover { inside in
            if inside { hover = LensBubble.groupID } else if active { hover = nil }
        }
        .accessibilityLabel(lens.expanded ? "Collapse Other Items" : "Expand Other Items")
        .accessibilityValue("\(group.items.count) items, \(LensBubble.others(group).amount)")
    }

    private func row(_ item: SpaceNode, page: SpacePage) -> some View {
        let file = page.files.contains(item.path)
        let checked = lens.selection.checked[item.path] != nil
        let active = (hover ?? lens.focus) == item.path
        return HStack(spacing: 8) {
            if checked || lens.canPick(item) {
                Toggle(item.name, isOn: Binding(get: { checked }, set: { _ in lens.toggle(item) }))
                    .toggleStyle(.checkbox).labelsHidden().tint(Theme.accent)
                    .accessibilityLabel("Select \(item.name)")
            } else if !lens.browseOnly {
                Image(systemName: "info.circle").foregroundStyle(Color.primary.opacity(0.65))
                    .help("Explore only. Use Show in Finder to inspect this item.")
                    .accessibilityLabel("Explore only")
            }
            HStack(spacing: 9) {
                LensIcon(node: item, size: 29)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if let growth = care.space?.growth(of: item.path), growth >= SpaceScan.noticeable {
                        Text("+\(Store.bytes(growth))").font(.caption2).foregroundStyle(Theme.warning)
                    }
                }
                Spacer(minLength: 1)
                Text((item.unread == true ? "≥ " : "") + Store.bytes(item.size))
                    .font(.system(size: 12, weight: .medium).monospacedDigit()).fixedSize().foregroundStyle(Color.primary.opacity(0.8))
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { open(item) }
            .onTapGesture { select(item) }
            .accessibilityElement(children: .combine)
            .accessibilityAction { open(item) }
            Button { open(item) } label: {
                Image(systemName: file ? "magnifyingglass" : "chevron.right").font(.caption.bold()).frame(width: 19, height: 30)
            }.accessibilityLabel(file ? "Reveal \(item.name) in Finder" : "Open \(item.name)")
        }.padding(.horizontal, 9).frame(height: 43)
        .background(Color.primary.opacity(active ? 0.155 : checked ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 9))
        .animation(reduced ? nil : .smooth(duration: 0.14), value: active)
        .onHover { inside in if inside { hover = item.path } else if hover == item.path { hover = nil } }
        .contextMenu {
            if !file { Button("Open Folder") { open(item) } }
            Button("Show in Finder") { reveal(item) }
            if checked || lens.canPick(item) {
                Button(checked ? "Deselect" : "Select for Review") { lens.toggle(item) }

            }
        }
        .help(item.path + (item.freesAtLeast.map { "\nShared blocks. At least \(Store.bytes($0)) exclusive." } ?? ""))
    }

    private func footer(_ page: SpacePage, width: CGFloat) -> some View {
        let selected = lens.selection.checked.values
        let amount = lens.selection.total
        let focus = hover ?? lens.focus
        let item = focus.flatMap { path in page.items.first { $0.path == path } }
        return HStack(spacing: 16) {
            VStack(spacing: 7) {
                if let disk = care.monitor.vitals.disk, disk.total > 0 {
                    let used = max(0, disk.total - disk.available)
                    HStack {
                        Text(disk.name).lineLimit(1)
                        Spacer()
                        Text("\(Store.bytes(used)) of \(Store.bytes(disk.total)) used").foregroundStyle(Color.primary.opacity(0.8))
                    }.font(.system(size: 12, weight: .semibold))
                    ProgressView(value: min(1, Double(used) / Double(disk.total)))
                        .tint(Color.primary.opacity(0.9)).accessibilityLabel("Startup disk usage")
                } else {
                    Text("Double-click a folder to explore").font(.callout)
                }
            }.frame(width: width)
            Spacer(minLength: 0)
            if selected.isEmpty, hover == LensBubble.groupID, let group = lens.remainder {
                Text("\(Store.counted(group.items.count, "item"))  ·  \(LensBubble.others(group).amount)").font(.callout)
            } else if selected.isEmpty, let item {
                VStack(spacing: 3) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Text(item.freesAtLeast.map { "\(Store.bytes(item.size)) · ≥ \(Store.bytes($0)) exclusive" }
                         ?? Store.bytes(item.size)).foregroundStyle(Color.primary.opacity(0.78))
                }.font(.callout)
            } else if selected.isEmpty && lens.browseOnly {
                Text("Double-click a folder to explore").font(.callout).foregroundStyle(Color.primary.opacity(0.8))
            } else {
                Text(selected.isEmpty ? "No items selected" : "\(Store.counted(selected.count, "item")) selected  ·  \(Store.bytes(amount))")
                    .lineLimit(1).minimumScaleFactor(0.75).font(.system(size: 13, weight: .medium))
            }
            Spacer(minLength: 0)
            if !selected.isEmpty {
                Button("Review Selection") { lens.selection.review() }
                    .buttonStyle(GlassActionStyle(compact: true))
            } else if let focus = lens.focus, let target = page.items.first(where: { $0.path == focus }) {
                Button("Show in Finder") { reveal(target) }
            } else if lens.browseOnly {
                Button("Show in Finder") { reveal(page.folder) }
            } else {
                Button("Review Selection") {}.disabled(true)
            }
        }.frame(height: 45)
    }

    private func select(_ item: SpaceNode) {
        if lens.current?.remainder?.items.contains(where: { $0.path == item.path }) == true { lens.expanded = true }
        lens.focus = item.path
    }

    private func open(_ item: SpaceNode) {
        if lens.current?.files.contains(item.path) == true { reveal(item); return }
        select(item)
        Task { await care.scanSpace(opening: item.path) }
    }

    private func reveal(_ item: SpaceNode) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    private func growthList(_ node: SpaceNode) -> some View {
        let growers = care.space?.growers(under: node.path) ?? []
        return VStack(alignment: .leading, spacing: 14) {
            if let since = care.space?.previousAt {
                Text("Growth since \(since.formatted(date: .abbreviated, time: .omitted))").font(.headline)
            }
            if growers.isEmpty { Text("No large increases in the saved overview.") }
            ForEach(growers) { grower in
                HStack {
                    Text((grower.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("+\(Store.bytes(grower.grew))").monospacedDigit()
                    if let destination = SpaceDestination.of(grower.path, home: NSHomeDirectory()) {
                        let module: Care.Module = switch destination {
                        case .cloud: .cloud
                        case .developer: .developer
                        case .clutter: .clutter
                        }
                        Button(module.rawValue) { growth = false; care.open(module) }
                    }
                }
            }
        }.padding(20).frame(width: 425)
    }
}
