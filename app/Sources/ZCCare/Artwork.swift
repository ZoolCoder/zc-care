import SwiftUI

/// The same object appears on a module's intro, in its header and in Smart Care.
enum Artwork: String, CaseIterable {
    case cleanup, apps, protection, performance, clutter, brand, intelligence, search, package
    case spaceLens, cloud, developer, workstation, tools, activity, smartCare, mail, complete

    @MainActor private static let images: [Artwork: NSImage] = {
        // SwiftPM puts the resources beside the executable. The signed app
        // carries them directly under Contents/Resources instead.
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        return Dictionary(uniqueKeysWithValues: allCases.compactMap { art -> (Artwork, NSImage)? in
            guard let url = bundle.url(forResource: art.rawValue, withExtension: "png", subdirectory: "GlassIcons"),
                  let image = NSImage(contentsOf: url) else { return nil }
            return (art, image)
        })
    }()

    @MainActor var image: NSImage? { Self.images[self] }

    static func matching(_ symbol: String) -> Artwork? {
        switch symbol {
        case "trash.fill", "trash", "xmark.bin.fill": .cleanup
        case "brain.head.profile", "brain", "brain.fill": .intelligence
        case "envelope.fill", "paperclip", "mail.fill": .mail
        case "shippingbox.fill", "shippingbox": .package
        case "folder.fill", "folder", "doc.on.doc.fill": .clutter
        case "arrow.up.circle.fill", "square.grid.2x2.fill": .apps
        case "chart.pie.fill", "magnifyingglass": .spaceLens
        case "lock.shield.fill", "shield.fill": .protection
        case "macbook", "desktopcomputer", "display": .workstation
        case "hammer.fill", "chevron.left.forwardslash.chevron.right": .developer
        case "bolt.fill", "gauge.with.dots.needle.67percent": .performance
        case "icloud.fill": .cloud
        case "sparkles": .smartCare
        case "wrench.and.screwdriver.fill": .tools
        default: nil
        }
    }
}

extension Care.Module {
    var art: Artwork {
        switch self {
        case .smartCare: .smartCare
        case .cleanup: .cleanup
        case .apps: .apps
        case .protection: .protection
        case .performance: .performance
        case .clutter: .clutter
        case .spaceLens: .spaceLens
        case .cloud: .cloud
        case .developer: .developer
        case .workstation: .workstation
        case .tools: .tools
        case .activity: .activity
        }
    }
}

struct GlassIcon: View {
    let art: Artwork
    let size: CGFloat
    var fallback = "sparkles"

    init(_ art: Artwork, size: CGFloat, fallback: String = "sparkles") {
        self.art = art
        self.size = size
        self.fallback = fallback
    }

    var body: some View {
        Group {
            if let image = art.image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .scaleEffect(1.12)
            } else {
                Image(systemName: fallback).resizable().scaledToFit().padding(size * 0.18)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A single pool of light behind the whole window keeps the tint continuous
/// across the navigation and content. No live backdrop sampling is needed.
struct Aurora: View {
    var module: Care.Module = .smartCare
    var vivid = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let look = module.look
        let smart = module == .smartCare
        let strength: Double = opaque || contrast == .increased ? 0.12 : (smart || vivid ? 0.9 : 0.48)
        ZStack {
            Theme.floor
            LinearGradient(colors: smart ? [Theme.hex(0x351B4C), Theme.hex(0x140D34), Theme.hex(0x211239)]
                           : look.floor, startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(strength)
            GeometryReader { g in
                let span = max(g.size.width, g.size.height)
                RadialGradient(colors: [smart ? Theme.hex(0x871568) : look.glow, .clear],
                               center: UnitPoint(x: 0.96, y: 0.04), startRadius: 0, endRadius: span * 0.63)
                    .opacity(strength * (smart ? 0.88 : 0.44))
                RadialGradient(colors: [smart ? Theme.hex(0x3635AD) : look.tint[0], .clear],
                               center: UnitPoint(x: 0.25, y: 0.95), startRadius: 0, endRadius: span * 0.58)
                    .opacity(strength * 0.32)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
