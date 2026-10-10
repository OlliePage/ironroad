import Foundation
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

    @Test("Headline total and Log badge equal the sum of the tiles on a boosted Full body workout")
    func totalsIncludeTheBonusOnce() {
        let earned: [WorkoutXPAttributionPayload] = [
            .init(skill: .back, xp: 156), .init(skill: .chest, xp: 83), .init(skill: .quads, xp: 96)
        ]
        let bonus: [WorkoutXPAttributionPayload] = [.init(skill: .back, xp: 29)]
        let tileSum = WorkoutSkillTileFigure.figures(attributions: earned, bonus: bonus).reduce(0) { $0 + $1.attribution.xp }
        let earnedTotal = earned.reduce(0) { $0 + $1.xp }
        #expect(tileSum == 364)
        #expect(earnedTotal + WorkoutSkillTileFigure.bonusXP(attributions: earned, bonus: bonus) == tileSum)
        // A hero card that also folds in 701 of activity credit: 1,065 against tiles of 1,065.
        let withActivity = earned + [.init(skill: .conditioning, xp: 701)]
        let heroTotal = withActivity.reduce(0) { $0 + $1.xp } + WorkoutSkillTileFigure.bonusXP(attributions: withActivity, bonus: bonus)
        #expect(heroTotal == 1_065)
    }

    @Test("No bonus, a zero bonus, or a bonus without a tile adds nothing to the total")
    func noBonusAddsNothing() {
        for bonus in [nil, [], [WorkoutXPAttributionPayload(skill: .back, xp: 0)], [.init(skill: .glutes, xp: 9)]] as [[WorkoutXPAttributionPayload]?] {
            #expect(WorkoutSkillTileFigure.bonusXP(attributions: [.init(skill: .back, xp: 156)], bonus: bonus) == 0)
        }
    }

    @Test("A workout summary's shown total includes the bonus once; without a bonus it is the earned total")
    func summaryTotalIncludesBonus() {
        func summary(bonus: [WorkoutXPAttributionPayload]?) -> WorkoutSummaryPayload {
            WorkoutSummaryPayload(
                id: "w", title: "Full body", startedAt: nil, endedAt: Date(timeIntervalSince1970: 0), exerciseCount: 3,
                attributions: [.init(skill: .back, xp: 156), .init(skill: .chest, xp: 83), .init(skill: .quads, xp: 96)],
                detailsAvailable: true, bonusAttributions: bonus)
        }
        #expect(summary(bonus: [.init(skill: .back, xp: 29)]).totalXPIncludingMuscleMemory == 364)
        #expect(summary(bonus: [.init(skill: .back, xp: 29)]).totalXP == 335)
        #expect(summary(bonus: nil).totalXPIncludingMuscleMemory == 335)
    }
}
