import SwiftUI

struct ModuleIntro: View {
    @Bindable var care: Care
    let module: Care.Module
    @Environment(\.appPalette) private var palette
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
                        .foregroundStyle(palette.detail)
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
                                            .background(palette.check, in: RoundedRectangle(cornerRadius: 8))
                                            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                    }
                                    .accessibilityHidden(true)
                                Text(feature.title).font(.system(size: 16, weight: .semibold))
                            }
                        }
                    }
                    if module == .spaceLens {
                        LensTarget(care: care).padding(.top, 24)
                    }
                }
                .frame(width: width * 0.42, alignment: .leading)
            }
            .foregroundStyle(palette.ink)
            .position(x: geometry.size.width / 2, y: geometry.size.height * 0.47)
            .id(module)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.98)))
        }
        .overlay(alignment: .bottom) {
            Button("Scan") { Task { await care.enter(module) } }
                .buttonStyle(GlassActionStyle())
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 34)
        }
        .overlay(alignment: .topTrailing) {
            if care.hasResults(module) {
                Button("View Results") { care.entered.insert(module) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.detail)
                    .padding(26)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 5) {
                Text("by")
                GlassIcon(.zoolcoder, size: 15)
                Text("ZoolCoder").fontWeight(.semibold)
            }
            .foregroundStyle(palette.detail)
            .padding(22)
        }
    }
}
