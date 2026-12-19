import AppKit
import SwiftUI
import ZCCareCore

// MARK: Developer

struct DeveloperView: View {
    @Bindable var care: Care
    @State private var picked: Set<String> = []
    @State private var pickedOutputs: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            CareHeader(title: "Developer", subtitle: subtitle, busy: care.scanningDeveloper,
                   action: ("Rescan", { Task { await care.scanDeveloper() } }))
            ScrollView {
                SectionStack(spacing: 18) {
                    CareSection("Dependencies of Idle Projects") {
                        if care.dependencies.isEmpty {
                            Text(care.scanningDeveloper ? "Looking through your projects…"
                                 : "No project untouched for 90 days keeps its dependencies.")
                                .foregroundStyle(.secondary).padding(10)
                        }
                        ForEach(care.dependencies) { dep in
                            projectFolder(dep, symbol: "shippingbox.fill", picked: $picked)
                        }
                        if !care.dependencies.isEmpty {
                            PickBar(store: care.store, ids: care.dependencies.map(\.id), picked: $picked,
                                    size: care.dependencies.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.size },
                                    note: "node_modules, Python virtualenvs and Rust or Maven target folders; an install brings them back.") {
                                Task { await care.trashDependencies(care.dependencies.filter { picked.contains($0.id) }) }
                            }
                        }
                    }
                    if !care.buildOutputs.isEmpty { buildOutputs }
                    SharedCopiesSection(care: care)
                    if !care.staleBuilds.isEmpty { staleBuilds }
                    if !care.activeBuilds.isEmpty { activeBuilds }
                    if !care.xcodeSpots.isEmpty { xcode }
                    HomebrewSection(care: care)
                    SimulatorRuntimesSection(care: care)
                    AndroidSection(care: care)
                    if let usage = care.docker, !usage.isEmpty {
                        docker(usage)
                    } else if care.docker == nil, care.scannedDeveloper, dockerInstalled {
                        dockerDown
                    }
                    CareSection("Local AI Models") {
                        if care.models.isEmpty {
                            Text(care.scanningDeveloper ? "Looking for models…"
                                 : "No Ollama, LM Studio or Hugging Face models on this Mac.")
                                .foregroundStyle(.secondary).padding(10)
                        }
                        ForEach(care.models) { model in
                            CareRow(icon: SymbolTile(symbol: "brain.fill", colors: Tint.pink, size: 32),
                                title: model.name,
                                detail: model.source.rawValue + " · downloaded " + relativeDate(model.modified),
                                value: Store.bytes(model.size)) {
                                Button { NSWorkspace.shared.activateFileViewerSelecting(model.paths) } label: {
                                    Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                                }
                                .controlSize(.small)
                                .help("Show in Finder")
                                Button(removalButton(care.store)) { Task { await care.trash(model) } }
                                    .controlSize(.small)
                                    .help(removalVerb(care.store))
                                    .gatedOnBusy(care.store)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 70)
            }
        }
    }

    /// A folder in a project, named with the project, to pick for removal.
    private func projectFolder(_ folder: LargeFile, symbol: String, picked: Binding<Set<String>>) -> some View {
        HStack(spacing: 10) {
            PickBox(id: folder.id, picked: picked)
            CareRow(icon: SymbolTile(symbol: symbol, colors: Tint.orange, size: 32),
                title: folder.url.deletingLastPathComponent().lastPathComponent + "/" + folder.name,
                detail: (folder.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
                    + " · project changed " + relativeDate(folder.modified),
                value: Store.bytes(folder.size)) {
                Button { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) } label: {
                    Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                }
                .controlSize(.small)
                .help("Show in Finder")
            }
        }
        .padding(.leading, 8)
    }

    private var buildOutputs: some View {
        CareSection("Build Output of Idle Projects") {
            ForEach(care.buildOutputs) { folder in
                projectFolder(folder, symbol: "hammer.circle.fill", picked: $pickedOutputs)
            }
            PickBar(store: care.store, ids: care.buildOutputs.map(\.id), picked: $pickedOutputs,
                    size: care.buildOutputs.filter { pickedOutputs.contains($0.id) }.reduce(0) { $0 + $1.size },
                    note: "Flutter, Gradle and Cargo output git ignores, in projects with no commit or change for 14 days; the next build makes it again.") {
                Task { await care.trashBuildOutputs(care.buildOutputs.filter { pickedOutputs.contains($0.id) }) }
            }
        }
    }

    private var staleBuilds: some View {
        CareSection("Old Rust Builds") {
            ForEach(care.staleBuilds) { builds in
                CareRow(icon: SymbolTile(symbol: "gearshape.2.fill", colors: Tint.orange, size: 32),
                    title: builds.project.lastPathComponent,
                    detail: "\(Store.counted(builds.folders.count, "build-script folder")) over a week old · "
                        + (builds.project.path as NSString).abbreviatingWithTildeInPath,
                    value: Store.bytes(builds.size)) {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([builds.project.appendingPathComponent("target")]) } label: {
                        Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                    }
                    .controlSize(.small)
                    .help("Show in Finder")
                    Button(removalButton(care.store)) { Task { await care.trash(builds) } }
                        .controlSize(.small)
                        .help(removalVerb(care.store))
                        .gatedOnBusy(care.store)
                }
            }
        }
    }

    private var activeBuilds: some View {
        CareSection("Largest Folders of Projects in Use") {
            ForEach(care.activeBuilds) { folder in
                CareRow(icon: SymbolTile(symbol: "shippingbox.fill", colors: Tint.gray, size: 32),
                    title: folder.url.deletingLastPathComponent().lastPathComponent + "/" + folder.name,
                    detail: (folder.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
                        + " · project changed " + relativeDate(folder.modified),
                    value: Store.bytes(folder.size)) {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([folder.url]) } label: {
                        Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                    }
                    .controlSize(.small)
                    .help("Show in Finder")
                }
            }
            Text("Work there needs these, so ZC Care does not remove them. cargo clean, mvn clean or a fresh install shrinks one.")
                .font(.caption).foregroundStyle(.secondary).padding(10)
        }
    }

    private var xcode: some View {
        CareSection("Xcode") {
            ForEach(care.xcodeSpots) { spot in
                CareRow(icon: SymbolTile(symbol: "hammer.fill", colors: Tint.blue, size: 32),
                    title: spot.title, detail: spot.detail, value: Store.bytes(spot.size)) {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([spot.url]) } label: {
                        Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                    }
                    .controlSize(.small)
                    .help("Show in Finder")
                    Button(removalButton(care.store)) { Task { await care.trash(spot) } }
                        .controlSize(.small)
                        .help(removalVerb(care.store))
                        .gatedOnBusy(care.store)
                }
            }
        }
    }

    private func docker(_ usage: [DockerUsage]) -> some View {
        CareSection("Docker") {
            ForEach(usage) { item in
                CareRow(icon: SymbolTile(symbol: "shippingbox.fill", colors: Tint.cyan, size: 32),
                    title: item.type,
                    detail: "\(item.total) in all, \(item.active) in use · \(Store.bytes(item.reclaimable)) can be pruned",
                    value: Store.bytes(item.size)) { EmptyView() }
            }
            if care.colimaDisk > 0 {
                CareRow(icon: SymbolTile(symbol: "internaldrive.fill", colors: Tint.cyan, size: 32),
                    title: "Colima's disk",
                    detail: "What Docker's data takes on this Mac. It grows as Docker writes and shrinks only when a prune trims it.",
                    value: Store.bytes(care.colimaDisk)) { EmptyView() }
            }
            HStack {
                Text("Pruning deletes for good, there is no Trash for it. Build cache and dangling images come back when Docker builds or pulls.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Prune Build Cache") {
                    Task {
                        await care.pruneDocker("Prune Docker build cache", arguments: Docker.pruneBuildCache,
                                               what: "Deletes Docker's build cache for good; Docker has no Trash. The next build is slower and rebuilds it.")
                    }
                }
                .controlSize(.small)
                .disabled(care.store.busy != nil)
                Button("Prune Dangling Images") {
                    Task {
                        await care.pruneDocker("Prune dangling Docker images", arguments: Docker.pruneDanglingImages,
                                               what: "Deletes images with no tag and no container for good; Docker has no Trash. Tagged images stay.")
                    }
                }
                .controlSize(.small)
                .disabled(care.store.busy != nil)
            }
            .padding(10)
        }
    }

    /// The CLI is there; whether its daemon answers is what `care.docker` tells.
    private var dockerInstalled: Bool {
        care.store.program("docker") != nil
            || ["/usr/local/bin/docker", "/Applications/Docker.app/Contents/Resources/bin/docker"]
                .contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var dockerDown: some View {
        CareSection("Docker") {
            CareRow(icon: SymbolTile(symbol: "shippingbox.fill", colors: Tint.gray, size: 32),
                title: "Docker is not running", detail: "Start Docker Desktop, then Rescan to see its images and build cache.",
                value: "") { EmptyView() }
        }
    }

    private var subtitle: String {
        let total = care.developer + care.xcodeSpots.reduce(0) { $0 + $1.size }
            + (care.docker ?? []).reduce(0) { $0 + $1.size }
        return total > 0 ? "\(Store.bytes(total)) in Xcode, Docker, idle projects and local AI models"
            : "Xcode, Docker, idle projects and local AI models"
    }
}
