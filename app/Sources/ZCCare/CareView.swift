import AppKit
import SwiftUI
import ZCCareCore

/// The Care window for this Mac and its
/// zc-care config. A sidebar of modules, glass cards, a round button.
@MainActor
final class CareWindow: NSObject, NSWindowDelegate {
    let care: Care
    private var window: NSWindow?

    init(store: Store) {
        care = Care(store: store)
    }

    /// A Dock click restores this window without restarting a scan or changing modules.
    func bringForward() {
        let window = self.window ?? make()
        self.window = window
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func show(_ module: Care.Module? = nil, results: Bool = false) {
        if let module { care.module = module }
        if results { care.open(care.module) }
        bringForward()
        if !results, care.module != .cleanup, !care.showsIntro(care.module), !care.fresh, !care.scanning {
            Task { await care.scan() }
        }
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.title = "ZC Care"
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        // Keep Settings and the Smart Care review action reachable.
        window.minSize = NSSize(width: 900, height: 660)
        let host = NSHostingController(rootView: CareView(care: care))
        // The window keeps the size its owner gives it, whatever a module holds.
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1000, height: 660))
        window.center()
        window.setFrameAutosaveName("ZCCare")
        return window
    }
}

struct CareView: View {
    @Bindable var care: Care
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showingCleanup: Bool { care.module == .smartCare && care.cleanupRun != nil }
    private var showingResults: Bool { care.module == .smartCare && !care.showsIntro(.smartCare) }
    private var showingReview: Bool { care.module == .smartCare && care.smartSection != nil && !care.showsIntro(.smartCare) }
    private var showingScan: Bool { care.module == .smartCare && care.scanning && !care.showsIntro(.smartCare) }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(care: care, compact: showingResults || showingCleanup || ([Care.Module.cleanup, .spaceLens].contains(care.module) && !care.showsIntro(care.module)))
            VStack(spacing: 0) {
                if care.store.accessLost { AccessLostBanner(store: care.store) }
                Group {
                    if showingCleanup, let run = care.cleanupRun {
                        SmartCleanupView(care: care, run: run)
                            .transition(reduceMotion ? .identity : .opacity)
                    } else if showingScan {
                        SmartScanView(care: care)
                            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.98)))
                    } else if showingReview, let section = care.smartSection {
                        SmartReviewView(care: care, section: section)
                            .transition(reduceMotion ? .identity : .opacity)
                    } else if care.showsIntro(care.module) {
                        ModuleIntro(care: care, module: care.module)
                    } else {
                        switch care.module {
                        case .smartCare: SmartCareView(care: care)
                        case .cleanup: CleanupView(care: care)
                        case .clutter: ClutterView(care: care)
                        case .developer: DeveloperView(care: care)
                        case .apps: ApplicationsView(care: care)
                        case .performance: PerformanceView(care: care)
                        case .protection: ProtectionView(care: care)
                        case .spaceLens: SpaceLensView(care: care)
                        case .cloud: CloudCleanupView(care: care)
                        case .workstation: MyWorkstation(care: care)
                        case .tools: MyTools(care: care)
                        case .activity: MyActivity(care: care)
                        }
                    }
                }
                // minHeight 0: a module taller than the window must not push the window's content.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
                if (care.store.busy != nil || care.store.message != nil),
                   (!showingCleanup || care.store.cancelBusy != nil || care.cleanupRun?.finished == true),
                   care.module != .cleanup || care.standaloneRun?.finished != false {
                    Toast(store: care.store).padding(.bottom, care.module == .cleanup && care.cleanupCategory != nil ? 80 : 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .sheet(item: $care.review) { ReviewSheet(prompt: $0) }
        .sheet(item: $care.quitRequest) { QuitSheet(prompt: $0) }
        .sheet(isPresented: Binding(get: { care.completed != nil }, set: { if !$0 { care.completed = nil } })) {
            if let log = care.completed { CompletionSheet(log: log) { care.completed = nil } }
        }
        .tint(Theme.accent)
        .buttonStyle(PillButtonStyle())
        .background {
            Aurora(module: showingCleanup ? .cleanup : care.module,
                   vivid: showingCleanup || showingScan || care.module == .spaceLens || care.module == .cleanup || care.showsIntro(care.module))
            if care.module == .spaceLens && !care.showsIntro(.spaceLens) {
                LinearGradient(colors: [Theme.hex(0x110B2C), Theme.hex(0x180A38), Theme.hex(0x300960)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Theme.hex(0x640CE2).opacity(0.56), .clear],
                               center: UnitPoint(x: 0.15, y: 0.83), startRadius: 0, endRadius: 525)
            }
            if showingCleanup || care.module == .cleanup {
                RadialGradient(colors: [Theme.hex(0x9DB917).opacity(0.42), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 620)
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: showingCleanup)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: showingReview)
        .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: showingScan)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: care.module)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: care.showsIntro(care.module))
        .ignoresSafeArea()
    }
}

/// Says Full Disk Access went missing, which an update causes, rather than
/// letting permissions and Put Back fail without a word.
private struct AccessLostBanner: View {
    let store: Store

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark.fill").foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access stopped working").font(.callout.weight(.semibold))
                Text("It worked before; after an update macOS no longer honours it, even if the switch still shows on. Switch ZC Care off and on again. Privacy permissions, Safari data and Put Back need it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Don't Remind Me") { store.forgetAccess() }.buttonStyle(.zcLink)
            Button("Open Settings…") { Access.openFullDiskSettings() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Theme.warning.opacity(0.12))
        .padding(.top, 28)
    }
}

/// How a module looks: its floor, its tint and what its intro says.
struct ModuleLook {
    var floor: [Color]
    var glow: Color
    var tint: [Color]
    var title: String
    var pitch: String
    var features: [(symbol: String, title: String)]
}

extension Care.Module {
    var sidebarSymbol: String {
        switch self {
        case .smartCare: "desktopcomputer"
        case .cleanup: "opticaldiscdrive.fill"
        case .protection: "hand.raised.fill"
        case .performance: "bolt.fill"
        case .apps: "app.badge.fill"
        case .clutter: "folder.fill"
        case .spaceLens: "internaldrive.fill"
        case .tools: "square.3.layers.3d"
        case .activity: "chart.line.uptrend.xyaxis"
        default: symbol
        }
    }

    var look: ModuleLook {
        switch self {
        case .smartCare:
            ModuleLook(floor: [rgb(0.22, 0.05, 0.36), rgb(0.42, 0.08, 0.52), rgb(0.62, 0.12, 0.58)], glow: rgb(1, 0.35, 0.8),
                       tint: Tint.pink, title: "Smart Care", pitch: "Quick maintenance that takes care of the essentials.",
                       features: [("magnifyingglass", "Quick Scan"), ("arrow.down.circle.fill", "Package Updates"),
                                  ("checkmark.shield.fill", "Security Check")])
        case .cleanup:
            ModuleLook(floor: [rgb(0.03, 0.22, 0.12), rgb(0.06, 0.36, 0.16), rgb(0.22, 0.42, 0.08)], glow: rgb(0.3, 0.9, 0.45),
                       tint: Tint.green, title: "Junk Cleanup", pitch: "Clear caches, logs and build output to win back free space.",
                       features: [("trash.fill", "System Junk"), ("brain.head.profile", "AI Clutter"),
                                  ("paperclip", "Mail Attachments"), ("xmark.bin.fill", "Trash Bins")])
        case .protection:
            ModuleLook(floor: [rgb(0.40, 0.04, 0.32), rgb(0.58, 0.10, 0.48), rgb(0.36, 0.02, 0.22)], glow: rgb(1, 0.35, 0.75),
                       tint: Tint.pink, title: "Protection", pitch: "Check your Mac for risky settings and apps that run unseen.",
                       features: [("checkmark.shield.fill", "Security Settings"), ("gearshape.2.fill", "Background Items"),
                                  ("lock.fill", "Application Permissions")])
        case .performance:
            ModuleLook(floor: [rgb(0.62, 0.24, 0.06), rgb(0.70, 0.18, 0.08), rgb(0.42, 0.07, 0.05)], glow: rgb(1, 0.55, 0.2),
                       tint: Tint.orange, title: "Performance", pitch: "Keep your Mac in top shape with recommended maintenance.",
                       features: [("wrench.and.screwdriver.fill", "Maintenance Tasks"), ("power", "Login Items"),
                                  ("cpu", "Background Apps")])
        case .apps:
            ModuleLook(floor: [rgb(0.04, 0.10, 0.36), rgb(0.08, 0.20, 0.55), rgb(0.26, 0.14, 0.55)], glow: rgb(0.25, 0.55, 1),
                       tint: Tint.blue, title: "Applications", pitch: "Uninstall, update and adopt apps, and clear what old ones left.",
                       features: [("xmark.app.fill", "App Uninstaller"), ("arrow.up.circle.fill", "Homebrew Updater"),
                                  ("puzzlepiece.extension.fill", "File Leftovers"), ("shippingbox.fill", "Brewfile Adoption")])
        case .clutter:
            ModuleLook(floor: [rgb(0.0, 0.22, 0.26), rgb(0.02, 0.34, 0.34), rgb(0.0, 0.20, 0.28)], glow: rgb(0.15, 0.8, 0.65),
                       tint: Tint.cyan, title: "My Clutter", pitch: "Sort through your files and reduce the mess in a few clicks.",
                       features: [("folder.fill", "Large Files"), ("doc.on.doc.fill", "Duplicates"),
                                  ("arrow.down.circle.fill", "Old Downloads"), ("opticaldiscdrive.fill", "Installers")])
        case .spaceLens:
            ModuleLook(floor: [rgb(0.065, 0.03, 0.16), rgb(0.14, 0.045, 0.30), rgb(0.23, 0.045, 0.46)], glow: rgb(0.44, 0.08, 0.85),
                       tint: Tint.violet, title: "Space Lens", pitch: "See what takes up space on your Mac and explore your largest folders.",
                       features: [("circle.hexagongrid.fill", "Visual Storage Map"), ("eye.fill", "Hidden Files"),
                                  ("folder.fill", "Large Folders Overview")])
        case .cloud:
            ModuleLook(floor: [rgb(0.05, 0.16, 0.42), rgb(0.10, 0.30, 0.62), rgb(0.16, 0.42, 0.72)], glow: rgb(0.4, 0.7, 1),
                       tint: Tint.blue, title: "Cloud Cleanup", pitch: "Free the space your cloud files take here and keep them in the cloud.",
                       features: [("icloud.fill", "iCloud Drive"), ("externaldrive.fill.badge.icloud", "Google Drive"),
                                  ("cloud.fill", "OneDrive"), ("shippingbox.fill", "Dropbox")])
        case .developer:
            ModuleLook(floor: [rgb(0.04, 0.10, 0.18), rgb(0.06, 0.20, 0.30), rgb(0.08, 0.28, 0.36)], glow: rgb(0.2, 0.75, 0.95),
                       tint: Tint.cyan, title: "Developer", pitch: "Win back what idle projects and local AI models hold.",
                       features: [("shippingbox.fill", "Idle Project Dependencies"), ("brain.fill", "Local AI Models")])
        case .workstation:
            ModuleLook(floor: [rgb(0.03, 0.10, 0.14), rgb(0.05, 0.20, 0.24), rgb(0.07, 0.30, 0.30)], glow: rgb(0.3, 0.9, 0.8),
                       tint: Tint.green, title: "My Workstation", pitch: "What your config declares, and what is in place.", features: [])
        case .tools:
            ModuleLook(floor: [rgb(0.08, 0.07, 0.20), rgb(0.16, 0.11, 0.32), rgb(0.26, 0.13, 0.40)], glow: rgb(0.6, 0.45, 1),
                       tint: Tint.violet, title: "My Tools", pitch: "Every tool in one place.", features: [])
        case .activity:
            ModuleLook(floor: [rgb(0.03, 0.08, 0.24), rgb(0.06, 0.16, 0.40), rgb(0.12, 0.10, 0.42)], glow: rgb(0.35, 0.6, 1),
                       tint: Tint.blue, title: "My Activity", pitch: "How your Mac is doing and what ZC Care did.", features: [])
        }
    }
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

// MARK: Sidebar

private struct Sidebar: View {
    @Bindable var care: Care
    let compact: Bool

    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Spacer().frame(height: 40)
            ForEach(Array(Care.Module.modules.enumerated()), id: \.element) { i, m in
                if m == .developer { Spacer().frame(height: 12) }
                row(m, key: KeyEquivalent(Character("\(i + 1)")))
            }
            ForEach(Care.Module.extras) { row($0) }
            Spacer(minLength: 4)
            Divider().padding(.vertical, 4)
            SidebarRow(compact: compact, title: "Menu Panel", symbol: "menubar.rectangle", badge: nil, selected: false) {
                NSApp.sendAction(#selector(AppDelegate.showPanel), to: nil, from: nil)
            }
            SidebarRow(compact: compact, title: "Settings", symbol: "gearshape", badge: nil, selected: false) {
                care.store.openSettings?()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(width: compact ? 76 : 208)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(opaque ? Theme.sidebar : Color.clear)
        .overlay(alignment: .trailing) {
            LinearGradient(colors: [.clear, .white.opacity(0.13), .clear], startPoint: .top, endPoint: .bottom)
                .frame(width: 1)
        }
    }

    /// The first nine modules open with ⌘1 to ⌘9, as tabs do.
    private func row(_ m: Care.Module, key: KeyEquivalent? = nil) -> some View {
        SidebarRow(compact: compact, title: m.rawValue, symbol: m.sidebarSymbol, accent: m.look.tint[0], badge: compact ? nil : badge(m), selected: care.module == m) {
            care.module = m
        }
        .keyboardShortcut(key.map { KeyboardShortcut($0) })
        .overlay(alignment: .topTrailing) {
            if m == .smartCare && care.scanning {
                ScanGauge(progress: care.scanProgress)
                    .frame(width: 17, height: 17)
                    .offset(x: compact ? 0 : -6, y: compact ? -4 : 9)
                    .allowsHitTesting(false)
            }
        }
    }

    private func badge(_ m: Care.Module) -> String? {
        guard care.scannedAt != nil else { return nil }
        switch m {
        case .smartCare, .tools: return nil
        case .workstation:
            let n = care.store.snapshot?.targets.map(\.gaps).reduce(0, +) ?? 0
            return n > 0 ? "\(n)" : nil
        case .activity:
            let n = care.recommendations.count
            return n > 0 ? "\(n)" : nil
        case .cleanup: return care.junk + care.aiBeyondJunk > 0 ? Store.bytes(care.junk + care.aiBeyondJunk) : nil
        case .clutter: return care.clutter > 0 ? Store.bytes(care.clutter) : nil
        case .developer: return care.developer > 0 ? Store.bytes(care.developer) : nil
        case .apps:
            let n = care.allUpdates
            return n > 0 ? "\(n)" : nil
        case .performance: return care.startup.isEmpty ? nil : "\(care.startup.count)"
        case .protection: return care.untrusted.isEmpty ? nil : "\(care.untrusted.count)"
        case .spaceLens: return care.space.map { Store.bytes($0.root.size) }
        case .cloud:
            let n = care.cloud?.reduce(0) { $0 + $1.downloaded } ?? 0
            return n > 0 ? Store.bytes(n) : nil
        }
    }
}

private struct SidebarRow: View {
    let compact: Bool
    let title: String
    let symbol: String
    var accent: Color = Theme.accent
    let badge: String?
    let selected: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: selected ? [.white, accent] : [.white, .white.opacity(0.55)],
                                                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: (selected ? accent : .black).opacity(0.28), radius: 3, y: 2)
                    .frame(width: 23)
                if !compact {
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .frame(height: 36)
            .background {
                if selected {
                    GlassSurface(tint: accent.opacity(0.34), radius: 13)
                } else if over {
                    RoundedRectangle(cornerRadius: 13).fill(.white.opacity(0.075))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { over = $0 }
        .help(badge.map { "\(title): \($0)" } ?? title)
    }
}
