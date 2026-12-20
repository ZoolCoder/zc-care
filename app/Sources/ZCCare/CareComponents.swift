import AppKit
import SwiftUI
import ZCCareCore

// MARK: Shared pieces

/// What a removal is called in a dialog: the Trash unless the setting deletes.
@MainActor func removalVerb(_ store: Store) -> String { store.deletesPermanently ? "Delete" : "Move to Trash" }

/// The same, short enough for a row's button.
@MainActor func removalButton(_ store: Store) -> String { store.deletesPermanently ? "Delete" : "Trash" }

/// One phrase for the Trash row, wherever it shows.
let trashRowDetail = "Emptying deletes what is in it for good"

/// The flag on a launch agent or background item that showed up since the last look.
let appearedFlag = "Appeared"

extension View {
    /// Disabled while the Store runs a change; it ignores a second one.
    func gatedOnBusy(_ store: Store) -> some View { disabled(store.busy != nil) }
}

/// Keep the colored light behind the artwork and the leading text legible.
struct GlassSurface: View {
    var tint: Color = .clear
    var selected = false
    var radius: CGFloat = 20
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let solid = opaque || contrast == .increased
        ZStack {
            if solid { shape.fill(Theme.sidebar) }
            shape.fill(LinearGradient(colors: [.white.opacity(selected ? 0.055 : 0.125), .white.opacity(0.06)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(LinearGradient(colors: [tint.opacity(selected ? 0.50 : 0.08), tint.opacity(selected ? 0.82 : 0.18)],
                                      startPoint: .bottomLeading, endPoint: .topTrailing))
            if selected {
                shape.fill(LinearGradient(colors: [.white.opacity(0.09), .clear, Theme.floor.opacity(0.24)],
                                          startPoint: .top, endPoint: .bottom))
            }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(solid ? 0.65 : selected ? 0.5 : 0.22),
                                                       .white.opacity(solid ? 0.35 : 0.045), .white.opacity(0.12)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .allowsHitTesting(false)
    }
}

struct Glass: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(GlassSurface())
    }
}

struct AuroraAction: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 19, weight: .semibold))
            .foregroundStyle(Theme.floor)
            .frame(minWidth: compact ? 0 : 200, minHeight: compact ? 30 : 50)
            .padding(.horizontal, compact ? 14 : 28)
            .background(Capsule(style: .circular).fill(LinearGradient(colors: [Theme.hex(0xF0DFFF), Theme.hex(0xC7A1FA)],
                                                       startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.55)))
            .clipShape(Capsule(style: .circular))
            .shadow(color: Theme.violet.opacity(enabled ? 0.28 : 0), radius: 17, y: 4)
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.52)
            .contentShape(Capsule(style: .circular))
    }
}

/// ⌘F puts the cursor in a search field, wherever it was.
private struct FindShortcut: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .background {
                Button("Find") { focused = true }
                    .keyboardShortcut("f")
                    .opacity(0)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func findShortcut() -> some View { modifier(FindShortcut()) }
}

struct CareHeader: View {
    let module: Care.Module
    let subtitle: String
    var busy = false
    var search: Binding<String>?
    var action: (title: String, run: () -> Void)?
    /// Replaces the action while busy, for work that can stop.
    var stop: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            GlassIcon(module.art, size: 50, fallback: module.symbol)
                .overlay {
                    if busy { ScanOrbit(tint: module.look.glow).padding(-4) }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(module.rawValue).font(.system(size: 28, weight: .semibold)).tracking(-0.45)
                    .accessibilityValue(busy ? "In progress" : "")
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            if let search {
                TextField("Search", text: search)
                    .textFieldStyle(.roundedBorder)
                    .findShortcut()
                    .frame(width: 200)
            }
            if busy, let stop {
                Button("Stop", action: stop)
            } else if let action {
                if action.title == "Rescan" {
                    Button(action.title, action: action.run).disabled(busy)
                        .keyboardShortcut("r")
                        .help("\(action.title) (⌘R)")
                } else {
                    Button(action.title, action: action.run).disabled(busy)
                }
            }
        }
        .padding(.top, 32)
        .padding(.horizontal, 28)
        .padding(.bottom, 14)
    }
}

/// What the Store is doing, or what it last did.
struct Toast: View {
    @Bindable var store: Store

    var body: some View {
        let failed = store.message?.failed ?? false
        HStack(spacing: 8) {
            Image(systemName: failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(failed ? Theme.bad : Theme.good)
                .spinning(store.busy != nil)
            Text(store.busy.map { $0 + "…" } ?? store.message?.text ?? "").lineLimit(2)
            if let cancel = store.cancelBusy {
                Button("Cancel", action: cancel).buttonStyle(.zcLink)
            }
            if store.busy == nil, store.message != nil {
                Button { store.message = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }.buttonStyle(.plain)
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule(style: .circular).fill(.ultraThinMaterial))
        .overlay(Capsule(style: .circular).strokeBorder(Color.white.opacity(0.12)))
        .opacity(store.busy == nil && store.message == nil ? 0 : 1)
        .frame(maxWidth: 560)
    }
}

func relativeDate(_ date: Date?) -> String {
    guard let date else { return "no record" }
    return date.formatted(.relative(presentation: .named))
}

struct FileRow: View {
    @Bindable var care: Care
    let file: LargeFile
    var showsFolder = false
    var dateLabel = "modified"
    var flag: String?
    /// Removes the row's file in place of `Care.trash`.
    var remove: ((LargeFile) -> Void)?

    var body: some View {
        let folder = (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        CareRow(icon: Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 32, height: 32),
            title: showsFolder ? folder : file.name,
            detail: (showsFolder ? file.name : folder) + (file.opened.map { " · opened " + relativeDate($0) }
                ?? file.modified.map { " · \(dateLabel) " + relativeDate($0) } ?? ""),
            value: Store.bytes(file.size), flag: flag, flagColor: Theme.good) {
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
            }
            .controlSize(.small)
            .help("Show in Finder")
            Button(removalButton(care.store)) {
                if let remove { remove(file) } else { Task { await care.trash(file) } }
            }
                .controlSize(.small)
                .help(removalVerb(care.store))
                .gatedOnBusy(care.store)
        }
        .contextMenu { IgnoreMenu(store: care.store, url: file.url) }
    }
}

/// A file row's menu: show it, or keep ZC Care away from it for good.
struct IgnoreMenu: View {
    let store: Store
    let url: URL

    var body: some View {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Divider()
        Button("Ignore \(url.lastPathComponent)") { store.ignore(url) }
        Button("Ignore Its Folder") { store.ignore(url.deletingLastPathComponent()) }
    }
}

/// A leading-aligned column that gives no spacing to an empty child, so a
/// section that loads itself can keep a zero-height view to load from.
struct SectionStack: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let shown = sizes.filter { $0.height > 0 }
        let height = shown.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(shown.count - 1, 0))
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        var first = true
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if size.height > 0 {
                if !first { y += spacing }
                first = false
            }
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: size.height))
            y += size.height
        }
    }
}

struct CareSection<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.system(size: 16, weight: .semibold)) }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .modifier(Card())
        }
    }
}

struct CareRow<Icon: View, Actions: View>: View {
    let icon: Icon
    let title: String
    let detail: String
    let value: String
    var flag: String?
    var flagColor = Theme.warning
    @ViewBuilder let actions: Actions
    @State private var over = false

    init(icon: Icon, title: String, detail: String, value: String, flag: String? = nil, flagColor: Color = Theme.warning,
         @ViewBuilder actions: () -> Actions) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.value = value
        self.flag = flag
        self.flagColor = flagColor
        self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1)
                    if let flag {
                        Text(flag).font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule(style: .circular).fill(flagColor.opacity(0.25)))
                            .foregroundStyle(flagColor)
                            .fixedSize()
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if !value.isEmpty { Text(value).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
            actions
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(over ? 0.06 : 0)))
        .onHover { over = $0 }
    }
}

/// Files with a checkbox each, and a bar to remove what is picked.
struct FileList: View {
    @Bindable var care: Care
    let files: [LargeFile]
    var dateLabel = "modified"
    /// Each row's own Remove goes through `action` too, not `Care.trash`.
    var rowsUseAction = false
    /// Removes the files picked.
    let action: ([LargeFile]) -> Void
    @State private var picked: Set<String> = []

    var body: some View {
        ForEach(files) { file in
            HStack(spacing: 10) {
                PickBox(id: file.id, picked: $picked)
                FileRow(care: care, file: file, dateLabel: dateLabel, remove: rowsUseAction ? { action([$0]) } : nil)
            }
            .padding(.leading, 8)
        }
        if !files.isEmpty {
            PickBar(store: care.store, ids: files.map(\.id), picked: $picked,
                    size: files.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.size }) {
                action(files.filter { picked.contains($0.id) })
            }
        }
    }
}
