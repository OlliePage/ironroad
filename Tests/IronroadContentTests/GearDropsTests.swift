import Foundation
import IronroadCore
import Testing

@Suite("Gear drop table")
struct GearDropsTests {
    @Test("A full-size workout's chance is exactly one in N")
    func fullSizeChance() {
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: 1_250) == 1.0 / 150)
        #expect(GearDropTable.chance(oneIn: 4_000, baseWorkoutXP: 1_250) == 1.0 / 4_000)
    }

    @Test("A half-size workout halves it, and a bigger one is capped at the full-size chance")
    func scalesThenCaps() {
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: 625) == 0.5 / 150)
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: 5_000) == 1.0 / 150)
    }

    @Test("No usable base XP means no chance")
    func noBase() {
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: 0) == 0)
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: .nan) == 0)
        #expect(GearDropTable.chance(oneIn: 150, baseWorkoutXP: -1) == 0)
    }

    @Test("A wrong number of unit rolls returns nothing")
    func wrongLength() {
        let table = GearDropTable(entries: [GearDropEntry(itemID: "a", oneIn: 10), GearDropEntry(itemID: "b", oneIn: 20)])
        #expect(table.roll(baseWorkoutXP: 1_250, unitRolls: [0.0]).isEmpty)
        #expect(table.roll(baseWorkoutXP: 1_250, unitRolls: [0, 0, 0]).isEmpty)
    }

    @Test("Every entry rolls, won or not, in item-id order whatever the row order")
    func orderedAndComplete() {
        let table = GearDropTable(entries: [GearDropEntry(itemID: "b", oneIn: 20), GearDropEntry(itemID: "a", oneIn: 10)])
        #expect(table.entries.map(\.itemID.rawValue) == ["a", "b"])
        let rolls = table.roll(baseWorkoutXP: 1_250, unitRolls: [0.05, 0.5])
        #expect(rolls.map(\.itemID.rawValue) == ["a", "b"])
        #expect(rolls.map(\.won) == [true, false])
        #expect(rolls[0].chance == 0.1)
        #expect(rolls[1].oneIn == 20)
    }

    /// Judged over the items of 22 December 2026: one added since brings its
    /// own row and needs no line here.
    @Test("The four Armoury weapons keep their approved odds, no other shipped item drops, and the table is in id order")
    func builtInRows() throws {
        let shipped = Set(try ItemCatalogFixtureTests.copies.flatMap(ItemCatalogFixtureTests.frozen).map(\.id))
        let odds = GearDropTable.builtIn.entries.filter { shipped.contains($0.itemID) }.map { "\($0.itemID.rawValue):\($0.oneIn)" }
        #expect(odds == ["braemar_hammer:1000.0", "fellrunners_spear:4000.0", "plate_flail:400.0", "stack_pin_dirk:150.0"])
        let ids = GearDropTable.builtIn.entries.map(\.itemID.rawValue)
        #expect(ids == ids.sorted())
    }

    @Test("Mixing adds its three ingredients at their approved odds, and changes no weapon's")
    func ingredientRows() {
        let added = GearDropTable.builtInWithIngredients.entries.filter { !GearDropTable.builtIn.entries.contains($0) }
        #expect(added.map { "\($0.itemID.rawValue):\($0.oneIn)" } == ["creatine_salts:40.0", "whey_lump:15.0", "whey_shake:15.0"])
        #expect(GearDropTable.builtInWithIngredients.entries.count == GearDropTable.builtIn.entries.count + added.count)
        #expect(Set(added.map(\.itemID)) == ItemRecipeBook.builtIn.rawIngredientIDs)
    }

    /// Fragments are left out: their one chance is shared between the sets.
    @Test("200,000 full-size sessions pay every item at its approved rate, and no Preservation Potion")
    func measuredRates() {
        let sessions = 200_000
        var stream = SeededStream(seed: 84, name: "session-drop-rates")
        var wins: [ItemID: Int] = [:]
        for _ in 0..<sessions {
            let draws = SessionRewardDraws.draw(
                baseXPBySkill: [.chest: GearDropTable.fullSizeBaseXP], occurredAt: Date(timeIntervalSince1970: 0),
                clueScrollRules: .default, mixingEnabled: true,
                dropRoll: { stream.nextUnit() }, gearRoll: { _ in stream.nextUnit() })
            for drop in draws.sessionDrops { wins[drop.itemID, default: 0] += 1 }
            for gear in draws.gearRolls where gear.won { wins[gear.itemID, default: 0] += 1 }
        }
        let approved: [ItemID: Double] = [
            "whey_shake": 1.0 / 15, "whey_lump": 1.0 / 15, "creatine_salts": 1.0 / 40,
            "stack_pin_dirk": 1.0 / 150, "plate_flail": 1.0 / 400, "blued_steel_barbell": 1.0 / 400, "braemar_hammer": 1.0 / 1_000, "fellrunners_spear": 1.0 / 4_000,
            "bonus_xp_potion": 0.10, "lamp_lesser": 0.20, "lamp_standard": 0.08, "lamp_greater": 0.03, "lamp_radiant": 0.005
        ]
        for (item, chance) in approved {
            let expected = Double(sessions) * chance
            let spread = (expected * (1 - chance)).squareRoot()
            #expect(abs(Double(wins[item] ?? 0) - expected) <= 4 * spread, "\(item.rawValue): \(wins[item] ?? 0), expected \(expected)")
        }
        #expect(wins["preservation_potion"] == nil)
    }

    @Test("200,000 full-size draws win the Dirk about one time in 150")
    func dirkRate() throws {
        var stream = SeededStream(seed: 7, name: "gear-drop-rate")
        let dirkIndex = try #require(GearDropTable.builtIn.entries.firstIndex { $0.itemID == "stack_pin_dirk" })
        var wins = 0
        for _ in 0..<200_000 {
            let unitRolls = GearDropTable.builtIn.entries.map { _ in Double(stream.next() >> 11) / 9_007_199_254_740_992 }
            let rolls = GearDropTable.builtIn.roll(baseWorkoutXP: GearDropTable.fullSizeBaseXP, unitRolls: unitRolls)
            if rolls[dirkIndex].won { wins += 1 }
        }
        let expected = 200_000.0 / 150
        #expect(abs(Double(wins) - expected) <= expected * 0.10)
    }
}
