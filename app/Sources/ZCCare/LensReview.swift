import SwiftUI
import ZCCareCore

/// An editable review of the exact rows collected from the map.
struct LensReview: View {
    let care: Care
    @State private var showingLog = false
    private var lens: LensBrowser { care.lens }
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { proxy in
            let width = min(940, proxy.size.width - 40)
            let iconSize = min(310, width * 0.32)
            VStack(spacing: 0) {
                HStack {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 24).background(Color.primary.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Back to Map")
                    .keyboardShortcut(.cancelAction).disabled(lens.moving)
                    Spacer()
                }
                Spacer(minLength: 6)
                HStack(spacing: 22) {
                    GlassIcon(.introSpaceLens, size: iconSize)
                        .overlay(alignment: .bottomTrailing) {
                            if let receipt = lens.receipt {
                                Image(systemName: receipt.allDone ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    .font(.system(size: 46)).symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, receipt.allDone ? Color.green : Color.orange)
                                    .shadow(radius: 7).padding(iconSize * 0.08)
                            }
                        }
                    if let receipt = lens.receipt { completion(receipt) } else { checklist }
                }
                .padding(.horizontal, 8)
                Spacer(minLength: 10)
                actions
            }
            .padding(22)
            .frame(width: width, height: min(570, proxy.size.height - 26))
            .background {
                ZStack {
                    GlassSurface(radius: 30, tint: Theme.accent)
                    RadialGradient(colors: [.white.opacity(0.21), .clear], center: .topLeading,
                                   startRadius: 0, endRadius: width * 0.8)
                }.clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review before moving to Trash")
                .font(.system(size: 26, weight: .medium)).lineLimit(2).minimumScaleFactor(0.82)
                .accessibilityAddTraits(.isHeader)
            Text("Only checked items will move. Folders include all their contents.")
                .foregroundStyle(Color.primary.opacity(0.76)).font(.callout).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(lens.selection.rows) { pick in reviewRow(pick) }
                }
            }
            .frame(maxHeight: min(296, CGFloat(lens.selection.rows.count) * 62))
            .disabled(lens.moving)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reviewRow(_ pick: SpacePick) -> some View {
        let included = lens.selection.checked[pick.id] != nil
        let directory = (pick.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return HStack(spacing: 10) {
            if lens.finishedPaths.contains(pick.id) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else if lens.movingPath == pick.id {
                ProgressView().controlSize(.small)
            } else {
                Toggle(pick.node.name, isOn: Binding(get: { included }, set: { value in
                    if value != (lens.selection.checked[pick.id] != nil) { lens.selection.toggle(pick) }
                })).toggleStyle(.checkbox).labelsHidden().tint(.pink)
                    .accessibilityLabel("Include \(pick.node.name)")
            }
            LensIcon(node: pick.node, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(pick.node.name).font(.system(size: 14, weight: .semibold))
                Text(directory).font(.callout).foregroundStyle(Color.primary.opacity(0.68))
            }.lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Spacer(minLength: 0)
            Text(Store.bytes(pick.node.size)).monospacedDigit().fixedSize()
            Button { NSWorkspace.shared.activateFileViewerSelecting([pick.url]) } label: {
                Image(systemName: "magnifyingglass").frame(width: 22, height: 24)
            }.buttonStyle(.plain).accessibilityLabel("Show \(pick.node.name) in Finder").help("Show in Finder")
        }
        .padding(.horizontal, 5).frame(height: 60).opacity(included ? 1 : 0.6)
        .animation(reduced ? nil : .smooth(duration: 0.16), value: included)
        .help(pick.id)
    }

    private func completion(_ log: RunLog) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(log.allDone ? "Moved to Trash" : "Some items stayed")
                .font(.system(size: 28, weight: .medium)).accessibilityAddTraits(.isHeader)
            if !log.done.isEmpty {
                Text("\(Store.counted(log.done.count, "item"))  ·  \(Store.bytes(log.freed))").font(.title3.weight(.medium))
                Text("You can restore items from Trash. Disk space is reclaimed when you empty it.")
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.primary.opacity(0.78))
            }
            if showingLog || !log.failed.isEmpty {
                let lines = showingLog ? log.lines : log.failed
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { line in
                            HStack {
                                Image(systemName: line.done ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    .foregroundStyle(line.done ? Color.green : Color.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(line.name).font(.headline).lineLimit(1).truncationMode(.middle)
                                    Text(line.failure ?? (line.detail as NSString).abbreviatingWithTildeInPath)
                                        .foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                                }
                                Spacer()
                                Text(Store.bytes(line.size)).monospacedDigit().fixedSize()
                            }.help(line.path)
                        }
                    }
                }.frame(maxHeight: min(172, CGFloat(lines.count) * 56))
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        HStack(spacing: 15) {
            Spacer(minLength: 0)
            if lens.receipt != nil {
                Button(showingLog ? "Hide Log" : "View Log") {
                    withAnimation(reduced ? nil : .smooth(duration: 0.22)) { showingLog.toggle() }
                }.buttonStyle(.plain)
                Button("Back to Map", action: close).buttonStyle(GlassActionStyle(compact: true))
            } else if let status = lens.status {
                ProgressView().controlSize(.small)
                Text(lens.stopRequested ? "Stopping…" : status).font(.headline)
                Button("Stop") { lens.stopRequested = true }.disabled(lens.stopRequested)
            } else {
                Text("\(Store.counted(lens.selection.checked.count, "item")) selected")
                Divider().frame(height: 16)
                Text(Store.bytes(lens.selection.total)).monospacedDigit().foregroundStyle(Color.primary.opacity(0.78))
                Button("Move to Trash") { Task { await care.moveSpaceSelectionToTrash() } }
                    .buttonStyle(.borderedProminent).controlSize(.large).tint(.pink)
                    .disabled(lens.selection.checked.isEmpty || lens.moving || care.store.busy != nil)
            }
        }.font(.system(size: 14, weight: .semibold)).frame(height: 42)
    }

    private func close() {
        guard !lens.moving else { return }
        lens.selection.close()
        lens.receipt = nil
    }
}
