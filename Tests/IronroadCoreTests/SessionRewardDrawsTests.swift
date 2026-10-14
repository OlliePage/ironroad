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
        #expect(rolls.drawn == 12 + GearDropTable.builtIn.entries.count)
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
        #expect(rolls.drawn == 11 + GearDropTable.builtIn.entries.count)
        #expect(draws.baseWorkoutXP == 20_000)
        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 20_000, unitRolls: [0.01], acquiredAt: at))
        #expect(draws.equipmentDrops.map(\.itemID) == [.ironboundBarbell])
        #expect(draws.petRolls == [.chest: 0.5])
    }

    @Test("Gear rolls come last and leave every earlier field exactly as the same rolls gave before")
    func gearRollsDoNotMoveEarlierFields() {
        func unit(_ stream: inout SeededStream) -> Double { Double(stream.next() >> 11) / 9_007_199_254_740_992 }
        var stream = SeededStream(seed: 11, name: "session-reward-draws")
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900],
            occurredAt: at, clueScrollRules: .default, dropRoll: { unit(&stream) })

        var replay = SeededStream(seed: 11, name: "session-reward-draws")
        let equipment = (0..<EquipmentDropTable.default.entries.count).map { _ in unit(&replay) }
        let chestPet = unit(&replay)
        let tricepsPet = unit(&replay)
        let tableRolls = (0..<(SessionDropTable.default.entries.count + 2)).map { _ in unit(&replay) }
        let gear = (0..<GearDropTable.builtIn.entries.count).map { _ in unit(&replay) }

        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: equipment, acquiredAt: at))
        #expect(draws.petRolls == [.chest: chestPet, .triceps: tricepsPet])
        #expect(draws.unitRolls == tableRolls)
        #expect(draws.unitRolls.count == 9)
        #expect(draws.sessionDrops == SessionDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: Array(tableRolls[0..<8])))
        let clueChance = ClueScrollRules.default.chance(baseWorkoutXP: 1_200)
        #expect(draws.clueScrollRoll == (tableRolls[8] < clueChance ? tableRolls[8] : nil))
        #expect(draws.gearRolls == GearDropTable.builtIn.roll(baseWorkoutXP: 1_200, unitRolls: gear))
        #expect(draws.gearRolls.count == GearDropTable.builtIn.entries.count)
    }
}
