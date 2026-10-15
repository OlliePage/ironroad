import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Workout XP policy persistence")
struct SQLiteWorkoutXPPolicyTests {
    @Test("Only persisted deadline settlements report a missing-reading deadline")
    func deadlineReasonRequiresActualDeadlineFacts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for id in ["deadline", "cached", "phone", "immediate"] {
                try seedEnergy(id: id, in: db)
            }
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome SET status='neutralUnavailable',
                    evidence_status='recoveryUnavailable', finalized_at=1000
                """)
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET evidence_source='none' WHERE workout_id='cached'")
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET store_instance_id='phone', computed_at=1000, energy_rules_version=1, ledger_revision=1, workout_cursor=1 WHERE workout_id='phone'")
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET finalization_policy='immediateNeutral' WHERE workout_id='immediate'")
        }
        try await database.writer.read { db in
            for id in ["deadline", "cached", "phone", "immediate"] {
                let outcome = try #require(try readRecoveryEnergyXPOutcome(workoutID: id, for: .owner, from: db))
                #expect(outcome.neutralReason == (id == "deadline" ? "readingDeadlinePassed" : nil))
                #expect(outcome.awardedXP == 120)
            }
        }
    }

    @Test("Unknown persisted policy rejects challenges, claims, timeouts and outcome reads")
    func unknownPolicyRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        let challenge = try await database.writer.write { db in
            try seedEnergy(id: "unknown", in: db)
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET finalization_policy = 'unknown'")
            return try String.fetchOne(db, sql: "SELECT challenge FROM recovery_energy_xp_outcome")!
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { Date(timeIntervalSince1970: 100) })
        let expected = SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: "unknown")
        await #expect(throws: expected) {
            try await store.pendingChallenges(limit: 10, for: .owner)
        }
        let attestation = RecoveryEnergyXPAttestationPayload(
            workoutID: "unknown", challenge: challenge, preWorkoutBalance: 50,
            energyRulesVersion: 1, storeInstanceID: "policy-tests", ledgerRevision: 1,
            workoutCursor: 1, computedAt: Date(timeIntervalSince1970: 100), evidenceStatus: .complete
        )
        await #expect(throws: expected) { try await store.apply(attestation, for: .owner) }
        await #expect(throws: expected) {
            try await store.finalizeExpired(at: Date(timeIntervalSince1970: 1000), limit: 10)
        }
        await #expect(throws: expected) {
            try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 10, for: .owner)
        }
        let other = try UserID("not-owner")
        #expect(try await store.apply(attestation, for: other) == .notFound)
        let status = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT status FROM recovery_energy_xp_outcome")
        }
        #expect(status == "pending")
    }

    @Test("Ambiguous pre-policy Energy outcomes keep their policy, facts and XP across all migrations")
    func policyMigrationPreservesExistingRows() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ironroad-policy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("old.sqlite").path
        let before: [Row]
        let columns: [String]
        do {
            let queue = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(queue, upTo: "v22-journey-gather")
            try queue.write { db in
                for id in ["pending", "applied", "neutral"] {
                    try seedEnergy(id: id, in: db)
                }
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied', pre_workout_balance = 100,
                        tier = 'freshLegs', multiplier_numerator = 11,
                        multiplier_denominator = 10, energy_rules_version = 1,
                        store_instance_id = 'legacy-phone', ledger_revision = 3,
                        workout_cursor = 3, computed_at = 101,
                        evidence_status = 'complete', finalized_at = 102
                    WHERE workout_id = 'applied'
                    """)
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'neutralUnavailable', evidence_status = 'recoveryUnavailable',
                        finalized_at = 1000
                    WHERE workout_id = 'neutral'
                    """)
            }
            (columns, before) = try queue.read { db in
                (try db.columns(in: "recovery_energy_xp_outcome").map(\.name),
                 try Row.fetchAll(db, sql: "SELECT * FROM recovery_energy_xp_outcome ORDER BY workout_id"))
            }
        }
        let database = try IronroadDatabase(path: path)
        try database.writer.read { db in
            let after = try Row.fetchAll(db, sql: "SELECT \(columns.joined(separator: ", ")) FROM recovery_energy_xp_outcome ORDER BY workout_id")
            #expect(after == before)
            #expect(try String.fetchAll(db, sql: "SELECT finalization_policy FROM recovery_energy_xp_outcome")
                == ["energyEvidence", "energyEvidence", "energyEvidence"])
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event") == 360)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event") == 0)
            // Genuine Energy timeouts predate v33 too. Missing readings cannot
            // prove immediate-neutral policy, and migrating must not invent a
            // historical calculation receipt to justify a relabelling.
            #expect(try String.fetchOne(db, sql: "SELECT finalization_policy FROM recovery_energy_xp_outcome WHERE workout_id='neutral'") == "energyEvidence")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_receipt") == 0)
        }
    }

    // A complete old-format row, deliberately independent of the new policy API.
    private func seedEnergy(id: String, in db: Database) throws {
        try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at) VALUES (?, 'earned', 100)", arguments: [id])
        try db.execute(sql: "INSERT INTO xp_event (workout_id, kind, skill, xp, occurred_at) VALUES (?, 'earned', 'chest', 120, 100)", arguments: [id])
        try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at) VALUES (?, 'Workout', 40, 100)", arguments: [id])
        try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (workout_id, started_at, occurred_at, title, cost, formula_version) VALUES (?, 40, 100, 'Workout', 10, 1)", arguments: [id])
        try db.execute(sql: """
            INSERT INTO recovery_energy_xp_outcome
                (workout_id, challenge, status, deadline_at, multiplier_numerator,
                 multiplier_denominator, formula_version, evidence_version, issued_energy_rules_version)
            VALUES (?, ?, 'pending', 1000, 1, 1, 1, 1, 1)
            """, arguments: [id, UUID().uuidString.lowercased()])
    }
}
