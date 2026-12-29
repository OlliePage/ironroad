import Foundation
import Testing

@testable import IronroadCore

@Suite("The capes given at level 99")
struct SkillCapesTests {
    @Test("Each asks for level 99 in its own skill, and nobody can buy, sell or find one")
    func catalogue() throws {
        for (skill, id) in SkillCapes.all {
            let cape = try #require(ItemCatalog.item(id), "\(id.rawValue)")
            #expect(cape.slot == .cape && cape.requirement == EquipRequirement(skill: skill, level: 99))
            #expect(!cape.soldInShop && KineticsPrices.sell(id) == nil)
            #expect(SkillCapes.cape(for: skill) == id && SkillCapes.skill(of: id) == skill)
        }
        #expect(SkillCapes.itemIDs.count == 3)
        #expect(SkillCapes.cape(for: .biceps) == nil && SkillCapes.skill(of: "tattered_cape") == nil)
        var found: [ItemID] = GearDropTable.builtInWithIngredients.entries.map(\.itemID)
        found += GearDropTable.builtInSkillGear.entries.map(\.itemID)
        found += SpeciesRegistry.all.flatMap(\.drops.entries).map(\.itemID)
        found += GatherTables.all.values.flatMap(\.entries).map(\.itemID)
        found += Array(WildFinds.itemIDs)
        #expect(SkillCapes.itemIDs.isDisjoint(with: found))
    }

    @Test("One is due at 99 today, once, and not at 98 or to somebody who has it")
    func due() {
        #expect(SkillCapes.due(levelsBySkill: [.chest: 98, .prayer: 1], held: []).isEmpty)
        #expect(SkillCapes.due(levelsBySkill: [.chest: 99, .prayer: 99, .back: 99], held: [])
            == ["cape_of_the_iron_bar", "cape_of_the_still_hour"])
        #expect(SkillCapes.due(levelsBySkill: [.chest: 99], held: ["cape_of_the_iron_bar"]).isEmpty)
        #expect(SkillCapes.due(levelsBySkill: [:], held: []).isEmpty)
    }

    @Test("A cape is the last thing next to wear in its skill")
    func nextToWear() {
        #expect(NextWearable.lookup(skill: .prayer, peakLevel: 98)?.items.map(\.id) == ["cape_of_the_still_hour"])
        #expect(NextWearable.lookup(skill: .prayer, peakLevel: 99) == nil)
    }
}
