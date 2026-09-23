import Foundation
import IronroadCore
import Testing

private final class ScriptedRolls: @unchecked Sendable {
    private var values: [Double]
    private(set) var drawn = 0
    init(_ values: [Double]) { self.values = values }
    func next() -> Double { drawn += 1; return values.isEmpty ? 0.999 : values.removeFirst() }
}

@Suite("Session reward draws")
struct SessionRewardDrawsTests {
    private let at = Date(timeIntervalSince1970: 1_000)

    @Test("Equipment first, then one pet per skill with base XP in Stats order, then nine table rolls")
    func drawOrder() {
        let script: [Double] = [0.01, 0.2, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.001]
        let rolls = ScriptedRolls(script)
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900], ownedItemIDs: [],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 12)
        #expect(draws.baseWorkoutXP == 1_200)
        #expect(draws.equipmentDrop == WorkoutDropTable.roll(baseWorkoutXP: 1_200, unitRoll: 0.01,
                                                             ownedItemIDs: [], acquiredAt: at))
        #expect(draws.petRolls == [.chest: 0.2, .triceps: 0.3])
        #expect(draws.unitRolls == Array(script[3...]))
        #expect(draws.sessionDrops == SessionDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: Array(script[3..<11])))
        #expect(draws.clueScrollChance == ClueScrollRules.default.chance(baseWorkoutXP: 1_200))
        #expect(draws.clueScrollRoll == (0.001 < draws.clueScrollChance ? 0.001 : nil))
    }

    @Test("A skill without base XP draws no pet, and an owned item never drops")
    func ownedAndUntrained() {
        let rolls = ScriptedRolls([0.0])
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.prayer: 0], ownedItemIDs: [.ironboundBarbell],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 10)
        #expect(draws.equipmentDrop == nil && draws.petRolls.isEmpty && draws.sessionDrops.isEmpty)
        #expect(draws.clueScrollRoll == nil)
    }
}
