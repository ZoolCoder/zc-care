import Foundation

/// AppKit screen coordinates. Pick the dashboard position once, before any
/// detail is selected. Never reserve a transparent, clickable inspector area.
public struct MenuPlacement: Equatable, Sendable {
    public let dashboard: CGRect
    public let inspector: CGRect?

    public init(visibleFrame: CGRect, anchor: CGPoint) {
        let safe = visibleFrame.insetBy(dx: 8, dy: 6)
        let width = min(430, safe.width)
        let top = min(safe.maxY, max(safe.minY + min(650, safe.height), anchor.y))
        let height = min(650, top - safe.minY)
        let x = min(max((anchor.x - width / 2).rounded(), safe.minX), safe.maxX - width)
        dashboard = CGRect(x: x, y: top - height, width: width, height: height)
        let step = width + 8
        // Only use a side that can accommodate the full inspector. On a
        // centered status item, even a wide screen can have too little room.
        let offset: CGFloat = dashboard.midX < safe.midX ? step : -step
        let candidate = dashboard.offsetBy(dx: offset, dy: 0)
        inspector = safe.contains(candidate) ? candidate : nil
    }

    public func inspectorFrame(height: CGFloat) -> CGRect? {
        guard let frame = inspector else { return nil }
        let h = min(frame.height, max(1, height.rounded(.up)))
        return CGRect(x: frame.minX, y: frame.maxY - h, width: frame.width, height: h)
    }
}
