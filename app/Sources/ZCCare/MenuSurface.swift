import SwiftUI

/// Both halves of the popover use the same opaque base, even over light wallpapers.
struct MenuBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Theme.hex(0x291366), Theme.hex(0x140C3D), Theme.hex(0x080426)],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                RadialGradient(colors: [Theme.hex(0x6636AC).opacity(0.53), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 475)
            }
    }
}

struct MenuSurface: View {
    var selected = false
    var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        shape.fill(selected ? Theme.hex(0x6857D7).opacity(0.44) : Color.white.opacity(hovered ? 0.14 : 0.077))
            .overlay(shape.strokeBorder(selected ? Theme.hex(0xADABFF) : .white.opacity(contrast == .increased ? 0.42 : 0.055),
                                        lineWidth: selected ? 2 : 1))
    }
}

struct MenuCardStyle: ButtonStyle {
    var selected = false
    var dimmed = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(MenuSurface(selected: selected, hovered: hovered || configuration.isPressed))
            .contentShape(RoundedRectangle(cornerRadius: 11))
            .opacity(configuration.isPressed ? 0.73 : dimmed && !hovered ? 0.63 : 1)
            .onHover { hovered = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small hardware illustration, sized for the header instead of an app icon.
struct MenuComputer: View {
    let portable: Bool

    var body: some View {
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
