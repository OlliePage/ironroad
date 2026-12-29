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

    @Test("The Barbell's chance follows Ollie's curve: 15% at 20k, 17.5% at 30k, 20% from 40k")
    func barbellCurve() {
        let table = EquipmentDropTable.default
        func chance(_ xp: Double) -> Double { table.chance(for: .ironboundBarbell, baseWorkoutXP: xp) }
        #expect(chance(0) == 0)
        #expect(chance(-5) == 0)
        #expect(chance(.nan) == 0)
        #expect(abs(chance(5_000) - 0.0375) < 1e-12)
        #expect(abs(chance(20_000) - 0.15) < 1e-12)
        #expect(abs(chance(26_032) - 0.16508) < 1e-12)
        #expect(abs(chance(30_000) - 0.175) < 1e-12)
        #expect(abs(chance(40_000) - 0.20) < 1e-12)
        #expect(abs(chance(80_000) - 0.20) < 1e-12)
    }

    @Test("Every table curve rises through increasing XP to a chance at most 1")
    func curvesAreWellFormed() {
        for entry in EquipmentDropTable.default.entries {
            let xs = entry.curve.map(\.baseWorkoutXP), ps = entry.curve.map(\.chance)
            #expect(!entry.curve.isEmpty)
            #expect(zip(xs, xs.dropFirst()).allSatisfy { $0 < $1 } && xs.first! > 0)
            #expect(zip(ps, ps.dropFirst()).allSatisfy { $0 <= $1 } && ps.allSatisfy { $0 > 0 && $0 <= 1 })
        }
    }

    @Test("Owning an item never stops it dropping again")
    func repeatsAllowed() {
        // The table has no notion of ownership at all: same inputs, same win.
        // 20,000 base XP puts the Barbell's chance at 0.15, comfortably above the 0.01 roll.
        let at = Date(timeIntervalSince1970: 1_788_000_000)
        let first = EquipmentDropTable.default.roll(baseWorkoutXP: 20_000, unitRolls: [0.01], acquiredAt: at)
        let second = EquipmentDropTable.default.roll(baseWorkoutXP: 20_000, unitRolls: [0.01], acquiredAt: at)
        #expect(first.map(\.itemID) == [.ironboundBarbell])
        #expect(second == first)
    }

    @Test("Every row rolls independently and several can win on one workout")
    func independentRows() {
        // A single curve point at (1_000, 0.5) reproduces the old
        // `min(maximumChance, xp / baseXPPerUnitChance)` shape exactly:
        // linear from (0, 0) to (1_000, 0.5), flat beyond it.
        let table = EquipmentDropTable(entries: [
            EquipmentDropEntry(itemID: .ironboundBarbell, curve: [.init(baseWorkoutXP: 1_000, chance: 0.5)]),
            EquipmentDropEntry(itemID: .ironboundBarbell, curve: [.init(baseWorkoutXP: 1_000, chance: 0.5)])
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

    @Test("A worn outfit shows on lifting skills only, beside the Barbell")
    func outfitEffect() throws {
        let effects = EquipmentCatalog.activeEffects(for: .chest, equippedItemIDs: [.ironboundBarbell], liftingXPMultiplier: 1.5)
        #expect(effects.map(\.title) == ["Ironbound Barbell", "Lifting outfit"])
        #expect(effects.last?.detail == "+50% Chest XP from every lift")
        #expect(effects.last?.sourceKind == "equipment")
        #expect(Set(effects.map(\.id)).count == 2)
        for (skill, multiplier) in [(Skill.endurance, 1.5), (.prayer, 1.5), (.chest, 1), (.chest, nil)] {
            #expect(EquipmentCatalog.activeEffects(for: skill, equippedItemIDs: [], liftingXPMultiplier: multiplier).isEmpty)
        }
    }

    @Test("A better barbell shows on the page of each skill it raises, and on no other")
    func barbellEffect() throws {
        func effects(_ skill: Skill, _ barbell: ItemID) -> [SkillActiveEffectPayload] {
            EquipmentCatalog.activeEffects(for: skill, equippedItemIDs: [], barbell: barbell)
        }
        let quads = try #require(effects(.quads, "blued_steel_barbell").first)
        #expect(quads.title == "Blued-Steel Barbell" && quads.detail == "+10% Quads XP from barbell lifts")
        #expect(quads.sourceKind == "equipment")
        #expect(effects(.back, "blued_steel_barbell").isEmpty && effects(.back, "star_iron_barbell").count == 1)
        for skill in Skill.allCases {
            #expect(effects(skill, "lodestone_barbell").count == (skill.isLifting ? 1 : 0), "\(skill.rawValue)")
        }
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
