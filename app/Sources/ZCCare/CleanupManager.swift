import SwiftUI
import ZCCareCore

struct CleanupManager: View {
    @Bindable var care: Care
    let category: CleanupCategory
    @State private var query = ""
    @State private var searching = false
    @State private var byName = false
    @State private var selectedOnly = false
    @FocusState private var focused: Bool
    private let accent = Theme.hex(0xB61F8F)
    private let highlight = Theme.hex(0xEDEAF5)
    private var trash: Bool { category == .trash }
    private var filter: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let groups = care.cleanupGroups
        let picked = groups.compactMap { $0.picked(care.cleanupSelection) }
        let scope = picked.filter { ($0.category == .trash) == trash }
        let visible = (selectedOnly ? scope : groups.filter { $0.category == category }).filter { group in
            filter.isEmpty || group.title.localizedCaseInsensitiveContains(filter) ||
                group.files.contains { $0.name.localizedCaseInsensitiveContains(filter) }
        }
        let rows = byName ? visible.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : visible
        let active = rows.first { $0.id == care.cleanupFocus[category] } ?? rows.first
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { g in
                HStack(spacing: 0) {
                    categories(picked).frame(width: min(206, max(158, g.size.width * 0.19)))
                    Divider()
                    groupList(rows, picked: picked, active: active)
                        .frame(width: min(320, max(215, g.size.width * 0.275)))
                    Divider()
                    if let active {
                        details(active).id(active.id)
                    } else {
                        empty.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            Divider()
            footer(scope, active: active)
        }
        .buttonStyle(.plain).foregroundStyle(Color.primary)
        .background(.white).tint(accent).environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding([.top, .bottom, .trailing], 9)
        .disabled(care.handlingCleanup)
        .onChange(of: scope.isEmpty) { _, empty in if empty { selectedOnly = false } }
    }

    private var header: some View {
        ZStack {
            if !searching {
                Text("Cleanup Manager").font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 16) {
                Button { care.cleanupCategory = nil } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").foregroundStyle(accent)
                        Text("Back")
                    }
                }.keyboardShortcut("[")
                Spacer()
                if searching {
                    TextField("Search groups and files", text: $query)
                        .textFieldStyle(.roundedBorder).focused($focused).frame(maxWidth: 320)
                        .onAppear { focused = true }
                }
                Button {
                    searching.toggle()
                    if !searching { query = "" }
                } label: {
                    Image(systemName: searching ? "xmark.circle.fill" : "magnifyingglass")
                        .foregroundStyle(accent).frame(width: 24, height: 26)
                }.keyboardShortcut("f").accessibilityLabel(searching ? "Close Search" : "Search")
                HStack(spacing: 4) {
                    Text("Sort by")
                    Menu(byName ? "Name" : "Size") {
                        Button("Size") { byName = false }
                        Button("Name") { byName = true }
                    }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(accent)
                }
            }.font(.system(size: 14, weight: .medium))
        }.padding(.horizontal, 22).frame(height: 56)
        .onExitCommand {
            if searching { searching = false; query = "" }
            else { care.cleanupCategory = nil }
        }
    }

    private func categories(_ picked: [CleanupGroup]) -> some View {
        VStack(spacing: 6) {
            ForEach(CleanupCategory.allCases, id: \.self) { item in
                let count = picked.filter { $0.category == item }.reduce(0) { $0 + $1.files.count }
                let active = category == item && !selectedOnly
                Button {
                    query = ""
                    selectedOnly = false
                    care.cleanupCategory = item
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.rawValue).font(.system(size: 14, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.79)
                        if count > 0 {
                            Text("\(count) selected").foregroundStyle(accent).font(.caption.weight(.medium))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11).frame(height: 48)
                    .background(active ? highlight : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(item.rawValue)
                .accessibilityValue("\(count) selected")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
        }.padding(.horizontal, 9).padding(.top, 20)
    }

    private func groupList(_ rows: [CleanupGroup], picked: [CleanupGroup], active: CleanupGroup?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(selectedOnly ? "Selected Items" : category.rawValue)
                .font(.system(size: 17, weight: .bold)).padding(.horizontal, 10)
            Text(trash ? "Review separately in Finder." : selectedOnly ? "Confirm each group separately." : "Choose a group to inspect its contents.")
                .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(rows) { group in
                        let choice = picked.first { $0.id == group.id }
                        Button { care.cleanupFocus[category] = group.id } label: {
                            HStack(spacing: 7) {
                                GlassIcon(group.art, size: 31).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                                    Text(Store.bytes(group.bytes)).font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if let choice {
                                    Text(Store.bytes(choice.bytes)).font(.system(size: 11, weight: .bold)).fixedSize()
                                        .padding(.horizontal, 5).padding(.vertical, 3)
                                        .foregroundStyle(.white).background(accent, in: RoundedRectangle(cornerRadius: 5))
                                }
                            }
                            .padding(9).frame(minHeight: 58)
                            .background(active?.id == group.id ? highlight : .clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(group.title)
                        .accessibilityValue(choice.map { "\(Store.bytes($0.bytes)) selected" } ?? "None selected")
                        .accessibilityAddTraits(active?.id == group.id ? .isSelected : [])
                    }
                }
            }
        }.padding(.horizontal, 9).padding(.top, 23)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            GlassIcon(category.art, size: 72)
            if !filter.isEmpty {
                Text("No matches").font(.headline)
                Button("Clear Search") { query = "" }.foregroundStyle(accent)
            } else if (category == .mail && !Access.fullDisk) || (trash && !care.trashComplete) {
                Text("Limited access").font(.headline)
                Text("Some files couldn’t be read. Check Full Disk Access in System Settings.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Open System Settings…") { Access.openFullDiskSettings() }.foregroundStyle(accent)
            } else {
                Text("Nothing to review here").font(.headline)
            }
        }.padding(24)
    }

    private func details(_ group: CleanupGroup) -> some View {
        let matching = !filter.isEmpty && group.title.localizedCaseInsensitiveContains(filter)
            && !group.files.contains(where: { $0.name.localizedCaseInsensitiveContains(filter) }) ? "" : filter
        let visible = CleanupSelection.visible(group.files, matching: matching, byName: byName)
        let on = Set(care.cleanupSelection.selected(in: group.id, from: group.files).map(\.id))
        let count = visible.filter { on.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text(group.title).font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(group.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text("Select")
                Menu(count == 0 ? "None" : count == visible.count ? "All" : "Custom") {
                    Button(matching.isEmpty ? "All" : "All Matches") { care.cleanupSelection.set(visible, in: group.id, selected: true) }
                    Button(matching.isEmpty ? "None" : "Deselect Matches") { care.cleanupSelection.set(visible, in: group.id, selected: false) }
                }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(accent).disabled(visible.isEmpty)
                if visible.count == 1, let file = visible.first, !filter.isEmpty {
                    Button("Only This Item") { care.cleanupSelection.selectOnly(file, in: group.id) }.foregroundStyle(accent)
                }
                Spacer()
                Text("\(count) of \(visible.count)").monospacedDigit().foregroundStyle(.secondary)
            }.padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(visible) { file in
                        ReviewFileLine(url: file.url, size: file.size, checked: on.contains(file.id)) { checked in
                            care.cleanupSelection.set([file], in: group.id, selected: checked)
                        }
                        .contextMenu {
                            Button("Select Only This Item") { care.cleanupSelection.selectOnly(file, in: group.id) }
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                            if !trash {
                                Button("Always Keep") {
                                    care.cleanupSelection.set([file], in: group.id, selected: false)
                                    care.store.ignore(file.url)
                                    care.cleanupGroups = care.buildCleanupGroups()
                                }
                            }
                        }
                    }
                }
            }
        }.padding(.horizontal, 19).padding(.top, 23)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func footer(_ groups: [CleanupGroup], active: CleanupGroup?) -> some View {
        let files = groups.flatMap(\.files)
        let size = files.reduce(Int64(0)) { $0 + $1.size }
        let target = groups.first { $0.id == active?.id }
        let review = !trash && !files.isEmpty && (!filter.isEmpty || target == nil || (!selectedOnly && groups.count > 1))
        return HStack(spacing: 14) {
            Button(trash ? "Deselect Trash" : "Deselect All") { care.cleanupSelection.clear(trash: trash) }
                .foregroundStyle(accent).disabled(files.isEmpty)
            if !files.isEmpty {
                Button(selectedOnly ? "Show All" : "Show Selected") { query = ""; selectedOnly.toggle() }
                    .foregroundStyle(accent)
            }
            Spacer(minLength: 0)
            Text(files.isEmpty ? "Nothing selected" : "\(Store.counted(files.count, "item")) selected · \(Store.bytes(size))")
                .font(.system(size: 14, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Button("Done") { care.cleanupCategory = nil }.keyboardShortcut(.defaultAction)
            Button {
                if trash { NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url)) }
                else if review { query = ""; searching = false; selectedOnly = true }
                else if let target { Task { await care.cleanReviewed(target) } }
            } label: {
                Text(trash ? "Show in Finder" : review ? "Review Selection" : groups.count > 1 ? "Clean This Group…" : "Clean Up…")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 39)
                    .background(LinearGradient(colors: [Theme.hex(0xD728B6), accent], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 11))
                    .contentShape(Rectangle())
            }
            .disabled(files.isEmpty || care.cleanupBusy)
            .opacity(files.isEmpty || care.cleanupBusy ? 0.46 : 1)
        }.padding(.horizontal, 18).frame(height: 66).background(Theme.hex(0xF8F7FB))
    }
}
