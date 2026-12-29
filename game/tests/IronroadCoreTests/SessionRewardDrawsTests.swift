import Foundation
@testable import IronroadCore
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
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next, gearRoll: { _ in 0.5 })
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
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next, gearRoll: { _ in 0.5 })
        #expect(rolls.drawn == 11)
        #expect(draws.baseWorkoutXP == 20_000)
        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 20_000, unitRolls: [0.01], acquiredAt: at))
        #expect(draws.equipmentDrops.map(\.itemID) == [.ironboundBarbell])
        #expect(draws.petRolls == [.chest: 0.5])
    }

    private func unit(_ stream: inout SeededStream) -> Double { Double(stream.next() >> 11) / 9_007_199_254_740_992 }

    private func itemRoll(_ id: ItemID) -> Double {
        var stream = SeededStream(seed: 5, name: "gear:\(id.rawValue)")
        return unit(&stream)
    }

    @Test("Gear rolls take no value from the shared sequence, so every earlier field is what the same rolls always gave")
    func gearRollsDoNotMoveEarlierFields() {
        var stream = SeededStream(seed: 11, name: "session-reward-draws")
        var drawn = 0
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900],
            occurredAt: at, clueScrollRules: .default, dropRoll: { drawn += 1; return unit(&stream) },
            gearRoll: itemRoll)

        var replay = SeededStream(seed: 11, name: "session-reward-draws")
        let equipment = (0..<EquipmentDropTable.default.entries.count).map { _ in unit(&replay) }
        let chestPet = unit(&replay)
        let tricepsPet = unit(&replay)
        let tableRolls = (0..<(SessionDropTable.default.entries.count + 2)).map { _ in unit(&replay) }

        #expect(drawn == equipment.count + 2 + tableRolls.count)
        #expect(draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: equipment, acquiredAt: at))
        #expect(draws.petRolls == [.chest: chestPet, .triceps: tricepsPet])
        #expect(draws.unitRolls == tableRolls)
        #expect(draws.unitRolls.count == 9)
        #expect(draws.sessionDrops == SessionDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: Array(tableRolls[0..<8])))
        let clueChance = ClueScrollRules.default.chance(baseWorkoutXP: 1_200)
        #expect(draws.clueScrollRoll == (tableRolls[8] < clueChance ? tableRolls[8] : nil))
        #expect(draws.gearRolls == GearDropTable.builtIn.roll(
            baseWorkoutXP: 1_200, unitRolls: GearDropTable.builtIn.entries.map { itemRoll($0.itemID) }))
    }

    @Test("Switching mixing on adds the ingredients' own rolls and moves nothing else")
    func mixingAddsOnlyTheIngredients() {
        func run(_ mixingEnabled: Bool) -> SessionRewardDraws {
            var stream = SeededStream(seed: 11, name: "session-reward-draws")
            return SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900],
                occurredAt: at, clueScrollRules: .default, mixingEnabled: mixingEnabled,
                dropRoll: { unit(&stream) }, gearRoll: itemRoll)
        }
        let (off, on) = (run(false), run(true))
        #expect(on.equipmentDrops == off.equipmentDrops)
        #expect(on.petRolls == off.petRolls)
        #expect(on.unitRolls == off.unitRolls)
        #expect(on.sessionDrops == off.sessionDrops)
        #expect(on.clueScrollRoll == off.clueScrollRoll)
        let ingredients: Set<ItemID> = ["whey_shake", "whey_lump", "creatine_salts"]
        #expect(off.gearRolls.map(\.itemID) == GearDropTable.builtIn.entries.map(\.itemID))
        #expect(on.gearRolls.filter { !ingredients.contains($0.itemID) } == off.gearRolls)
        #expect(Set(on.gearRolls.map(\.itemID)).subtracting(off.gearRolls.map(\.itemID)) == ingredients)
        for gear in on.gearRolls { #expect(gear.roll == itemRoll(gear.itemID)) }
    }

    @Test("A session of its own kind adds the Prayer or Endurance gear's rolls and moves nothing else")
    func skillGearAddsOnlyItsOwnRolls() {
        func run(_ base: [Skill: Double], _ activity: ActivityType? = nil, mixing: Bool = false) -> SessionRewardDraws {
            var stream = SeededStream(seed: 11, name: "session-reward-draws")
            return SessionRewardDraws.draw(baseXPBySkill: base, activity: activity, occurredAt: at, clueScrollRules: .default,
                                           mixingEnabled: mixing, dropRoll: { unit(&stream) }, gearRoll: itemRoll)
        }
        let everyWorkout = GearDropTable.builtIn.entries.map(\.itemID)
        func added(_ draws: SessionRewardDraws) -> Set<ItemID> { Set(draws.gearRolls.map(\.itemID)).subtracting(everyWorkout) }
        let lift = run([.chest: 900]), sitting = run([.prayer: 900]), swim = run([.endurance: 900], .swimming)
        #expect(lift.gearRolls.map(\.itemID) == everyWorkout)
        #expect(added(sitting).count == 11 && added(sitting).contains("abbey_robe") && !added(sitting).contains("tidewalker_coat"))
        #expect(added(swim).count == 11 && added(swim).contains("night_divers_goggles"))
        #expect(added(run([.endurance: 900], .running)) == added(swim).subtracting(["night_divers_goggles"]))
        // A lift that happens to hold a run is a workout, and its lifts find no running gear.
        #expect(added(run([.chest: 900], nil, mixing: true)) == ["whey_shake", "whey_lump", "creatine_salts"])
        for draws in [sitting, swim] {
            #expect(draws.equipmentDrops == lift.equipmentDrops && draws.unitRolls == lift.unitRolls)
            #expect(draws.sessionDrops == lift.sessionDrops && draws.clueScrollRoll == lift.clueScrollRoll)
            #expect(draws.gearRolls.filter { everyWorkout.contains($0.itemID) } == lift.gearRolls)
            #expect(draws.gearRolls.map(\.itemID.rawValue) == draws.gearRolls.map(\.itemID.rawValue).sorted())
            for gear in draws.gearRolls { #expect(gear.roll == itemRoll(gear.itemID)) }
        }
    }

    @Test("A day's second sitting draws for what the first left, and a replay judges its saved rolls the same")
    func laterSitting() {
        let short = 5 * 136.0, long = 10 * 136.0
        #expect(PrayerCredit.undrawnShare(ofSittingXP: long, afterDrawing: 0) == 1)
        #expect(PrayerCredit.undrawnShare(ofSittingXP: short, afterDrawing: long) == 0)
        let share = PrayerCredit.undrawnShare(ofSittingXP: short, afterDrawing: short)
        #expect(abs(short * share - (1_250 - short)) < 1e-9, "the day stops growing at a full-size session")

        let lamp: ItemID = "lamp_lesser"
        func finds(_ roll: Double, share: Double) -> SessionRewardDraws {
            SessionRewardDraws.draw(baseXPBySkill: [.prayer: short], share: share, occurredAt: at, clueScrollRules: .default,
                                    dropRoll: { roll }, gearRoll: { _ in roll })
        }
        // 680 XP of 6,250 alone, 570 of 6,250 after another 680.
        for (roll, alone, later) in [(0.09, true, true), (0.10, true, false), (0.11, false, false)] {
            #expect(finds(roll, share: 1).sessionDrops.contains { $0.itemID == lamp } == alone, "\(roll) alone")
            let second = finds(roll, share: share)
            #expect(second.sessionDrops.contains { $0.itemID == lamp } == later, "\(roll) later")
            #expect(second.unitRolls[7] == roll, "which fragment it is decides no chance")
            #expect(SessionDropTable.default.roll(baseWorkoutXP: short, unitRolls: Array(second.unitRolls[0..<8])) == second.sessionDrops)
        }
        let nothingLeft = finds(0, share: 0)
        #expect(nothingLeft.sessionDrops.isEmpty && nothingLeft.clueScrollRoll == nil && !nothingLeft.gearRolls.contains(where: \.won))
        #expect(nothingLeft.petRolls == [.prayer: 0], "a pet goes by all the XP the skill has had")
    }

    @Test("Adding, removing or reordering a gear entry moves no other field and no other item's roll")
    func gearTableChangesMoveNothingElse() {
        func run(_ table: GearDropTable) -> SessionRewardDraws {
            var stream = SeededStream(seed: 11, name: "session-reward-draws")
            return SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900],
                occurredAt: at, clueScrollRules: .default, dropRoll: { unit(&stream) },
                gearTable: table, gearRoll: itemRoll)
        }
        let a = GearDropEntry(itemID: "a_item", oneIn: 100)
        let c = GearDropEntry(itemID: "c_item", oneIn: 300)
        let empty = run(GearDropTable(entries: []))
        let two = run(GearDropTable(entries: [c, a]))
        let three = run(GearDropTable(entries: [c, GearDropEntry(itemID: "b_item", oneIn: 200), a]))

        for other in [two, three] {
            #expect(other.equipmentDrops == empty.equipmentDrops)
            #expect(other.petRolls == empty.petRolls)
            #expect(other.unitRolls == empty.unitRolls)
            #expect(other.sessionDrops == empty.sessionDrops)
            #expect(other.clueScrollRoll == empty.clueScrollRoll)
        }
        #expect(empty.gearRolls.isEmpty)
        #expect(two.gearRolls.map(\.itemID.rawValue) == ["a_item", "c_item"])
        #expect(three.gearRolls.map(\.itemID.rawValue) == ["a_item", "b_item", "c_item"])
        #expect(three.gearRolls.filter { $0.itemID != "b_item" } == two.gearRolls)
        #expect(two.gearRolls[0].roll == itemRoll("a_item"))
    }
}
