import Foundation
import Testing

@testable import IronroadCore

@Suite("Session drop table")
struct SessionDropsTests {
    private static let entries = SessionDropTable.default.entries

    @Test("Every entry is zero at zero XP, linear below the cap, and capped at 1,250 XP")
    func chanceShape() {
        for entry in Self.entries {
            let label = entry.itemID?.rawValue ?? "fragment"
            #expect(SessionDropTable.chance(entry: entry, baseWorkoutXP: 0) == 0)
            #expect(SessionDropTable.chance(entry: entry, baseWorkoutXP: -1) == 0)
            #expect(SessionDropTable.chance(entry: entry, baseWorkoutXP: .nan) == 0)

            // Every entry reaches its cap at 1,250 XP (Decision 2), so half
            // that XP is halfway to the cap regardless of the entry's own
            // `baseXPPerUnitChance` — a small tolerance absorbs the rounding
            // in the greater lamp's published constant (41,667, not the
            // exact 41,666.67).
            let halfwayChance = SessionDropTable.chance(entry: entry, baseWorkoutXP: 625)
            #expect(abs(halfwayChance - entry.maximumChance / 2) < 0.0005, "\(label)")

            let atCap = SessionDropTable.chance(entry: entry, baseWorkoutXP: 1_250)
            #expect(abs(atCap - entry.maximumChance) < 0.0005, "\(label)")

            // Far past the cap, `min` returns the literal constant exactly.
            #expect(
                SessionDropTable.chance(entry: entry, baseWorkoutXP: 100_000) == entry.maximumChance,
                "\(label)"
            )
        }
    }

    @Test("A roll of 0 on every unit wins the whole table at 1,250 XP")
    func dropsEverything() {
        let unitRolls = [Double](repeating: 0, count: Self.entries.count + 1)
        let drops = SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: unitRolls)
        #expect(drops.count == Self.entries.count)
        #expect(drops.allSatisfy { $0.quantity == 1 })
        // The fragment entry (index 0) picked FragmentSets.all[0] because the
        // set-pick roll (the extra, final unit roll) is also 0.
        #expect(drops[0].itemID == FragmentSets.ironFrame.itemID)
    }

    @Test("A roll of just under the cap on every unit wins nothing")
    func dropsNothing() {
        let unitRolls = [Double](repeating: 0.999_999, count: Self.entries.count + 1)
        let drops = SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: unitRolls)
        #expect(drops.isEmpty)
    }

    @Test("A malformed unitRolls array rolls nothing, matching EquipmentDropTable.roll's own recovery")
    func malformedUnitRollsRollNothing() {
        let validCount = Self.entries.count + 1

        // Wrong length: too few and too many.
        #expect(SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [0, 0]).isEmpty)
        #expect(SessionDropTable.default.roll(
            baseWorkoutXP: 1_250,
            unitRolls: [Double](repeating: 0, count: validCount + 1)
        ).isEmpty)

        // Right length, one element out of `[0, 1)` or non-finite.
        for badValue: Double in [1.0, -0.001, .nan, .infinity] {
            var unitRolls = [Double](repeating: 0, count: validCount)
            unitRolls[0] = badValue
            #expect(
                SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: unitRolls).isEmpty,
                "\(badValue)"
            )
        }
    }

    @Test("The fragment pick reads the last unit roll over FragmentSets.all in equal thirds")
    func fragmentPickThirds() {
        let fragmentEntryIndex = 0
        var otherRolls = [Double](repeating: 0.999_999, count: Self.entries.count + 1)
        otherRolls[fragmentEntryIndex] = 0 // wins the fragment entry itself

        for (index, fragmentSet) in FragmentSets.all.enumerated() {
            var unitRolls = otherRolls
            // A pick roll anywhere within this third of [0, 1) must resolve
            // to this set.
            unitRolls[Self.entries.count] = (Double(index) + 0.5) / Double(FragmentSets.all.count)
            let drops = SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: unitRolls)
            #expect(drops.map(\.itemID) == [fragmentSet.itemID])
        }
    }

    @Test("Every session drop item resolves in the catalogue and is ledger-side")
    func catalogueItemsResolve() {
        let ids: [ItemID] = [
            "preservation_potion", "bonus_xp_potion",
            "lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant",
            "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette"
        ]
        for id in ids {
            let item = ItemCatalog.item(id)
            #expect(item != nil, "\(id.rawValue)")
            #expect(item?.ledgerSide == true, "\(id.rawValue)")
        }
        for entry in Self.entries {
            guard let itemID = entry.itemID else { continue }
            #expect(ItemCatalog.item(itemID)?.kind == entry.kind, "\(itemID.rawValue)")
        }
    }

    @Test("FightHand never turns a ledger-side item into a card")
    func fightHandNeverCardsALedgerSidePotion() {
        // Every ledger-side item in the catalogue, one stack each, so the
        // hand sees the full bag a ledger-side potion or lamp could ever
        // occupy.
        let ledgerSideItems = ItemCatalog.all.filter(\.ledgerSide)
        #expect(!ledgerSideItems.isEmpty)
        let stacks = ledgerSideItems.map { ItemStack(itemID: $0.id, quantity: 1) }
        let input = FightInput(
            character: CombatStatistics.project(levelsBySkill: [:], weapon: nil),
            weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: stacks,
            speciesID: SpeciesRegistry.all[0].id, seed: 0,
            rulesVersion: CombatRules.default.schemaVersion
        )
        let cards = FightHand.cards(input: input, bag: stacks)
        for item in ledgerSideItems {
            #expect(!cards.contains { $0.id == .drink(item.id) }, "\(item.id.rawValue)")
            #expect(!cards.contains { $0.id == .eat(item.id) }, "\(item.id.rawValue)")
        }

        // The `!ledgerSide` guard in `FightHand.cards`'s potion case is
        // defence in depth, not something this test alone exercises: today
        // every ledger-side item's `potion` is nil, which already excludes
        // it from a card before the guard is ever reached. Pin that
        // precondition explicitly, so a future ledger-side potion that
        // *does* carry a fight-shaped `potion` effect is caught here rather
        // than silently making the guard load-bearing without a test that
        // knows it.
        for item in ledgerSideItems where item.kind == .potion {
            #expect(item.potion == nil, "\(item.id.rawValue) is ledger-side but carries a fight potion effect")
        }
    }

    @Test("No species fight drop table names a session-drop item")
    func fightDropTablesStayDisjoint() {
        let sessionDropItemIDs = Set(
            Self.entries.compactMap(\.itemID) + FragmentSets.all.map(\.itemID)
        )
        for species in SpeciesRegistry.all {
            for entry in species.drops.entries {
                #expect(!sessionDropItemIDs.contains(entry.itemID), "\(species.id.rawValue) drops \(entry.itemID.rawValue)")
            }
        }
    }
}
