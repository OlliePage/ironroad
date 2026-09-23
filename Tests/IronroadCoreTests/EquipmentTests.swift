import Foundation
import Testing
@testable import IronroadCore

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

    @Test("The Barbell row keeps the released odds shape")
    func barbellChance() {
        let table = EquipmentDropTable.default
        #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 0) == 0)
        #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 500) == 0.1)
        #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 1_250) == 0.25)
        #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 20_000) == 0.25)
        #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: .nan) == 0)
    }

    @Test("Owning an item never stops it dropping again")
    func repeatsAllowed() {
        // The table has no notion of ownership at all: same inputs, same win.
        let at = Date(timeIntervalSince1970: 1_788_000_000)
        let first = EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [0.01], acquiredAt: at)
        let second = EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [0.01], acquiredAt: at)
        #expect(first.map(\.itemID) == [.ironboundBarbell])
        #expect(second == first)
    }

    @Test("Every row rolls independently and several can win on one workout")
    func independentRows() {
        let table = EquipmentDropTable(entries: [
            EquipmentDropEntry(itemID: .ironboundBarbell, maximumChance: 0.5, baseXPPerUnitChance: 1_000),
            EquipmentDropEntry(itemID: .ironboundBarbell, maximumChance: 0.5, baseXPPerUnitChance: 1_000)
        ])
        let at = Date(timeIntervalSince1970: 1_788_000_000)
        #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.1, 0.2], acquiredAt: at).count == 2)
        #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.1, 0.9], acquiredAt: at).count == 1)
        #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.9, 0.9], acquiredAt: at).isEmpty)
    }

    @Test("A malformed roll array wins nothing rather than trapping")
    func malformedRolls() {
        let at = Date(timeIntervalSince1970: 1_788_000_000)
        #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [], acquiredAt: at).isEmpty)
        #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [1.0], acquiredAt: at).isEmpty)
        #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [.nan], acquiredAt: at).isEmpty)
    }

    @Test("A copy is named by its item and the workout that found it")
    func copyIdentity() {
        let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        #expect(owned.copyID == "ironbound_barbell@w-1")
        #expect(owned.id == owned.copyID)
    }

    @Test("An update body may name a copy, and an old item-only body still decodes")
    func updateRequestCompatibility() throws {
        let legacy = try JSONDecoder().decode(EquipmentSlotUpdateRequest.self, from: Data(#"{"itemID":"ironbound_barbell"}"#.utf8))
        #expect(legacy.itemID == .ironboundBarbell && legacy.copyID == nil)
        let named = try JSONDecoder().decode(EquipmentSlotUpdateRequest.self,
            from: Data(#"{"itemID":"ironbound_barbell","copyID":"ironbound_barbell@w-1"}"#.utf8))
        #expect(named.copyID == "ironbound_barbell@w-1")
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
