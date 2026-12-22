import Foundation
import Testing
@testable import IronroadCore

@Suite("Equipped catalogue boost summary")
struct EquipmentBoostSummaryTests {
    @Test func everyEquippedEffectHasAQualifiedRow() {
        for item in EquipmentCatalog.all {
            let rows = EquipmentBoostSummary.rows(equippedItems: [item])
            #expect(rows.count == item.xpBoosts.count)
            for (row, boost) in zip(rows, item.xpBoosts) {
                #expect(row.skill == boost.skill)
                #expect(row.text.contains("+5%"))
                #expect(row.text.contains(boost.exerciseTag))
                #expect(!row.text.contains("—"))
            }
        }
    }

    @Test func emptyLoadoutHasNoBoosts() {
        #expect(EquipmentBoostSummary.rows(equippedItems: []).isEmpty)
    }

    @Test func aWornOutfitHasOneRowOfItsOwn() {
        let rows = EquipmentBoostSummary.rows(equippedItems: [EquipmentCatalog.ironboundBarbell], liftingXPMultiplier: 1.5)
        #expect(rows.map(\.text) == ["Lifting outfit +50% XP on every lift", "Chest +5% on barbell lifts"])
        #expect(rows.first?.skill == nil)
        // Nothing on, and a server that does not count outfits.
        #expect(EquipmentBoostSummary.rows(equippedItems: [], liftingXPMultiplier: 1).isEmpty)
        #expect(EquipmentBoostSummary.rows(equippedItems: [], liftingXPMultiplier: nil).isEmpty)
    }

    @Test("An opened chest says what an outfit piece adds and asks for, and nothing about anything else")
    func chestLine() {
        #expect(EquipmentBoostSummary.chestLine("ironbound_headguard")
            == "Ironbound Headguard: +20% XP from every lift. Requires any lifting skill at level 20 to equip.")
        // Anyone can wear a level 1 piece, so there is no level to name.
        #expect(EquipmentBoostSummary.chestLine("leather_hood") == "Leather Hood: +8% XP from every lift.")
        for id: ItemID in ["wood_axe", "lamp_lesser", "bonus_xp_potion", "not_in_this_app"] {
            #expect(EquipmentBoostSummary.chestLine(id) == nil, "\(id.rawValue)")
        }
    }

    @Test func multipleEffectsAndRestrictionsAreNotCollapsed() {
        let item = EquipmentItemDefinition(id: .ironboundBarbell, name: "Test", lore: "", slot: .weapon,
            rarity: .common, assetName: "", xpBoosts: [
                .init(skill: .chest, exerciseTag: "barbell", multiplierNumerator: 105, multiplierDenominator: 100),
                .init(skill: .chest, exerciseTag: "dumbbell", multiplierNumerator: 110, multiplierDenominator: 100),
                .init(skill: .back, exerciseTag: "cable", multiplierNumerator: 103, multiplierDenominator: 100)
            ])
        #expect(EquipmentBoostSummary.rows(equippedItems: [item]).map(\.text)
            == ["Chest +5% on barbell lifts", "Chest +10% on dumbbell lifts", "Back +3% on cable lifts"])
    }
}
