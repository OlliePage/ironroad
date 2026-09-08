@testable import Ironroad
import SwiftUI
import Testing

@Suite("Connected phone panel")
@MainActor
struct PhoneShellLayoutTests {
    @Test("The outline contains the tab, connecting neck and panel on either rail", arguments: [true, false])
    func joinedOutline(_ top: Bool) {
        let size = CGSize(width: 390, height: 740)
        let tab = CGRect(x: 104, y: top ? 6 : 660, width: 88, height: 68)
        let panel = CGRect(x: 18, y: 87, width: 354, height: 560)
        let shape = PhoneConnectedPanelShape(source: tab, panel: panel, fromTop: top)
        let path = shape.path(in: CGRect(origin: .zero, size: size))
        #expect(path.contains(CGPoint(x: tab.midX, y: tab.midY)))
        #expect(path.contains(CGPoint(x: panel.midX, y: panel.midY)))
        #expect(path.contains(CGPoint(x: tab.midX, y: top ? 80 : 652)))
        #expect(!path.contains(CGPoint(x: 2, y: panel.midY)))
    }

    @Test("The well preserves both rails on different phones and expands for a fight", arguments: [CGSize(width: 375, height: 650), CGSize(width: 402, height: 756)])
    func wellBounds(_ size: CGSize) {
        let normal = PhoneShellOverlayLayout.wellFrame(in: size, inFight: false)
        let fight = PhoneShellOverlayLayout.wellFrame(in: size, inFight: true)
        #expect(normal.maxY <= size.height - PhoneShellOverlayLayout.bottomRailHeight)
        #expect(normal.minY >= PhoneShellOverlayLayout.topRailHeight)
        #expect(fight.minY == 0)
        #expect(fight.height > normal.height)
        #expect(fight.maxY == normal.maxY)
    }

    @Test("The approved parchment is bundled in the iPhone app")
    func bundledMap() {
        #expect(UIImage(named: "WorldMapParchment") != nil)
    }
}
