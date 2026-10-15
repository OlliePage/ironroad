import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp ritual stage")
struct LampRitualStageTests {
    @Test("The lamp and the XP row stay at the height the reveal put them")
    func lampAndXPDoNotMoveVertically() {
        #expect(LampRitualStage.reveal.lamp == LampRitualStage.result.lamp)
        #expect(LampRitualStage.reveal.xp.centre.y == LampRitualStage.result.xp.centre.y)
        #expect(LampRitualStage.result.card.centre.y == LampRitualStage.result.xp.centre.y)
    }

    @Test("The settled skill card sits left of the XP and below the lamp, inside the screen")
    func settledCardIsBesideTheXP() {
        let result = LampRitualStage.result
        #expect(result.card.right < result.xp.left)
        #expect(result.card.top > result.lamp.bottom)
        #expect(result.xp.top > result.lamp.bottom)
        #expect(result.card.left >= 0)
        #expect(result.xp.right <= LampRitualStage.canvasWidth)
    }

    @Test("The reveal card starts below the XP and ends as the smaller settled card")
    func cardShrinks() {
        let reveal = LampRitualStage.reveal.card
        let settled = LampRitualStage.result.card
        #expect(reveal.top > LampRitualStage.reveal.xp.bottom)
        #expect(settled.width < reveal.width && settled.height < reveal.height)
    }

    @Test("The light runs about three seconds, counts for most of it, and a settle follows")
    func timing() {
        #expect(LampRitualStage.countUp < LampRitualStage.lightDuration)
        #expect(LampRitualStage.lightDuration >= 2.9 && LampRitualStage.lightDuration <= 3.1)
        #expect(LampRitualStage.settle > 0 && LampRitualStage.settle <= 0.7)
    }
}
