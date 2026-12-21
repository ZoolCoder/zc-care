import ImageIO
import SwiftUI

/// A four-second Higgsfield loop, packed as 12 × 8 transparent frames.
/// Decode once on first use. Crops share the same pixels across active scans.
struct ScanOrbit: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.appPalette) private var palette

    private static let frames: [CGImage] = {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let url = bundle.url(forResource: "ScanHalo", withExtension: "png", subdirectory: "GlassIcons"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return [] }
        let edge = sheet.width / 12
        return (0..<96).compactMap { i in
            sheet.cropping(to: CGRect(x: i % 12 * edge, y: i / 12 * edge, width: edge, height: edge))
        }
    }()

    var body: some View {
        ZStack {
            Circle().stroke(palette.dark ? tint.opacity(0.6) : palette.accent.opacity(0.55), lineWidth: 1)
            if !reduced, !Self.frames.isEmpty {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { time in
                    let index = Int(time.date.timeIntervalSinceReferenceDate * 24) % Self.frames.count
                    Image(decorative: Self.frames[index], scale: 1)
                        .resizable().scaledToFit()
                        .saturation(palette.dark ? 1 : 1.5)
                        .brightness(palette.dark ? 0 : -0.15)
                        .scaleEffect(1.15)
                        .transaction { $0.animation = nil }
                }
            } else {
                Circle().stroke(AngularGradient(colors: [palette.accent, tint, palette.accent], center: .center), lineWidth: 2)
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct LoadingStatus: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        HStack(spacing: 11) {
            ScanOrbit(tint: Theme.accent).frame(width: 28, height: 28)
                .overlay { GlassIcon(.zoolcoder, size: 18) }
            Text(title).font(.callout)
        }
    }
}
