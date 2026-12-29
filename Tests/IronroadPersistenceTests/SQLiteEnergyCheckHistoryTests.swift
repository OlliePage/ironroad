import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Immutable Energy check history")
struct SQLiteEnergyCheckHistoryTests {
    @Test func frozenHistoryIgnoresForeignOriginsChecksAndActivityRows() async throws {
        let database = try IronroadDatabase.inMemory()
        let fixture = SQLiteEnergyCheckReplayTests()
        let other = try UserID("history-other")
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { fixture.at })
        for (user, id) in [(UserID.owner, "own"), (other, "foreign")] {
            try await seedEnergyTestNotificationPreferences(database, user: user)
            try await fixture.process(database, id: id, at: fixture.at, sets: 2, cardio: true, cached: true, user: user)
            let challenge = try #require(try await store.pendingChallenges(limit: 1, for: user).challenges.first)
            _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: id,
                challenge: challenge.challenge, preWorkoutBalance: 7, energyRulesVersion: 1,
                storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
                computedAt: fixture.at, evidenceStatus: .complete), for: user)
        }
        let history = SQLiteWorkoutHistoryStore(database: database)
        let ledger = SQLiteSkillLedgerStore(database: database)
        let before = try #require(try await history.workout(id: "own", frozenOriginal: true, for: .owner))
        let rows = try await ledger.entries(for: .chest, awardLimit: 100, user: .owner).entries
        #expect(before.activities?.isEmpty == false && before.recoveryEnergyXP?.energyChecks?.count == 1)
        try await database.writer.write { db in
            // Legal same-source coordinates in another account must never join
            // through source_id, operation_key or activity_id without user_id.
            for table in ["energy_history_source", "energy_history_origin_amount", "activity", "activity_record", "activity_revision", "energy_history_adjustment"] {
                let columns = try db.columns(in: table).map(\.name)
                let select = columns.map { column -> String in
                    if column == "user_id" { return "'history-other'" }
                    if column == "projection_run_id" { return "(SELECT projection_run_id FROM recovery_energy_check WHERE user_id = 'history-other')" }
                    if column == "operation_key" { return "(SELECT operation_key FROM recovery_energy_check WHERE user_id = 'history-other')" }
                    if column == "amount" { return "900000" }
                    if column == "display_json" { return "json_set(display_json, '$.title', 'Foreign private title')" }
                    if table == "activity_record", column == "link_state" { return "'pending'" }
                    if table == "activity_revision", column == "revision" { return "999" }
                    return column
                }
                try db.execute(sql: "INSERT INTO \(table) (\(columns.joined(separator: ","))) SELECT \(select.joined(separator: ",")) FROM \(table) WHERE user_id = 'owner'")
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
        #expect(try await history.workout(id: "own", frozenOriginal: true, for: .owner) == before)
        #expect(try await ledger.entries(for: .chest, awardLimit: 100, user: .owner).entries == rows)
        #expect(try await history.workout(id: "foreign", frozenOriginal: true, for: .owner) == nil)
        try await assertCompleteHistory(database)
    }

    @Test func workoutLineKeepsScoredXPAfterCheck() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 22)
        let history = SQLiteWorkoutHistoryStore(database: database)
        let before = try #require(try await history.workout(id: "checked", for: .owner))
        #expect(before.frozenOriginal == false)
        #expect(try await history.workout(id: "checked", frozenOriginal: true, for: .owner)?.frozenOriginal == true)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 48), for: .owner)
        let after = try #require(try await history.workout(id: "checked", for: .owner))
        #expect(after.frozenOriginal == false, "Repricing XP cannot make unchanged source facts stale")
        #expect(after.attributions == before.attributions)
        #expect(after.exercises == before.exercises)
        #expect(after.recoveryEnergyXP?.preWorkoutBalance == 22)
        #expect(after.recoveryEnergyXP?.awardedXP == before.recoveryEnergyXP?.awardedXP)
        let check = try #require(after.recoveryEnergyXP?.energyChecks?.first)
        #expect(abs(check.xpChange - 113.08231218650449) < 1e-10)
        let canonical = try await database.writer.read { db in try readRecoveryEnergyXPOutcome(workoutID: "checked", for: .owner, from: db) }
        #expect(canonical?.preWorkoutBalance == 48 && canonical?.energyChecks == nil)
        let state = try await fixture.snapshot(database)
        _ = try await history.recentWorkouts(limit: 10, for: .owner)
        _ = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 1, user: .owner)
        #expect(try await fixture.snapshot(database) == state)
    }

    @Test("Changed source facts keep the complete protected receipt original", arguments: [
        "UPDATE workout_log SET title = 'Changed' WHERE workout_id = 'checked'",
        "UPDATE workout_log SET started_at = COALESCE(started_at, 0) + 1 WHERE workout_id = 'checked'",
        "UPDATE workout_log SET ended_at = ended_at + 1 WHERE workout_id = 'checked'",
        "UPDATE workout_exercise SET title = 'Changed' WHERE workout_id = 'checked'",
        "UPDATE workout_exercise SET template_id = 'changed' WHERE workout_id = 'checked'",
        "PRAGMA defer_foreign_keys = ON; UPDATE workout_exercise SET exercise_index = exercise_index + 100 WHERE workout_id = 'checked'; UPDATE workout_set SET exercise_index = exercise_index + 100 WHERE workout_id = 'checked'; UPDATE workout_set_xp SET exercise_index = exercise_index + 100 WHERE workout_id = 'checked'",
        "INSERT INTO workout_exercise(user_id, workout_id, exercise_index, title, template_id) SELECT user_id, workout_id, exercise_index + 100, title, template_id FROM workout_exercise WHERE workout_id = 'checked'",
        "UPDATE workout_set SET set_type = 'warmup' WHERE workout_id = 'checked'",
        "UPDATE workout_set SET weight_kg = COALESCE(weight_kg, 0) + 1 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET repetitions = COALESCE(repetitions, 0) + 1 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET distance_metres = 123 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET duration_seconds = 123 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET rpe = 9 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET is_scored = 0 WHERE workout_id = 'checked'",
        "UPDATE workout_set SET message = 'Changed' WHERE workout_id = 'checked'",
        "DELETE FROM workout_set_xp WHERE workout_id = 'checked'; UPDATE workout_set SET set_index = set_index + 100 WHERE workout_id = 'checked'",
        "DELETE FROM workout_set_xp WHERE workout_id = 'checked'; DELETE FROM workout_set WHERE workout_id = 'checked'"
    ])
    func changedSourceStaysOriginal(sql: String) async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 22)
        let history = SQLiteWorkoutHistoryStore(database: database)
        let original = try #require(try await history.workout(id: "checked", frozenOriginal: true, for: .owner))
        #expect(try await history.workout(id: "checked", for: .owner)?.frozenOriginal == false)
        #expect(try await history.frozenWorkoutIDs(among: ["checked", "unknown"], for: .owner).isEmpty)
        try await database.writer.write { db in try db.execute(sql: sql) }
        let after = try #require(try await history.workout(id: "checked", for: .owner))
        #expect(after == original, "Source edits must not relabel or rewrite original XP, Energy or trace")
        // The Log's rosette asks the same question of many workouts at once.
        #expect(try await history.frozenWorkoutIDs(among: ["checked", "unknown"], for: .owner) == ["checked"])
        #expect(try await history.frozenWorkoutIDs(among: ["unknown"], for: .owner).isEmpty)
        #expect(try await history.frozenWorkoutIDs(among: ["checked"], for: UserID("other")).isEmpty)
        #expect(try await history.workout(id: "checked", frozenOriginal: true, for: .owner) == original)
        #expect(try await history.workout(id: "checked", for: UserID("other")) == nil)
    }

    @Test func sourceClassificationDoesNotReadRepricedSkillXP() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        let history = SQLiteWorkoutHistoryStore(database: database)
        let before = try #require(try await history.workout(id: "checked", for: .owner))
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set_xp SET skill = 'future-skill' WHERE workout_id = 'checked' AND skill = 'chest'")
        }
        let after = try #require(try await history.workout(id: "checked", for: .owner))
        #expect(after == before, "Source classification must not parse or replace immutable XP with live XP")
        #expect(after.frozenOriginal == false)
    }

    @Test func floorAwardIsFoldedIntoCheckLine() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(seed: [.chest: 1000, .triceps: 300])
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 7), for: .owner)
        let page = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .chest, awardLimit: 100, user: .owner)
        #expect(page.entries.filter { $0.kind == "energy_check" }.count == 1)
        #expect(!page.entries.contains { $0.kind == "granted" && $0.workoutID.hasPrefix("energy-floor:") })
        let origin = try #require(page.entries.first { $0.kind == "earned" })
        #expect(abs(origin.xp - 340.09717950828417) < 1e-10)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(abs(page.entries.reduce(0) { $0 + $1.xp } - totals.first { $0.skill == .chest }!.total) < 1e-10)
        let original = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "checked", for: .owner)?.recoveryEnergyXP)
        #expect(original.status == .neutralUnavailable && original.tier == nil && original.preWorkoutBalance == nil)
    }

    /// The statements a read runs, listed again each time one runs again.
    private func statements(_ database: IronroadDatabase, during read: () async throws -> Void) async throws -> [String] {
        final class Log: @unchecked Sendable { var statements: [String] = [] }
        let log = Log()
        try await database.writer.write { db in
            db.trace { event in if case let .statement(statement) = event { log.statements.append(statement.sql) } }
        }
        try await read()
        try await database.writer.write { db in db.trace() }
        return log.statements
    }

    /// Every entry shows its stored original. Reading all of them again for each
    /// entry made the Log slower with every workout ever logged.
    @Test("The Log reads the stored originals once, and for each entry only what belongs to it")
    func storedOriginalsAreReadOnce() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        try await fixture.process(database, id: "checked", at: fixture.at, sets: 2, cardio: true, cached: true)
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { fixture.at })
        let challenge = try #require(try await store.pendingChallenges(limit: 1, for: .owner).challenges.first)
        _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
            challenge: challenge.challenge, preWorkoutBalance: 7, energyRulesVersion: 1,
            storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: fixture.at, evidenceStatus: .complete), for: .owner)
        for day in 1...2 {
            try await fixture.process(database, id: "day-\(day)", at: fixture.at.addingTimeInterval(Double(day) * 86_400), sets: 2, cardio: true)
        }
        // This one was scored before originals were stored.
        try await database.writer.write { db in
            for table in ["energy_history_adjustment", "energy_history_origin_amount", "energy_history_source"] {
                try db.execute(sql: "DELETE FROM \(table) WHERE source_id = ?", arguments: ["day-2"])
            }
        }

        let log = SQLiteWorkoutHistoryStore(database: database)
        let page = try await statements(database) {
            let ids = try await log.recentWorkouts(limit: 10, for: .owner).map(\.id)
            #expect(ids == ["day-2", "day-1", "checked"])
        }
        #expect(page.count { $0.contains("FROM energy_history_origin_amount") } == 1)
        #expect(page.count { $0.contains("operation_kind = 'energyCheck'") } == 1, "one entry has one check")
        #expect(!page.contains { $0.contains("FROM skill_decay_event") }, "every contribution was read for one entry's bonus")

        let adjustments = try #require(page.first { $0.contains("operation_kind <> 'energyCheck'") })
        let plan = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN \(adjustments)", arguments: StatementArguments(Array(repeating: "", count: adjustments.count { $0 == "?" })))
                .map { $0["detail"] as String }.filter { $0.contains("adjustment") }
        }
        #expect(!plan.isEmpty && plan.allSatisfy { $0.contains("source_id=?") }, "\(plan)")

        for id in ["day-2", "day-1", "checked"] {
            let detail = try await statements(database) {
                let entry = try await log.workout(id: id, for: .owner)
                #expect(entry != nil)
            }
            #expect(detail.count { $0.contains("FROM energy_history_origin_amount") } == 1, "\(id)")
        }
    }

    @Test func movePointsKeepInitialAwardedAmounts() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        try await fixture.process(database, id: "checked", at: fixture.at, sets: 12, cached: true)
        let journey = SQLiteJourneyStore(database: database)
        let before = try await journey.state(for: .owner)
        #expect(before.balance > 0)
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { fixture.at })
        let challenge = try #require(try await store.pendingChallenges(limit: 1, for: .owner).challenges.first)
        _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
            challenge: challenge.challenge, preWorkoutBalance: 7, energyRulesVersion: 1,
            storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: fixture.at, evidenceStatus: .complete), for: .owner)
        #expect(try await journey.state(for: .owner).balance == before.balance)
    }

    @Test func zeroNetChangedCheckSurvivesAndConfirmationIsHidden() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(xp: [.chest: 83])
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 7), for: .owner)
        let ledger = SQLiteSkillLedgerStore(database: database)
        let first = try await ledger.entries(for: .chest, awardLimit: 1, after: nil, user: .owner)
        #expect(first.entries.count == 1 && first.entries[0].kind == "energy_check")
        #expect(first.entries.first?.xp == 0)
        #expect(first.entries.first?.energyCheck?.levelKept == true)
        let cursor = try #require(first.nextCursor)
        for _ in 0..<10 {
            #expect(try await ledger.entries(for: .chest, awardLimit: 1, after: nil, user: .owner).nextCursor == cursor, "one place, one cursor")
        }
        let second = try await ledger.entries(for: .chest, awardLimit: 1, after: cursor, user: .owner)
        #expect(second.entries.first?.xp == 83 && !second.hasMore)
        #expect(try await ledger.entries(for: .back, awardLimit: 1, user: .owner).entries.isEmpty)
        let unchanged = try await fixture.fixture(balance: 22)
        _ = try await SQLiteRecoveryEnergyXPStore(database: unchanged, now: { fixture.now })
            .apply(fixture.attestation(balance: 25), for: .owner)
        #expect(try await SQLiteSkillLedgerStore(database: unchanged).entries(for: .chest, awardLimit: 1, user: .owner).entries.first?.kind == "earned")
    }

    @Test func mixedSignedHistoryPaginationCountsBeforeExpansion() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 22)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 48), for: .owner)
        for index in 0..<107 {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "lamp-\(index)",
                xpBySkill: [.chest: Double(index) + 0.125], kind: .granted, occurredAt: fixture.now, for: .owner)
        }
        let ledger = SQLiteSkillLedgerStore(database: database)
        var after: String?, entries: [SkillLedgerEntryPayload] = [], cursors = Set<String>()
        repeat {
            let page = try await ledger.entries(for: .chest, awardLimit: 3, after: after, user: .owner)
            #expect(page.hasMore == (page.nextCursor != nil))
            entries += page.entries
            after = page.nextCursor
            if let after { #expect(cursors.insert(after).inserted) }
        } while after != nil
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(entries.count == 109)
        let total = try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest }!.total
        #expect(abs(entries.reduce(0) { $0 + $1.xp } - total) < 1e-9)
        let cursor = try #require(cursors.first)
        await #expect(throws: SkillLedgerContinuationError.self) {
            try await ledger.entries(for: .back, awardLimit: 3, after: cursor, user: .owner)
        }
        await #expect(throws: SkillLedgerContinuationError.self) {
            try await ledger.entries(for: .chest, awardLimit: 3, includeDecayEvents: false, after: cursor, user: .owner)
        }
        await #expect(throws: SkillLedgerContinuationError.self) {
            try await ledger.entries(for: .chest, awardLimit: 3, after: cursor, user: UserID("other"))
        }
    }

    @Test func historySurvivesHevyEditAndDelete() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 22)
        let history = SQLiteWorkoutHistoryStore(database: database, now: { fixture.now })
        let before = try #require(try await history.workout(id: "checked", for: .owner))
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 48), for: .owner)
        let checkBytes = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM recovery_energy_check")
        }
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_exercise SET title = 'Edited bench' WHERE user_id = 'owner' AND workout_id = 'checked'")
            try db.execute(sql: "UPDATE workout_set SET repetitions = 8 WHERE user_id = 'owner' AND workout_id = 'checked'")
        }
        let edited = try #require(try await history.workout(id: "checked", frozenOriginal: true, for: .owner))
        #expect(edited.exercises == before.exercises)
        #expect(try await history.removeWorkout(id: "checked", for: .owner))
        #expect(try await history.workout(id: "checked", for: .owner) == nil)
        let removed = try #require(try await history.workout(id: "checked", frozenOriginal: true, for: .owner))
        #expect(removed.sourceRemoved == true && removed.exercises == before.exercises)
        #expect(try await history.workout(id: "checked", frozenOriginal: true, for: UserID("other")) == nil)
        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 100, user: .owner)
        #expect(page.entries.contains { $0.kind == "earned" && $0.sourceRemoved == true })
        let total = try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest }!.total
        #expect(abs(page.entries.reduce(0) { $0 + $1.xp } - total) < 1e-9)
        #expect(try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM recovery_energy_check") } == checkBytes)
    }

    @Test func ledgerRowsSumToTotalsAfterCappedCheckAndBothDecayPaths() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        try await fixture.process(database, id: "old", at: fixture.at.addingTimeInterval(-60 * 86400), sets: 20, back: true)
        try await fixture.process(database, id: "checked", at: fixture.at.addingTimeInterval(-86400), sets: 3, cardio: true, cached: true)
        try await fixture.process(database, id: "later", at: fixture.at.addingTimeInterval(-43200), sets: 3)
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { fixture.at })
        let challenge = try #require(try await store.pendingChallenges(limit: 1, for: .owner).challenges.first)
        _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
            challenge: challenge.challenge, preWorkoutBalance: 7, energyRulesVersion: 1, storeInstanceID: "phone",
            ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor, computedAt: fixture.at, evidenceStatus: .complete), for: .owner)
        try await assertCompleteHistory(database)
        try await fixture.process(database, id: "unprotected-later", at: fixture.at, sets: 2)
        try await assertCompleteHistory(database)
        let frozen = try await SQLiteWorkoutHistoryStore(database: database).workout(id: "checked", for: .owner)
        #expect(frozen?.activities?.isEmpty == false)
        let later = try await SQLiteWorkoutHistoryStore(database: database).workout(id: "later", for: .owner)
        #expect(later?.recoveryEnergyXP?.energyChecks?.isEmpty != false)
        let checkBytes = try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM recovery_energy_check") }
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 82 })
            .replay(fromDate: nil, reason: .weighIn, now: fixture.at.addingTimeInterval(1), causeKey: "history-mass-change", for: .owner)
        try await assertCompleteHistory(database)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 82 })
            .rescore(toScoringVersion: ScoringVersion.current.id, operationID: "energy-history-rescore-v7", now: fixture.at.addingTimeInterval(2), for: .owner)
        _ = try await SQLiteSkillDecayStore(database: database, bodyMassResolver: { _, _, _ in 82 })
            .evaluate(at: fixture.at.addingTimeInterval(30 * 86400), for: .owner)
        try await assertCompleteHistory(database)
        #expect(try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM recovery_energy_check") } == checkBytes)
        let current = try await SQLiteWorkoutHistoryStore(database: database).workout(id: "checked", for: .owner)
        #expect(current?.exercises == frozen?.exercises)
        #expect(current?.recoveryEnergyXP?.energyChecks == frozen?.recoveryEnergyXP?.energyChecks)

        let legacy = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: legacy).append(workoutID: "legacy", xpBySkill: [.chest: 1000],
            kind: .earned, occurredAt: fixture.at, for: .owner)
        _ = try await legacy.writer.write { db in
            try captureInitialEnergyHistory(source: .init(kind: "award", id: "legacy", capturedAt: fixture.at), in: db, for: .owner)
        }
        _ = try await SQLiteSkillDecayStore(database: legacy).evaluate(at: fixture.at.addingTimeInterval(30 * 86400), for: .owner)
        try await assertCompleteHistory(legacy)
    }

    @Test func protectedClampAfterDirectGrant() async throws {
        let database = try IronroadDatabase.inMemory()
        let at = Date(timeIntervalSince1970: 300)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: [.chest: 100], kind: .earned, occurredAt: at, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO skill_decay_event(user_id,skill,evaluated_day,xp_removed,occurred_at) VALUES ('owner','chest','0',120,300)")
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: at), in: db, for: .owner)
        }
        try await assertCompleteHistory(database)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "direct", xpBySkill: [.chest: 10], kind: .granted, occurredAt: at, for: .owner)
        try await assertCompleteHistory(database)
        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 100, user: .owner)
        #expect(page.entries.filter { $0.kind == "balance_adjustment" }.map(\.xp) == [20])
        #expect(page.entries.filter { $0.kind == "award_adjustment" }.map(\.xp) == [-10])
    }


    @Test func activityPublicationThenSeparationKeepsOneOrigin() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteEnergyCheckReplayTests().process(database, id: "w", at: t0.addingTimeInterval(5400), sets: 1, cardio: true, cached: true)
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let submission = HealthActivitySubmission(submissionID: "health-" + uuid, workoutUUID: uuid, sourceRevision: 1,
            activity: .rowing, startedAt: t0.addingTimeInterval(4200), endedAt: t0.addingTimeInterval(4505),
            activeSeconds: 305, distanceMetres: 800, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .record(submission, record: HealthActivities.validate(submission, now: t0.addingTimeInterval(9000)),
                receivedAt: t0.addingTimeInterval(9000), for: .owner)
        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_source WHERE source_id = 'activity-hevy-w-1'")
        }
        #expect(before.count == 1)
        let totalsBefore = try await skillTotals(database)
        _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .answer(recordID: "health-" + uuid, .init(answer: .separate),
                answeredAt: t0.addingTimeInterval(9000), for: .owner)
        #expect(try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_source WHERE source_id = 'activity-hevy-w-1'")
        } == before)
        let origins = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_kind = 'award' AND source_id LIKE 'activity-%'")
        }
        #expect(origins == 2)
        try await assertCompleteHistory(database)

        // Its one result comes with the answer, and leaves the sweep nothing.
        try await expectResultMovedByItsOwnXP("activity-health-" + uuid, from: totalsBefore, database)
        #expect(try await SQLiteActivitySettlementStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .settleDue(now: t0.addingTimeInterval(9060), for: .owner) == 0)
        try await assertCompleteHistory(database)
    }

    @Test func precisionOnlyAndCancellingOperationsDoNotConsumePages() async throws {
        let database = try IronroadDatabase.inMemory()
        let at = Date(timeIntervalSince1970: 100)
        for id in ["a", "b"] {
            try await SQLiteSkillXPStore(database: database).append(workoutID: id, xpBySkill: [.chest: 100], kind: .granted, occurredAt: at, for: .owner)
        }
        try await database.writer.write { db in
            for id in ["a", "b"] { try captureInitialEnergyHistory(source: .init(kind: "grant", id: id, capturedAt: at), in: db, for: .owner) }
            try db.execute(sql: "UPDATE xp_event SET xp = CASE workout_id WHEN 'a' THEN 110 ELSE 90 END WHERE user_id = 'owner'")
            try reconcileProtectedEnergyHistory(operation: .decay(id: "cancel", at: at.addingTimeInterval(10)), in: db, for: .owner)
            try db.execute(sql: """
                INSERT INTO energy_history_adjustment(user_id,operation_key,operation_kind,occurred_at,source_kind,source_id,skill,component,amount,after_amount,revision)
                VALUES ('owner','decay:checkpoint','decay',120,'grant','a','chest','granted',0,110,2)
                """)
        }
        let ledger = SQLiteSkillLedgerStore(database: database)
        let first = try await ledger.entries(for: .chest, awardLimit: 1, after: nil, user: .owner)
        #expect(first.entries.count == 1 && first.entries[0].kind == "granted")
        let cursor = try #require(first.nextCursor)
        let second = try await ledger.entries(for: .chest, awardLimit: 1, after: cursor, user: .owner)
        #expect(second.entries.count == 1 && !second.hasMore && second.nextCursor == nil)
        #expect(first.entries[0].xp + second.entries[0].xp == 200)
    }

    @Test func unownedFloorPrefixRemainsAGrant() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 22)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "energy-floor:unowned", xpBySkill: [.chest: 10],
            kind: .granted, occurredAt: fixture.now, for: .owner)
        let entries = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 10, user: .owner).entries
        #expect(entries.contains { $0.workoutID == "energy-floor:unowned" && $0.kind == "granted" && $0.xp == 10 })
    }

    func assertCompleteHistory(_ database: IronroadDatabase) async throws {
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let ledger = SQLiteSkillLedgerStore(database: database)
        for total in totals {
            var after: String?, rows: [SkillLedgerEntryPayload] = [], cursorIDs = Set<String>()
            repeat {
                let page = try await ledger.entries(for: total.skill, awardLimit: 13, after: after, user: .owner)
                #expect(page.hasMore == (page.nextCursor != nil))
                rows += page.entries; after = page.nextCursor
                if let after { #expect(cursorIDs.insert(after).inserted) }
            } while after != nil
            #expect(Set(rows.map(\.id)).count == rows.count)
            let sum = try energyHistorySum(rows.map(\.xp))
            let scale = max(1, rows.reduce(0) { $0 + abs($1.xp) })
            #expect(abs(sum - total.total) <= scale.ulp * Double(max(8, rows.count * 4)), "\(total.skill): \(sum) versus \(total.total)")
        }
    }

}
