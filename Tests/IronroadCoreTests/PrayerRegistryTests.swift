import Testing

@testable import IronroadCore

@Suite("Prayer registry")
struct PrayerRegistryTests {

    @Test("Five prayers, ascending unlock levels, every id unique")
    func shape() {
        let all = PrayerRegistry.all
        #expect(all.count == 5)
        #expect(all.map(\.unlockLevel) == all.map(\.unlockLevel).sorted())
        #expect(Set(all.map(\.unlockLevel)).count == all.count)
        #expect(Set(all.map(\.id)).count == 5)
        #expect(all.allSatisfy { $0.cost > 0 })
    }

    @Test("Protect Item is the first prayer and Redemption the last")
    func order() {
        #expect(PrayerRegistry.all.first?.effect == .protectItem)
        #expect(PrayerRegistry.all.last?.effect == .redemption)
    }

    @Test("Unlocked prayers are those at or below the level")
    func unlocked() {
        let first = PrayerRegistry.all[0]
        #expect(PrayerRegistry.unlocked(atLevel: first.unlockLevel - 1).isEmpty)
        #expect(PrayerRegistry.unlocked(atLevel: first.unlockLevel).map(\.id) == [first.id])
        #expect(PrayerRegistry.unlocked(atLevel: 99).count == 5)
    }
}
