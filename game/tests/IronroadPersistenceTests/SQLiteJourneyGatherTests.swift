import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `fi-gathering`'s persistence suite: the gather node's roll, written inside
/// `SQLiteJourneyStore.spend`'s existing write transaction beside
/// `journey_node_event`, into its own append-only `journey_gather`
/// (migration `v22-journey-gather`). `SQLiteJourneyNodeTests` covers every
/// other node kind; this suite is gather's own, following its file and
/// helper shape exactly.
@Suite("SQLite journey gather")
struct SQLiteJourneyGatherTests {
    private let end = Date(timeIntervalSince1970: 10_600)
    private let deadline = Date(timeIntervalSince1970: 1_000_000)

    /// Generous enough that the resulting Move Point balance comfortably
    /// covers every leg in the lowlands (11 legs at 1 Move Point each).
    private static let generousBaseXP = 50_000.0

    @Test("A gather arrival at the crossing credits the bag and writes the row")
    func gatherCreditsTheBagOnArrival() async throws {
        let (database, store) = try await makeFundedStore()
        // Ordinal 1 walks to the merchant (leg 3), short of the crossing;
        // ordinal 2 then walks the one leg on to the crossing's gather (leg
        // 4) — `.owner`'s own real roll there, computed once directly from
        // the production stream (see `expectedOrchardItems` below).
        _ = try await store.spend(regionID: "lowlands", toLeg: 3, ordinal: 1, at: end, for: .owner)
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 2, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        guard let gather = response.arrivals.last?.outcome?.gather else {
            Issue.record("Expected the crossing arrival to carry a gather outcome")
            return
        }
        #expect(gather.tableID == "orchard")
        #expect(gather.name == "Orchard")
        let ordinalTwoItems = try expectedItems(tableID: "orchard", leg: 4, ordinal: 2, user: .owner)
        #expect(gather.items.map { ItemStack(itemID: ItemID(rawValue: $0.itemID), quantity: $0.quantity) } == ordinalTwoItems)
        #expect(!ordinalTwoItems.isEmpty, "ordinal 2 is expected to be a non-bare roll for this fixture")

        let row = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db, sql: """
                    SELECT table_id, leg, spend_ordinal, items_json FROM journey_gather
                    WHERE user_id = ? AND region_id = 'lowlands' AND leg = 4
                    """,
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(row?["table_id"] == "orchard")
        let spendOrdinal: Int64? = row?["spend_ordinal"]
        #expect(spendOrdinal == 2)
        // The stored `items_json` must be the same non-empty roll the
        // response reported — not left as an unconditional `"[]"` a store
        // that never persisted the real roll would still pass every check
        // above with (fixer item 1).
        let storedItemsJSON: String? = row?["items_json"]
        let decoded = try storedItemsJSON.map {
            try APIJSONCoding.decode([JourneyArrivalItemPayload].self, from: Data($0.utf8))
        }
        #expect(decoded == gather.items)

        for item in ordinalTwoItems {
            let held = try await database.writer.read { db in
                try Int.fetchOne(
                    db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                    arguments: [UserID.owner.rawValue, item.itemID.rawValue]
                )
            }
            #expect(held == item.quantity)
        }
    }

    // MARK: The golden bare patch (Task 3, `guest` at leg 4 ordinal 1)

    @Test("A bare gather writes a row with no items and credits nothing — the golden yield for a guest at leg 4 ordinal 1")
    func bareGatherWritesRowWithNoItemsAndCreditsNothing() async throws {
        let guest = try UserID("guest")
        let (database, store) = try await makeFundedStore(for: guest)
        // A guest's own real roll at the crossing (leg 4), the very first
        // spend (ordinal 1): every entry in `orchard` independently misses.
        // This value moves only if the guest's raw value, the
        // "gather:<region>:<leg>" stream name, or `GatherTables.orchard`'s
        // own entries move — any of which is a deliberate recalibration, not
        // an accident. "The patch was bare" is still a recorded gather.
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: guest
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        guard let gather = response.arrivals.last?.outcome?.gather else {
            Issue.record("Expected the crossing arrival to carry a gather outcome")
            return
        }
        #expect(gather.tableID == "orchard")
        #expect(gather.items.isEmpty)

        let row = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db, sql: """
                    SELECT table_id, items_json FROM journey_gather
                    WHERE user_id = ? AND region_id = 'lowlands' AND leg = 4 AND spend_ordinal = 1
                    """,
                arguments: [guest.rawValue]
            )
        }
        #expect(row?["table_id"] == "orchard")
        let itemsJSON: String? = row?.optional("items_json")
        let decoded = try itemsJSON.map {
            try APIJSONCoding.decode([JourneyArrivalItemPayload].self, from: Data($0.utf8))
        }
        #expect(decoded == [])

        let bagRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [guest.rawValue])
        }
        #expect(bagRows == 0)
    }

    // MARK: The once-per-arrival constraint (Decision 4)

    @Test("The unique constraint refuses a second row at the same (user, region, leg, ordinal)")
    func uniqueConstraintRefusesTheSameLegAndOrdinalTwice() async throws {
        let (database, _) = try await makeFundedStore()
        try await seedGatherRow(database, leg: 4, ordinal: 1, tableID: "orchard", itemsJSON: "[]")

        await #expect(throws: DatabaseError.self) {
            try await seedGatherRow(database, leg: 4, ordinal: 1, tableID: "orchard", itemsJSON: "[]")
        }

        let rows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_gather WHERE leg = 4 AND spend_ordinal = 1"
            )
        }
        #expect(rows == 1)
    }

    // MARK: A misconfigured gather leg throws rather than writing a fake patch (fixer item 2)

    @Test("A gather leg with no table-id entry throws SQLiteJourneyStoreError.missingGatherTable, and writes nothing")
    func missingGatherTableThrowsAndWritesNothing() async throws {
        let (database, _) = try await makeFundedStore()
        // Deliberately bypasses `Journey.Constants.validate()`, which would
        // catch this ahead of time — leg 4 is still mirrored as `.gather` in
        // `regionNodeKinds`, but its table-id entry is missing, the exact
        // misconfiguration `validate()` exists to catch and this store must
        // still refuse safely if it is ever reached anyway.
        var gatherTables = Journey.Constants.default.regionGatherTables
        gatherTables["lowlands"]?[4] = nil
        let misconfigured = Journey.Constants(
            regionLegCounts: Journey.Constants.default.regionLegCounts,
            regionNodeKinds: Journey.Constants.default.regionNodeKinds,
            regionGatherTables: gatherTables
        )
        let store = SQLiteJourneyStore(database: database, constants: misconfigured)

        await #expect(throws: SQLiteJourneyStoreError.missingGatherTable(regionID: "lowlands", leg: 4)) {
            _ = try await store.spend(regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: .owner)
        }

        let spendRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_spend WHERE user_id = ?",
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(spendRows == 0)
        let gatherRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_gather WHERE user_id = ?",
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(gatherRows == 0)
        let bagRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(bagRows == 0)
        // The whole spend transaction rolled back, including the campfire
        // (leg 2) and merchant (leg 3) node events this same walk reached
        // before the gather leg threw.
        let nodeEventRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE user_id = ?",
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(nodeEventRows == 0)
    }

    // MARK: Real spends through both gather legs (fixer item 3, replacing the
    // raw-SQL "later ordinal gathers again" test that never exercised leg
    // 10 / spring through the real store at all).

    @Test("A single long spend gathers at both gather legs — leg 4 (orchard) and leg 10 (spring) — at the same ordinal")
    func aSingleSpendGathersAtBothGatherLegs() async throws {
        let (database, store) = try await makeFundedStore()
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 11, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }

        let gatherArrivals = response.arrivals.filter { $0.kind == "gather" }
        #expect(gatherArrivals.map(\.leg) == [4, 10])
        #expect(gatherArrivals.map { $0.outcome?.gather?.tableID } == ["orchard", "spring"])
        #expect(gatherArrivals.map { $0.outcome?.gather?.name } == ["Orchard", "Spring"])

        let rows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db, sql: """
                    SELECT leg, table_id, spend_ordinal FROM journey_gather
                    WHERE user_id = ? ORDER BY leg ASC
                    """,
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(rows.count == 2)
        #expect(rows.map { $0["leg"] as Int } == [4, 10])
        #expect(rows.map { $0["table_id"] as String } == ["orchard", "spring"])
        #expect(rows.map { $0["spend_ordinal"] as Int64 } == [1, 1])

        // Both gathers' items must be credited to the bag — merged with
        // every other item this same long walk paid (treasure at leg 5,
        // the event's lamp at leg 6), read straight off the response the
        // real store produced, so an overlapping item id (both `orchard`
        // and `spring` can each roll `stew`) is summed rather than
        // overwritten.
        var expectedBag: [String: Int] = [:]
        for arrival in response.arrivals {
            if let item = arrival.outcome?.item {
                expectedBag[item.itemID, default: 0] += item.quantity
            }
            if let gather = arrival.outcome?.gather {
                for item in gather.items {
                    expectedBag[item.itemID, default: 0] += item.quantity
                }
            }
        }
        for (itemID, quantity) in expectedBag {
            let held = try await database.writer.read { db in
                try Int.fetchOne(
                    db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                    arguments: [UserID.owner.rawValue, itemID]
                )
            }
            #expect(held == quantity, "\(itemID)")
        }
        let totalBagRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue]
            )
        }
        #expect(totalBagRows == expectedBag.count)
    }

    @Test("Two separate spends gather at leg 4 then leg 10, at two different ordinals")
    func twoSpendsGatherAtDifferentOrdinals() async throws {
        let (database, store) = try await makeFundedStore()
        guard case .spent(let firstResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the first spend to succeed")
            return
        }
        guard case .spent(let secondResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 10, ordinal: 2, at: end, for: .owner
        ) else {
            Issue.record("Expected the second spend to succeed")
            return
        }
        #expect(firstResponse.arrivals.last?.outcome?.gather?.tableID == "orchard")
        #expect(secondResponse.arrivals.last?.outcome?.gather?.tableID == "spring")

        let rows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db, sql: """
                    SELECT leg, table_id, spend_ordinal FROM journey_gather
                    WHERE user_id = ? ORDER BY leg ASC
                    """,
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(rows.count == 2)
        #expect(rows.map { $0["leg"] as Int } == [4, 10])
        #expect(rows.map { $0["table_id"] as String } == ["orchard", "spring"])
        #expect(rows.map { $0["spend_ordinal"] as Int64 } == [1, 2])
    }

    // MARK: Isolation

    @Test("A second user's gather at the same leg is invisible to, and independent of, the first")
    func secondUsersGatherIsInvisibleAndIndependent() async throws {
        let other = try UserID("guest")
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w-owner", user: .owner, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-owner", user: .owner, numerator: 1, denominator: 1, at: end)
        try await insertWorkout(database, workoutID: "w-other", user: other, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-other", user: other, numerator: 1, denominator: 1, at: end)
        let store = SQLiteJourneyStore(database: database)

        // The guest's own roll at leg 4 ordinal 1 is bare (see the golden test
        // above); `.owner`'s is not — two different users draw independently
        // even at the exact same leg and ordinal.
        guard case .spent(let ownerResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected owner's spend to succeed")
            return
        }
        guard case .spent(let otherResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: other
        ) else {
            Issue.record("Expected other's spend to succeed")
            return
        }
        #expect(ownerResponse.arrivals.last?.outcome?.gather?.items.isEmpty == false)
        #expect(otherResponse.arrivals.last?.outcome?.gather?.items.isEmpty == true)

        let ownerRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_gather WHERE user_id = ?",
                arguments: [UserID.owner.rawValue]
            )
        }
        let otherRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_gather WHERE user_id = ?",
                arguments: [other.rawValue]
            )
        }
        #expect(ownerRows == 1)
        #expect(otherRows == 1)

        let ownerBag = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect((ownerBag ?? 0) > 0)
        let otherBag = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [other.rawValue])
        }
        #expect(otherBag == 0)
    }

    // MARK: recentGathers on the read side (fixer item 8)

    @Test("state(for:) reports recent gathers newest first, scoped to the user and the region")
    func stateReportsRecentGathersNewestFirst() async throws {
        let other = try UserID("other-user")
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w-owner", user: .owner, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-owner", user: .owner, numerator: 1, denominator: 1, at: end)
        try await insertWorkout(database, workoutID: "w-other", user: other, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-other", user: other, numerator: 1, denominator: 1, at: end)
        let store = SQLiteJourneyStore(database: database)

        _ = try await store.spend(regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: .owner)
        _ = try await store.spend(regionID: "lowlands", toLeg: 10, ordinal: 2, at: end, for: .owner)
        // A second user's own gather at leg 4 must never surface in owner's list.
        _ = try await store.spend(regionID: "lowlands", toLeg: 4, ordinal: 1, at: end, for: other)

        let state = try await store.state(for: .owner)
        let recentGathers = try #require(state.recentGathers)
        #expect(recentGathers.map(\.leg) == [10, 4], "newest first")
        #expect(recentGathers.map(\.tableID) == ["spring", "orchard"])
        #expect(recentGathers.map(\.spendOrdinal) == [2, 1])
        #expect(recentGathers.allSatisfy { $0.occurredAt == end })

        let orchardItems = try expectedItems(tableID: "orchard", leg: 4, ordinal: 1, user: .owner)
        let springItems = try expectedItems(tableID: "spring", leg: 10, ordinal: 2, user: .owner)
        let orchardPayloads = orchardItems.map { JourneyArrivalItemPayload(itemID: $0.itemID.rawValue, quantity: $0.quantity) }
        let springPayloads = springItems.map { JourneyArrivalItemPayload(itemID: $0.itemID.rawValue, quantity: $0.quantity) }
        #expect(recentGathers.last?.items == orchardPayloads)
        #expect(recentGathers.first?.items == springPayloads)
    }

    @Test("recentGathers is bounded by JourneyNodeRules.maximumRecentGathersListed")
    func recentGathersIsBounded() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w1", user: .owner, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end)
        // Only one gather leg exists in the lowlands' authored mirror per
        // spend, so seed extra rows directly (the same reasoning
        // `seedGatherRow` documents) to exercise the bound itself, rather
        // than the single-gather-per-arrival shape.
        for ordinal in Int64(1)...3 {
            try await seedGatherRow(database, leg: 4, ordinal: ordinal, tableID: "orchard", itemsJSON: "[]")
        }
        let store = SQLiteJourneyStore(
            database: database, nodeRules: JourneyNodeRules(maximumRecentGathersListed: 2)
        )
        let state = try await store.state(for: .owner)
        #expect(state.recentGathers?.count == 2)
        #expect(state.recentGathers?.map(\.spendOrdinal) == [3, 2], "newest first, bounded")
    }

    // MARK: Helpers

    /// The exact stream `SQLiteJourneyStore.runGatherBehaviour` constructs
    /// for `(user, "lowlands", leg, ordinal)`, rolled through the same
    /// public `GatherTables.roll` the store itself calls — so these
    /// expectations are computed from the real production path, not
    /// hand-derived.
    private func expectedItems(tableID: String, leg: Int, ordinal: Int64, user: UserID) throws -> [ItemStack] {
        var stream = SeededStream(
            seed: FNV1a64.hash(Array(user.rawValue.utf8)),
            name: GatherTables.streamName(regionID: "lowlands", nodeID: leg), ordinals: [ordinal]
        )
        return GatherTables.roll(tableID: tableID, stream: &stream)
    }

    /// Seeds a `journey_gather` row directly, bypassing the store — the same
    /// reasoning `SQLiteJourneyNodeTests.seedNodeEvent` documents: a genuine
    /// second arrival at the same leg cannot be produced through today's
    /// store API, since a spend only ever moves forward.
    private func seedGatherRow(
        _ database: IronroadDatabase, leg: Int, ordinal: Int64, tableID: String, itemsJSON: String,
        regionID: String = "lowlands", user: UserID = .owner
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO journey_gather
                        (user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, regionID, leg, tableID, ordinal, itemsJSON,
                    self.end.timeIntervalSince1970
                ]
            )
        }
    }

    private func makeFundedStore(for user: UserID = .owner) async throws -> (IronroadDatabase, SQLiteJourneyStore) {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w1", user: user, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w1", user: user, numerator: 1, denominator: 1, at: end)
        let store = SQLiteJourneyStore(database: database)
        return (database, store)
    }

    /// Writes one scored workout directly, threading the real `user`
    /// through every table itself — the same reasoning
    /// `SQLiteJourneyStoreTests`' own `insertWorkout` documents.
    private func insertWorkout(
        _ database: IronroadDatabase,
        workoutID: String,
        user: UserID,
        baseXP: Double,
        endedAt: Date
    ) async throws {
        try await database.writer.write { db in
            try claimAward(
                workoutID: workoutID, kind: .earned, occurredAt: endedAt, in: db, for: user
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log
                        (workout_id, kind, title, started_at, ended_at, user_id)
                    VALUES (?, 'earned', 'Workout', ?, ?, ?)
                    """,
                arguments: [
                    workoutID, endedAt.timeIntervalSince1970,
                    endedAt.timeIntervalSince1970, user.rawValue
                ]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise
                        (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, 0, 'Bench Press', NULL, ?)
                    """,
                arguments: [workoutID, user.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set
                        (workout_id, exercise_index, set_index, set_type,
                         weight_kg, repetitions, is_scored, user_id)
                    VALUES (?, 0, 0, 'normal', 100, 5, 1, ?)
                    """,
                arguments: [workoutID, user.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set_xp
                        (workout_id, exercise_index, set_index, skill, xp, user_id)
                    VALUES (?, 0, 0, 'chest', ?, ?)
                    """,
                arguments: [workoutID, baseXP, user.rawValue]
            )
            try write(
                xpBySkill: [.chest: baseXP], workoutID: workoutID, kind: .earned,
                occurredAt: endedAt, to: db, for: user
            )
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(
                    workoutID: workoutID, startedAt: nil, occurredAt: endedAt,
                    title: "Workout", cost: 10, formulaVersion: 1
                ),
                pendingXPDeadlineAt: deadline,
                to: db,
                for: user
            )
        }
    }

    /// Flips a workout's Energy outcome straight to `applied`, bypassing the
    /// full attestation protocol — this suite is about gather, not Energy
    /// finalisation, which has its own suite.
    private func finalizeApplied(
        _ database: IronroadDatabase,
        workoutID: String,
        user: UserID,
        numerator: Int,
        denominator: Int,
        at date: Date
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied', pre_workout_balance = 50, tier = 'normal',
                        multiplier_numerator = ?, multiplier_denominator = ?,
                        energy_rules_version = 1, store_instance_id = 'test-store',
                        ledger_revision = 0, workout_cursor = 0, computed_at = ?,
                        evidence_status = 'complete', finalized_at = ?
                    WHERE workout_id = ? AND user_id = ?
                    """,
                arguments: [
                    numerator, denominator, date.timeIntervalSince1970,
                    date.timeIntervalSince1970, workoutID, user.rawValue
                ]
            )
            guard db.changesCount == 1 else {
                struct FinalizeDidNotMatch: Error {}
                throw FinalizeDidNotMatch()
            }
        }
    }
}
