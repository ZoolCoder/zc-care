import SwiftUI

struct MenuSurface: View {
    var selected = false
    var hovered = false

    var body: some View {
        GlassSurface(radius: 13, tint: selected ? Theme.accent : .clear, highlighted: hovered || selected)
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 1.5))
    }
}

struct MenuCardStyle: ButtonStyle {
    var selected = false
    var dimmed = false
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(MenuSurface(selected: selected, hovered: hovered || configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: 13))
            .opacity(configuration.isPressed ? 0.73 : dimmed && !hovered ? 0.9 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: selected)
            .onHover { hovered = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small hardware illustration, sized for the header instead of an app icon.
struct MenuComputer: View {
    let portable: Bool
    let refreshing: Bool

    var body: some View {
        ZStack {
            computer.opacity(refreshing ? 0 : 1)
            if refreshing {
                ScanOrbit(tint: Theme.accent).frame(width: 35, height: 35)
                    .overlay { GlassIcon(.zoolcoder, size: 22) }
                    .accessibilityElement().accessibilityLabel("Refreshing")
            }
        }
    }

    private var computer: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Theme.hex(0xA0FFF7), Theme.hex(0x31BCEC), Theme.hex(0x355DE4), Theme.hex(0xAF94FE)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .top) {
                    if portable { Capsule().fill(.black).frame(width: 7, height: 3) }
                }
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.85), lineWidth: 1.8))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.6), lineWidth: 0.6))
                .frame(width: 47, height: 31)
                .shadow(color: .cyan.opacity(0.42), radius: 12)
            if !portable { Rectangle().fill(.gray.gradient).frame(width: 9, height: 4) }
            Capsule().fill(LinearGradient(colors: [.gray, .white, .gray, .white, .gray],
                                          startPoint: .leading, endPoint: .trailing))
                .frame(width: portable ? 55 : 22, height: 2.5)
        }
        .shadow(color: .black.opacity(0.4), radius: 3, y: 3)
        .accessibilityHidden(true)
    }
}
