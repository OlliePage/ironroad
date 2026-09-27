import Foundation
import Testing

@testable import IronroadCore

/// The XP a skill holds at the start of `level`.
private func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }

/// The whole cost of the level after `level`, which is what a lamp is a share of.
private func cost(after level: Int) -> Int {
    LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)
}

/// `perMille` of `cost`, rounded up to whole XP.
private func share(_ cost: Int, _ perMille: Int) -> Int { (cost * perMille + 999) / 1_000 }

@Suite("Lamp spend rule")
struct LampSpendTests {

    @Test("At level 94 each grade pays its share of the 826,944-XP next level, rounded up to whole XP")
    func gradeSharesAtLevel94() throws {
        #expect(cost(after: 94) == 826_944)
        let paid = LampGrade.allCases.map { LampSpend.xp(for: $0, atTotalXP: start(of: 94), rules: .default) }
        #expect(paid == [16_539, 41_348, 82_695, 206_736])
    }

    @Test("Four Radiant lamps are a free level, even at level 1 where a quarter of the level is not whole XP")
    func fourRadiantsAreAFreeLevel() throws {
        for level in [1, 2, 7, 50, 94, 98] {
            let outcome = try LampSpend.spend(grade: .radiant, quantity: 4, atTotalXP: start(of: level), rules: .default).get()
            #expect(outcome.levelAfter == level + 1, "level \(level)")
        }
        let atOne = try LampSpend.spend(grade: .radiant, quantity: 4, atTotalXP: 0, rules: .default).get()
        #expect(atOne.lamps.map(\.xp) == [21, 21, 21, 21])
    }

    @Test("Five Standard lamps at level 94 never pay less than one Radiant")
    func fiveStandardsCoverARadiant() throws {
        let standards = try LampSpend.spend(grade: .standard, quantity: 5, atTotalXP: start(of: 94), rules: .default).get()
        let radiant = try LampSpend.spend(grade: .radiant, quantity: 1, atTotalXP: start(of: 94), rules: .default).get()
        #expect(radiant.xp == 206_736)
        #expect(standards.xp == 206_740)
        #expect(standards.xp >= radiant.xp)
    }

    @Test("A lamp pays a share of the whole next level, not of the XP still needed to reach it")
    func shareOfTheWholeLevel() throws {
        let partway = start(of: 94) + 700_000
        #expect(LampSpend.xp(for: .standard, atTotalXP: partway, rules: .default) == 41_348)
    }

    @Test("A batch prices each lamp at the level it is rubbed at, so crossing a level pays more than merging")
    func batchCrossesALevel() throws {
        let total = start(of: 95) - 1_000
        let outcome = try LampSpend.spend(grade: .radiant, quantity: 3, atTotalXP: total, rules: .default).get()

        #expect(outcome.lamps.count == 3)
        #expect(outcome.lamps[0].xp == 206_736)
        #expect(outcome.lamps[0].levelBefore == 94 && outcome.lamps[0].levelAfter == 95)
        #expect(outcome.lamps[1].xp == share(cost(after: 95), 250))
        #expect(outcome.lamps[1].levelBefore == 95)
        #expect(outcome.levelBefore == 94)
        #expect(outcome.levelAfter == outcome.lamps[2].levelAfter)
        #expect(outcome.xp == outcome.lamps.map(\.xp).reduce(0, +))
        #expect(outcome.xp > 3 * 206_736)
        #expect(outcome.totalXPAfter == total + Double(outcome.xp))
    }

    @Test("Lamps inside one level each pay the same share, one entry per lamp")
    func batchWithinALevel() throws {
        let outcome = try LampSpend.spend(grade: .lesser, quantity: 4, atTotalXP: start(of: 94), rules: .default).get()
        #expect(outcome.lamps.map(\.xp) == [16_539, 16_539, 16_539, 16_539])
        #expect(outcome.levelBefore == 94 && outcome.levelAfter == 94)
    }

    @Test("A skill at 99 refuses the lamp rather than wasting it")
    func refusedAtMaximumLevel() {
        #expect(LampSpend.xp(for: .radiant, atTotalXP: start(of: 99), rules: .default) == nil)
        #expect(LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 99), rules: .default)
            == .failure(.skillAtMaximumLevel))
        #expect(LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: start(of: 99) * 3, rules: .default)
            == .failure(.skillAtMaximumLevel))
    }

    @Test("The lamp that reaches 99 pays in full, and a batch that would rub one at 99 is refused whole")
    func reachingTheCap() throws {
        let nearlyThere = start(of: 99) - 100
        let one = try LampSpend.spend(grade: .radiant, quantity: 1, atTotalXP: nearlyThere, rules: .default).get()
        #expect(one.lamps.map(\.xp) == [share(cost(after: 98), 250)])
        #expect(one.levelAfter == 99)
        #expect(LampSpend.spend(grade: .radiant, quantity: 2, atTotalXP: nearlyThere, rules: .default)
            == .failure(.skillAtMaximumLevel))
    }

    @Test("The usable count stops where the skill reaches 99, and never exceeds the limit")
    func maximumUsable() {
        #expect(LampSpend.maximumUsable(grade: .radiant, atTotalXP: start(of: 99) - 100, limit: 5, rules: .default) == 1)
        #expect(LampSpend.maximumUsable(grade: .lesser, atTotalXP: 0, limit: 10, rules: .default) == 10)
        #expect(LampSpend.maximumUsable(grade: .lesser, atTotalXP: start(of: 99), limit: 10, rules: .default) == 0)
        #expect(LampSpend.maximumUsable(grade: .lesser, atTotalXP: 0, limit: 0, rules: .default) == 0)
    }

    @Test("A quantity outside one to the per-spend maximum is refused")
    func invalidQuantity() {
        for quantity in [0, -1, LampSpendConstants.maximumQuantity + 1] {
            #expect(LampSpend.spend(grade: .lesser, quantity: quantity, atTotalXP: 0, rules: .default)
                == .failure(.invalidQuantity))
        }
    }

    @Test("A skill with no XP, or an unreadable total, is priced at level 1")
    func levelOneFloor() {
        #expect(LampSpend.xp(for: .radiant, atTotalXP: 0, rules: .default) == 21)
        #expect(LampSpend.xp(for: .radiant, atTotalXP: -5, rules: .default) == 21)
        #expect(LampSpend.xp(for: .radiant, atTotalXP: .nan, rules: .default) == 21)
    }

    @Test("The shares are tunable, and a share outside one to a thousand per mille is rejected")
    func rules() throws {
        #expect(LampRules.default == LampRules(lesserPerMille: 20, standardPerMille: 50,
                                               greaterPerMille: 100, radiantPerMille: 250))
        let doubled = LampRules(lesserPerMille: 40, standardPerMille: 100, greaterPerMille: 200, radiantPerMille: 500)
        try doubled.validate()
        #expect(LampSpend.xp(for: .standard, atTotalXP: start(of: 94), rules: doubled) == 82_695)
        #expect(throws: LampRules.ValidationError.perMilleOutOfRange(.lesser)) {
            try LampRules(lesserPerMille: 0, standardPerMille: 50, greaterPerMille: 100, radiantPerMille: 250).validate()
        }
        #expect(throws: LampRules.ValidationError.perMilleOutOfRange(.radiant)) {
            try LampRules(lesserPerMille: 20, standardPerMille: 50, greaterPerMille: 100, radiantPerMille: 1_001).validate()
        }
    }

    @Test("Every grade is a catalogue lamp, and only lamps have a grade")
    func gradesAreCatalogueLamps() {
        for grade in LampGrade.allCases {
            #expect(ItemCatalog.item(grade.itemID)?.kind == .lamp)
            #expect(LampGrade(itemID: grade.itemID) == grade)
        }
        #expect(Set(ItemCatalog.all.filter { $0.kind == .lamp }.map(\.id)) == Set(LampGrade.allCases.map(\.itemID)))
        #expect(LampGrade(itemID: "bread") == nil)
        #expect(LampGrade(itemID: "lamp_") == nil)
    }

    @Test("A lamp's award id names its grade, so the ledger can title the row")
    func awardIDs() {
        let id = LampSpend.awardID(grade: .greater, spendID: 12, ordinal: 3)
        #expect(id == "lamp_greater:12:3")
        #expect(LampSpend.grade(fromAwardID: id) == .greater)
        #expect(LampSpend.grade(fromAwardID: "workout-1") == nil)
        #expect(LampSpend.grade(fromAwardID: "lamp_greater") == nil)
    }

    @Test("A request id is a lowercase UUID prefixed with lamp-, with nothing after it")
    func requestIDPattern() {
        #expect(LampSpendConstants.isValidRequestID("lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(!LampSpendConstants.isValidRequestID("lamp-8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2"))
        #expect(!LampSpendConstants.isValidRequestID("shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(!LampSpendConstants.isValidRequestID("lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2\n"))
    }
}
