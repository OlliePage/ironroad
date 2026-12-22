import Testing

@testable import IronroadCore

@Suite("Prayer registry")
struct PrayerRegistryTests {

    @Test("v2 to v5 keep the five switches: distinct levels, each with a drain, none a card, and none is Protect Item",
          arguments: [CombatRules.v2, .v3, .v4, .v5])
    func switches(rules: CombatRules) {
        let all = PrayerRegistry.all(rules: rules)
        #expect(all.map(\.id) == ["ward", "strength", "eagle_eye", "steady", "redemption"])
        #expect(all.map(\.unlockLevel) == [20, 35, 50, 60, 70])
        #expect(all.map(\.drain) == [2, 3, 2, 2, 4])
        #expect(all.map(\.effect) == [
            .buff(.defence, percent: 30), .buff(.strength, percent: 25), .buff(.accuracy, percent: 15),
            .staminaRegen(bonus: 2), .redemption
        ])
        #expect(all.allSatisfy { $0.cost == nil })
        #expect(PrayerRegistry.redemption == "redemption")
        #expect(!all.contains { $0.id == "protect_item" })
    }

    @Test("v6 has decision 31's five in the art brief's order: distinct levels, each with a cost, none with a drain")
    func cards() {
        let all = PrayerRegistry.all(rules: .v6)
        #expect(all.map(\.name) == ["Stone Skin", "Iron Grip", "Second Wind", "Quickening", "Temper"])
        #expect(all.map(\.unlockLevel) == [20, 35, 50, 60, 70])
        #expect(all.map(\.cost) == [6, 2, 10, 8, 2])
        #expect(all.allSatisfy { $0.drain == 0 }, "Chi no longer drains")
        #expect(all.map(\.effect) == [
            .negatesHeavyMove, .readsHighestLifting, .restoresHitPoints, .grantsTurn, .trades
        ])
        #expect(!all.contains { $0.id == "protect_item" })
    }

    @Test("Ids are never shared between the versions, so a name can be looked up without knowing the rules")
    func everyVersion() {
        let every = PrayerRegistry.everyVersion
        #expect(every.count == 10)
        #expect(Set(every.map(\.id)).count == every.count)
        #expect(Set(every.map(\.name)).count == every.count)
    }

    @Test("Lookup by id and by level reads the version's own five")
    func lookup() {
        #expect(PrayerRegistry.prayer("ward", rules: .v5)?.name == "Ward")
        #expect(PrayerRegistry.prayer("ward", rules: .v6) == nil)
        #expect(PrayerRegistry.prayer("stone_skin", rules: .v6)?.name == "Stone Skin")
        #expect(PrayerRegistry.prayer("stone_skin", rules: .v5) == nil)
        #expect(PrayerRegistry.prayer("nobody", rules: .v6) == nil)
        for rules in [CombatRules.v5, .v6] {
            #expect(PrayerRegistry.unlocked(atLevel: 1, rules: rules).isEmpty)
            #expect(PrayerRegistry.unlocked(atLevel: 19, rules: rules).isEmpty)
            #expect(PrayerRegistry.unlocked(atLevel: 20, rules: rules).count == 1)
            #expect(PrayerRegistry.unlocked(atLevel: 99, rules: rules) == PrayerRegistry.all(rules: rules))
        }
        #expect(PrayerRegistry.unlocked(atLevel: 35, rules: .v5).map(\.id) == ["ward", "strength"])
        #expect(PrayerRegistry.unlocked(atLevel: 35, rules: .v6).map(\.id) == ["stone_skin", "iron_grip"])
    }

    @Test("The Protect Item level is a rule, above the first prayer and within the level curve")
    func protectItemLevel() {
        let rules = CombatRules.default
        #expect(rules.protectItemPrayerLevel > PrayerRegistry.all(rules: rules)[0].unlockLevel)
        #expect(rules.protectItemPrayerLevel <= LevelCurve.maximumLevel)
    }
}
