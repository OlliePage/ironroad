import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite journey store")
struct SQLiteJourneyStoreTests {
    private let start = Date(timeIntervalSince1970: 10_000)
    private let end = Date(timeIntervalSince1970: 10_600)
    private let deadline = Date(timeIntervalSince1970: 1_000_000)

    @Test("An award appears once a workout's outcome is terminal, and not before")
    func awardAppearsOnlyAfterTerminal() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 2_700, endedAt: end
        )
        let store = SQLiteJourneyStore(database: database)

        // Still pending: the workout earned real set XP, but no award.
        let pendingState = try await store.state(for: .owner)
        #expect(pendingState.balance == 0)
        #expect(pendingState.spendable == 0)

        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )

        let terminalState = try await store.state(for: .owner)
        #expect(terminalState.balance == Journey.movePoints(baseSessionXP: 2_700, multiplier: 1))
    }

    @Test("A workout with no Energy outcome row at all contributes nothing")
    func missingOutcomeContributesNothing() async throws {
        // Neither pending nor terminal: a trace with no outcome row must not
        // be read as terminal at full multiplier.
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try claimAward(workoutID: "w1", kind: .earned, occurredAt: end, in: db, for: .owner)
            try db.execute(
                sql: """
                    INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                    VALUES ('w1', 'earned', 'Workout', ?, ?, ?)
                    """,
                arguments: [end.timeIntervalSince1970, end.timeIntervalSince1970, UserID.owner.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                    VALUES ('w1', 0, 'Bench Press', NULL, ?)
                    """,
                arguments: [UserID.owner.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set
                        (workout_id, exercise_index, set_index, set_type, weight_kg, repetitions, is_scored, user_id)
                    VALUES ('w1', 0, 0, 'normal', 100, 5, 1, ?)
                    """,
                arguments: [UserID.owner.rawValue]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set_xp (workout_id, exercise_index, set_index, skill, xp, user_id)
                    VALUES ('w1', 0, 0, 'chest', 50000, ?)
                    """,
                arguments: [UserID.owner.rawValue]
            )
        }
        let store = SQLiteJourneyStore(database: database)
        let state = try await store.state(for: .owner)
        #expect(state.balance == 0)
    }

    @Test("A terminal outcome's multiplier reaches the Move Point figure")
    func terminalMultiplierIsApplied() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 20_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 4, at: end
        )
        let store = SQLiteJourneyStore(database: database)
        let state = try await store.state(for: .owner)
        #expect(state.balance == Journey.movePoints(baseSessionXP: 20_000, multiplier: 0.25))
    }

    @Test("A duplicate ordinal is rejected")
    func duplicateOrdinalIsRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 50_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        let store = SQLiteJourneyStore(database: database)

        let first = try await store.spend(
            regionID: "lowlands", toLeg: 1, ordinal: 1, at: end, for: .owner
        )
        guard case .spent = first else {
            Issue.record("Expected the first spend to succeed; got \(first)")
            return
        }

        let second = try await store.spend(
            regionID: "lowlands", toLeg: 2, ordinal: 1, at: end, for: .owner
        )
        #expect(second == .wrongOrdinal)
    }

    @Test("The read names the last spend ordinal and the leg cost, so a phone can spend and detect a landed retry")
    func readCarriesTheOrdinalAndLegCost() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 50_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        var constants = Journey.Constants.default
        constants.movePointsPerLeg = 2
        let store = SQLiteJourneyStore(database: database, constants: constants)

        let before = try await store.state(for: .owner)
        #expect(before.lastSpendOrdinal == 0, "no spend yet: the next ordinal is 1")
        #expect(before.movePointsPerLeg == 2)

        for ordinal: Int64 in 1...2 {
            guard case .spent = try await store.spend(
                regionID: "lowlands", toLeg: Int(ordinal), ordinal: ordinal, at: end, for: .owner
            ) else { Issue.record("expected spend \(ordinal) to land"); return }
        }
        let after = try await store.state(for: .owner)
        #expect(after.lastSpendOrdinal == 2)
        #expect(try await store.state(for: try UserID("someone_else")).lastSpendOrdinal == 0)
    }

    @Test("A leg past the region's last is refused, and the last leg is reachable")
    func legBeyondTheRegionIsInvalid() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 50_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        let store = SQLiteJourneyStore(database: database)
        let legCount = Journey.Constants.default.regionLegCount(for: "lowlands") ?? 0

        let beyond = try await store.spend(
            regionID: "lowlands", toLeg: legCount, ordinal: 1, at: end, for: .owner
        )
        #expect(beyond == .invalidLeg)

        let last = try await store.spend(
            regionID: "lowlands", toLeg: legCount - 1, ordinal: 1, at: end, for: .owner
        )
        guard case .spent(let state) = last else {
            Issue.record("Expected the last leg to be reachable; got \(last)")
            return
        }
        #expect(state.position == legCount - 1)
    }

    @Test("A second user's spends are invisible")
    func secondUsersSpendsAreInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("other-user")

        try await insertWorkout(
            database, workoutID: "owner-workout", user: .owner, baseXP: 50_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "owner-workout", user: .owner,
            numerator: 1, denominator: 1, at: end
        )
        try await insertWorkout(
            database, workoutID: "other-workout", user: other, baseXP: 5_000, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "other-workout", user: other,
            numerator: 1, denominator: 1, at: end
        )

        let store = SQLiteJourneyStore(database: database)

        // Both users spend ordinal 1. If the log were not scoped by
        // account, the second insert would collide with the first on
        // `UNIQUE (user_id, ordinal)`.
        let ownerSpend = try await store.spend(
            regionID: "lowlands", toLeg: 1, ordinal: 1, at: end, for: .owner
        )
        let otherSpend = try await store.spend(
            regionID: "lowlands", toLeg: 1, ordinal: 1, at: end, for: other
        )
        guard case .spent(let ownerState) = ownerSpend else {
            Issue.record("Expected owner's spend to succeed; got \(ownerSpend)")
            return
        }
        guard case .spent(let otherState) = otherSpend else {
            Issue.record("Expected other's spend to succeed; got \(otherSpend)")
            return
        }

        #expect(ownerState.position == 1)
        #expect(otherState.position == 1)
        #expect(ownerState.balance == 50 - 1)
        #expect(otherState.balance == 5 - 1)

        // `ownerState`/`otherState` are now `JourneySpendResponsePayload`
        // (Decision 6 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`
        // added `arrivals`), so `GET /journey`'s `JourneyStatePayload` is
        // compared field by field rather than by full struct equality.
        let ownerRead = try await store.state(for: .owner)
        let otherRead = try await store.state(for: other)
        #expect(ownerRead.balance == ownerState.balance)
        #expect(ownerRead.position == ownerState.position)
        #expect(ownerRead.regionID == ownerState.regionID)
        #expect(ownerRead.spendable == ownerState.spendable)
        #expect(ownerRead.respawnLeg == ownerState.respawnLeg)
        #expect(ownerRead.nodeKind == ownerState.nodeKind)
        #expect(otherRead.balance == otherState.balance)
        #expect(otherRead.position == otherState.position)
        #expect(otherRead.regionID == otherState.regionID)
        #expect(otherRead.spendable == otherState.spendable)
        #expect(otherRead.respawnLeg == otherState.respawnLeg)
        #expect(otherRead.nodeKind == otherState.nodeKind)
    }

    // MARK: The store's seeding is pinned, per-user (fixer pass M1)

    @Test("The treasure at leg 5 is exactly the seeded stream's own pick — a golden value")
    func treasureAtLegFiveIsGolden() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database, workoutID: "w1", user: .owner, baseXP: 50_000, endedAt: end)
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        let store = SQLiteJourneyStore(database: database)

        guard case .spent(let response) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected the spend to succeed")
            return
        }
        // Computed once, directly from the real stream:
        // `SeededStream(seed: FNV1a64.hash(Array(UserID.owner.rawValue
        // .utf8)), name: "treasure:lowlands", ordinals: [5])` drawn over
        // `TreasureTable.default`. This value moves only if `.owner`'s raw
        // value, the "treasure:<region>" stream name, or
        // `TreasureTable.default`'s own entries move — any of which is a
        // deliberate recalibration, not an accident.
        #expect(response.arrivals.last?.outcome?.item?.itemID == "stew")
    }

    @Test("Two different users draw different treasure at the same leg")
    func treasureDiffersBetweenUsers() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("other-user")
        try await insertWorkout(database, workoutID: "w1", user: .owner, baseXP: 50_000, endedAt: end)
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        try await insertWorkout(database, workoutID: "w2", user: other, baseXP: 50_000, endedAt: end)
        try await finalizeApplied(
            database, workoutID: "w2", user: other, numerator: 1, denominator: 1, at: end
        )
        let store = SQLiteJourneyStore(database: database)

        guard case .spent(let ownerResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: .owner
        ) else {
            Issue.record("Expected owner's spend to succeed")
            return
        }
        guard case .spent(let otherResponse) = try await store.spend(
            regionID: "lowlands", toLeg: 5, ordinal: 1, at: end, for: other
        ) else {
            Issue.record("Expected other's spend to succeed")
            return
        }
        // At least one of the treasure or event legs must differ between
        // two users; leg 5 (treasure) already does, per the golden value
        // above and its counterpart for `other-user`.
        #expect(
            ownerResponse.arrivals.last?.outcome?.item?.itemID
                != otherResponse.arrivals.last?.outcome?.item?.itemID
        )
    }

    @Test("Reprocessing the same workout leaves its award unchanged")
    func reprocessingLeavesAwardUnchanged() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(
            database, workoutID: "w1", user: .owner, baseXP: 2_700, endedAt: end
        )
        try await finalizeApplied(
            database, workoutID: "w1", user: .owner, numerator: 1, denominator: 1, at: end
        )
        let store = SQLiteJourneyStore(database: database)
        let before = try await store.state(for: .owner)

        // A replayed webhook attempts to score the same workout and kind
        // again. `xp_award`'s uniqueness rejects it before any table
        // changes, exactly as it does for every other ingest replay.
        await #expect(throws: DuplicateXPAppend.self) {
            try await database.writer.write { db in
                try claimAward(
                    workoutID: "w1", kind: .earned, occurredAt: end, in: db, for: .owner
                )
            }
        }

        let after = try await store.state(for: .owner)
        #expect(after.balance == before.balance)
    }

    // MARK: Helpers

    /// Writes one scored workout directly, threading the real `user` through
    /// every table itself — rather than through
    /// `SQLiteWorkoutScoreStore.commit(...,workout:,recoveryEnergyDebit:)`,
    /// whose `writeWorkoutHistory` helper does not accept a user and so
    /// always writes `workout_log`/`workout_exercise`/`workout_set`/
    /// `workout_set_xp` under the column default (`owner`) regardless of who
    /// the workout truly belongs to. That gap is pre-existing, outside this
    /// workstream's file list, and orthogonal to the journey store itself
    /// (`workout_set_xp.user_id` is what `readAwards` predicates on), so this
    /// suite reuses the store layer's correctly-scoped internal helpers
    /// (`claimAward`, `write(xpBySkill:...)`,
    /// `writeRecoveryEnergyWorkoutDebit`) directly instead of relying on it.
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
    /// full attestation protocol: this suite is about the journey store's
    /// read model, not Energy finalisation, which has its own suite.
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
