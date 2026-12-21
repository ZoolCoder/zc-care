import SwiftUI

enum AppAppearance: String, CaseIterable {
    case system = "System", light = "Liquid Glass", dark = "Aurora"

    // Retain the Smart Care preference when upgrading from the pilot.
    static let key = "smartCareAppearance"

    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

struct AppearancePicker: View {
    @AppStorage(AppAppearance.key) private var choice = AppAppearance.system

    var body: some View {
        Picker("Appearance", selection: Binding(get: { choice }, set: { value in
            choice = value
            value.apply()
        })) {
            ForEach(AppAppearance.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }
    }
}

struct AppPalette {
    let scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var ink: Color { dark ? .white : Theme.hex(0x10202A) }
    var detail: Color { ink.opacity(dark ? 0.80 : 0.75) }
    var accent: Color { Theme.accent }
    var check: Color { Theme.hex(dark ? 0x8651D3 : 0x007581) }
    var highlight: Color { accent.opacity(dark ? 0.17 : 0.11) }
    var review: Color { dark ? Theme.hex(0x17192B).opacity(0.96) : Color.white.opacity(0.92) }
    var action: [Color] {
        dark ? [Theme.hex(0x7340DC), Theme.hex(0xB22C97)] : [Theme.hex(0x00808B), Theme.hex(0x00626E)]
    }
}

extension EnvironmentValues {
    var appPalette: AppPalette { AppPalette(scheme: colorScheme) }
}

struct AppBackdrop: View {
    @Environment(\.appPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = palette.dark
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Theme.hex(dark ? 0x101225 : 0xF5F1EC)
                if !opaque && contrast != .increased {
                    RadialGradient(colors: [Theme.hex(dark ? 0x25477E : 0xFFCEB5), .clear],
                                   center: UnitPoint(x: 0.14, y: 0.66), startRadius: 0, endRadius: w * 0.57)
                    RadialGradient(colors: [Theme.hex(dark ? 0x652260 : 0x91DFDA), .clear],
                                   center: UnitPoint(x: 0.95, y: 0.31), startRadius: 0, endRadius: w * 0.53)
                    // A continuous sweep across the window shows through neighboring cards.
                    Path { p in
                        p.move(to: CGPoint(x: -0.1*w, y: 0.36*h))
                        p.addCurve(to: CGPoint(x: 1.1*w, y: 0.09*h),
                                   control1: CGPoint(x: 0.37*w, y: 1.33*h),
                                   control2: CGPoint(x: 0.60*w, y: 0.15*h))
                        p.addCurve(to: CGPoint(x: -0.1*w, y: 0.74*h),
                                   control1: CGPoint(x: 0.62*w, y: 0.48*h),
                                   control2: CGPoint(x: 0.6*w, y: 1.05*h))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: dark
                        ? [Theme.hex(0x009CBB), Theme.hex(0x7141DD), Theme.hex(0xCF307C)]
                        : [Theme.hex(0xFF937D), Theme.hex(0xFAE0DA), Theme.hex(0x4AC6C3)],
                                         startPoint: .leading, endPoint: .trailing))
                    .opacity(dark ? 0.55 : 0.75)
                    .blur(radius: dark ? w * 0.037 : 1.5)
                    RadialGradient(colors: [Theme.hex(dark ? 0x0A0E21 : 0xBBF0EE), .clear],
                                   center: .bottomTrailing, startRadius: 0, endRadius: w * 0.54)
                }
            }
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct GlassSurface: View {
    var radius: CGFloat = 20
    var tint: Color = .clear
    var highlighted = false
    @Environment(\.appPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = palette.dark
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let solid = opaque || contrast == .increased
        ZStack {
            if solid {
                shape.fill(dark ? Theme.hex(0x24253A) : .white)
            } else {
                shape.fill(dark ? Theme.hex(0x18182C).opacity(0.38) : .white.opacity(0.54))
                shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.10 : 0.36), .white.opacity(0.025)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(RadialGradient(colors: [tint.opacity(dark ? 0.22 : 0.18), .clear],
                                          center: UnitPoint(x: 0.83, y: 0.91), startRadius: 0, endRadius: 145))
            }
            if highlighted { shape.fill(.white.opacity(dark ? 0.07 : 0.16)) }
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.29 : 1),
                                                       .white.opacity(dark ? 0.10 : 0.24),
                                                       .white.opacity(dark ? 0.2 : 0.72)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: highlighted ? 1.6 : 1)
            if contrast == .increased { shape.strokeBorder(Color.primary.opacity(0.55)) }
        }
        .shadow(color: Color.black.opacity(dark ? 0.13 : 0.075), radius: 8, y: 5)
        .allowsHitTesting(false)
    }
}

struct GlassActionStyle: ButtonStyle {
    var primary = true
    var compact = false
    @Environment(\.appPalette) private var palette
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 15, weight: .semibold))
            .foregroundStyle(primary ? .white : palette.ink)
            .padding(.horizontal, compact ? 14 : 20).frame(height: compact ? 30 : 40)
            .background {
                if primary {
                    Capsule().fill(LinearGradient(colors: palette.action, startPoint: .leading, endPoint: .trailing))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.38)))
                        .shadow(color: palette.check.opacity(enabled ? 0.35 : 0), radius: over ? 12 : 7, y: 3)
                } else {
                    GlassSurface(radius: 22, highlighted: over)
                }
            }
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.07 : over && enabled ? 0.045 : 0)
            .opacity(enabled ? 1 : 0.46)
            .scaleEffect(reduced || !configuration.isPressed ? 1 : 0.97)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
            .onHover { over = $0 }
    }
}
