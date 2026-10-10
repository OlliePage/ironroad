import Testing

@testable import IronroadCore

@Suite("Adventure Log skill tile figures")
struct WorkoutSkillTileFiguresTests {
    private let split: [WorkoutXPAttributionPayload] = [
        .init(skill: .quads, xp: 961), .init(skill: .glutes, xp: 1_152), .init(skill: .conditioning, xp: 1_917)
    ]

    @Test("Only the boosted skill is marked, and its figure is earned plus bonus")
    func boostedTileAddsBonusOnce() {
        let figures = WorkoutSkillTileFigure.figures(attributions: split, bonus: [.init(skill: .glutes, xp: 29)])
        #expect(figures.map(\.isMuscleMemoryBoosted) == [false, true, false])
        #expect(figures.map(\.attribution.xp) == [961, 1_181, 1_917])
    }

    @Test("Nil, empty and zero bonuses leave every tile unmarked with unchanged figures")
    func noBonusLeavesTilesAlone() {
        for bonus in [nil, [], [WorkoutXPAttributionPayload(skill: .glutes, xp: 0)]] as [[WorkoutXPAttributionPayload]?] {
            let figures = WorkoutSkillTileFigure.figures(attributions: split, bonus: bonus)
            #expect(figures.allSatisfy { !$0.isMuscleMemoryBoosted })
            #expect(figures.map(\.attribution) == split)
        }
    }

    @Test("A bonus for a skill with no tile is ignored")
    func bonusWithoutTile() {
        let figures = WorkoutSkillTileFigure.figures(attributions: split, bonus: [.init(skill: .chest, xp: 5)])
        #expect(figures.map(\.attribution) == split)
    }
}
