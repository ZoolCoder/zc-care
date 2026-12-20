import SwiftUI

struct ModuleIntro: View {
    @Bindable var care: Care
    let module: Care.Module
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let look = module.look
        GeometryReader { geometry in
            let width = min(geometry.size.width, 1050)
            HStack(spacing: width * 0.065) {
                GlassIcon(module.illustration, size: width * 0.40, fallback: module.symbol)
                    .shadow(color: .black.opacity(0.22), radius: 15, y: 16)
                    .shadow(color: look.glow.opacity(0.32), radius: 38, y: 4)
                VStack(alignment: .leading, spacing: 0) {
                    Text(look.title)
                        .font(.system(size: min(45, width * 0.051), weight: .regular))
                        .tracking(-0.7).lineLimit(1).minimumScaleFactor(0.76)
                        .accessibilityAddTraits(.isHeader)
                    Text(look.pitch)
                        .font(.system(size: 17))
                        .lineSpacing(3)
                        .foregroundStyle(.white.opacity(0.77))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                        .padding(.bottom, 35)
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(look.features, id: \.title) { feature in
                            HStack(spacing: 17) {
                                Image(systemName: feature.symbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .frame(width: 28, height: 28)
                                    .background {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.09)],
                                                                 startPoint: .top, endPoint: .bottom))
                                            .background(look.tint[0].opacity(0.38), in: RoundedRectangle(cornerRadius: 8))
                                            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                    }
                                    .accessibilityHidden(true)
                                Text(feature.title).font(.system(size: 16, weight: .semibold))
                            }
                        }
                    }
                }
                .frame(width: width * 0.42, alignment: .leading)
            }
            .foregroundStyle(.white)
            .position(x: geometry.size.width / 2, y: geometry.size.height * 0.47)
            .id(module)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.98)))
        }
        .overlay(alignment: .bottom) {
            Button("Scan") { Task { await care.enter(module) } }
                .buttonStyle(ScanButtonStyle(tint: look.glow))
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 34)
        }
        .overlay(alignment: .topTrailing) {
            if care.hasResults(module) {
                Button("View Results") { care.entered.insert(module) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .padding(26)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 5) {
                Text("by")
                GlassIcon(.zoolcoder, size: 15)
                Text("ZoolCoder").fontWeight(.semibold)
            }
            .foregroundStyle(.white.opacity(0.6))
            .padding(22)
        }
    }
}

private struct ScanButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 94, height: 94)
            .background {
                Circle().fill(LinearGradient(colors: [tint.opacity(0.94), tint.opacity(0.28)],
                                             startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
                    .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 6))
                    .shadow(color: tint.opacity(0.52), radius: over ? 23 : 15, y: 3)
                Circle().strokeBorder(.white.opacity(0.23)).padding(-5)
            }
            .contentShape(Circle())
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.95 : over ? 1.045 : 1)
            .brightness(over ? 0.06 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.2), value: over)
            .onHover { over = $0 }
    }
}

/// Cleanup summary with an optional action.
struct ResultCard: View {
    let title: String
    let art: Artwork
    let tint: Color
    let figure: String
    let detail: String
    var working = false
    var link: (title: String, run: () -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .medium))
                Text(figure).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .spinning(working)
                Text(working ? "Looking…" : detail)
                    .font(.callout).foregroundStyle(.white.opacity(0.76))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let link {
                    Button(link.title, action: link.run)
                        .accessibilityLabel("Clean all \(title)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GlassIcon(art, size: 96)
                .shadow(color: tint.opacity(0.38), radius: 18, y: 8)
        }
        .padding(18)
        .background(GlassSurface(tint: tint, radius: 19))
    }
}
