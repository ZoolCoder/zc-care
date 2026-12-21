import SwiftUI
import ZCCareCore

/// Keep each module in its row. The current card expands and the others
/// settle into their results as the concurrent reads finish.
struct SmartScanView: View {
    let care: Care
    @Environment(\.appPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var progress: SmartScanProgress { care.scanProgress }
    private var active: SmartScanProgress.Group { progress.current?.group ?? .clutter }

    var body: some View {
        VStack(spacing: 0) {
            Text("Smart Care").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.detail).frame(height: 60)
                .accessibilityAddTraits(.isHeader)
            GeometryReader { proxy in
                let topActive = active != .applications && active != .clutter
                let gap: CGFloat = 14
                let height = proxy.size.height - gap
                let width = proxy.size.width
                let topWidth = width - 2 * gap
                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        ForEach([SmartScanProgress.Group.cleanup, .protection, .performance], id: \.self) { group in
                            let share = topActive ? (group == active ? 0.57 : 0.215) : 1.0 / 3.0
                            tile(group).frame(width: topWidth * share)
                        }
                    }
                    .frame(height: height * (topActive ? 0.68 : 0.32))
                    HStack(spacing: gap) {
                        tile(.applications)
                            .frame(width: (width - gap) * (topActive ? 0.57 : active == .applications ? 0.64 : 0.36))
                        tile(.clutter)
                    }
                    .frame(height: height * (topActive ? 0.32 : 0.68))
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.52), value: active)
            }
            HStack(spacing: 14) {
                ScanGauge(progress: progress).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(progress.finished.count) of \(progress.total) checks finished")
                        .font(.headline.monospacedDigit())
                        .contentTransition(.numericText())
                    Text("You can use your Mac while the scan runs.")
                        .font(.callout).foregroundStyle(palette.detail)
                }
                Spacer()
                Button {
                    NSApp.keyWindow?.performMiniaturize(nil)
                } label: {
                    Label("Minimize", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .buttonStyle(GlassActionStyle(primary: false))
                .help("Continue scanning in the Dock")
            }
            .frame(height: 82)
        }
        .padding(.horizontal, 26)
        .foregroundStyle(palette.ink)
    }

    private func tile(_ group: SmartScanProgress.Group) -> some View {
        let current = group == active
        let done = progress.isFinished(group)
        return ScanTile(group: group, active: current, done: done,
                        subtitle: current ? reading : done ? result(group) : "")
    }

    private var reading: String {
        switch progress.current {
        case .caches: care.monitor.lastMeasuredCache.map { "Measured \($0)" } ?? "App caches and temporary files"
        case .ai: "Local AI caches and logs"
        case .disk: "Disk health and snapshots"
        case .system: "Security checks and package updates"
        case .agents: "Login items and background agents"
        case .apps: care.appScanStatus
        case .files: care.findingDuplicates ? "Comparing duplicate files" : "Large files and old downloads"
        case .developer: care.developerScanStatus
        case nil: "Preparing results…"
        }
    }

    private func result(_ group: SmartScanProgress.Group) -> String {
        switch group {
        case .cleanup: care.junk + care.aiBeyondJunk > 0 ? Store.bytes(care.junk + care.aiBeyondJunk) : "All clear"
        case .protection: care.store.healthUnknown ? "Not checked" : Store.counted(care.store.findings.count, "finding")
        case .performance: Store.counted(care.startup.count, "startup item")
        case .applications: Store.counted(care.apps.count, "app")
        case .clutter: care.spotlightOff && care.clutter == 0 ? "Not checked" : Store.bytes(care.clutter)
        }
    }
}

extension SmartScanProgress.Group {
    var presentation: (title: String, headline: String, art: Artwork, color: Color) {
        switch self {
        case .cleanup: ("Cleanup", "Looking for junk…", .cleanup, Theme.hex(0x52E9BB))
        case .protection: ("Protection", "Checking your Mac…", .protection, Theme.hex(0xFF91C9))
        case .performance: ("Performance", "Checking startup…", .performance, Theme.hex(0xFFBE65))
        case .applications: ("Applications", "Checking apps…", .apps, Theme.hex(0x74C9FF))
        case .clutter: ("My Clutter", "Looking for clutter…", .clutter, Theme.hex(0x61E5EB))
        }
    }
}

private struct ScanTile: View {
    let group: SmartScanProgress.Group
    let active: Bool
    let done: Bool
    let subtitle: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appPalette) private var palette

    var body: some View {
        let look = group.presentation
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let size = min(258, min(w * 0.56, h * 0.56))
            ZStack {
                GlassSurface(radius: 19, tint: look.color, highlighted: active)
                if active {
                    Text(look.headline)
                        .font(.system(size: min(37, w * 0.076), weight: .semibold))
                        .tracking(-0.6).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: w - 32)
                        .position(x: w / 2, y: h * 0.14)
                    ScanOrbit(tint: look.color)
                        .frame(width: size * 1.06, height: size * 1.06)
                        .position(x: w / 2, y: h * 0.52)
                    Text(subtitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.detail)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: w - 26)
                        .position(x: w / 2, y: h * 0.91)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 4) {
                            Text(look.title).font(.system(size: 16, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.74)
                            Spacer(minLength: 0)
                            if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent) }
                        }
                        if done {
                            Text(subtitle).font(.system(size: 14, weight: .medium).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(palette.detail)
                        }
                        Spacer()
                    }
                    .padding(15)
                    .zIndex(1)
                }
                let compactArt = max(26, min(w * 0.65, h * 0.52, (h - 64) / 1.12))
                GlassIcon(look.art, size: active ? size * 0.83 : compactArt)
                    .shadow(color: look.color.opacity(active ? 0.57 : 0.2), radius: 15, y: 6)
                    .opacity(active ? 1 : done ? 0.76 : 0.46)
                    .position(x: active ? w * 0.5 : w - compactArt * 0.56 - 14,
                              y: active ? h * 0.52 : h - compactArt * 0.56 - 10)
            }
            .frame(width: w, height: h)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(active ? look.headline : look.title)
        .accessibilityValue(subtitle)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: done)
    }
}

struct ScanGauge: View {
    let progress: SmartScanProgress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(Theme.sidebar)
            if progress.finished.isEmpty {
                Circle().fill(Theme.accent).padding(5)
            }
            Circle().stroke(Theme.accent.opacity(0.3), lineWidth: 1)
            Circle().trim(from: 0, to: progress.fraction)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .padding(2).rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress.fraction)
        }
        .accessibilityHidden(true)
    }
}
