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
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 12)
        #expect(draws.baseWorkoutXP == 1_200)
        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: [0.01], acquiredAt: at))
        #expect(draws.petRolls == [.chest: 0.2, .triceps: 0.3])
        #expect(draws.unitRolls == Array(script[3...]))
        #expect(draws.sessionDrops == SessionDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: Array(script[3..<11])))
        #expect(draws.clueScrollChance == ClueScrollRules.default.chance(baseWorkoutXP: 1_200))
        #expect(draws.clueScrollRoll == (0.001 < draws.clueScrollChance ? 0.001 : nil))
    }

    @Test("A skill without base XP draws no pet, and the Barbell can still win")
    func untrainedSkillAndRepeatWin() {
        // Previously this scenario passed ownedItemIDs: [.ironboundBarbell] to prove an
        // owned item never drops again. That notion is gone: the table has no ownership
        // concept, so the same winning roll wins here exactly as it would for a first-timer.
        // 20,000 base XP puts the Barbell's chance at 0.15, comfortably above the 0.01 roll.
        let script: [Double] = [0.01, 0.5, 0, 0, 0, 0, 0, 0, 0, 0, 0.001]
        let rolls = ScriptedRolls(script)
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.prayer: 0, .chest: 20_000],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 11)
        #expect(draws.baseWorkoutXP == 20_000)
        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 20_000, unitRolls: [0.01], acquiredAt: at))
        #expect(draws.equipmentDrops.map(\.itemID) == [.ironboundBarbell])
        #expect(draws.petRolls == [.chest: 0.5])
    }
}
