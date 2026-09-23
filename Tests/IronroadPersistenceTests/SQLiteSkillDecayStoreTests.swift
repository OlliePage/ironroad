import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

// A midnight UTC instant, so every day boundary this suite reasons about is
// exact rather than fighting an arbitrary time-of-day offset.
private let dayZero = Date(timeIntervalSince1970: 86_400 * 19_700)
private let secondsPerDay: Double = 86_400
private let liftingRules = SkillDecay.Rules.default.lifting

private func peakXP(forLevel level: Int) -> Double {
    Double(LevelCurve.xp(forLevel: level))
}

@Suite("SQLite skill decay store")
struct SQLiteSkillDecayStoreTests {

    @Test("Legacy decay uses only its account's Energy outcome", arguments: [false, true], [false, true])
    func energyOutcomeIsAccountScoped(sameAccount: Bool, pending: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let otherUser = try UserID("other-user")
        let outcomeUser = sameAccount ? UserID.owner : otherUser
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "shared-id", xpBySkill: [.chest: 100_000],
            kind: .earned, occurredAt: dayZero, for: .owner
        )

        // The legacy schema keys workout parents globally, but scopes XP
        // events and Energy outcomes independently. Its foreign keys permit
        // this mismatch; public append does not support a second same-ID award.
        // No raw scoring input is seeded, so evaluate uses the legacy path.
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO workout_log (workout_id, user_id, title, started_at, ended_at)
                VALUES ('shared-id', ?, 'Legacy workout', ?, ?)
                """, arguments: [outcomeUser.rawValue, dayZero.timeIntervalSince1970, dayZero.timeIntervalSince1970])
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit
                    (workout_id, user_id, started_at, occurred_at, title, cost, formula_version)
                VALUES ('shared-id', ?, ?, ?, 'Legacy workout', 10, 1)
                """, arguments: [outcomeUser.rawValue, dayZero.timeIntervalSince1970, dayZero.timeIntervalSince1970])
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome
                    (workout_id, user_id, challenge, status, deadline_at, multiplier_numerator,
                     multiplier_denominator, formula_version, evidence_version, issued_energy_rules_version)
                VALUES ('shared-id', ?, 'decay-scope', 'pending', ?, 1, 1, 1, 1, 1)
                """, arguments: [outcomeUser.rawValue, dayZero.timeIntervalSince1970 + 3_600])
            if !pending {
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied', pre_workout_balance = 0, tier = 'exhausted',
                        multiplier_numerator = 1, multiplier_denominator = 4,
                        energy_rules_version = 1, store_instance_id = 'legacy-phone',
                        ledger_revision = 1, workout_cursor = 1, computed_at = ?,
                        evidence_status = 'complete', finalized_at = ?
                    WHERE workout_id = 'shared-id' AND user_id = ?
                    """, arguments: [dayZero.timeIntervalSince1970, dayZero.timeIntervalSince1970, outcomeUser.rawValue])
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }

        // One day of grace, then one half-life, with the floor at level 1:
        // exactly half the eligible peak is removed. A local pending outcome
        // holds progression at zero; an absent local outcome is neutral.
        let rules = SkillDecay.Rules(lifting: .init(graceDays: 1, halfLifeDays: 1, floorLevelsBelowPeak: 99))
        let store = SQLiteSkillDecayStore(database: database, rules: rules)
        let checkpoint = dayZero.addingTimeInterval(2 * secondsPerDay)
        let expectedRemoved = sameAccount ? (pending ? 0.0 : 12_500.0) : 50_000.0
        let batch = try await store.evaluate(at: checkpoint, for: .owner)
        #expect(abs(batch.totalXPRemoved - expectedRemoved) < 0.001)
        let totals = try await store.decayedBySkill(for: .owner)
        #expect(abs((totals[.chest] ?? 0) - expectedRemoved) < 0.001)
        #expect(try await store.decayedBySkill(for: otherUser).isEmpty)
        let repeated = try await store.evaluate(at: checkpoint, for: .owner)
        #expect(repeated.appendedRowCount == 0)
        #expect(repeated.totalXPRemoved == 0)
    }

    @Test("Two evaluations on the same day append once")
    func twoEvaluationsSameDayAppendOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)

        let first = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(first.appendedRowCount > 0)

        // Same calendar day, a few hours later.
        let sameDayLater = thirtyDaysOn.addingTimeInterval(3 * 60 * 60)
        let second = try await decayStore.evaluate(at: sameDayLater, for: .owner)
        #expect(second.appendedRowCount == 0)
        #expect(second.totalXPRemoved == 0)
    }

    @Test("A thirty-day catch-up appends more than one row, and the cumulative total matches the pure projection")
    func thirtyDayCatchUpMatchesPureProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let peak = peakXP(forLevel: 50)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peak],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)

        // Grace is 21 days, so nine or ten calendar-day checkpoints fall
        // past it by day 30 — well more than the single lump sum a naive
        // "just insert one row" implementation would produce.
        #expect(batch.appendedRowCount > 1)

        let decayed = try await decayStore.decayedBySkill(for: .owner)
        let cumulativeRemoved = decayed[.chest] ?? 0
        #expect(abs(cumulativeRemoved - batch.totalXPRemoved) < 0.001)

        let pureProjection = SkillDecay.projection(
            peakXP: peak, lastFedAt: dayZero, evaluatedAt: thirtyDaysOn, rules: liftingRules
        )
        let expectedRemoved = peak - pureProjection
        #expect(abs(cumulativeRemoved - expectedRemoved) < 0.001)

        // Monotone: a later evaluation only ever removes more, never less.
        let sixtyDaysOn = dayZero.addingTimeInterval(60 * secondsPerDay)
        try await decayStore.evaluate(at: sixtyDaysOn, for: .owner)
        let laterDecayed = try await decayStore.decayedBySkill(for: .owner)[.chest] ?? 0
        #expect(laterDecayed >= cumulativeRemoved)
    }

    @Test("A session appended after decay resets grace: no new rows until grace elapses again")
    func sessionResetsGrace() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let firstBatch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(firstBatch.appendedRowCount > 0)

        // A fresh session the next day resets `lastFedAt`.
        let freshSession = dayZero.addingTimeInterval(31 * secondsPerDay)
        try await xpStore.append(
            workoutID: "w2",
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: freshSession,
            for: .owner
        )

        // A day later, still well inside the new 21-day grace: nothing new.
        let dayAfterSession = freshSession.addingTimeInterval(secondsPerDay)
        let secondBatch = try await decayStore.evaluate(at: dayAfterSession, for: .owner)
        #expect(secondBatch.appendedRowCount == 0)
        #expect(secondBatch.totalXPRemoved == 0)
    }

    @Test("A second user's decay rows are invisible to the first")
    func secondUserInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let otherUser = try UserID("other-user")
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )
        try await xpStore.append(
            workoutID: "w1-other-user",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: otherUser
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)

        let ownerDecayed = try await decayStore.decayedBySkill(for: .owner)
        let otherDecayed = try await decayStore.decayedBySkill(for: otherUser)
        #expect((ownerDecayed[.chest] ?? 0) > 0)
        #expect(otherDecayed[.chest] == nil)
    }

    @Test("Deleting every decay row restores the pre-decay totals exactly")
    func deletingDecayRestoresTotals() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1",
            xpBySkill: [.chest: peakXP(forLevel: 50)],
            kind: .earned,
            occurredAt: dayZero,
            for: .owner
        )

        let beforeDecay = try await xpStore.totals(for: .owner)
        let chestBefore = try #require(beforeDecay.first { $0.skill == .chest })
        #expect(chestBefore.decayed == 0)

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(batch.totalXPRemoved > 0)

        let afterDecay = try await xpStore.totals(for: .owner)
        let chestAfter = try #require(afterDecay.first { $0.skill == .chest })
        #expect(chestAfter.decayed > 0)
        #expect(chestAfter.total < chestBefore.total)
        #expect(chestAfter.level < chestBefore.level)
        #expect(chestAfter.peakLevel == chestBefore.level)

        // No store API deletes a decay row — this reaches around it, on
        // purpose, to prove the projection discipline: the log is what
        // decay *is*, so removing it must restore the earned history
        // exactly, with nothing else to reconcile.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM skill_decay_event")
        }

        let restored = try await xpStore.totals(for: .owner)
        let chestRestored = try #require(restored.first { $0.skill == .chest })
        #expect(chestRestored == chestBefore)
    }

    private func seedPause(_ database: IronroadDatabase, start: Date, end: Date, id: String = "p1") async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [
                    UserID.owner.rawValue, id, start.timeIntervalSince1970, end.timeIntervalSince1970,
                    start.timeIntervalSince1970
                ])
        }
    }

    @Test("A pause spanning grace removes nothing")
    func pauseSpanningGraceRemovesNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1", xpBySkill: [.chest: peakXP(forLevel: 50)], kind: .earned, occurredAt: dayZero, for: .owner
        )

        // A 25-day pause starting the day the skill was last fed -- longer
        // on its own than lifting's 21-day grace.
        try await seedPause(
            database, start: dayZero, end: dayZero.addingTimeInterval(25 * secondsPerDay)
        )

        let decayStore = SQLiteSkillDecayStore(database: database)
        let thirtyDaysOn = dayZero.addingTimeInterval(30 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: thirtyDaysOn, for: .owner)
        #expect(batch.appendedRowCount == 0)
        #expect(batch.totalXPRemoved == 0)
        #expect(try await decayStore.decayedBySkill(for: .owner)[.chest] == nil)
    }

    @Test("A pause in the middle of decay delays the cumulative total by exactly its own length")
    func pauseInTheMiddleDelaysTheTotal() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let peak = peakXP(forLevel: 50)
        try await xpStore.append(
            workoutID: "w1", xpBySkill: [.chest: peak], kind: .earned, occurredAt: dayZero, for: .owner
        )

        // A five-day pause starting ten days past grace (21 days), well
        // into the decay period.
        let pauseStart = dayZero.addingTimeInterval(31 * secondsPerDay)
        let pauseEnd = pauseStart.addingTimeInterval(5 * secondsPerDay)
        try await seedPause(database, start: pauseStart, end: pauseEnd)

        let decayStore = SQLiteSkillDecayStore(database: database)
        let checkpoint = dayZero.addingTimeInterval(60 * secondsPerDay)
        let batch = try await decayStore.evaluate(at: checkpoint, for: .owner)
        #expect(batch.appendedRowCount > 0)
        let pausedTotal = try await decayStore.decayedBySkill(for: .owner)[.chest] ?? 0

        // Exactly what an unpaused skill shows five days earlier -- the
        // pause's own length, since it lies entirely inside the decay
        // period and ends well before the checkpoint.
        let unpausedDatabase = try IronroadDatabase.inMemory()
        let unpausedXPStore = SQLiteSkillXPStore(database: unpausedDatabase)
        try await unpausedXPStore.append(
            workoutID: "w1", xpBySkill: [.chest: peak], kind: .earned, occurredAt: dayZero, for: .owner
        )
        let unpausedDecayStore = SQLiteSkillDecayStore(database: unpausedDatabase)
        _ = try await unpausedDecayStore.evaluate(
            at: checkpoint.addingTimeInterval(-5 * secondsPerDay), for: .owner
        )
        let unpausedTotal = try await unpausedDecayStore.decayedBySkill(for: .owner)[.chest] ?? 0

        #expect(abs(pausedTotal - unpausedTotal) < 0.001)
    }

    /// Exercises the grace-end helper indirectly through `evaluate`, as the
    /// file's other tests already do for the rest of this evaluator: a
    /// four-day pause starting three days before grace (21 days) would
    /// otherwise end pushes the first decayed row's `evaluated_day` later
    /// by exactly those four days.
    @Test("A pause overlapping the grace boundary moves the first decayed row by the pause's own length")
    func pauseOverlappingGraceBoundaryShiftsTheFirstRow() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "w1", xpBySkill: [.chest: peakXP(forLevel: 50)], kind: .earned, occurredAt: dayZero, for: .owner
        )
        let pauseStart = dayZero.addingTimeInterval(18 * secondsPerDay) // 3 days before day 21
        let pauseEnd = pauseStart.addingTimeInterval(4 * secondsPerDay)
        try await seedPause(database, start: pauseStart, end: pauseEnd)

        let decayStore = SQLiteSkillDecayStore(database: database)
        let checkpoint = dayZero.addingTimeInterval(40 * secondsPerDay)
        _ = try await decayStore.evaluate(at: checkpoint, for: .owner)

        let firstRow = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: """
                SELECT evaluated_day FROM skill_decay_event
                WHERE user_id = ? AND skill = ? ORDER BY CAST(evaluated_day AS INTEGER) LIMIT 1
                """, arguments: [UserID.owner.rawValue, Skill.chest.rawValue])
        }
        let dayZeroEpochDay = Int(dayZero.timeIntervalSince1970 / secondsPerDay)
        // Without the pause, the first row past grace would land on day 21
        // (grace's own length); the four-day pause pushes it to day 25.
        #expect(firstRow?["evaluated_day"] == String(dayZeroEpochDay + 25))
    }
}
