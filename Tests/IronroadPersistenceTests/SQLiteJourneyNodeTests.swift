import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Records every call a test's injected clue-scroll seam receives, and hands
/// back a scripted result. `@unchecked Sendable` because
/// `SQLiteJourneyStore.spend`'s single write transaction means these calls
/// never actually overlap — the same reasoning
/// `ScoringWorkoutProcessorTests.SequencedRolls` documents for its own
/// scripted spy.
private final class RecordingClueScrollSeam: @unchecked Sendable {
    private(set) var calls: [(user: UserID, at: Date, sourceRef: String)] = []
    private let result: String?

    init(result: String?) {
        self.result = result
    }

    func grant(user: UserID, at date: Date, sourceRef: String) -> String? {
        calls.append((user, date, sourceRef))
        return result
    }
}

private struct SeamFailure: Error, Equatable {}

@Suite("SQLite journey node behaviours")
struct SQLiteJourneyNodeTests {
    private let end = Date(timeIntervalSince1970: 10_600)
    private let deadline = Date(timeIntervalSince1970: 1_000_000)

    /// Generous enough that the resulting Move Point balance comfortably
    /// covers every leg in the lowlands (11 legs at 1 Move Point each).
    private static let generousBaseXP = 50_000.0

    @Test("A campfire records a rest and becomes the respawn point")
    func campfireSetsRespawnLeg() async throws {
        let (_, store) = try await makeFundedStore()
        // Leg 2 (hearth) is the lowlands' first campfire.
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 2, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.respawnLeg == 2)
        #expect(response.arrivals.last?.outcome == .rest)

        let state = try await store.state(for: .owner)
        #expect(state.respawnLeg == 2)
        #expect(state.nodeKind == "campfire")
    }

    @Test("A second, later campfire updates the respawn point")
    func laterCampfireUpdatesRespawnLeg() async throws {
        let (_, store) = try await makeFundedStore()
        _ = try await store.spend(regionID: "lowlands", toLeg: 2, ordinal: 1, at: end, for: .owner)
        // Leg 9 (shallows) is the lowlands' second campfire.
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 9, ordinal: 2, at: end, for: .owner
        ) else {
            Issue.record("Expected the second spend to succeed")
            return
        }
        #expect(response.respawnLeg == 9)
    }

    // MARK: The partial unique index (fixer pass M4)

    @Test("The once-only index is partial: it names exactly treasure and event")
    func onceOnlyIndexIsPartial() async throws {
        let (database, _) = try await makeFundedStore()
        let sql = try await database.writer.read { db in
            try String.fetchOne(
                db, sql: "SELECT sql FROM sqlite_master WHERE name = 'idx_journey_node_event_once_only'"
            )
        } ?? ""
        // Same precedent as `MultiUserScopingTests.xpEventUniquenessIsPerUser`:
        // read the index's own SQL back from `sqlite_master` rather than
        // trusting a description of it, and match the migration's literal
        // text exactly.
        #expect(sql.contains("WHERE kind IN ('treasure', 'event')"), "\(sql)")
    }

    @Test("A rest can repeat: two rest rows at the same (user, region, leg) both succeed")
    func aRestCanRepeat() async throws {
        let (database, _) = try await makeFundedStore()
        try await seedNodeEvent(database, kind: "rest", leg: 2)
        // The partial index excludes `rest`, so a second row at the exact
        // same `(user_id, region_id, leg, kind)` must not collide with it —
        // unlike `treasure` or `event`, a campfire is meant to repeat.
        try await seedNodeEvent(database, kind: "rest", leg: 2)

        let restRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE kind = 'rest' AND leg = 2"
            )
        }
        #expect(restRows == 2)
    }

    @Test("A rest in another region never surfaces as this region's respawn point")
    func respawnLegIsScopedToItsRegion() async throws {
        let (database, store) = try await makeFundedStore()
        // A rest recorded for a different region — the leg number (9) is
        // deliberately one the lowlands spend below never reaches, so a
        // query that forgot to filter `region_id` would surface it wrongly.
        try await seedNodeEvent(database, kind: "rest", leg: 9, regionID: "other-region")

        let beforeAnyLowlandsRest = try await store.state(for: .owner)
        #expect(beforeAnyLowlandsRest.respawnLeg == nil)

        // Leg 2 (hearth) is the lowlands' first campfire.
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 2, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.respawnLeg == 2)

        let state = try await store.state(for: .owner)
        #expect(state.respawnLeg == 2)
    }

    @Test("A treasure node credits its item on a fresh visit")
    func treasureCreditsTheFirstVisit() async throws {
        let (database, store) = try await makeFundedStore()

        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        guard let outcome = response.arrivals.last?.outcome, let item = outcome.item else {
            Issue.record("Expected the treasure arrival to carry an item")
            return
        }
        #expect(TreasureTable.default.map(\.itemID.rawValue).contains(item.itemID))
        #expect(item.quantity == 1)

        let auditRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE kind = 'treasure' AND leg = 5"
            )
        }
        #expect(auditRows == 1)

        let held = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, item.itemID]
            )
        }
        #expect(held == item.quantity)
    }

    @Test("A treasure node already claimed reports alreadyClaimed and never double-credits")
    func treasureAlreadyClaimedNeverDoubleCredits() async throws {
        let (database, store) = try await makeFundedStore()
        // Simulates the row a first visit would already have written.
        // Nothing in today's store can move the position backward over a
        // claimed leg to produce a genuine second visit — that is
        // `fi-death`'s deliberately absent walk back to the respawn point —
        // so this seeds the claim directly to pin the once-only check
        // itself: `alreadyClaimed`, not a second credit.
        try await seedNodeEvent(
            database, kind: "treasure", leg: 5, itemID: "stew", quantity: 1
        )

        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.arrivals.last?.outcome == .alreadyClaimed)

        let auditRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE kind = 'treasure' AND leg = 5"
            )
        }
        #expect(auditRows == 1)

        let held = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = 'stew'",
                arguments: [UserID.owner.rawValue]
            )
        }
        #expect(held == nil)
    }

    @Test("An event node pays a lamp outright when the lamp roll passes")
    func eventPaysALampWhenTheRollPasses() async throws {
        let (database, store) = try await makeFundedStore(nodeRules: JourneyNodeRules(eventLampPerMille: 1_000))
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        guard let item = response.arrivals.last?.outcome?.item else {
            Issue.record("Expected a lamp item")
            return
        }
        #expect(ItemCatalog.item(ItemID(rawValue: item.itemID))?.kind == .lamp)

        // Pins the credit itself (fixer pass M2), the same way the
        // treasure test's own `bag_item` read does — an event lamp is
        // reported in the response but was never actually checked to have
        // reached the bag.
        let held = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, item.itemID]
            )
        }
        #expect(held == item.quantity)
    }

    @Test("An event node falls back to a lamp when the seam is nil")
    func eventFallsBackToLampWithNilSeam() async throws {
        let (_, store) = try await makeFundedStore(
            nodeRules: JourneyNodeRules(eventLampPerMille: 0), grantClueScroll: nil
        )
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        guard let item = response.arrivals.last?.outcome?.item else {
            Issue.record("Expected a lamp item")
            return
        }
        #expect(ItemCatalog.item(ItemID(rawValue: item.itemID))?.kind == .lamp)
    }

    @Test("An event node grants a clue scroll through a recording seam that returns a reference")
    func eventGrantsAClueScrollThroughTheSeam() async throws {
        let seam = RecordingClueScrollSeam(result: "scroll-ref-1")
        let (database, store) = try await makeFundedStore(
            nodeRules: JourneyNodeRules(eventLampPerMille: 0),
            grantClueScroll: { _, user, at, sourceRef in seam.grant(user: user, at: at, sourceRef: sourceRef) }
        )
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.arrivals.last?.outcome == .clueScroll("scroll-ref-1"))
        #expect(seam.calls.count == 1)
        #expect(seam.calls.first?.user == .owner)
        // "<region>:<leg>" — matching `v21-clue-scroll`'s own comment in
        // `Database.swift` for an event-granted scroll's `source_ref`
        // (fixer pass L6).
        #expect(seam.calls.first?.sourceRef == "lowlands:6")

        let auditRow = try await database.writer.read { db in
            try String.fetchOne(
                db, sql: "SELECT clue_scroll_ref FROM journey_node_event WHERE kind = 'event' AND leg = 6"
            )
        }
        #expect(auditRow == "scroll-ref-1")
    }

    @Test("An event node falls back to a lamp when the seam returns nil")
    func eventFallsBackToLampWhenSeamReturnsNil() async throws {
        let seam = RecordingClueScrollSeam(result: nil)
        let (_, store) = try await makeFundedStore(
            nodeRules: JourneyNodeRules(eventLampPerMille: 0),
            grantClueScroll: { _, user, at, sourceRef in seam.grant(user: user, at: at, sourceRef: sourceRef) }
        )
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(seam.calls.count == 1)
        guard let item = response.arrivals.last?.outcome?.item else {
            Issue.record("Expected the fallback lamp item")
            return
        }
        #expect(ItemCatalog.item(ItemID(rawValue: item.itemID))?.kind == .lamp)
    }

    @Test("An event node already claimed reports alreadyClaimed without rolling or calling the seam")
    func eventAlreadyClaimedNeverRollsAgain() async throws {
        let seam = RecordingClueScrollSeam(result: "should-never-be-granted")
        let (database, store) = try await makeFundedStore(
            nodeRules: JourneyNodeRules(eventLampPerMille: 0),
            grantClueScroll: { _, user, at, sourceRef in seam.grant(user: user, at: at, sourceRef: sourceRef) }
        )
        try await seedNodeEvent(database, kind: "event", leg: 6, clueScrollRef: "already-here")

        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.arrivals.last?.outcome == .alreadyClaimed)
        #expect(seam.calls.isEmpty)
    }

    @Test("A merchant node records a visit and the response says shop: true")
    func merchantRecordsVisit() async throws {
        let (database, store) = try await makeFundedStore()
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 3, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        let merchantArrival = response.arrivals.first { $0.kind == "merchant" }
        #expect(merchantArrival?.outcome == .shop)

        let visits = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE kind = 'visit' AND leg = 3")
        }
        #expect(visits == 1)
    }

    @Test("A multi-leg spend walks through every node in order; waypoints and dens carry no outcome")
    func multiLegSpendWalksThroughEveryNodeInOrder() async throws {
        let (_, store) = try await makeFundedStore(nodeRules: JourneyNodeRules(eventLampPerMille: 1_000))
        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 9, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        #expect(response.arrivals.map(\.leg) == [1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(response.arrivals.map(\.kind) == [
            "waypoint", "campfire", "merchant", "gather", "treasure", "event", "waypoint", "den", "campfire"
        ])
        #expect(response.arrivals[0].outcome == nil) // banner, waypoint
        // crossing, gather: always carries an outcome, even a bare patch.
        #expect(response.arrivals[3].outcome?.gather?.tableID == "orchard")
        #expect(response.arrivals[6].outcome == nil) // scarp, waypoint
        #expect(response.arrivals[7].outcome == nil) // moor, den
        #expect(response.respawnLeg == 9)
    }

    @Test("A failing behaviour rolls back the entire spend, including every earlier leg's writes")
    func failingBehaviourRollsBackTheWholeSpend() async throws {
        let (database, store) = try await makeFundedStore(
            nodeRules: JourneyNodeRules(eventLampPerMille: 0),
            grantClueScroll: { _, _, _, _ in throw SeamFailure() }
        )
        // From 0 to 6 walks through the campfire (leg 2), the merchant (leg
        // 3), the gather at the crossing (leg 4) and the treasure (leg 5)
        // before the event (leg 6) throws.
        await #expect(throws: SeamFailure.self) {
            _ = try await store.spend(regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner)
        }

        let state = try await store.state(for: .owner)
        #expect(state.position == 0)
        #expect(state.respawnLeg == nil)
        #expect(state.balance == Journey.movePoints(baseSessionXP: Self.generousBaseXP, multiplier: 1))

        let spendRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journey_spend WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(spendRows == 0)

        let nodeEventRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(nodeEventRows == 0)

        let gatherRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM journey_gather WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(gatherRows == 0)

        let bagRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ?", arguments: [UserID.owner.rawValue])
        }
        #expect(bagRows == 0)
    }

    @Test("A second user's node behaviours and respawn point are invisible to the first")
    func secondUsersNodeEventsAreInvisible() async throws {
        let other = try UserID("other-user")
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w-owner", user: .owner, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-owner", user: .owner, numerator: 1, denominator: 1, at: end)
        try await insertWorkout(database, workoutID: "w-other", user: other, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w-other", user: other, numerator: 1, denominator: 1, at: end)
        let store = SQLiteJourneyStore(database: database)

        _ = try await store.spend(regionID: "lowlands", toLeg: 2, ordinal: 1, at: end, for: .owner)

        let otherState = try await store.state(for: other)
        #expect(otherState.respawnLeg == nil)
        #expect(otherState.position == 0)

        // The owner walks all the way to the treasure at leg 5 first and
        // claims it — leaving a `journey_node_event` row under `.owner`'s
        // `user_id` at that exact `(region, leg, kind)` — before the other
        // user ever reaches it. If `nodeEventAlreadyClaimed`'s query forgot
        // its `user_id` predicate, the other user's own visit below would
        // wrongly read back as already claimed by the owner's row (fixer
        // pass M3).
        guard case .spent(let ownerTreasureResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 2, at: end, for: .owner
        ) else {
            Issue.record("Expected owner's spend to leg 5 to succeed")
            return
        }
        #expect(ownerTreasureResponse.arrivals.last?.outcome?.item != nil)

        guard case .spent(let otherResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: other
        ) else {
            Issue.record("Expected other's spend to succeed")
            return
        }
        // Other's own treasure at leg 5 is freshly claimed — the owner's
        // own claim moments earlier has no bearing on it.
        #expect(otherResponse.arrivals.last?.outcome?.item != nil)
        #expect(otherResponse.arrivals.last?.outcome != .alreadyClaimed)

        let auditRows = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM journey_node_event WHERE kind = 'treasure' AND leg = 5"
            )
        }
        #expect(auditRows == 2)

        let ownerState = try await store.state(for: .owner)
        #expect(ownerState.respawnLeg == 2)
    }

    // MARK: The event node seam, wired for real (SEAM)

    @Test("A production SQLiteStoreSet's event node grants a real clue scroll through the wired seam")
    func eventNodeSeamIsWiredThroughAProductionSQLiteStoreSet() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: Self.generousBaseXP, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )

        // `eventLampPerMille: 0` forces the event leg's roll to take the
        // clue-scroll branch every time, rather than the lamp — the same
        // forcing `eventGrantsAClueScrollThroughTheSeam` above uses, but
        // here through the real `SQLiteStoreSet.journey`, not a recording
        // stand-in for the seam.
        let storeSet = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            nodeRules: JourneyNodeRules(eventLampPerMille: 0),
            refreshExerciseTemplates: { [] }
        )

        guard case .spent(let response) = try await storeSet.journey.spend(
            regionID: "lowlands", toLeg: 6, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }

        guard let ref = response.arrivals.last?.outcome?.clueScroll else {
            Issue.record(
                "Expected the event leg to grant a clue scroll, got \(String(describing: response.arrivals.last?.outcome))"
            )
            return
        }
        #expect(ref == "lowlands:6")

        let row = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db, sql: "SELECT source, source_ref FROM clue_scroll WHERE source_ref = ?",
                arguments: [ref]
            )
        }
        #expect(row?["source"] == "event")
        #expect(row?["source_ref"] == "lowlands:6")
    }

    // MARK: Helpers

    private func makeFundedStore(
        nodeRules: JourneyNodeRules = .default,
        grantClueScroll: (@Sendable (Database, UserID, Date, String) throws -> String?)? = nil
    ) async throws -> (IronroadDatabase, SQLiteJourneyStore) {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w1", user: .owner, baseXP: Self.generousBaseXP, endedAt: end)
        try await finalizeApplied(database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end)
        let store = SQLiteJourneyStore(database: database, nodeRules: nodeRules, grantClueScroll: grantClueScroll)
        return (database, store)
    }

    /// Seeds a `journey_node_event` row directly, bypassing the store, to
    /// simulate a claim that already exists — see the once-only tests
    /// above for why a genuine second visit cannot yet be produced through
    /// the store's own API.
    private func seedNodeEvent(
        _ database: IronroadDatabase, kind: String, leg: Int,
        itemID: String? = nil, quantity: Int? = nil, clueScrollRef: String? = nil,
        regionID: String = "lowlands"
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO journey_node_event
                        (user_id, region_id, leg, kind, spend_ordinal, item_id, quantity,
                         clue_scroll_ref, occurred_at)
                    VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?)
                    """,
                arguments: [
                    UserID.owner.rawValue, regionID, leg, kind, itemID, quantity, clueScrollRef,
                    self.end.timeIntervalSince1970
                ]
            )
        }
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
    /// full attestation protocol — this suite is about node behaviours, not
    /// Energy finalisation, which has its own suite.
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
