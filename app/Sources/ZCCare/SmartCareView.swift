import SwiftUI
import ZCCareCore

struct SmartCareView: View {
    @Bindable var care: Care
    @State private var showingHealth = false
    @Environment(\.appPalette) private var palette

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
                        .font(.system(size: 32, weight: .semibold))
                        .tracking(-0.6).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(height: small ? 52 : 78)
                        .accessibilityAddTraits(.isHeader)
                    grid
                        .frame(height: min(560, max(340, geometry.size.height - (small ? 226 : 251))))
                    footer
                }
                .frame(maxWidth: 1240)
                .padding(.horizontal, 26)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(palette.ink)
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
        .foregroundStyle(palette.detail)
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
                           value: count > 0 ? Store.counted(packages, "update") : care.smartPackages == nil ? "Not checked" : "Up to date",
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
            HStack(spacing: 18) {
                Text(amounts.isEmpty ? (bytes > 0 || count > 0 ? "Nothing selected" : "No pending changes") : amounts.joined(separator: "  ·  "))
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                    .foregroundStyle(palette.detail)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Button("Review Changes") { care.smartSection = data.firstSelected }
                    .buttonStyle(GlassActionStyle())
                    .disabled(!canReview)
                Button("Run…") { Task { await care.run(expected: plan, choices: choices) } }
                    .buttonStyle(GlassActionStyle(primary: false))
                    .disabled(!canReview || plan.isEmpty)
                    .help("Confirm each selected step before it runs")
            }
            .padding(.bottom, 5)
            if !plan.isEmpty || problem != nil || checking || care.reviewing {
                Text(note).font(.system(size: 13)).foregroundStyle(palette.detail)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if care.store.setupProblem != nil {
                Button("Open Settings…") { care.store.openSettings?() }.buttonStyle(.plain).foregroundStyle(palette.accent)
            } else if !checking && (care.store.message != nil || (bytes == 0 && count == 0)) {
                Button("View My Activity") { care.open(.activity) }.buttonStyle(.plain).foregroundStyle(palette.accent)
            }
        }
        .padding(.top, 22).padding(.bottom, 10)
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
    @Environment(\.appPalette) private var palette
    @State private var hovering = false

    var body: some View {
        let look = group.presentation
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let inset = min(24, max(16, w * 0.065))
            // GlassIcon has a built-in 1.12 overscan. Keep the full silhouette
            // inside the card, below the main value even at minimum height.
            let size = min(154, w * 0.40, h * 0.52, max(52, (h - 82) / 1.12))
            ZStack(alignment: .topTrailing) {
                GlassSurface(tint: look.color, highlighted: hovering)
                Group {
                    if let review {
                        Button(action: review) {
                            content(size: size, inset: inset, palette: palette)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Review \(look.title)")
                        .accessibilityValue("\(value), \(caption)")
                        .help("Review \(look.title)")
                    } else {
                        content(size: size, inset: inset, palette: palette)
                    }
                }
                if let toggle {
                    Button(action: toggle) {
                        Image(systemName: partial ? "minus" : "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(checked ? Color.white : Color.clear)
                            .frame(width: 19, height: 19)
                            .background(checked ? palette.check : palette.ink.opacity(0.07), in: Circle())
                            .overlay(Circle().strokeBorder(palette.ink.opacity(checked ? 0.08 : 0.46)))
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(checked ? "Deselect \(look.title)" : "Select \(look.title)")
                    .accessibilityRepresentation {
                        Toggle(look.title, isOn: Binding(get: { checked }, set: { if $0 != checked { toggle() } }))
                            .toggleStyle(.checkbox)
                            .accessibilityValue(partial ? "Partially selected" : checked ? "Selected" : "Not selected")
                    }
                    .padding(.top, inset - 7).padding(.trailing, inset + 10)
                }
            }
            .frame(width: w, height: h)
            .onHover { hovering = $0 && review != nil }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hovering)
        }
    }

    private func content(size: CGFloat, inset: CGFloat, palette: AppPalette) -> some View {
        let look = group.presentation
        return ZStack(alignment: .bottomTrailing) {
            GlassIcon(look.art, size: size)
                .shadow(color: look.color.opacity(palette.dark ? 0.34 : 0.16), radius: 13, y: 5)
                .scaleEffect(hovering && !reduceMotion ? 1.035 : 1)
                .padding(.trailing, inset + size * 0.05)
                .padding(.bottom, 12 + size * 0.05)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(look.title).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.detail)
                    Spacer(minLength: toggle == nil ? 0 : 38)
                    if review != nil {
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.ink.opacity(hovering ? 0.92 : 0.54))
                    }
                }
                Text(value)
                    .font(.system(size: 29, weight: .semibold))
                    .tracking(-0.55).monospacedDigit()
                    .foregroundStyle(palette.ink)
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.detail)
                    .padding(.trailing, size * 0.92)
                Spacer(minLength: 0)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            .padding(inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
