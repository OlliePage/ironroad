import CoreGraphics
import Testing
import UIKit
@testable import Ironroad

@Suite("iPhone Skills grid tile layout")
struct PhoneSkillTileLayoutTests {
    /// Tile height the Skills grid gives each row on iPhone 17 Pro (five rows).
    private let iPhone17ProTileHeight: CGFloat = 83

    @Test func iconBoxIsSixteenPercentLargerThanBeforeTheFeedback() {
        let layout = PhoneSkillTile.Layout(height: iPhone17ProTileHeight)
        #expect(abs(layout.icon.width - 58) < 0.01)
        #expect(abs(layout.icon.height - 49 * 1.16) < 0.01)
    }

    @Test func extraIconHeightComesFromSpacingAndPaddingSoTheNameStaysPut() {
        for height: CGFloat in [70, 83, 95] {
            let layout = PhoneSkillTile.Layout(height: height)
            let before = 2 + min(60, max(36, height - 34)) + 7
            #expect(abs(layout.spacing + layout.icon.height + layout.bottomPadding - before) < 0.01)
            #expect(layout.spacing >= 0 && layout.bottomPadding >= 0)
        }
    }

    /// Ollie, 10 Oct 2026: no icon may sit on its progress bar. Skill icons
    /// never draw outside their box (iconScale is capped to the canvas), so a
    /// box bottom above the bar's top edge guarantees a gap for every skill.
    @Test func everyIconSitsClearAboveItsProgressBar() {
        typealias L = PhoneSkillTile.Layout
        for height: CGFloat in [70, 83, 95] {
            let layout = L(height: height)
            let barTop = L.barBottomInset + L.barHeight
            #expect(layout.iconBottomInset - barTop >= 2)
            // Still inside the tile: the icon's top stays below the top padding.
            #expect(layout.iconBottomInset + layout.icon.height <= height - 6)
        }
    }

    @Test func raisingTheIconKeepsItsSixteenPercentSize() {
        let layout = PhoneSkillTile.Layout(height: iPhone17ProTileHeight)
        #expect(layout.iconBottomInset > layout.bottomPadding)
        #expect(abs(layout.icon.height - 49 * 1.16) < 0.01)
    }

    /// The app keeps the corners and repeats what lies between them: three
    /// turns of the twist, six points each.
    @Test func theBorderOfAWholeDiaryIsInTheApp() throws {
        let picture = try #require(UIImage(named: "SkillGridBorder"))
        let side = 2 * SkillGridBorder.corner + 18
        #expect(picture.size == CGSize(width: side, height: side))
    }
}
