import Foundation
import Testing
@testable import FitnessXPCore

@Suite("Equipment and workout drops")
struct EquipmentTests {
    @Test("The Ironbound Barbell has one exact, scoped effect")
    func catalogueDefinition() throws {
        let item = EquipmentCatalog.ironboundBarbell

        #expect(item.id == .ironboundBarbell)
        #expect(item.slot == .weapon)
        #expect(item.rarity == .common)
        let boost = try #require(item.xpBoosts.first)
        #expect(boost.skill == .chest)
        #expect(boost.exerciseTag == "barbell")
        #expect(boost.multiplierNumerator == 105)
        #expect(boost.multiplierDenominator == 100)
    }

    @Test("Drop chance scales with base XP and caps at twenty-five percent")
    func dropChance() {
        #expect(WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 0) == 0)
        #expect(WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 500) == 0.1)
        #expect(WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 1_250) == 0.25)
        #expect(WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 20_000) == 0.25)
        #expect(WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: .nan) == 0)
    }

    @Test("A boundary roll drops once and an owned unique weapon never rerolls")
    func uniqueDrop() {
        let date = Date(timeIntervalSince1970: 1_000)
        let won = WorkoutDropTable.roll(
            baseWorkoutXP: 500,
            unitRoll: 0.099_999,
            ownedItemIDs: [],
            acquiredAt: date
        )
        let boundary = WorkoutDropTable.roll(
            baseWorkoutXP: 500,
            unitRoll: 0.1,
            ownedItemIDs: [],
            acquiredAt: date
        )
        let duplicate = WorkoutDropTable.roll(
            baseWorkoutXP: 500,
            unitRoll: 0,
            ownedItemIDs: [.ironboundBarbell],
            acquiredAt: date
        )

        #expect(won?.itemID == .ironboundBarbell)
        #expect(won?.chance == 0.1)
        #expect(boundary == nil)
        #expect(duplicate == nil)
    }

    @Test("The weapon boosts only chest XP on explicitly tagged exercises")
    func scopedModifier() throws {
        let result = LiftingXP.Result(
            xpBySkill: [.chest: 100, .triceps: 40],
            rollingBestsByExerciseID: [:],
            setResults: [
                .init(
                    exerciseID: "barbell-bench",
                    setIndex: 0,
                    xpBySkill: [.chest: 60, .triceps: 20],
                    isScored: true,
                    message: nil
                ),
                .init(
                    exerciseID: "dumbbell-bench",
                    setIndex: 0,
                    xpBySkill: [.chest: 40, .triceps: 20],
                    isScored: true,
                    message: nil
                )
            ]
        )

        let modified = EquipmentXPModifier.applying(
            equippedItemIDs: [.ironboundBarbell],
            taggedExerciseIDs: ["barbell": ["barbell-bench"]],
            to: result
        )

        #expect(modified.xpBySkill[.chest] == 103)
        #expect(modified.xpBySkill[.triceps] == 40)
        #expect(modified.setResults[0].xpBySkill[.chest] == 63)
        #expect(modified.setResults[0].xpBySkill[.triceps] == 20)
        #expect(modified.setResults[1] == result.setResults[1])
    }

    @Test("Equipped catalogue effects use the existing forward-compatible payload")
    func activeEffect() throws {
        let effect = try #require(EquipmentCatalog.activeEffects(
            for: .chest,
            equippedItemIDs: [.ironboundBarbell]
        ).first)

        #expect(effect.title == "Ironbound Barbell")
        #expect(effect.detail == "+5% Chest XP from barbell exercises")
        #expect(effect.sourceKind == "equipment")
        #expect(EquipmentCatalog.activeEffects(
            for: .back,
            equippedItemIDs: [.ironboundBarbell]
        ).isEmpty)
    }

    @Test("Unequip encodes explicit null while a missing itemID is rejected")
    func explicitUnequipWireShape() throws {
        let encoded = try JSONEncoder().encode(EquipmentSlotUpdateRequest(itemID: nil))
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(Set(object.keys) == ["itemID"])
        #expect(object["itemID"] is NSNull)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                EquipmentSlotUpdateRequest.self,
                from: Data("{}".utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                EquipmentSlotUpdateRequest.self,
                from: Data("{\"itemId\":null}".utf8)
            )
        }
    }
}
