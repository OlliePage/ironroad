import Foundation
import Testing

@testable import IronroadCore

@Suite("The barbells above the Ironbound one")
struct BarbellsTests {
    @Test("Each is a two-handed weapon in the catalogue, dearer to hold and stronger than the last")
    func catalogue() throws {
        let items = try Barbells.all.map { try #require(ItemCatalog.item($0.itemID), "\($0.itemID.rawValue)") }
        #expect(items.allSatisfy { $0.kind == .weapon && $0.twoHanded && !$0.soldInShop })
        let levels = items.compactMap { $0.requirement?.level }
        #expect(levels == [25, 50, 75])
        #expect(items.compactMap { $0.requirement?.skill } == [.chest, .quads, .back])
        #expect(Barbells.all.map(\.percent) == [10, 20, 35])
        #expect(!Barbells.itemIDs.contains("ironbound_barbell"), "it keeps its own rule")
    }

    @Test("What one raises, in every barbell lift")
    func boosts() {
        let blued = Barbells.boosts(of: "blued_steel_barbell")
        #expect(blued.map(\.skill) == [.chest, .quads])
        #expect(blued.allSatisfy { $0.exerciseTag == "any_barbell" && $0.multiplier == 1.1 })
        #expect(Set(Barbells.boosts(of: "lodestone_barbell").map(\.skill)) == Set(Skill.lifting))
        #expect(Barbells.boosts(of: "wood_axe").isEmpty && Barbells.boosts(of: "ironbound_barbell").isEmpty)
    }

    @Test("A workout's own boosts say which barbell raised it")
    func behind() {
        for id in Barbells.itemIDs { #expect(Barbells.behind(Barbells.boosts(of: id)) == id) }
        let ironbound = EquipmentCatalog.all.flatMap(\.xpBoosts)
        #expect(Barbells.behind(ironbound) == nil && Barbells.behind([]) == nil)
        #expect(Barbells.behind(ironbound + Barbells.boosts(of: "star_iron_barbell")) == "star_iron_barbell")
    }

    /// EP13: gear already earned stays earned, so this is the best-ever level.
    @Test("It counts from the hand alone, and only at the level it asks for")
    func held() {
        let blued: [WornSlot: ItemID] = [.weapon: "blued_steel_barbell"]
        #expect(Barbells.held(worn: blued, levelsBySkill: [.chest: 24, .back: 99]) == nil)
        #expect(Barbells.held(worn: blued, levelsBySkill: [.chest: 25]) == "blued_steel_barbell")
        #expect(Barbells.held(worn: [.weapon: "wood_axe"], levelsBySkill: [.shoulders: 99]) == nil)
        #expect(Barbells.boosts(worn: [:], levelsBySkill: [.chest: 99]).isEmpty)
        #expect(Barbells.boosts(worn: blued, levelsBySkill: [.chest: 25]).count == 2)
    }

    @Test("A lift's XP rises in the skills the barbell names and in no other")
    func modifier() {
        let modifiers = EquipmentXPModifier.modifiers(
            boosts: Barbells.boosts(of: "blued_steel_barbell"),
            taggedExerciseIDs: ["barbell": ["bench"], Barbells.exerciseTag: ["bench", "row"]])
        #expect(modifiers["bench"]?[.chest] == 1.1 && modifiers["bench"]?[.quads] == 1.1 && modifiers["bench"]?[.triceps] == nil)
        #expect(modifiers["row"]?[.chest] == 1.1)
        #expect(modifiers["curl"] == nil)
    }

    @Test("What the app says of each passes the copy rules, and a server that counts no gear sells no promise")
    func copy() throws {
        #expect(Barbells.fact("star_iron_barbell") == "+20% Chest, Quads and Back XP from barbell lifts")
        #expect(Barbells.fact("lodestone_barbell") == "+35% XP from every barbell lift")
        let item = try #require(ItemCatalog.item("blued_steel_barbell"))
        #expect(EquipmentBoostSummary.facts(item, liftingXPMultiplier: nil, skillGear: .live).first
            == "+10% Chest and Quads XP from barbell lifts")
        #expect(EquipmentBoostSummary.facts(item, liftingXPMultiplier: nil, skillGear: .live)
            .contains("Breaks after 20 sessions that it adds XP to"))
        #expect(!EquipmentBoostSummary.facts(item, liftingXPMultiplier: nil).contains { $0.contains("XP") })
        for id in Barbells.itemIDs {
            for line in [Barbells.fact(id), Barbells.worn(id)].compactMap(\.self) {
                #expect(DisplayCopyPolicy.violations(in: line, tier: .instruction) == [], "\(line)")
            }
        }
    }
}
