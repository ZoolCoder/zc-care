import SwiftUI

struct ModuleIntro: View {
    @Bindable var care: Care
    let module: Care.Module

    var body: some View {
        let look = module.look
        VStack(spacing: 0) {
            Spacer()
            HStack(spacing: 40) {
                GlassIcon(module.art, size: 246, fallback: module.symbol)
                    .shadow(color: look.glow.opacity(0.38), radius: 36, y: 12)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 0) {
                    Text(look.title).font(.system(size: 40, weight: .regular))
                    Text(look.pitch).font(.title3).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                        .padding(.bottom, 26)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(look.features, id: \.title) { f in
                            HStack(spacing: 14) {
                                SymbolTile(symbol: f.symbol, colors: look.tint, size: 28)
                                Text(f.title).font(.headline)
                            }
                        }
                    }
                }
                .frame(maxWidth: 380, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 40)
            Spacer()
            Button("Scan") { Task { await care.enter(module) } }
                .buttonStyle(AuroraAction())
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 36)
        }
        .id(module)
        .transition(.opacity)
    }
}

/// Cleanup summary with an optional action.
/// Callers set working only while there is no figure yet: a rescan keeps
/// the last one up.
struct ResultCard: View {
    let title: String
    let symbol: String
    let colors: [Color]
    let figure: String
    let detail: String
    var working = false
    var link: (title: String, run: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                SymbolTile(symbol: symbol, colors: colors, size: 40)
            }
            Spacer(minLength: 0)
            Text(figure).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .spinning(working)
            Text(working ? "Looking…" : detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let link {
                Button(link.title, action: link.run).buttonStyle(.zcLink).font(.callout.weight(.semibold))
            }
        }
        .modifier(Glass())
    }
}
