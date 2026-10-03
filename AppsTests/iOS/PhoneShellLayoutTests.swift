@testable import Ironroad
import IronroadCore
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

/// App audit F39: receipt tiles shrank and truncated skill names to fit the
/// XP beside them. `TileLabel` puts the name above the value; these check
/// that both then fit the narrowest tile's text column whole.
@Suite("Receipt tile label fits")
@MainActor
struct TileLabelFitTests {
    @Test("Every skill name fits the narrowest tile on one line, unshrunk")
    func everySkillNameFits() {
        let font = UIFont.systemFont(ofSize: TileLabelMetrics.nameFontSize, weight: .heavy)
        for skill in Skill.allCases {
            let name = skill.displayName.uppercased() as NSString
            let width = name.size(withAttributes: [.font: font, .kern: TileLabelMetrics.nameTracking]).width
            #expect(width <= TileLabelMetrics.minimumTextWidth,
                    "\(name) needs \(width)pt of \(TileLabelMetrics.minimumTextWidth)pt")
        }
    }

    @Test("A six-figure award fits under the name at default and large text")
    func sixFigureAwardFits() throws {
        for size in [DynamicTypeSize.large, .xxxLarge] {
            let renderer = ImageRenderer(content: XPAmount(xp: 227_016.8, size: .tile)
                .environment(\.dynamicTypeSize, size))
            renderer.scale = 1
            let image = try #require(renderer.uiImage)
            #expect(image.size.width <= TileLabelMetrics.minimumTextWidth,
                    "+227,017 needs \(image.size.width)pt at \(size)")
        }
    }
}
