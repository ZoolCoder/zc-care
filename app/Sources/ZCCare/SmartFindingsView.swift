import AppKit
import SwiftUI
import ZCCareCore

/// A quick inspection stays inside Smart Care. Each maintenance command
/// retains its own confirmation, and files here can only be revealed.
struct SmartFindingsView: View {
    let care: Care
    let section: SmartSection
    let query: String
    let byName: Bool

    private func matches(_ text: String) -> Bool {
        query.isEmpty || text.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if section == .performance { performance } else { clutter }
            }
            .padding(26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var performance: some View {
        let tasks = care.suggestedMaintenance.filter { matches($0.title) || matches($0.detail) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let agents = care.startup.filter { matches($0.label) || matches($0.program) }
        if tasks.isEmpty && agents.isEmpty && !query.isEmpty {
            empty("No matches")
        } else {
            if !tasks.isEmpty || query.isEmpty {
                heading("Maintenance Tasks", detail: "These tasks are due based on your activity. Each asks for confirmation before it runs.")
                if tasks.isEmpty { empty("No maintenance tasks are due.") }
                ForEach(tasks) { task in
                    HStack(spacing: 14) {
                        SymbolTile(symbol: task.symbol, colors: Tint.orange, size: 36)
                            .accessibilityHidden(true)
                        description(task.title, task.detail)
                        Spacer(minLength: 12)
                        Button("Run…") { Task { await care.run(task) } }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Run \(task.title)")
                            .disabled(care.smartBusy)
                    }.padding(.vertical, 9)
                    Divider()
                }
            }
            if !agents.isEmpty || query.isEmpty {
                heading("Startup Items", detail: "These items start automatically. Open Performance to manage them.")
                if agents.isEmpty { empty("No startup items found.") }
                ForEach(agents) { agent in
                    HStack(spacing: 14) {
                        SymbolTile(symbol: "bolt.fill", colors: Tint.violet, size: 34).accessibilityHidden(true)
                        description(agent.label, (agent.program as NSString).abbreviatingWithTildeInPath)
                        Spacer()
                        if agent.running { Text("Running").foregroundStyle(.secondary) }
                    }.padding(.vertical, 8)
                    Divider()
                }
            }
        }
    }

    @ViewBuilder private var clutter: some View {
        let groups = care.duplicates.filter { group in group.files.contains { matches($0.name) } }
            .sorted { lhs, rhs in
                if !byName && lhs.wasted != rhs.wasted { return lhs.wasted > rhs.wasted }
                return lhs.keeper.name.localizedStandardCompare(rhs.keeper.name) == .orderedAscending
            }
        let files = SmartClutter.files(large: care.largeFiles, downloads: care.oldDownloads, installers: care.diskImages,
                                       query: query, byName: byName)
        heading("Files and Downloads", detail: care.spotlightOff
            ? "Spotlight indexing is off. Only Downloads and Desktop were checked."
            : "Inspect files in Finder. Open My Clutter to compare copies or choose files to remove.")
        if groups.isEmpty && files.isEmpty {
            empty(query.isEmpty ? "No matching files were found in the locations checked." : "No matches")
        }
        ForEach(files) { file in
            fileRow(file, note: (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
        }
        if !groups.isEmpty {
            heading("Duplicate Groups", detail: "Expand a group to compare its locations. The suggested original is marked Keep.")
            ForEach(groups) { group in
                DisclosureGroup {
                    ForEach(group.files) { file in
                        fileRow(file, note: (file == group.keeper ? "Keep · " : "") +
                                (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    }
                } label: {
                    HStack {
                        Text(group.keeper.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text("\(group.files.count) copies · \(Store.bytes(group.wasted)) extra").foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 10)
                Divider()
            }
        }
    }

    private func heading(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.bottom, 14).padding(.top, 6)
    }

    private func description(_ name: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle).help(name)
            Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func fileRow(_ file: LargeFile, note: String) -> some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable().frame(width: 34, height: 34).accessibilityHidden(true)
            description(file.name, note)
            Spacer()
            Text(Store.bytes(file.size)).monospacedDigit().fixedSize()
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                Image(systemName: "magnifyingglass").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .accessibilityLabel("Show \(file.name) in Finder")
            .help("Show in Finder")
        }.padding(.vertical, 8)
        Divider()
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 24)
    }
}
