import Foundation
import Testing
@testable import ZCCareCore

struct MenuPlacementTests {
    @Test func statusItemStaysOverDashboard() throws {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let layout = MenuPlacement(visibleFrame: screen, anchor: CGPoint(x: 1106, y: 949))
        let full = try #require(layout.inspector)
        #expect(layout.dashboard.midX == 1106)
        #expect(full.maxX + 8 == layout.dashboard.minX)
        let cases: [(CGFloat, CGFloat)] = [(240.5, 241), (650, 650), (790, 650)]
        for (h, expected) in cases {
            let detail = try #require(layout.inspectorFrame(height: h))
            #expect(detail.maxY == layout.dashboard.maxY)
            #expect(detail.height == expected)
            #expect(detail.minX == full.minX)
        }
    }

    @Test func leftAndRightEdgesOnSecondaryScreen() throws {
        let screen = CGRect(x: -1440, y: -310, width: 1440, height: 850)
        for x in [-1439, -1] {
            let layout = MenuPlacement(visibleFrame: screen, anchor: CGPoint(x: x, y: 535))
            let side = try #require(layout.inspector)
            #expect(screen.contains(side) && screen.contains(layout.dashboard))
            #expect((side.minX > layout.dashboard.maxX) == (x == -1439))
            #expect(!side.intersects(layout.dashboard))
        }
    }

    @Test func useInlineDetailsWhenNeitherSideFits() {
        for width in [380, 876, 1024] {
            let screen = CGRect(x: 0, y: 0, width: width, height: 585)
            let layout = MenuPlacement(visibleFrame: screen, anchor: CGPoint(x: width / 2, y: 580))
            #expect(layout.inspector == nil)
            #expect(screen.contains(layout.dashboard))
            #expect(layout.dashboard.height == 573)
        }
    }

    @Test func exactFitBesideDashboard() {
        let screen = CGRect(x: 0, y: 0, width: 884, height: 800)
        let layout = MenuPlacement(visibleFrame: screen, anchor: CGPoint(x: 850, y: 790))
        #expect(layout.inspector?.minX == 8)
        #expect(layout.dashboard.maxX == 876)
    }
}
