import SwiftUI
import ZCCareCore

struct SmartCareView: View {
    @Bindable var care: Care
    @State private var showingHealth = false

    private var results: SmartResults { SmartResults(care) }
    private var bytes: Int64 { care.junk + care.aiBeyondJunk }
    private var count: Int { care.smartPackages?.count ?? 0 }
    private var canReview: Bool {
        !care.smartBusy && care.scannedAt != nil && (bytes > 0 || count > 0)
    }
    private var checking: Bool { care.scanning || care.scannedAt == nil }
    private var title: String {
        if care.reviewing { return "Reviewing changes" }
        if checking { return care.scannedAt == nil ? "Checking your Mac" : "Refreshing results" }
        if bytes > 0 || count > 0 || care.clutter > 0 || !care.suggestedMaintenance.isEmpty ||
            !care.store.findings.isEmpty { return "Ready for review" }
        if problem != nil || care.store.accessLost { return "Some checks are incomplete" }
        return "No cleanup or package updates needed"
    }
    private var problem: String? {
        if let problem = care.store.setupProblem { return problem }
        if care.smartPackages == nil { return "Package updates could not be checked. Try Rescan." }
        if care.store.snapshot?.errors.isEmpty == false { return "Some checks failed. Try Rescan." }
        return nil
    }

    private var note: String {
        if checking { return care.scannedAt == nil ? "Checking storage, packages and system health…" : "Showing previous results while checks finish." }
        if care.reviewing { return "Each step asks for your confirmation." }
        let instruction: String
        if results.selectedBytes > 0 {
            instruction = care.store.deletesPermanently
                ? "Cleanup deletes permanently. Nothing changes until you confirm."
                : "Nothing changes until you confirm. Cleanup moves files to the Trash."
        } else if results.update {
            instruction = "Nothing changes until you confirm."
        } else if bytes > 0 || count > 0 {
            instruction = "Open Review Changes to choose items."
        } else {
            return problem ?? "You can still review the findings above."
        }
        return [instruction, problem].compactMap { $0 }.joined(separator: "\n")
    }

    var body: some View {
        GeometryReader { geometry in
            let small = geometry.size.height < 650
            ScrollView {
                VStack(spacing: 0) {
                    toolbar.frame(height: 54)
                    Text(title)
                        .font(.system(size: 31, weight: .medium))
                        .tracking(-0.6).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(height: small ? 52 : 69)
                        .accessibilityAddTraits(.isHeader)
                    grid
                        .frame(height: min(560, max(340, geometry.size.height - (small ? 242 : 266))))
                    footer
                }
                .frame(maxWidth: 1240)
                .padding(.horizontal, 26)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { if care.maintenance.isEmpty { care.loadMaintenance() } }
        .sheet(isPresented: $showingHealth) {
            VStack(spacing: 16) {
                HStack {
                    GlassIcon(.protection, size: 42)
                    Text("Health").font(.title.bold())
                    Spacer()
                    Button("Done") { showingHealth = false }.keyboardShortcut(.cancelAction)
                }
                ScrollView { HealthTab(store: care.store) }
            }
            .padding(22)
            .frame(width: 540, height: 420)
            .themed()
        }
    }

    private var toolbar: some View {
        ZStack {
            Text("Smart Care").font(.system(size: 15, weight: .semibold))
            HStack {
                Button { care.entered.remove(.smartCare) } label: {
                    Label("Start Over", systemImage: "arrow.uturn.backward.circle")
                }
                .help("Return to Smart Care without changing your scan")
                .keyboardShortcut("[")
                Spacer()
                Button { Task { await care.scan() } } label: {
                    Label("Rescan", systemImage: "arrow.counterclockwise")
                }
                .keyboardShortcut("r")
            }
            .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
            .disabled(care.smartBusy)
        }
        .foregroundStyle(.white.opacity(0.84))
    }

    /// The five cards stay in their scan positions. Only operations included
    /// in the confirmed plan expose a selection control.
    private var grid: some View {
        let data = results
        let picked = data.selectedBytes
        let packages = data.update ? data.updateCount : count
        let due = care.suggestedMaintenance.count
        let findings = care.store.findings.count
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                ResultTile(group: .cleanup,
                           value: bytes > 0 ? Store.bytes(picked > 0 ? picked : bytes) : "All clear",
                           caption: bytes == 0 ? "No junk found" : picked > 0 ? "selected" : "available",
                           checked: picked > 0, partial: picked > 0 && picked < bytes,
                           toggle: bytes > 0 ? { care.selection.toggleCleanup(available: data.available) } : nil,
                           review: bytes > 0 ? { care.smartSection = data.firstCleanup } : nil)
                ResultTile(group: .protection,
                           value: care.store.healthUnknown ? "Not checked" : findings == 0 ? "All clear" : Store.counted(findings, "finding"),
                           caption: "Health checks", review: { showingHealth = true })
                ResultTile(group: .performance,
                           value: due == 0 ? Store.counted(care.startup.count, "startup item") : Store.counted(due, "task"),
                           caption: due == 0 ? "at login" : "to review", review: { care.smartSection = .performance })
            }
            HStack(spacing: 14) {
                ResultTile(group: .applications,
                           value: count > 0 ? Store.counted(packages, "package update") : care.smartPackages == nil ? "Not checked" : "Up to date",
                           caption: count == 0 ? "Packages" : data.update ? "selected" : "available",
                           checked: data.update, partial: data.update && data.updateCount < count,
                           toggle: count > 0 ? { care.selection.togglePackages(available: data.packages) } : nil,
                           review: count > 0 ? { care.smartSection = .packages } : nil)
                ResultTile(group: .clutter,
                           value: care.clutter > 0 ? Store.bytes(care.clutter) : care.spotlightOff ? "Partial scan" : "All clear",
                           caption: care.spotlightOff ? "Limited by Spotlight" : "Files and downloads",
                           review: { care.smartSection = .clutter })
            }
        }
        .disabled(care.smartBusy || checking)
    }

    private var footer: some View {
        let plan = care.selectedStages
        let choices = care.selection
        let data = results
        let amounts = [data.selectedBytes > 0 ? Store.bytes(data.selectedBytes) : nil,
                       data.update ? Store.counted(data.updateCount, "update") : nil].compactMap { $0 }
        return VStack(spacing: 6) {
            HStack(spacing: 22) {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(amounts.isEmpty ? (bytes > 0 || count > 0 ? "Nothing selected" : "No pending changes") : amounts.joined(separator: "  ·  "))
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    Text(amounts.isEmpty ? (bytes > 0 || count > 0 ? "Choose items to run" : "Review individual cards") : "Selected for this run")
                        .font(.callout).foregroundStyle(.white.opacity(0.74))
                }
                .lineLimit(1).minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, alignment: .trailing)
                Button("Run…") { Task { await care.run(expected: plan, choices: choices) } }
                    .buttonStyle(ScanButtonStyle(tint: Theme.hex(0xD517D9), diameter: 76))
                    .disabled(!canReview || plan.isEmpty)
                    .help("Confirm each selected step before it runs")
                Button("Review Changes") { care.smartSection = data.firstSelected }
                    .disabled(!canReview)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !plan.isEmpty || problem != nil || checking || care.reviewing {
                Text(note).font(.system(size: 13)).foregroundStyle(.white.opacity(0.84))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if care.store.setupProblem != nil {
                Button("Open Settings…") { care.store.openSettings?() }.buttonStyle(.zcLink)
            } else if !checking && (care.store.message != nil || (bytes == 0 && count == 0)) {
                Button("View My Activity") { care.open(.activity) }.buttonStyle(.zcLink)
            }
        }
        .padding(.top, 18).padding(.bottom, 10)
    }
}

private struct ResultTile: View {
    let group: SmartScanProgress.Group
    let value: String
    let caption: String
    var checked = false
    var partial = false
    var toggle: (() -> Void)?
    var review: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    var body: some View {
        let look = group.presentation
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let solid = opaque || contrast == .increased
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let size = min(196, w * 0.54, h * 0.84)
            ZStack(alignment: .topLeading) {
                GlassSurface(tint: look.color.opacity(0.37), radius: 17)
                if !solid {
                    RadialGradient(colors: [look.color.opacity(0.72), look.color.opacity(0.23), .clear],
                                   center: UnitPoint(x: 0.94, y: 0.32), startRadius: 0, endRadius: size * 1.18)
                }
                GlassIcon(look.art, size: size)
                    .shadow(color: look.color.opacity(0.42), radius: 14, y: 6)
                    .scaleEffect(hovering && !reduceMotion ? 1.045 : 1)
                    .position(x: w - size * 0.28, y: size * 0.27)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    if let toggle {
                        Button(action: toggle) {
                            HStack(spacing: 8) {
                                Image(systemName: partial ? "minus" : "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(checked ? Color.white : Color.clear)
                                    .frame(width: 22, height: 22)
                                    .background(.white.opacity(checked ? 0.19 : 0.06), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.42)))
                                Text(look.title)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityRepresentation {
                            Toggle(look.title, isOn: Binding(get: { checked }, set: { if $0 != checked { toggle() } }))
                                .toggleStyle(.checkbox)
                                .accessibilityValue(partial ? "Partially selected" : checked ? "Selected" : "Not selected")
                        }
                    } else {
                        Text(look.title)
                    }
                    Spacer(minLength: 0)
                    Text(value)
                        .font(.system(size: 29, weight: .semibold))
                        .tracking(-0.55).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        Text(caption).font(.system(size: 15, weight: .regular)).foregroundStyle(.white.opacity(0.84))
                        Spacer(minLength: 0)
                        if let review {
                            Button("Review", action: review)
                                .accessibilityLabel("Review \(look.title)")
                                .fixedSize()
                        }
                    }.frame(height: 30)
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.70)
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
            }
            .frame(width: w, height: h)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(hovering ? 0.40 : checked ? 0.24 : 0.08)))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: hovering)
        }
    }
}
