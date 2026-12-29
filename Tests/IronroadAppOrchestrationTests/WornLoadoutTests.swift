import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct WornLoadoutTests {
    private let barbell = OwnedEquipmentItemPayload(
        item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
        acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: true)

    private func equipment(_ items: OwnedEquipmentItemPayload...) -> EquipmentStatePayload {
        EquipmentStatePayload(items: items)
    }

    @Test func theBarbellAndTheBagsPiecesAllShow() {
        let loadout = WornLoadout(
            equipment: equipment(barbell),
            bagWorn: [.feet: "wayfarer_boots", .head: "leather_hood"])
        #expect(loadout.bySlot == [
            .weapon: .barbell(barbell), .feet: .bagItem("wayfarer_boots"), .head: .bagItem("leather_hood")])
    }

    @Test func aBarbellThatIsOnlyOwnedNotWornDoesNotShow() {
        let owned = OwnedEquipmentItemPayload(
            item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        #expect(WornLoadout(equipment: equipment(owned), bagWorn: [:]).bySlot.isEmpty)
    }

    /// The server clears the Barbell when a bag weapon goes on, so a read of the
    /// equipment taken a moment earlier must not put the Barbell back in the hand.
    @Test func aBagWeaponBeatsAStaleBarbellRecord() {
        #expect(ItemCatalog.item("plate_flail") != nil)
        let loadout = WornLoadout(equipment: equipment(barbell), bagWorn: [.weapon: "plate_flail"])
        #expect(loadout.bySlot[.weapon] == .bagItem("plate_flail"))
        #expect(loadout.twoHandedWeaponName != "Ironbound Barbell")
    }

    /// The server takes a two-handed weapon off when a shield goes on, so the Barbell record is the stale one.
    @Test func aWornBagShieldHidesAStaleTwoHandedBarbellRecord() {
        #expect(ItemCatalog.isTwoHanded("ironbound_barbell"))
        let loadout = WornLoadout(equipment: equipment(barbell), bagWorn: [.shield: "wayfarer_shield"])
        #expect(loadout.bySlot == [.shield: .bagItem("wayfarer_shield")])
        #expect(loadout.twoHandedWeaponName == nil)
    }

    @Test func onlyAShownBarbellEarnsItsBoosts() {
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [:]).xpBoostRows.map(\.text)
            == ["Chest +5% on barbell lifts"])
        #expect(WornLoadout(equipment: nil, bagWorn: [:]).xpBoostRows.isEmpty)
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [.shield: "wayfarer_shield"]).xpBoostRows.isEmpty)
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [.weapon: "plate_flail"]).xpBoostRows.isEmpty)
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [:]).wieldsIronboundBarbell)
        #expect(!WornLoadout(equipment: nil, bagWorn: [:]).wieldsIronboundBarbell)
        // Both hidden-as-stale cases: a bag shield displacing the two-handed Barbell, and a bag weapon replacing it.
        #expect(!WornLoadout(equipment: equipment(barbell), bagWorn: [.shield: "wayfarer_shield"]).wieldsIronboundBarbell)
        #expect(!WornLoadout(equipment: equipment(barbell), bagWorn: [.weapon: "plate_flail"]).wieldsIronboundBarbell)
    }

    @Test func theServersOutfitBoostShowsAboveTheBarbells() {
        let dressed = WornLoadout(equipment: equipment(barbell), bagWorn: [.head: "leather_hood"], liftingXPMultiplier: 1.5)
        #expect(dressed.xpBoostRows.map(\.text) == ["Lifting outfit +50% XP on every lift", "Chest +5% on barbell lifts"])
        // A server that does not count outfits says nothing, and neither does the screen.
        #expect(WornLoadout(equipment: nil, bagWorn: [.head: "leather_hood"]).xpBoostRows.isEmpty)
    }

    @Test func aBetterBarbellInTheHandHasItsOwnRow() {
        let held = WornLoadout(equipment: nil, bagWorn: [.weapon: "blued_steel_barbell"], liftingXPMultiplier: 1)
        #expect(held.xpBoostRows.map(\.text) == ["Chest and Quads +10% on barbell lifts"])
        // A server that counts no outfits counts no better barbell, and another weapon raises nothing.
        #expect(WornLoadout(equipment: nil, bagWorn: [.weapon: "blued_steel_barbell"]).xpBoostRows.isEmpty)
        #expect(WornLoadout(equipment: nil, bagWorn: [.weapon: "plate_flail"], liftingXPMultiplier: 1).xpBoostRows.isEmpty)
    }

    @Test func thePrayerAndEnduranceGearHasARowForEachSkill() {
        let boosts: [SkillGearBoost] = [.init(skill: .prayer, activity: nil, multiplier: 1.182),
                                        .init(skill: .endurance, activity: .swimming, multiplier: 1.1)]
        let dressed = WornLoadout(equipment: equipment(barbell), bagWorn: [.body: "abbey_robe"], liftingXPMultiplier: 1, skillGear: boosts)
        #expect(dressed.xpBoostRows.map(\.text)
            == ["Chest +5% on barbell lifts", "Prayer gear +18% XP", "Endurance gear +10% XP from swimming"])
        // The server says what counts. A piece it says nothing about earns no row.
        #expect(WornLoadout(equipment: nil, bagWorn: [.body: "abbey_robe"]).xpBoostRows.isEmpty)
    }

    @Test func defenceAddsUpTheBagPieces() {
        let loadout = WornLoadout(equipment: nil, bagWorn: [.head: "leather_hood", .shield: "wayfarer_shield"])
        #expect(loadout.totalDefence == 8)
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [:]).totalDefence == 0)
    }

    @Test func theBarbellIsTwoHandedAndABagWeaponMayNotBe() {
        #expect(WornLoadout(equipment: equipment(barbell), bagWorn: [:]).twoHandedWeaponName == "Ironbound Barbell")
        let oneHanded = WornLoadout(equipment: nil, bagWorn: [.weapon: "wood_axe"])
        #expect(!ItemCatalog.isTwoHanded("wood_axe"))
        #expect(oneHanded.twoHandedWeaponName == nil)
        #expect(WornLoadout(equipment: nil, bagWorn: [:]).twoHandedWeaponName == nil)
    }

    @Test func aTwoHandedBagWeaponNamesItself() throws {
        let twoHanded = try #require(ItemCatalog.all.first { $0.slot == .weapon && $0.twoHanded })
        let loadout = WornLoadout(equipment: nil, bagWorn: [.weapon: twoHanded.id])
        #expect(loadout.twoHandedWeaponName == twoHanded.name)
    }
}
