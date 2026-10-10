import CoreGraphics
import Testing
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
}
