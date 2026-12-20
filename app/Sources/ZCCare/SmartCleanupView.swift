import SwiftUI
import ZCCareCore

/// Keep the same surface on screen while the work finishes and the receipt arrives.
struct SmartCleanupView: View {
    let care: Care
    let run: CleanupRun
    var standalone = false

    private func close() {
        if standalone { care.standaloneRun = nil }
        else { care.cleanupRun = nil }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var showingLog = false
    @State private var arrived = false

    private var heading: String {
        if run.pendingPackages != nil {
            if care.store.refreshing { return "Checking updates…" }
            return care.store.cancelBusy == nil ? "Preparing updates…" : "Updating packages…"
        }
        if !run.finished { return "Cleaning up…" }
        if run.succeeded { return "Cleanup complete!" }
        if run.failures > 0 { return "Cleanup incomplete" }
        if run.stopped { return "Cleanup stopped" }
        return "Nothing to clean"
    }

    private var action: String {
        if run.count == 0 && run.bytes == 0 { return "No files were changed" }
        let verb = run.permanent ? "deleted permanently" : "moved to Trash"
        if run.count == 0 { return "Partially deleted" }
        return "\(Store.counted(run.count, "item")) \(verb)"
    }

    private var stageLabel: String {
        if run.results.count == run.total { return "Finishing up…" }
        if run.total == 1 { return run.permanent ? "Deleting selected items" : "Moving selected items to Trash" }
        return "Group \(run.results.count + 1) of \(run.total)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(run.pendingPackages == nil ? "Cleanup" : "Applications").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82)).frame(height: 52)
            GeometryReader { proxy in
                let inset = min(100, proxy.size.width * 0.085)
                let size = min(360, proxy.size.width * 0.335, proxy.size.height * 0.6)
                ZStack {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(opaque ? AnyShapeStyle(Theme.hex(0x16392C)) : AnyShapeStyle(
                            LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.14), .black.opacity(0.23)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(RoundedRectangle(cornerRadius: 30).strokeBorder(.white.opacity(0.17)))
                        .shadow(color: .black.opacity(0.14), radius: 30, y: 10)
                    if showingLog {
                        log.padding(.horizontal, 38).padding(.top, 34).padding(.bottom, 82)
                    } else {
                        HStack(spacing: 0) {
                            emblem.frame(width: size, height: size).offset(x: -size * 0.15)
                            summary.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.trailing, 18).padding(.bottom, 14)
                    }
                    if run.finished {
                        controls.frame(maxHeight: .infinity, alignment: .bottom).padding(22)
                    }
                }
                .padding(.horizontal, inset).padding(.bottom, 4)
            }
            .frame(maxWidth: 1270, maxHeight: 790)
            .padding(.vertical, 24)
            Spacer(minLength: 0)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: showingLog)
        .animation(reduceMotion ? nil : .smooth(duration: 0.42), value: run.finished)
    }

    private var emblem: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [.mint.opacity(0.5), .clear],
                                         center: .center, startRadius: 12, endRadius: 165))
            if !run.finished {
                ScanOrbit(tint: .mint)
                GeometryReader { proxy in
                    GlassIcon(run.pendingPackages == nil ? .cleanup : .apps, size: proxy.size.width * 0.76)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if run.succeeded {
                GeometryReader { proxy in
                    GlassIcon(.complete, size: proxy.size.width)
                        .scaleEffect(reduceMotion || arrived ? 1 : 0.84)
                        .onAppear {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.26)) {
                                arrived = true
                            }
                        }
                }
                .transition(reduceMotion ? .identity : .opacity)
            } else {
                GlassIcon(.activity, size: 206)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.62, bounce: 0.22), value: run.finished)
        .accessibilityHidden(true)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(heading)
                .font(.system(size: 38, weight: .semibold)).tracking(-0.9)
                .lineLimit(1).minimumScaleFactor(0.68).accessibilityAddTraits(.isHeader)
            if run.finished {
                HStack(spacing: 12) {
                    GlassIcon(.cleanup, size: 46).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        if run.bytes > 0 {
                            Text(Store.bytes(run.bytes)).font(.system(size: 25, weight: .semibold))
                        }
                        Text(action).font(.system(size: 16)).foregroundStyle(.white.opacity(0.85))
                    }
                }
                if run.failures > 0 {
                    Text("\(Store.counted(run.failures, "item")) skipped or unavailable")
                        .foregroundStyle(.yellow)
                }
            } else if let count = run.pendingPackages {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Store.counted(count, "package")).font(.title3.weight(.medium))
                    ProgressView().progressViewStyle(.linear).tint(.mint)
                        .accessibilityLabel("Package update in progress")
                    Text(action).foregroundStyle(.secondary)
                }.frame(maxWidth: 330, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(run.current).font(.title3.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    ProgressView(value: run.fraction).tint(.mint)
                        .accessibilityLabel("Cleanup progress")
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.26), value: run.fraction)
                    Text(stageLabel)
                        .foregroundStyle(.secondary).monospacedDigit()
                }.frame(maxWidth: 330)
            }
        }.foregroundStyle(.white).textSelection(.enabled)
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Button { showingLog.toggle() } label: {
                Label(showingLog ? "Hide Log" : "View Log",
                      systemImage: run.failures > 0 ? "exclamationmark.triangle.fill" : "list.bullet.rectangle")
            }
            .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
            Spacer()
            if showingLog && run.count > 0 {
                Button("My Activity") {
                    close()
                    care.open(.activity)
                }.buttonStyle(.plain)
            }
            Button { close() } label: {
                Text("Done").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.black).padding(.horizontal, 19).frame(height: 40)
                    .background(.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
            }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var log: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Cleanup Log").font(.title.bold())
            Text(action).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(run.results.enumerated()), id: \.offset) { _, result in
                        HStack(spacing: 12) {
                            let warning = result.failures > 0
                            Image(systemName: warning ? "exclamationmark.triangle.fill" :
                                    result.count > 0 ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle(warning ? Color.yellow : Color.white)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(result.name).lineLimit(1).truncationMode(.middle).help(result.name)
                                Text(Store.counted(result.count, "item") +
                                     (warning ? " · \(result.failures) skipped or unavailable" : ""))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Store.bytes(result.bytes)).monospacedDigit()
                        }.padding(.vertical, 13)
                        Divider()
                    }
                }
            }
        }
    }
}
