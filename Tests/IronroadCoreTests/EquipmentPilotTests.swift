import Foundation
import Testing

@testable import IronroadCore

@Suite("Equipment pilot")
struct EquipmentPilotTests {
    @Test("The approved six assets resolve to unique gameplay items with their intended slots and art")
    func catalogue() throws {
        let ids: [ItemID] = [
            "wood_axe", "leather_hood", "plate_cuirass",
            "wayfarer_boots", "wayfarer_shield", "road_amulet"
        ]
        #expect(EquipmentPilotCatalog.all.map(\.itemID) == ids)
        #expect(Set(ids).count == 6)
        let slots: [WornSlot] = [.weapon, .head, .body, .feet, .shield, .neck]
        for (entry, slot) in zip(EquipmentPilotCatalog.all, slots) {
            #expect(EquipmentPilotCatalog.item(entry.itemID) == entry)
            #expect(entry.definition.id == entry.itemID)
            #expect(entry.definition.slot == slot)
            #expect(entry.definition.assetName == "Item_\(entry.itemID.rawValue)"
                    || entry.itemID == "road_amulet")
        }
        #expect(EquipmentPilotCatalog.item("road_amulet_compact") == nil)
        #expect(EquipmentPilotCatalog.item("unknown") == nil)
        #expect(EquipmentPilotCatalog.item("road_amulet")?.definition.assetName == "Item_road_amulet_compact")
    }

    @Test("Existing items keep their original stats and requirements; new armour needs no skill")
    func itemDefinitions() throws {
        let axe = try #require(ItemCatalog.item("wood_axe"))
        #expect(axe.kind == .weapon && axe.requirement == EquipRequirement(skill: .shoulders, level: 5))
        #expect(axe.moves.map(\.power) == [9, 11] && axe.sellPrice == 14)
        let hood = try #require(ItemCatalog.item("leather_hood"))
        #expect(hood.kind == .armour && hood.requirement == EquipRequirement(skill: .flexibility, level: 1))
        #expect(hood.defence == 3 && hood.sellPrice == 5)
        let plate = try #require(ItemCatalog.item("plate_cuirass"))
        #expect(plate.kind == .armour && plate.requirement == EquipRequirement(skill: .endurance, level: 55))
        #expect(plate.defence == 24 && plate.sellPrice == 200)

        for (id, slot, defence, sell) in [
            (ItemID(rawValue: "wayfarer_boots"), WornSlot.feet, 2, 8),
            (ItemID(rawValue: "wayfarer_shield"), .shield, 5, 16),
            (ItemID(rawValue: "road_amulet"), .neck, 2, 12)
        ] {
            let item = try #require(ItemCatalog.item(id))
            #expect(item.kind == .armour && item.slot == slot)
            #expect(item.requirement == nil && item.defence == defence && item.sellPrice == sell)
            #expect(ItemCatalog.canEquip(item, levelsBySkill: [:]))
        }
        let worn: [WornSlot: ItemID] = [.feet: "wayfarer_boots", .shield: "wayfarer_shield", .neck: "road_amulet"]
        #expect(Loadout(weapon: nil, worn: worn).armourDefence == 9)
    }

    @Test("Rarity weights are stable for each asset")
    func rarity() {
        #expect(EquipmentPilotCatalog.all.map(\.rarity) == [.common, .common, .rare, .common, .uncommon, .rare])
        #expect(EquipmentPilotCatalog.all.map(\.weight) == [1, 1, 0.35, 1, 0.7, 0.35])
    }

    @Test("The pilot chance curve interpolates and caps without changing the barbell curve")
    func chanceCurve() {
        #expect(EquipmentPilotDropTable.rulesVersion == 1)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 0) == 0)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 10_000) == 0.025)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 20_000) == 0.05)
        #expect(abs(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 30_000) - 0.06) < 1e-12)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 40_000) == 0.07)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: 80_000) == 0.07)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: -.infinity) == 0)
        #expect(EquipmentPilotDropTable.aggregateChance(baseWorkoutXP: .nan) == 0)
        #expect(EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 20_000) == 0.15)
        #expect(EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 40_000) == 0.20)
    }

    @Test("Independent pilot rows compose to five and seven percent and combine with barbell odds")
    func independentOdds() {
        for (xp, expectedPilot, expectedCombined) in [(20_000.0, 0.05, 0.1925), (40_000.0, 0.07, 0.256)] {
            let missAll = EquipmentPilotCatalog.all.reduce(1.0) { miss, item in
                miss * (1 - EquipmentPilotDropTable.chance(for: item.itemID, baseWorkoutXP: xp))
            }
            #expect(abs((1 - missAll) - expectedPilot) < 1e-12)
            let barbell = EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: xp)
            #expect(abs((1 - (1 - barbell) * missAll) - expectedCombined) < 1e-12)
            let common = EquipmentPilotDropTable.chance(for: "wood_axe", baseWorkoutXP: xp)
            let uncommon = EquipmentPilotDropTable.chance(for: "wayfarer_shield", baseWorkoutXP: xp)
            let rare = EquipmentPilotDropTable.chance(for: "road_amulet", baseWorkoutXP: xp)
            #expect(common > uncommon && uncommon > rare && rare > 0)
        }
        #expect(EquipmentPilotDropTable.chance(for: "unknown", baseWorkoutXP: 20_000) == 0)
    }

    @Test("A roll records all six outcomes; thresholds permit multiple wins and zero XP never wins")
    func rolls() throws {
        let allWins = try #require(EquipmentPilotDropTable.roll(baseWorkoutXP: 20_000, unitRolls: Array(repeating: 0, count: 6)))
        #expect(allWins.count == 6 && allWins.allSatisfy(\.won))
        #expect(try JSONDecoder().decode(EquipmentPilotRoll.self, from: JSONEncoder().encode(allWins[0])) == allWins[0])
        let allLosses = try #require(EquipmentPilotDropTable.roll(baseWorkoutXP: 20_000, unitRolls: Array(repeating: 0.99, count: 6)))
        #expect(allLosses.count == 6 && allLosses.allSatisfy { !$0.won })
        let threshold = EquipmentPilotDropTable.chance(for: "wood_axe", baseWorkoutXP: 20_000)
        let atThreshold = try #require(EquipmentPilotDropTable.roll(baseWorkoutXP: 20_000,
            unitRolls: [threshold, 0.99, 0.99, 0.99, 0.99, 0.99]))
        #expect(!atThreshold[0].won)
        let zero = try #require(EquipmentPilotDropTable.roll(baseWorkoutXP: 0, unitRolls: Array(repeating: 0, count: 6)))
        #expect(zero.allSatisfy { !$0.won && $0.chance == 0 })
    }

    @Test("Malformed XP or randomness yields no recorded outcomes")
    func rejectsMalformedDraws() {
        for xp in [Double.nan, .infinity, -.infinity] {
            #expect(EquipmentPilotDropTable.roll(baseWorkoutXP: xp, unitRolls: Array(repeating: 0, count: 6)) == nil)
        }
        for rolls in [[Double](), [0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0],
                      [0, 0, 0, 0, 0, -0.01], [0, 0, 0, 0, 0, 1], [0, 0, 0, 0, 0, .nan]] {
            #expect(EquipmentPilotDropTable.roll(baseWorkoutXP: 20_000, unitRolls: rolls) == nil)
        }
    }
}
