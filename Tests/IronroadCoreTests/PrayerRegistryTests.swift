import Testing

@testable import IronroadCore

@Suite("Prayer registry")
struct PrayerRegistryTests {

    @Test("Prayers unlock one at a time at distinct levels, each with a drain, and none is Protect Item")
    func shape() {
        let all = PrayerRegistry.all
        #expect(all.count == 5)
        #expect(all.map(\.unlockLevel) == all.map(\.unlockLevel).sorted())
        #expect(Set(all.map(\.unlockLevel)).count == all.count)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { $0.drain > 0 })
        #expect(!all.contains { $0.id == "protect_item" })
        #expect(all.contains { $0.id == PrayerRegistry.redemption && $0.effect == .redemption })
        #expect(all.contains { if case .staminaRegen(let bonus) = $0.effect { bonus > 0 } else { false } })
    }

    @Test("Lookup by id and by level")
    func lookup() {
        #expect(PrayerRegistry.prayer("ward")?.name == "Ward")
        #expect(PrayerRegistry.prayer("nobody") == nil)
        #expect(PrayerRegistry.unlocked(atLevel: 1).isEmpty)
        #expect(PrayerRegistry.unlocked(atLevel: 35).map(\.id) == ["ward", "strength"])
        #expect(PrayerRegistry.unlocked(atLevel: 99).count == PrayerRegistry.all.count)
    }

    @Test("The Protect Item level is a rule, above the first prayer and within the level curve")
    func protectItemLevel() {
        let rules = CombatRules.default
        #expect(rules.protectItemPrayerLevel > PrayerRegistry.all[0].unlockLevel)
        #expect(rules.protectItemPrayerLevel <= LevelCurve.maximumLevel)
    }
}
