import SwiftUI
import ZCCareCore

struct SmartCareView: View {
    @Bindable var care: Care
    @State private var showingHealth = false

    private var bytes: Int64 { care.junk + care.aiBeyondJunk }
    private var count: Int { care.smartPackages?.count ?? 0 }
    private var canReview: Bool {
        !care.smartBusy && care.scannedAt != nil &&
        ((care.selection.cleanup && bytes > 0) || (care.selection.packages && count > 0))
    }
    private var checking: Bool { care.scanning || care.scannedAt == nil }
    private var title: String {
        if care.reviewing { return "Reviewing changes" }
        if checking { return care.scannedAt == nil ? "Checking your Mac" : "Refreshing results" }
        if bytes > 0 || count > 0 { return "Ready for review" }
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
        if care.selection.cleanup && bytes > 0 {
            instruction = care.store.deletesPermanently
                ? "Cleanup deletes permanently. Nothing changes until you confirm."
                : "Nothing changes until you confirm. Cleanup moves files to the Trash."
        } else if care.selection.packages && count > 0 {
            instruction = "Nothing changes until you confirm."
        } else if bytes > 0 || count > 0 {
            instruction = "Select an available task to review it."
        } else {
            return problem ?? "You can still review the findings above."
        }
        return [instruction, problem].compactMap { $0 }.joined(separator: "\n")
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 620
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    toolbar
                    Spacer(minLength: compact ? 10 : 20)
                    Text(title).font(.system(size: 36, weight: .bold)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: compact ? 10 : 18)
                    actions.frame(height: min(262, max(194, geometry.size.height * 0.35)))
                    findings.frame(height: min(148, max(116, geometry.size.height * 0.185)))
                        .padding(.top, 14)
                    Spacer(minLength: compact ? 10 : 20)
                    footer
                    if !compact { Spacer(minLength: 0) }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, compact ? 10 : 18)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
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
        HStack {
            Button { care.entered.remove(.smartCare) } label: {
                Label("Smart Care", systemImage: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
            }
            .buttonStyle(.plain)
            .disabled(care.smartBusy)
            .help("Back to Smart Care")
            .keyboardShortcut("[")
            Spacer()
            if care.scanning { ProgressView().controlSize(.small).accessibilityLabel("Scanning") }
            Button { Task { await care.scan() } } label: {
                Label("Rescan", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
            .disabled(care.smartBusy)
            .keyboardShortcut("r")
        }
    }

    private var actions: some View {
        HStack(spacing: 14) {
            TaskTile(title: "Cleanup", art: .cleanup, tint: Theme.hex(0x00876F),
                     value: bytes > 0 ? Store.bytes(bytes) : checking ? "Checking…" : "All clear",
                     caption: bytes > 0 ? "to clean" : "", available: bytes > 0, selected: $care.selection.cleanup)
            TaskTile(title: "Package updates", art: .apps, tint: Theme.hex(0x114DC5),
                     value: count > 0 ? count.formatted() : checking ? "Checking…" :
                        care.smartPackages == nil ? "Not checked" : "Up to date",
                     caption: count > 0 ? "available" : "", available: count > 0, selected: $care.selection.packages)
        }
        .disabled(care.smartBusy || checking)
    }

    private var findings: some View {
        HStack(spacing: 14) {
            FindingTile(title: "Health", art: .protection,
                        value: care.scannedAt == nil ? "Checking…" : care.store.healthUnknown ? "Not checked" : Store.counted(care.store.findings.count, "finding")) {
                showingHealth = true
            }
            FindingTile(title: "Performance", art: .performance,
                        value: care.scannedAt == nil ? "Checking…" : Store.counted(care.startup.count, "startup item")) {
                care.open(.performance)
            }
            FindingTile(title: "My Clutter", art: .clutter,
                        value: care.scannedAt == nil ? "Checking…" : care.spotlightOff && care.clutter == 0 ? "Not checked" :
                            care.clutter == 0 ? "All clear" : Store.bytes(care.clutter)) {
                care.open(.clutter)
            }
        }
        .disabled(care.scannedAt == nil || care.reviewing)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button("Review Changes") { Task { await care.run() } }
                .buttonStyle(AuroraAction())
                .disabled(!canReview)
            Text(note).font(.system(size: 13)).foregroundStyle(.white.opacity(0.83))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if care.store.setupProblem != nil {
                Button("Open Settings…") { care.store.openSettings?() }.buttonStyle(.zcLink)
            } else if !checking && (care.store.message != nil || (bytes == 0 && count == 0)) {
                Button("View My Activity") { care.open(.activity) }.buttonStyle(.zcLink)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TaskTile: View {
    let title: String
    let art: Artwork
    let tint: Color
    let value: String
    let caption: String
    let available: Bool
    @Binding var selected: Bool
    private var checked: Bool { available && selected }

    var body: some View {
        Button { selected.toggle() } label: {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    GlassSurface(tint: tint, selected: checked)
                    RadialGradient(colors: [tint.opacity(checked ? 0.68 : 0.15), .clear],
                                   center: UnitPoint(x: 0.85, y: 0.54),
                                   startRadius: 0, endRadius: g.size.width * 0.6)
                    GlassIcon(art, size: min(g.size.height * 1.07, g.size.width * 0.64))
                        .opacity(checked ? 1 : 0.53)
                        .shadow(color: tint.opacity(0.65), radius: 18, y: 6)
                        .position(x: g.size.width * 0.87, y: g.size.height * 0.5)
                    VStack(alignment: .leading, spacing: 5) {
                        if available {
                            Image(systemName: checked ? "checkmark" : "square")
                                .font(.system(size: 15, weight: .bold))
                                .frame(width: 26, height: 26)
                                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.36)))
                        }
                        Spacer().frame(maxHeight: 20)
                        Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white.opacity(0.88))
                        Spacer()
                        Text(value).font(.system(size: available ? 46 : 27, weight: .bold)).monospacedDigit()
                        if !caption.isEmpty { Text(caption).font(.system(size: 19)).foregroundStyle(.white.opacity(0.86)) }
                    }
                    .lineLimit(1).minimumScaleFactor(0.63)
                    .frame(width: g.size.width * 0.52, alignment: .leading)
                    .padding(20)
                }
                .frame(width: g.size.width, height: g.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(TileButtonStyle())
        .disabled(!available)
        .accessibilityLabel("\(title), \(value) \(caption)")
        .accessibilityValue(available ? checked ? "Selected" : "Not selected" : "Unavailable")
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

private struct FindingTile: View {
    let title: String
    let art: Artwork
    let value: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.86))
                    Spacer(minLength: 0)
                    GlassIcon(art, size: 64)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(value).font(.system(size: 21, weight: .semibold)).monospacedDigit()
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.70)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GlassSurface())
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel("\(title), \(value)")
    }
}

/// Keep read-only results legible, including during a scan.
private struct TileButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .brightness(enabled && hovering ? 0.045 : 0)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .onHover { hovering = $0 }
    }
}
