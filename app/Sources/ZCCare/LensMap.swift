import SwiftUI
import ZCCareCore

struct LensIcon: View {
    let node: SpaceNode
    let size: CGFloat
    @MainActor private static let icons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 180
        return cache
    }()

    private var icon: NSImage {
        let key = node.path as NSString
        if let image = Self.icons.object(forKey: key) { return image }
        let image = NSWorkspace.shared.icon(forFile: node.path)
        Self.icons.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        Image(nsImage: icon)
            .resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

enum LensBubble: Identifiable {
    case item(SpaceNode)
    case others(SpaceRemainder)

    // Real item identifiers are absolute paths.
    static let groupID = "other-items"
    var id: String {
        switch self {
        case .item(let node): node.path
        case .others: Self.groupID
        }
    }
    var name: String {
        switch self {
        case .item(let node): node.name
        case .others: "Other Items"
        }
    }
    var size: Int64 {
        switch self {
        case .item(let node): node.size
        case .others(let group): group.size
        }
    }
    @MainActor var amount: String {
        switch self {
        case .item(let node): (node.unread == true ? "≥ " : "") + Store.bytes(node.size)
        case .others(let group): (group.partial ? "≥ " : "") + Store.bytes(group.size)
        }
    }
}

/// Cache packing independently of hover, focus and search field changes.
@MainActor
private final class LensLayout {
    private var weights: [Int64] = []
    private var area = CGSize.zero
    private var frames: [CGRect] = []

    func place(_ bubbles: [LensBubble], in size: CGSize) -> [CGRect] {
        let sizes = bubbles.map(\.size)
        if size != area || sizes != weights {
            frames = SpaceBubbles.frames(sizes: sizes, in: size)
            area = size
            weights = sizes
        }
        return frames
    }
}

struct LensMap: View {
    @State private var layout = LensLayout()
    @State private var previous: Scene?
    @State private var progress: CGFloat = 1
    @State private var transitionID = 0
    let bubbles: [LensBubble]
    let focus: String?
    @Binding var hover: String?
    let selected: Set<String>
    let canPick: (SpaceNode) -> Bool
    let toggle: (SpaceNode) -> Void
    let activePath: String
    let select: (SpaceNode) -> Void
    let open: (SpaceNode) -> Void
    let toggleOthers: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private struct Scene: Equatable {
        let path: String
        let bubbles: [LensBubble]
        let frames: [CGRect]

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.path == rhs.path }

        func anchor(toward path: String, in size: CGSize) -> UnitPoint {
            guard let child = SpacePath.child(toward: path, from: self.path),
                  size.width > 0, size.height > 0,
                  let index = bubbles.firstIndex(where: { $0.id == child }) ?? bubbles.firstIndex(where: { $0.id == LensBubble.groupID }),
                  frames.indices.contains(index) else { return .center }
            return UnitPoint(x: frames[index].midX / size.width, y: frames[index].midY / size.height)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let current = Scene(path: activePath, bubbles: bubbles, frames: layout.place(bubbles, in: size))
            let up = previous.map { SpacePath.contains($0.path, below: current.path) } ?? false
            let origin = up ? current.anchor(toward: previous?.path ?? "", in: size)
                            : previous?.anchor(toward: current.path, in: size) ?? .center
            ZStack {
                if let previous {
                    layer(previous, size: size)
                        .scaleEffect(1 + (up ? -0.66 : 0.38) * progress, anchor: origin)
                        .opacity(1 - progress)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                layer(current, size: size)
                    .scaleEffect(1 + (up ? 0.38 : -0.66) * (1 - progress), anchor: origin)
                    .opacity(progress)
            }
            .onChange(of: current) { old, new in
                transitionID += 1
                let token = transitionID
                guard !reduced, !old.frames.isEmpty, !new.frames.isEmpty else {
                    previous = nil; progress = 1
                    return
                }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { previous = old; progress = 0 }
                // Install both layers before animating. Rapid Back/Forward
                // commands supersede the old transition and its completion.
                DispatchQueue.main.async {
                    guard token == transitionID else { return }
                    withAnimation(.smooth(duration: 0.34), completionCriteria: .removed) {
                        progress = 1
                    } completion: {
                        if token == transitionID { previous = nil }
                    }
                }
            }
        }.padding(16).clipped()
    }

    private func layer(_ scene: Scene, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(scene.bubbles, scene.frames)), id: \.0.id) { node, frame in
                bubble(node, diameter: frame.width)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduced ? nil : .smooth(duration: 0.2), value: scene.bubbles.map(\.id))
        .id(scene.path)
    }

    private func bubble(_ node: LensBubble, diameter d: CGFloat) -> some View {
        let active = (hover ?? focus) == node.id
        let checked = selected.contains(node.id)
        let amount = node.amount
        let name = d >= 79
        let size = d >= 112
        let icon = min(166, d * (name ? 0.405 : 0.53))
        return ZStack {
            Circle().fill(opaque ? Theme.adaptive(0x462481, 0xBDDFE2) : .clear)
            Circle().fill(LinearGradient(colors: [Theme.adaptive(0x140B39, 0xFCFFFF).opacity(0.83), Theme.adaptive(0x562595, 0xC5F1F1).opacity(0.5),
                                                   Theme.adaptive(active ? 0xAA71FF : 0x8742DD, active ? 0x63D8D3 : 0x96DADA).opacity(0.88)],
                                         startPoint: .top, endPoint: .bottom))
            Circle().fill(RadialGradient(stops: [
                .init(color: .clear, location: 0.66),
                .init(color: .white.opacity(0.025), location: 0.85),
                .init(color: Theme.adaptive(0xB980FF, 0x00A4A3).opacity(0.19), location: 0.96),
                .init(color: Theme.adaptive(0xC693FF, 0x2A9EAA).opacity(0.34), location: 1)
            ], center: .center, startRadius: 0, endRadius: d / 2))
            Circle().strokeBorder(checked ? Theme.adaptive(0xFF90E7, 0xA61C66) : active ? Theme.accent : Theme.adaptive(0xB579FF, 0x24838A).opacity(0.82), lineWidth: checked || active ? 2 : 1.2)
            VStack(spacing: 0) {
                Group {
                    switch node {
                    case .item(let item):
                        LensIcon(node: item, size: icon)
                            .opacity(item.name.hasPrefix(".") ? 0.64 : 1)
                    case .others:
                        Image(systemName: "square.stack.3d.up.fill")
                            .symbolRenderingMode(.hierarchical).font(.system(size: icon * 0.8))
                            .foregroundStyle(Color.primary.opacity(0.9)).frame(width: icon, height: icon)
                    }
                }
                    .shadow(color: .black.opacity(0.24), radius: 3, y: 3)
                if name {
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                        .font(.system(size: min(20, max(11, d * 0.078)), weight: .semibold))
                        .padding(.top, max(3, d * 0.055))
                }
                if size {
                    Text(amount)
                        .font(.system(size: min(19, d * 0.083), weight: .medium))
                        .minimumScaleFactor(0.75).lineLimit(1)
                }
            }.frame(width: d * 0.8).offset(y: name ? -d * 0.03 : 0)
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
        .shadow(color: active ? .purple.opacity(0.65) : .clear, radius: 9)
        .scaleEffect(active && !reduced ? 1.025 : 1)
        .animation(reduced ? nil : .smooth(duration: 0.16), value: active)
        .onTapGesture(count: 2) { if case .item(let item) = node { open(item) } else { toggleOthers() } }
        .onTapGesture { if case .item(let item) = node { select(item) } else { toggleOthers() } }
        .overlay(alignment: .topTrailing) {
            if case .item(let item) = node, checked || (active && canPick(item)) {
                Button { toggle(item) } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .semibold)).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.pink)
                        .background(.black.opacity(0.48), in: Circle()).frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .offset(x: 13 - d * 0.17, y: d * 0.17 - 13)
                .accessibilityLabel(checked ? "Deselect \(item.name)" : "Select \(item.name)")
            }
        }
        .onHover { inside in if inside { hover = node.id } else if hover == node.id { hover = nil } }
        .contextMenu {
            if case .item(let item) = node {
                if checked || canPick(item) {
                    Button(checked ? "Deselect" : "Select for Review") { toggle(item) }
                }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                }
            }
        }
        .help("\(node.name) · \(amount)\n" + (node.id == LensBubble.groupID ? "Expand or collapse the list" : "Double-click to open"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(node.name), \(amount)")
        .accessibilityAddTraits(.isButton)
        .accessibilityActions {
            if case .item(let item) = node, checked || canPick(item) {
                Button(checked ? "Deselect" : "Select for Review") { toggle(item) }
            }
        }
        .accessibilityAction { if case .item(let item) = node { open(item) } else { toggleOthers() } }
    }
}
