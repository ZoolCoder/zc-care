import AppKit
import SwiftUI
import ZCCareCore

// MARK: My Activity

/// CleanMyMac's My Activity: how the Mac is, what was cleaned, what to do next.
struct MyActivity: View {
    @Bindable var care: Care

    var body: some View {
        let log = care.store.activity
        VStack(spacing: 0) {
            CareHeader(module: .activity,
                   subtitle: log.since.map { "Since \($0.formatted(date: .abbreviated, time: .omitted))" }
                       ?? "What ZC Care cleans and runs shows here")
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        MacHealth(care: care)
                        StorageCleaned(log: log)
                    }
                    .frame(height: 260)
                    HStack(alignment: .top, spacing: 14) {
                        Recent(care: care, log: log)
                        Recommendations(care: care)
                    }
                    .frame(minHeight: 280)
                    AtAGlance(care: care)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 70)
            }
        }
    }
}

private struct MacHealth: View {
    @Bindable var care: Care

    var body: some View {
        // The panel's grade, so both say the same.
        let grade = care.monitor.vitals.grade(insecure: care.store.insecure)
        VStack(alignment: .leading, spacing: 10) {
            Text("Mac Health").font(.headline)
            HStack(spacing: 14) {
                GlassIcon(.workstation, size: 70)
                VStack(alignment: .leading, spacing: 2) {
                    Text(care.store.snapshot == nil && care.store.setupProblem == nil ? "…" : grade.rawValue).font(.title.weight(.bold)).foregroundStyle(grade.color)
                    Text(Host.current().localizedName ?? "This Mac").font(.callout)
                    Text(ProcessInfo.processInfo.operatingSystemVersionString).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if let disk = care.monitor.vitals.disk {
                let used = disk.total - disk.available
                HStack {
                    Text("\(Store.bytes(used)) used of \(Store.bytes(disk.total))").font(.callout)
                    Spacer()
                    Text("\(Store.bytes(disk.available)) free").font(.callout).foregroundStyle(.secondary)
                }
                ShareBar(share: Double(used) / Double(max(disk.total, 1)), colors: disk.isLow ? Tint.red : Tint.blue)
            }
        }
        .modifier(Glass())
        .task { await care.monitor.readHealth() }
    }
}

/// One tile per area that can need a look, each opening the view it names.
private struct AtAGlance: View {
    @Bindable var care: Care

    var body: some View {
        HStack(spacing: 14) {
            protection
            updates
            maintenance
            drive
        }
    }

    private var protection: some View {
        let settings = [care.gatekeeper] + care.securityChecks.map(\.on)
        let issues = settings.filter { $0 == false }.count + care.untrusted.count
        let checked = care.protectionCheckedAt != nil && !care.loadingProtection
        return tile("Protection", symbol: "hand.raised.fill",
                    value: !checked ? "Not checked" : issues == 0 ? "No issues" : Store.counted(issues, "issue"),
                    tint: !checked ? .secondary : issues == 0 ? Theme.good : Theme.warning) { care.open(.protection) }
    }

    private var updates: some View {
        let n = care.allUpdates
        let unchecked = care.updatesCheckedAt == nil || care.store.snapshot?.updatesUnknown == true
        return tile("Updates", symbol: "arrow.triangle.2.circlepath",
                    value: n == 0 ? (unchecked ? "Not checked" : "Up to date") : Store.counted(n, "update"),
                    tint: n > 0 ? Theme.warning : unchecked ? .secondary : Theme.good) {
            care.showUpdates = true
            care.open(.apps)
        }
    }

    private var maintenance: some View {
        let last = care.store.activity.entries.last { $0.kind == .maintenance }?.date
        let stale = last.map { Date.now.timeIntervalSince($0) > 30 * 86400 } ?? true
        return tile("Maintenance", symbol: "wrench.and.screwdriver.fill",
                    value: last.map { "Ran " + relativeDate($0) } ?? "Never run",
                    tint: stale ? Theme.warning : Theme.good) { care.open(.performance) }
    }

    private var drive: some View {
        let verdict = care.diskHealth?.verdict
        let value = switch verdict {
        case .good: "Healthy"
        case .watch: "Needs a look"
        case .failing: "Back up now"
        case .unknown: "No SMART data"
        case nil: "Not read"
        }
        let tint: Color = switch verdict {
        case .good: Theme.good
        case .watch: Theme.warning
        case .failing: Theme.bad
        default: .secondary
        }
        return tile("Startup Drive", symbol: "internaldrive.fill", value: value, tint: tint) {
            care.showStartupDisk = true
            care.open(.spaceLens)
        }
    }

    private func tile(_ title: String, symbol: String, value: String, tint: Color, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(value).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(Card())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title): \(value)")
    }
}

private struct StorageCleaned: View {
    let log: ActivityLog

    var body: some View {
        let byKind = log.freedByKind
        let top = max(byKind.first?.bytes ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("Local Storage Cleaned").font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Store.bytes(log.freed)).font(.largeTitle.weight(.bold))
                let week = log.freed(lastDays: 7)
                if week > 0 { Text("+\(Store.bytes(week)) this week").font(.callout).foregroundStyle(Theme.good) }
            }
            Spacer(minLength: 0)
            if byKind.isEmpty {
                Text("Nothing cleaned yet.").foregroundStyle(.secondary)
            }
            ForEach(byKind.prefix(4), id: \.kind) { k in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(k.kind.rawValue).font(.callout)
                        Spacer()
                        Text(Store.bytes(k.bytes)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    ShareBar(share: Double(k.bytes) / Double(top), colors: Tint.green)
                }
            }
        }
        .modifier(Glass())
    }
}

private struct Recommendations: View {
    @Bindable var care: Care

    var body: some View {
        let all = care.recommendations
        VStack(alignment: .leading, spacing: 10) {
            Text(all.isEmpty ? "No Recommendations" : "\(all.count) Recommendations").font(.headline)
            if all.isEmpty {
                Text(care.store.setupProblem ?? (care.store.snapshot == nil ? "Reading this Mac…"
                     : care.store.snapshot?.errors.isEmpty == false ? "Part of your setup could not be read."
                     : "Your Mac is in good shape."))
                    .foregroundStyle(.secondary)
            }
            ForEach(all) { r in
                HStack(spacing: 10) {
                    SymbolTile(symbol: r.symbol, colors: r.module.look.tint, size: 28)
                    Text(r.title).font(.callout).lineLimit(1)
                    Spacer()
                    Button("Go") {
                        r.prepare?(care)
                        care.open(r.module)
                    }
                    .controlSize(.small)
                }
            }
        }
        .modifier(Glass())
    }
}

private struct Recent: View {
    let care: Care
    private var store: Store { care.store }
    let log: ActivityLog

    var body: some View {
        let fullDisk = Access.fullDisk
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent Activity").font(.headline)
            if log.entries.isEmpty {
                Text("Clean or run a task and it shows here.").foregroundStyle(.secondary)
            }
            ForEach(Array(log.entries.suffix(8).reversed().enumerated()), id: \.offset) { offset, e in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        let lensReturn = e.putBack != nil && e.title.hasPrefix("Space Lens ·")
                        Text(lensReturn ? "Restored from Trash" : e.title)
                            .font(.callout).lineLimit(1).truncationMode(.middle)
                        Text((lensReturn ? "Space Lens · " : e.kind.rawValue == e.title ? "" : e.kind.rawValue + " · ")
                             + (e.putBack ?? e.date).formatted(.relative(presentation: .named))
                             + (lensReturn ? "" : e.putBack != nil ? " · put back" : store.finderReturns.contains(e.date) ? " · In Finder" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if e.bytes > 0 { Text(Store.bytes(e.bytes)).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
                    if let parent = care.lens.location(of: e) {
                        Button("View in Space Lens") {
                            care.lens.diskDetails = false
                            if parent != care.lens.history.current { _ = care.lens.revisit(parent) }
                            care.open(.spaceLens)
                        }
                        .controlSize(.small)
                        .disabled(care.scanningSpace || care.lens.moving || care.lens.reviewing)
                    } else if Store.mayPutBack(e, fullDisk: fullDisk) {
                        Button("Put Back") { store.putBack(e) }
                            .controlSize(.small)
                            .disabled(store.busy != nil)
                            .help(fullDisk ? "Restore to the original location" : "Select in Finder to put back")
                    }
                }
            }
            if !log.runsByKind.isEmpty {
                Text(Store.counted(log.entries.count, "cleanup or task", "cleanups and tasks") + " in all").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            }
        }
        .modifier(Glass())
    }
}

/// A thin rounded bar, filled to `share` in a gradient.
struct ShareBar: View {
    let share: Double
    let colors: [Color]

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * min(max(share, 0), 1))
            }
        }
        .frame(height: 6)
    }
}
