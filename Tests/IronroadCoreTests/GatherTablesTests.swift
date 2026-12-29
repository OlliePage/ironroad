import Foundation
import Testing

@testable import IronroadCore

@Suite("Gather tables")
struct GatherTablesTests {

    // MARK: The registry

    @Test("Every authored table id resolves in the registry", arguments: ["orchard", "spring", "herb_patch", "warren"])
    func everyTableIDResolves(id: String) {
        #expect(GatherTables.table(id) != nil)
        #expect(GatherTables.table(id)?.id == id)
    }

    /// W-GEN-03's cross-registry half: the world contract's per-biome gather
    /// tables (Appendix A, from generator 1.1.0) must name tables this
    /// registry holds, or a generated gather node would roll nothing.
    @Test("Every biome's gather tables in the world contract are tables the app holds",
          arguments: WorldRegistry.biomeRates)
    func worldBiomeGatherTablesResolve(rates: WorldBiomeRates) {
        #expect(!rates.gatherTables.isEmpty, "\(rates.biome)")
        for id in rates.gatherTables {
            // A generated gather node is named for its table (§9.2).
            #expect(GatherTables.table(id)?.name == WorldRegistry.gatherNames[id], "\(rates.biome): \(id)")
        }
    }

    @Test("An unknown table id resolves to nil")
    func unknownTableIDIsNil() {
        #expect(GatherTables.table("not-a-real-table") == nil)
    }

    @Test("The registry carries exactly the four authored tables")
    func registryHasFourTables() {
        #expect(Set(GatherTables.all.keys) == Set(["orchard", "spring", "herb_patch", "warren"]))
    }

    // MARK: Route disjointness (fi-gathering: "the species-drop-table test's shape")

    @Test(
        "No gather table yields anything ledger-side, unknown, or already claimed by a fight drop table",
        arguments: Array(GatherTables.all.values)
    )
    func disjointFromLedger(table: GatherTable) throws {
        // The species-drop-table precedent (`SessionDropsTests
        // .fightDropTablesStayDisjoint`): a gather table must never name an
        // item a session drop or a fragment set already owns, computed the
        // same way that test computes its own `sessionDropItemIDs`, since
        // that private set lives on a different test type in this same
        // target.
        let sessionDropItemIDs = Set(
            SessionDropTable.default.entries.compactMap(\.itemID) + FragmentSets.all.map(\.itemID)
        )
        for entry in table.entries {
            let item = try #require(ItemCatalog.item(entry.itemID), "\(entry.itemID.rawValue)")
            #expect(!item.ledgerSide, "\(table.id) gathers \(item.id.rawValue)")
            #expect(
                !sessionDropItemIDs.contains(entry.itemID),
                "\(table.id) gathers session-drop item \(entry.itemID.rawValue)"
            )
        }
    }

    @Test(
        "Every entry of every table stays within the structural invariants SpeciesRegistryTests.drops pins",
        arguments: Array(GatherTables.all.values)
    )
    func structuralInvariantsHold(table: GatherTable) {
        for entry in table.entries {
            #expect(entry.minimum >= 1, "\(table.id) \(entry.itemID.rawValue) minimum")
            #expect(entry.minimum <= entry.maximum, "\(table.id) \(entry.itemID.rawValue) minimum <= maximum")
            #expect((1...1_000).contains(entry.perMille), "\(table.id) \(entry.itemID.rawValue) perMille")
        }
    }

    @Test("No gather table ever pays coins — GatherTables.roll always draws over coinsMaximum: 0")
    func neverPaysCoins() {
        for table in GatherTables.all.values {
            for seed in UInt64(0)..<200 {
                var stream = SeededStream(
                    seed: seed, name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [1]
                )
                let items = GatherTables.roll(tableID: table.id, stream: &stream)
                #expect(!items.contains { $0.itemID == ItemCatalog.coins }, "\(table.id)")
            }
        }
    }

    // MARK: Determinism (Decision 3: keyed to region, node id and arrival ordinal)

    @Test("A gather roll is deterministic for the same seed, region, node and ordinal")
    func rollIsDeterministic() {
        func roll() -> [ItemStack] {
            var stream = SeededStream(
                seed: 42, name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [7]
            )
            return GatherTables.roll(tableID: "orchard", stream: &stream)
        }
        #expect(roll() == roll())
    }

    @Test("Different arrival ordinals at the same leg draw independently")
    func differentOrdinalsVary() {
        var sawDifferentRolls = false
        var firstRoll: [ItemStack]?
        for ordinal in Int64(0)..<50 {
            var stream = SeededStream(
                seed: 42, name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [ordinal]
            )
            let roll = GatherTables.roll(tableID: "orchard", stream: &stream)
            if let firstRoll, firstRoll != roll {
                sawDifferentRolls = true
                break
            }
            firstRoll = roll
        }
        #expect(sawDifferentRolls)
    }

    @Test("Different nodes at the same ordinal draw independently")
    func differentNodesVary() {
        var sawDifferentRolls = false
        var firstRoll: [ItemStack]?
        for nodeID in 0..<50 {
            var stream = SeededStream(
                seed: 42, name: GatherTables.streamName(regionID: "lowlands", nodeID: nodeID), ordinals: [1]
            )
            let roll = GatherTables.roll(tableID: "orchard", stream: &stream)
            if let firstRoll, firstRoll != roll {
                sawDifferentRolls = true
                break
            }
            firstRoll = roll
        }
        #expect(sawDifferentRolls)
    }

    @Test("Different users (seeds) draw independently at the same node and ordinal")
    func differentSeedsVary() {
        var sawDifferentRolls = false
        var firstRoll: [ItemStack]?
        for seed in UInt64(0)..<50 {
            var stream = SeededStream(
                seed: seed, name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [1]
            )
            let roll = GatherTables.roll(tableID: "orchard", stream: &stream)
            if let firstRoll, firstRoll != roll {
                sawDifferentRolls = true
                break
            }
            firstRoll = roll
        }
        #expect(sawDifferentRolls)
    }

    // MARK: Quantity range and a bare roll

    @Test("Every rolled quantity sits within its entry's own range", arguments: Array(GatherTables.all.values))
    func quantitiesStayInRange(table: GatherTable) {
        let ranges = Dictionary(uniqueKeysWithValues: table.entries.map { ($0.itemID, ($0.minimum, $0.maximum)) })
        for seed in UInt64(0)..<500 {
            var stream = SeededStream(
                seed: seed, name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [1]
            )
            for item in GatherTables.roll(tableID: table.id, stream: &stream) {
                guard let (minimum, maximum) = ranges[item.itemID] else {
                    Issue.record("\(table.id) yielded an item not in its own entries: \(item.itemID)")
                    continue
                }
                #expect(item.quantity >= minimum && item.quantity <= maximum, "\(table.id) \(item.itemID)")
            }
        }
    }

    @Test("A bare roll — every entry missing — is an empty array, not an error")
    func bareRollIsEmptyArray() {
        // A real roll at the crossing (leg 4) for a player named "guest", the
        // very first arrival ordinal: pinned again here, at the Core level, as the
        // simplest possible existence proof that an empty result is a valid
        // `[ItemStack]` rather than a special case. The persistence-level
        // golden test (`SQLiteJourneyGatherTests
        // .bareGatherWritesRowWithNoItemsAndCreditsNothing`) is the same
        // fixture, exercised through the real store.
        var stream = SeededStream(
            seed: FNV1a64.hash(Array("guest".utf8)),
            name: GatherTables.streamName(regionID: "lowlands", nodeID: 4), ordinals: [1]
        )
        let roll = GatherTables.roll(tableID: "orchard", stream: &stream)
        #expect(roll == [])
    }

    @Test("An unknown table id always rolls empty, never traps")
    func unknownTableIDRollsEmpty() {
        var stream = SeededStream(seed: 1, name: "gather:lowlands:4", ordinals: [1])
        #expect(GatherTables.roll(tableID: "not-a-real-table", stream: &stream) == [])
    }

    // MARK: Calibration numbers (pinned individually, the treasure-table precedent)

    /// The nine pieces of junk stand last in every table, so that they move no
    /// roll that was there before them.
    private static let junk: [String] = WildFinds.junk.map(\.rawValue)
    private static let junkRates: [Int] = Array(repeating: 18, count: 9)
    private static let oneOfEach: [Pair] = Array(repeating: Pair(1, 1), count: 9)

    @Test("Every orchard entry is pinned")
    func orchardEntriesArePinned() {
        #expect(GatherTables.orchard.entries.map(\.itemID.rawValue) == ["bread", "pie", "stew", "mug_of_raw_eggs"] + Self.junk)
        #expect(GatherTables.orchard.entries.map(\.perMille) == [600, 250, 150, 333] + Self.junkRates)
        #expect(GatherTables.orchard.entries.map { Pair($0.minimum, $0.maximum) } == [
            Pair(1, 3), Pair(1, 1), Pair(1, 1), Pair(1, 1)
        ] + Self.oneOfEach)
    }

    @Test("Every spring entry is pinned")
    func springEntriesArePinned() {
        #expect(GatherTables.spring.entries.map(\.itemID.rawValue) == [
            "stoneskin_draught", "hawkeye_tonic", "stew", "kipper"
        ] + Self.junk)
        #expect(GatherTables.spring.entries.map(\.perMille) == [450, 350, 200, 333] + Self.junkRates)
        #expect(GatherTables.spring.entries.map { Pair($0.minimum, $0.maximum) } == [
            Pair(1, 1), Pair(1, 1), Pair(1, 1), Pair(1, 1)
        ] + Self.oneOfEach)
    }

    @Test("Every herb_patch entry is pinned")
    func herbPatchEntriesArePinned() {
        #expect(GatherTables.herbPatch.entries.map(\.itemID.rawValue) == [
            "strength_draught", "hawkeye_tonic", "bread", "bowl_of_porridge"
        ] + Self.junk)
        #expect(GatherTables.herbPatch.entries.map(\.perMille) == [500, 300, 200, 333] + Self.junkRates)
        #expect(GatherTables.herbPatch.entries.map { Pair($0.minimum, $0.maximum) } == [
            Pair(1, 1), Pair(1, 1), Pair(1, 2), Pair(1, 1)
        ] + Self.oneOfEach)
    }

    @Test("Every warren entry is pinned")
    func warrenEntriesArePinned() {
        #expect(GatherTables.warren.entries.map(\.itemID.rawValue) == ["stew", "pie", "tattered_cape"] + Self.junk)
        #expect(GatherTables.warren.entries.map(\.perMille) == [600, 250, 150] + Self.junkRates)
        #expect(GatherTables.warren.entries.map { Pair($0.minimum, $0.maximum) } == [
            Pair(1, 2), Pair(1, 1), Pair(1, 1)
        ] + Self.oneOfEach)
    }

    private struct Pair: Equatable {
        let minimum: Int
        let maximum: Int
        init(_ minimum: Int, _ maximum: Int) {
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    // MARK: name is on the wire (fixer item 9: JourneyArrivalGatherPayload.name)

    @Test("Every table's display name is pinned")
    func namesArePinned() {
        #expect(GatherTables.orchard.name == "Orchard")
        #expect(GatherTables.spring.name == "Spring")
        #expect(GatherTables.herbPatch.name == "Herb Patch")
        #expect(GatherTables.warren.name == "Warren")
    }

    // MARK: Banned-word scan

    @Test("Every gather table's own name passes the fight's banned-vocabulary scan", arguments: Array(GatherTables.all.values))
    func namesPassTheBannedWordScan(table: GatherTable) {
        #expect(FightSurfaceStyle.violations(in: table.name).isEmpty, "\(table.id): \"\(table.name)\"")
    }

    // MARK: streamName

    @Test("streamName embeds the region and node id")
    func streamNameShape() {
        #expect(GatherTables.streamName(regionID: "lowlands", nodeID: 4) == "gather:lowlands:4")
        #expect(GatherTables.streamName(regionID: "highlands", nodeID: 10) == "gather:highlands:10")
    }
}
