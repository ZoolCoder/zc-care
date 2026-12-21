import SwiftUI
import ZCCareCore

extension Care {
    func reviewCleanup(_ category: CleanupCategory) {
        module = .cleanup
        if cleanupScanned {
            entered.insert(.cleanup)
            cleanupCategory = category
        } else {
            Task {
                await enter(.cleanup)
                if cleanupScanned && module == .cleanup { cleanupCategory = category }
            }
        }
    }
}

extension CleanupCategory {
    var art: Artwork {
        switch self {
        case .system: .introCleanup
        case .ai: .intelligence
        case .mail: .mail
        case .trash: .cleanup
        }
    }

    var detail: String {
        switch self {
        case .system: "App caches, logs, temporary folders and build files."
        case .ai: "Caches, logs and older versions of your AI tools. Your chats and settings stay."
        case .mail: "Local copies and downloads."
        case .trash: "Inspect items in Finder."
        }
    }
}

struct CleanupView: View {
    @Bindable var care: Care
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Group {
            if let run = care.standaloneRun {
                SmartCleanupView(care: care, run: run, standalone: true)
            } else if care.cleanupScanning || !care.cleanupScanned {
                scanning
            } else if let category = care.cleanupCategory {
                CleanupManager(care: care, category: category)
            } else {
                overview
            }
        }
        .animation(reduced ? nil : .smooth(duration: 0.25), value: care.cleanupCategory != nil)
        .animation(reduced ? nil : .smooth(duration: 0.32), value: care.cleanupScanning)
        .task {
            if !care.cleanupScanned && !care.scanningStandalone {
                Task { await care.enter(.cleanup) }
            } else if care.cleanupScanned && !care.cleanupScanning {
                care.cleanupGroups = care.buildCleanupGroups()
            }
        }
        .onChange(of: care.cleanupScanning) { _, scanning in
            if !scanning && care.cleanupScanned { care.cleanupGroups = care.buildCleanupGroups() }
        }
    }

    private var scanning: some View {
        VStack(spacing: 16) {
            Text("Cleanup").font(.headline)
            Spacer()
            ZStack {
                ScanOrbit(tint: .mint).frame(width: 216, height: 216)
                GlassIcon(.introCleanup, size: 174)
            }
            Text("Looking for junk…").font(.system(size: 31, weight: .medium)).padding(.top, 14)
            Text(care.monitor.scanning ? care.monitor.lastMeasuredCache ?? "Checking app caches and logs" :
                    care.scanningAI ? "Checking AI tools" : "Checking Mail, temporary folders and Trash")
                .foregroundStyle(Color.primary.opacity(0.8)).lineLimit(1)
            Spacer()
            Button("Minimize") { NSApp.keyWindow?.performMiniaturize(nil) }
        }.frame(maxWidth: .infinity).padding(.vertical, 24)
    }

    private var overview: some View {
        let groups = care.cleanupGroups
        let total = groups.filter { $0.category != .trash && $0.spot?.optional != true }.reduce(Int64(0)) { $0 + $1.bytes }
        let selected = groups.first { $0.category != .trash && $0.picked(care.cleanupSelection) != nil }
        let first = selected?.category ?? groups.first?.category ?? .system
        return GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        Text("Cleanup").font(.system(size: 15, weight: .semibold))
                        HStack {
                            Button { care.entered.remove(.cleanup) } label: {
                                Label("Start Over", systemImage: "arrow.uturn.backward.circle")
                            }.keyboardShortcut("[")
                            Spacer()
                            Button { Task { await care.enter(.cleanup) } } label: {
                                Label("Rescan", systemImage: "arrow.counterclockwise")
                            }.keyboardShortcut("r")
                        }.buttonStyle(.plain).disabled(care.cleanupBusy)
                    }.foregroundStyle(Color.primary.opacity(0.86)).frame(height: 54)
                    Spacer(minLength: 14)
                    Text(total > 0 ? "\(Store.bytes(total)) of files to review" : "Cleanup scan complete")
                        .font(.system(size: 28, weight: .semibold)).tracking(-0.4)
                        .lineLimit(1).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
                    Button("Review All Junk") { care.cleanupCategory = first }
                        .buttonStyle(GlassActionStyle()).padding(.top, 16)
                    Spacer(minLength: 30)
                    GeometryReader { grid in
                        let width = (grid.size.width - 28) / 3
                        HStack(spacing: 14) {
                            card(.system, in: groups).frame(width: width)
                            VStack(spacing: 14) {
                                card(.ai, in: groups)
                                HStack(spacing: 14) {
                                    card(.mail, in: groups)
                                    card(.trash, in: groups)
                                }
                            }
                        }
                    }.frame(height: max(362, min(530, proxy.size.height * 0.59)))
                }
                .padding(.bottom, 26).frame(minHeight: proxy.size.height)
                .frame(maxWidth: 1240).padding(.horizontal, 26).frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private func card(_ category: CleanupCategory, in groups: [CleanupGroup]) -> some View {
        let rows = groups.filter { $0.category == category }
        let amount = rows.filter { $0.spot?.optional != true }.reduce(Int64(0)) { $0 + $1.bytes }
        let selected = rows.compactMap { $0.picked(care.cleanupSelection) }.reduce(0) { $0 + $1.files.count }
        let limited = (category == .trash && !care.trashComplete) || (category == .mail && !Access.fullDisk)
        let value = amount > 0 ? Store.bytes(amount) : limited ? "Limited access" : rows.isEmpty ? "All clear" : "Review only"
        let tall = category == .system
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(category.rawValue).font(.system(size: 16, weight: .semibold))
                    Text(value).font(.system(size: 23, weight: .semibold)).monospacedDigit()
                }.lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 0)
                if !tall { GlassIcon(category.art, size: category == .ai ? 64 : 44).accessibilityHidden(true) }
            }
            Text(limited ? "Some items need Full Disk Access." : category.detail)
                .foregroundStyle(Color.primary.opacity(0.78)).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if tall {
                GlassIcon(category.art, size: 142).frame(maxWidth: .infinity).accessibilityHidden(true)
                Spacer(minLength: 4)
            }
            HStack {
                if selected > 0 { Text("\(selected) selected").font(.callout).lineLimit(1) }
                Spacer(minLength: 0)
                Button("Review") { care.cleanupCategory = category }
                    .accessibilityLabel("Review \(category.rawValue)")
            }
        }
        .foregroundStyle(Color.primary)
        .padding(17)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassSurface(radius: 17, tint: .mint.opacity(0.27)))
    }
}
