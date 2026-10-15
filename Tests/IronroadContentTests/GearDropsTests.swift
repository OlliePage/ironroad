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

    @Test("The built-in table holds the four Armoury weapons at their approved odds, in id order")
    func builtInRows() {
        let odds = GearDropTable.builtIn.entries.map { "\($0.itemID.rawValue):\(Int($0.oneIn))" }
        #expect(odds == ["braemar_hammer:1000", "fellrunners_spear:4000", "plate_flail:400", "stack_pin_dirk:150"])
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
