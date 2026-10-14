import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Loot of one activity with every id stripped, so two databases whose
/// activities were founded by different records can be compared.
private func loot(_ database: IronroadDatabase) throws -> [String] {
    try database.writer.read { db in
        let id = try String.fetchOne(db, sql: "SELECT activity_id FROM activity_settlement") ?? ""
        return try Row.fetchAll(db, sql: "SELECT entry_index, roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT item_id, quantity, roll, chance FROM session_drop WHERE workout_id = ? ORDER BY item_id", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT skill, roll, chance FROM skill_pet ORDER BY skill").map(\.description)
            + Row.fetchAll(db, sql: "SELECT current_units, eligible_units, forged FROM kinetics_forge WHERE workout_id = ?", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT item_id, base_workout_xp FROM equipment_pilot_roll WHERE workout_id = ? ORDER BY item_id", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT template FROM clue_scroll WHERE source_ref = ?", arguments: [id]).map(\.description)
            + Row.fetchAll(db, sql: "SELECT seed_key, loot_base_xp, cause FROM activity_settlement").map(\.description)
    }
}

private func settleDue(_ database: IronroadDatabase, at now: Date) throws -> Int {
    try database.writer.write { db in
        try settleDueActivities(now: now, rules: .init(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                                finalizer: SQLiteWorkoutOutcomeFinalizer(content: EnglishWorkoutOutcomeContentV1(), deliveryCreationEnabled: false),
                                bodyMassResolver: { _, _, _ in nil },
                                in: db, for: .owner)
    }
}

private func seedPendingEnergy(workoutID: String, in db: Database) throws {
    // The debit's FK needs its own `workout_log` row (which itself needs an
    // `xp_award` marker); the activity fixtures in this file never commit a
    // real Hevy workout for "w".
    try claimAward(workoutID: workoutID, kind: .earned, occurredAt: t0.addingTimeInterval(5400), in: db, for: .owner)
    try writeWorkoutHistory(
        WorkoutDetailPayload(id: workoutID, title: "w", startedAt: t0, endedAt: t0.addingTimeInterval(5400),
                             attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil),
        scoringVersion: 6, to: db, for: .owner
    )
    try writeRecoveryEnergyWorkoutDebit(
        RecoveryEnergyWorkoutDebit(workoutID: workoutID, occurredAt: t0.addingTimeInterval(5400), title: "w", cost: 10, formulaVersion: 1),
        pendingXPDeadlineAt: t0.addingTimeInterval(999_999_999), finalizationPolicy: .immediateNeutral, to: db, for: .owner
    )
}

/// Review finding 8 (PR #187, 28 Sep 2026): this used to call
/// `finalizeNeutralUnavailable`, which always finalises at the neutral 1/1
/// regardless of the `numerator`/`denominator` passed in, so a test naming
/// itself "at 3/4" was silently finalising at 1/1 instead. Applies the
/// requested tier directly, the same way `SQLiteActivityAwardTests.swift`'s
/// `applyEnergy` does.
private func finalizeEnergy(workoutID: String, numerator: Int, denominator: Int, in db: Database) throws {
    try db.execute(sql: """
        UPDATE recovery_energy_xp_outcome
        SET status = 'applied', pre_workout_balance = 100, tier = 'freshLegs',
            multiplier_numerator = ?, multiplier_denominator = ?, energy_rules_version = 1,
            store_instance_id = 'settlement-test', ledger_revision = 1, workout_cursor = 1,
            computed_at = ?, evidence_status = 'complete', finalized_at = ?
        WHERE user_id = ? AND workout_id = ?
        """, arguments: [numerator, denominator, t0.addingTimeInterval(999_999_999).timeIntervalSince1970,
                         t0.addingTimeInterval(999_999_999).timeIntervalSince1970, UserID.owner.rawValue, workoutID])
}

@Suite("Activity settlement: one loot roll per activity")
struct ActivitySettlementTests {

    @Test func seedDependsOnlyOnTheSettledRecordSet() {
        let a = ActivitySettlement.seed(user: .owner, recordIDs: ["hevy-w-4", "health-a"])
        let b = ActivitySettlement.seed(user: .owner, recordIDs: ["health-a", "hevy-w-4"])
        #expect(a == b)
        #expect(a != ActivitySettlement.seed(user: .owner, recordIDs: ["hevy-w-4"]))
    }

    @Test func nothingIsRolledBeforeSettlement() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        #expect(try loot(database).isEmpty)
        #expect(try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600 - 1)) == 0)
    }

    @Test func lootIsIdenticalWhenADoubtfulMatchIsAnsweredSameInEitherOrder() throws {
        func run(_ order: [ActivityAwardRequest], question: String) throws -> [String] {
            let database = try IronroadDatabase.inMemory()
            for request in order { try arrive(request, database) }
            _ = try database.writer.write { db in
                try answerActivityQuestion(recordID: question, answer: .same, answeredAt: t0.addingTimeInterval(9000), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            }
            return try loot(database)
        }
        let a = try run([hevyRow(), healthRow(metres: 800)], question: "health-a")
        let b = try run([healthRow(metres: 800), hevyRow()], question: "hevy-w-4")
        #expect(!a.isEmpty && a == b)
    }

    @Test func separateAnswerGivesTheSecondActivityItsOwnLoot() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        _ = try database.writer.write { db in
            try answerActivityQuestion(recordID: "health-a", answer: .separate, answeredAt: t0.addingTimeInterval(9000), bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        #expect(try settleDue(database, at: t0.addingTimeInterval(86_400)) == 2)
        let keys = try database.writer.read { db in try String.fetchAll(db, sql: "SELECT seed_key FROM activity_settlement ORDER BY seed_key") }
        #expect(keys == ["health-a", "hevy-w-4"])
    }

    @Test func lootIsIdenticalWhicheverRecordArrivesFirst() throws {
        let hevyFirst = try IronroadDatabase.inMemory(), healthFirst = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyFirst); try arrive(healthRow(watts: 110), hevyFirst)
        try arrive(healthRow(watts: 110), healthFirst); try arrive(hevyRow(), healthFirst)
        let snapshot = try loot(hevyFirst)
        #expect(!snapshot.isEmpty)
        #expect(snapshot == (try loot(healthFirst)))
    }

    @Test func aCompleteActivitySettlesInTheLinkingTransaction() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(), database)
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement") } == "complete")
    }

    @Test func aSingleSourceActivitySettlesOnceAtTheDeadline() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database)
        let due = t0.addingTimeInterval(5400 + 6 * 3600)
        #expect(try loot(database).isEmpty)
        #expect(try settleDue(database, at: due) == 1)
        let first = try loot(database)
        #expect(!first.isEmpty)
        #expect(try settleDue(database, at: due.addingTimeInterval(3600)) == 0)
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: due.addingTimeInterval(7200), in: db, for: .owner)
        }
        #expect(try loot(database) == first)
        #expect(try database.writer.read { db in try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement") } == "deadline")
    }

    @Test func pendingQuestionHoldsSettlementUntilAnsweredOrDue() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), database); try arrive(healthRow(metres: 800), database)
        #expect(try loot(database).isEmpty)
        #expect(try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600)) == 1)
    }

    @Test func lateLinkAfterSettlementLeavesLootStanding() throws {
        let database = try IronroadDatabase.inMemory()
        try arrive(hevyRow(active: 300, metres: nil), database)
        _ = try settleDue(database, at: t0.addingTimeInterval(5400 + 6 * 3600))
        let settled = try loot(database)
        let baseBefore = try state(database).base
        try arrive(healthRow(), database)                          // arrives a day late
        #expect(try state(database).base != baseBefore)            // XP still follows D5
        #expect(try loot(database) == settled)                     // loot does not
    }

    @Test func hevyActivityWaitsForItsWorkoutsEnergy() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in try seedPendingEnergy(workoutID: "w", in: db) }
        try arrive(hevyRow(), database); try arrive(healthRow(), database)
        #expect(try loot(database).isEmpty)
        try database.writer.write { db in try finalizeEnergy(workoutID: "w", numerator: 1, denominator: 1, in: db) }
        #expect(try settleDue(database, at: t0.addingTimeInterval(9000)) == 1)
    }

    @Test func roadwardenArrivesAtSettlementWhicheverOrder() async throws {
        let rules = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
        let workoutUUID = "c9a1b2d3-0000-4000-8000-000000000001"
        func sourceRef(_ order: [ActivityAwardRequest]) async throws -> String? {
            let database = try IronroadDatabase.inMemory()
            try await SQLiteRandomEventStore(database: database, enabled: true)
                .setCapability(.init(roadwardenHealth: true), at: t0, for: .owner)
            for request in order { try arrive(request, database, randomEvents: rules) }
            return try await database.writer.read { db in try String.fetchOne(db, sql: "SELECT source_ref FROM random_event") }
        }
        let run = (
            hevyRow(activity: .running, active: 1800, metres: 5000),
            healthRow(activity: .running, active: 1805, metres: 4990, sourceWorkoutID: workoutUUID, duration: 1805)
        )
        let a = try await sourceRef([run.0, run.1]), b = try await sourceRef([run.1, run.0])
        #expect(a == "derived-\(workoutUUID)" && a == b)
    }

    @Test func hevyHeldActivityOpensNoOutcomeOfItsOwnButHealthOnlyDoes() throws {
        let hevyHeld = try IronroadDatabase.inMemory(), healthOnly = try IronroadDatabase.inMemory()
        try arrive(hevyRow(), hevyHeld); try arrive(healthRow(), hevyHeld)
        try arrive(healthRow(), healthOnly)
        _ = try settleDue(healthOnly, at: t0.addingTimeInterval(86_400))
        func outcomes(_ database: IronroadDatabase) throws -> Int {
            try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event WHERE workout_id LIKE 'activity-%'")! }
        }
        #expect(try outcomes(hevyHeld) == 0)
        #expect(try outcomes(healthOnly) == 1)
    }

    /// Review finding 5 (PR #187, 28 Sep 2026), re-review residual gap: a
    /// Hevy-held activity's pilot win now reaches the bag
    /// (`finalizeEquipmentDiscoveries` runs under the activity's own id,
    /// since it opens no outcome of its own to run it for), but the push was
    /// never queued — `SQLiteWorkoutOutcomeFinalizer`'s own
    /// `queueEquipmentDiscoveryPush` call only runs from
    /// `openAndFinishHealthOutcome`, which a Hevy-held activity never
    /// reaches. The win itself is seeded directly (the real draw is a
    /// low-probability RNG this test does not need to defeat); what is under
    /// test is only that settlement finalises and pushes it exactly as a
    /// workout that opens its own outcome would.
    @Test func hevyHeldActivityPilotWinSendsADiscoveryPush() throws {
        // Search fixture, not production behaviour: the settlement pilot
        // draw is an internal seeded stream with no injection point (unlike
        // `SQLiteDerivedAwardStore`'s own `pilotDropRoll`), so the only way
        // to exercise a real win deterministically is to pick a paying
        // record-id pair whose derived seed happens to win. Index 175
        // (re-searched on 14 Oct 2026, when the gear rolls were added after
        // the clue-scroll roll and moved the pilot draw) with scaled-up evidence (near the drop table's 40,000 XP chance cap)
        // was found offline (a brute-force search over indices, discarded)
        // to draw a real win; this pins that discovery so a future change to
        // the drop table or the seeded stream that silently loses the win
        // fails this test rather than leaving the fix unverified. What is
        // under test is only the code added for finding 5: that a Hevy-held
        // activity's win is both finalised and pushed — the search also
        // caught a second, worse defect this fix needed: the old required
        // `JOIN game_event ... state = 'terminal'` in
        // `readEquipmentDiscovery`/`list` made every real win on this path
        // throw `corruptStoredDiscovery` and roll back the whole settlement,
        // because a Hevy-held activity never opens a `game_event` of its own
        // (owner decision 6). Fixed alongside the push in
        // `SQLiteEquipmentDiscoveryStore.swift`.
        let database = try IronroadDatabase.inMemory()
        let hevy = hevyRow(175, active: 1500, metres: 5000)
        let health = healthRow("health-w175", active: 1525, metres: 4950, duration: 1600)
        let activityID = "activity-hevy-w-175"
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                """, arguments: [Data([1]), t0.timeIntervalSince1970])
        }
        _ = try database.writer.write { db in
            try resolveActivity(hevy, causeKey: "t:hevy175", recordedAt: t0.addingTimeInterval(5400),
                                bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        _ = try database.writer.write { db in
            try resolveActivity(health, causeKey: "t:health175", recordedAt: t0.addingTimeInterval(9000),
                                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(content: EnglishWorkoutOutcomeContentV1(), deliveryCreationEnabled: true),
                                bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        let (wonCount, finalizedWonCount, pushCount) = try database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_pilot_roll WHERE workout_id = ? AND won = 1", arguments: [activityID])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_pilot_roll WHERE workout_id = ? AND won = 1 AND finalized_at IS NOT NULL", arguments: [activityID])!,
             try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM equipment_discovery_push_delivery p
                JOIN equipment_discovery d ON d.id = p.event_id
                WHERE d.workout_id = ?
                """, arguments: [activityID])!)
        }
        #expect(wonCount >= 1, "fixture no longer wins; re-search a record-id pair")
        #expect(finalizedWonCount == wonCount)
        #expect(pushCount == wonCount)
    }
}
