import AppKit
import SwiftUI
import ZCCareCore

// MARK: My Tools

private struct Tool: Identifiable {
    let title: String
    let detail: String
    let symbol: String
    let colors: [Color]
    var button = "Open"
    var isNew = false
    let run: @MainActor () -> Void
    var id: String { title }
}

/// CleanMyMac's My Tools: every tool as a card, to search and open.
struct MyTools: View {
    @Bindable var care: Care
    @State private var search = ""
    @AppStorage("savedToolTitles") private var savedTitles = ""

    private var saved: Set<String> { Set(savedTitles.split(separator: "\n").map(String.init)) }

    var body: some View {
        VStack(spacing: 0) {
            let results = shown
            let favorites = saved
            let pinned = results.filter { favorites.contains($0.id) }
            let other = results.filter { !favorites.contains($0.id) }
            CareHeader(module: .tools, subtitle: "Use the bookmark to keep tools at the top", search: $search)
            ScrollView {
                if results.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                VStack(alignment: .leading, spacing: 18) {
                    if !pinned.isEmpty {
                        Text("Saved").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        grid(pinned, isSaved: true)
                    }
                    if !other.isEmpty {
                        if !pinned.isEmpty {
                            Text("More Tools").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        }
                        grid(other, isSaved: false)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 70)
            }
        }
    }

    private func grid(_ tools: [Tool], isSaved: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
            ForEach(tools) { tool in
                ToolCard(tool: tool, busy: care.store.busy != nil, saved: isSaved) {
                    var titles = saved
                    if isSaved { titles.remove(tool.id) } else { titles.insert(tool.id) }
                    savedTitles = titles.sorted().joined(separator: "\n")
                }
            }
        }
    }

    private var shown: [Tool] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? tools : tools.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.detail.localizedCaseInsensitiveContains(q) }
    }

    private var tools: [Tool] {
        let care = care
        return [
            Tool(title: "Screen Cleaning Mode", detail: "Keyboard locks and screens go black, so nothing types while you wipe.",
                 symbol: "display", colors: Tint.blue, isNew: true) { ScreenCleaner.shared.start() },
            Tool(title: "AI Clutter", detail: "Remove AI tool caches, logs, temp files and old versions you no longer need.",
                 symbol: "brain.head.profile", colors: Tint.violet, button: "Review", isNew: true) { care.reviewCleanup(.ai) },
            Tool(title: "System Junk", detail: "Clear caches, logs and build output that come back on their own.",
                 symbol: "trash.fill", colors: Tint.green, button: "Review") { care.reviewCleanup(.system) },
            Tool(title: "Mail Attachments", detail: "Remove attachment copies Mail saved on opening; the mail keeps them.",
                 symbol: "paperclip", colors: Tint.blue, button: "Review", isNew: true) { care.reviewCleanup(.mail) },
            Tool(title: "Trash Bins", detail: "Empty the Trash; what is in it is deleted for good.", symbol: "xmark.bin.fill", colors: Tint.gray,
                 button: "Empty Trash…") { Task { await care.store.emptyTrash() } },
            Tool(title: "Large and Old Files", detail: "Find big files and downloads you have not opened in months.",
                 symbol: "folder.fill", colors: Tint.cyan, button: "Review") { care.open(.clutter) },
            Tool(title: "Duplicate Finder", detail: "Find copies of the same file and keep one.",
                 symbol: "doc.on.doc.fill", colors: Tint.cyan, button: "Review") { care.open(.clutter) },
            Tool(title: "Downloads", detail: "Review one-time files and installers left in Downloads.",
                 symbol: "arrow.down.circle.fill", colors: Tint.cyan, button: "Review") { care.open(.clutter) },
            Tool(title: "Space Lens", detail: "See what fills your home folder as a map.",
                 symbol: "chart.pie.fill", colors: Tint.violet) { care.open(.spaceLens) },
            Tool(title: "Cloud Cleanup", detail: "Remove downloads of cloud files and keep them in the cloud.",
                 symbol: "icloud.fill", colors: Tint.blue, isNew: true) { care.open(.cloud) },
            Tool(title: "App Uninstaller", detail: "Remove apps with everything they keep in the Library.",
                 symbol: "xmark.app.fill", colors: Tint.blue) { care.open(.apps) },
            Tool(title: "App Leftovers", detail: "Clear what apps you removed left behind.",
                 symbol: "puzzlepiece.extension.fill", colors: Tint.blue) { care.open(.apps) },
            Tool(title: "App Updater", detail: "Find newer versions from each app's own feed, the App Store and Homebrew.",
                 symbol: "arrow.up.circle.fill", colors: Tint.blue, isNew: true) {
                care.showUpdates = true
                care.open(.apps)
            },
            Tool(title: "Maintenance Tasks", detail: "Free RAM, flush DNS, reindex Spotlight and more.",
                 symbol: "wrench.and.screwdriver.fill", colors: Tint.orange) { care.open(.performance) },
            Tool(title: "Login Items", detail: "Choose what starts with your Mac.", symbol: "power", colors: Tint.orange) { care.open(.performance) },
            Tool(title: "Time Machine Snapshots", detail: "Thin local snapshots that hold space Time Machine already backed up.",
                 symbol: "clock.arrow.circlepath", colors: Tint.orange, button: "Thin") {
                if care.maintenance.isEmpty { care.loadMaintenance() }
                if let task = care.maintenance.first(where: { $0.id == "snapshots" }) { Task { await care.run(task) } }
            },
            Tool(title: "Background Items", detail: "See what runs unseen and turn it off.",
                 symbol: "gearshape.2.fill", colors: Tint.pink) { care.open(.protection) },
            Tool(title: "Gatekeeper Checks", detail: "Review how macOS assesses installed apps and their signatures.",
                 symbol: "ladybug.fill", colors: Tint.pink) { care.open(.protection) },
            Tool(title: "Application Permissions", detail: "Review which apps can use the camera, the screen and your files.",
                 symbol: "lock.fill", colors: Tint.pink) { care.open(.protection) },
            Tool(title: "Project Dependencies", detail: "Clear node_modules and virtualenvs of projects left alone.",
                 symbol: "shippingbox.fill", colors: Tint.cyan, button: "Review") { care.open(.developer) },
            Tool(title: "Docker", detail: "Prune the build cache and dangling images Docker keeps.",
                 symbol: "shippingbox.and.arrow.backward.fill", colors: Tint.blue, button: "Review") { care.open(.developer) },
            Tool(title: "Xcode", detail: "Clear derived data, device support and simulators.",
                 symbol: "hammer.fill", colors: Tint.blue, button: "Review") { care.open(.developer) },
            Tool(title: "Local AI Models", detail: "Remove Ollama, LM Studio and Hugging Face models you no longer run.",
                 symbol: "brain.fill", colors: Tint.cyan, button: "Review") { care.open(.developer) },
        ]
    }
}

private struct ToolCard: View {
    let tool: Tool
    let busy: Bool
    let saved: Bool
    let toggleSaved: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                SymbolTile(symbol: tool.symbol, colors: tool.colors, size: 50)
                Spacer()
                if tool.isNew && !saved {
                    Text("New").font(.caption2.weight(.bold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.18)))
                }
                Button(action: toggleSaved) {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(saved ? Theme.accent : Color.primary.opacity(0.84))
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.08), in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saved ? "Remove \(tool.title) from Saved" : "Save \(tool.title)")
                .help(saved ? "Remove from Saved" : "Save to the top of My Tools")
            }
            Text(tool.title).font(.headline).padding(.top, 4)
            Text(tool.detail).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(tool.button, action: tool.run).disabled(busy)
        }
        .frame(height: 190)
        .modifier(Glass())
    }
}
