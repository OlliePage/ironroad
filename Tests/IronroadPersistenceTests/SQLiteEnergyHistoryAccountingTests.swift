import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Immutable Energy history accounting")
struct SQLiteEnergyHistoryAccountingTests {
    @Test("Complete signed components reconcile negative raw totals and clamp; direct grants telescope")
    func directGrantReconcilesProtectedClamp() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try claimAward(workoutID: "seed", kind: .earned, occurredAt: Date(timeIntervalSince1970: 100), in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 100], workoutID: "seed", kind: .earned,
                occurredAt: Date(timeIntervalSince1970: 100), muscleMemoryRules: .default, to: db, for: .owner)
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 120, 200)")
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: Date(timeIntervalSince1970: 200)), in: db, for: .owner)
            let first = try readEnergyHistoryContributions(in: db, for: .owner)
            #expect(first.values.reduce(0) { $0 + $1.amount } == 0)
            #expect(first.first { $0.key.component == "clamp" && $0.key.skill == .chest }?.value.amount == 20)
            try claimAward(workoutID: "grant", kind: .granted, occurredAt: Date(timeIntervalSince1970: 300), in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 10], workoutID: "grant", kind: .granted,
                occurredAt: Date(timeIntervalSince1970: 300), muscleMemoryRules: .default, to: db, for: .owner)
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment") == -10)
            #expect(try String.fetchOne(db, sql: "SELECT operation_kind FROM energy_history_adjustment") == "award")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE projection_run_id IS NOT NULL") == 0)
            #expect(try readEnergyHistoryContributions(in: db, for: .owner).values.reduce(0) { $0 + $1.amount } == 0)
            #expect(try readEnergyHistoryContributions(in: db, for: UserID("other")).values.allSatisfy { $0.amount == 0 })
            try reconcileProtectedEnergyHistory(operation: .decay(id: "unchanged", at: Date(timeIntervalSince1970: 301)), in: db, for: .owner)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 1)
        }
    }

    @Test("Actual lamp spend adjusts protected clamp once, including duplicate retry")
    func lampReconcilesClamp() async throws {
        let database = try IronroadDatabase.inMemory()
        let at = Date(timeIntervalSince1970: 300)
        try await database.writer.write { db in
            try claimAward(workoutID: "seed", kind: .earned, occurredAt: at, in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 100], workoutID: "seed", kind: .earned, occurredAt: at,
                muscleMemoryRules: .default, to: db, for: .owner)
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 120, 300)")
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: at), in: db, for: .owner)
            try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES ('owner', 'lamp_lesser', 1, 300)")
        }
        let store = SQLiteLampStore(database: database)
        let request = LampSpendRequest(requestID: "lamp-11111111-1111-4111-8111-111111111111", itemID: "lamp_lesser", skill: .chest, quantity: 1)
        _ = try await store.spend(request, at: at, for: .owner)
        _ = try await store.spend(request, at: at, for: .owner)
        try await database.writer.read { db throws -> Void in
            let current = try readEnergyHistoryContributions(in: db, for: .owner)
            let clamp = current.first { $0.key.component == "clamp" && $0.key.skill == .chest }!.value.amount
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment") == clamp - 20)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 1)
            #expect(try String.fetchOne(db, sql: "SELECT operation_kind FROM energy_history_adjustment") == "award")
        }
    }

    @Test("Fallback decay updates protected canonical days without requiring a projection run")
    func fallbackDecayReconciles() async throws {
        let database = try IronroadDatabase.inMemory()
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy", xpBySkill: [.chest: 1000], kind: .earned, occurredAt: at, for: .owner)
        let store = SQLiteSkillDecayStore(database: database)
        let firstTime = at.addingTimeInterval(30 * 86400)
        _ = try await store.evaluate(at: firstTime, for: .owner)
        try await database.writer.write { db in
            let decayIDs = try String.fetchAll(db, sql: "SELECT skill || ':' || evaluated_day FROM skill_decay_event WHERE user_id = 'owner'")
            #expect(!decayIDs.isEmpty)
            for id in decayIDs { try captureInitialEnergyHistory(source: .init(kind: "decay", id: id, capturedAt: firstTime), in: db, for: .owner) }
            // Model an ordinary accepted change to existing canonical rows, then
            // prove the fallback owner's boundary reconciles even on a no-op evaluation.
            try db.execute(sql: "UPDATE skill_decay_event SET xp_removed = xp_removed / 2 WHERE user_id = 'owner'")
        }
        _ = try await store.evaluate(at: firstTime, for: .owner)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE operation_kind = 'decay'")! > 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE projection_run_id IS NOT NULL") == 0)
        }
    }

    @Test("Nonbinary telescoping never emits rounding-only no-op rows and preserves small signed changes")
    func fractionalTelescopingIsStable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            let at = Date(timeIntervalSince1970: 100)
            try claimAward(workoutID: "fractional", kind: .granted, occurredAt: at, in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 0.1], workoutID: "fractional", kind: .granted,
                occurredAt: at, muscleMemoryRules: .default, to: db, for: .owner)
            try captureInitialEnergyHistory(source: .init(kind: "grant", id: "fractional", capturedAt: at), in: db, for: .owner)
            for index in 0..<100 {
                let amount = 0.1 + Double(index % 13) * 0.13
                try db.execute(sql: "UPDATE xp_event SET xp = ? WHERE workout_id = 'fractional'", arguments: [amount])
                try reconcileProtectedEnergyHistory(operation: .decay(id: "change-\(index)", at: at), in: db, for: .owner)
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment")
                try reconcileProtectedEnergyHistory(operation: .decay(id: "noop-\(index)", at: at), in: db, for: .owner)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == count)
            }
            let baseline = try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id = 'fractional'")!
            for (id, amount) in [("small-positive", baseline + 1e-10), ("small-negative", baseline)] {
                try db.execute(sql: "UPDATE xp_event SET xp = ? WHERE workout_id = 'fractional'", arguments: [amount])
                try reconcileProtectedEnergyHistory(operation: .decay(id: id, at: at), in: db, for: .owner)
                let delta = try #require(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_adjustment WHERE operation_key = ?", arguments: ["decay:" + id]))
                #expect(id == "small-positive" ? delta > 0 : delta < 0)
                #expect(abs(abs(delta) - 1e-10) < 1e-13)
            }
        }
    }

    @Test("Canonical checkpoints survive cancellation, real tiny changes, reordering, retries and rollback")
    func immutableCanonicalCheckpoints() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("history-checkpoint-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("state.sqlite").path
        let database = try IronroadDatabase(path: path)
        try await database.writer.write { db in
            let at = Date(timeIntervalSince1970: 100)
            try claimAward(workoutID: "large", kind: .granted, occurredAt: at, in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 1e16, .back: 1], workoutID: "large", kind: .granted,
                occurredAt: at, muscleMemoryRules: .default, to: db, for: .owner)
            try captureInitialEnergyHistory(source: .init(kind: "grant", id: "large", capturedAt: at), in: db, for: .owner)
            // Model a real check's rounded before/after delta. Its canonical
            // result is one even though origin + stored delta sums to zero.
            let run = try recordProjectionRun(reason: .devReplay, now: at, workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
            try db.execute(sql: """
                INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at,
                    projection_run_id, source_kind, source_id, skill, component, amount, after_amount, revision)
                VALUES ('owner', 'energy-check:fixture', 'energyCheck', 100, ?, 'grant', 'large', 'chest', 'granted', -1e16, 1, 1)
                """, arguments: [run.runID])
            try db.execute(sql: "UPDATE xp_event SET xp = 1 WHERE workout_id = 'large' AND skill = 'chest'")
            try reconcileProtectedEnergyHistory(operation: .decay(id: "z-noop", at: at), in: db, for: .owner)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 1)
            try db.execute(sql: "UPDATE xp_event SET xp = 0 WHERE workout_id = 'large' AND skill = 'chest'")
            try db.inSavepoint {
                try reconcileProtectedEnergyHistory(operation: .decay(id: "a-checkpoint", at: at.addingTimeInterval(-10)), in: db, for: .owner)
                #expect(try Int.fetchOne(db, sql: "SELECT MAX(revision) FROM energy_history_adjustment") == 2)
                return .rollback
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 1)
            try reconcileProtectedEnergyHistory(operation: .award(id: "a-checkpoint", kind: .granted, at: at.addingTimeInterval(-10)), in: db, for: .owner)
            let checkpoint = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_adjustment WHERE revision = 2"))
            #expect(checkpoint["amount"] as Double == 0 && checkpoint["after_amount"] as Double == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE amount <> 0") == 1)
            // A distinct protected component allocates its own revision 1.
            for (id, value) in [("z", 1e12 + 1), ("a", 1.0), ("y", 1.000001), ("b", 0.999999),
                                ("x", 1.0), ("c", 1.0.nextUp), ("w", 1.0.nextDown)] {
                try db.execute(sql: "UPDATE xp_event SET xp = ? WHERE workout_id = 'large' AND skill = 'back'", arguments: [value])
                try reconcileProtectedEnergyHistory(operation: .decay(id: id, at: at), in: db, for: .owner)
                let change = try #require(try Row.fetchOne(db, sql: "SELECT amount, after_amount FROM energy_history_adjustment WHERE operation_key = ? AND skill = 'back'", arguments: ["decay:" + id]))
                #expect(change["after_amount"] as Double == value)
                #expect(change["amount"] as Double != 0)
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment")
                try reconcileProtectedEnergyHistory(operation: .decay(id: "noop-" + id, at: at), in: db, for: .owner)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == count)
            }
        }
        try await database.writer.write { db in
            let at = Date(timeIntervalSince1970: 100)
            let other = try UserID("other")
            // The legacy award sentinel is globally keyed; event rows and the
            // new sidecars are user-scoped. Reuse the existing sentinel to
            // exercise a colliding historical source ID in this fixture.
            try writeAward(xpBySkill: [.chest: 1], workoutID: "large", kind: .granted,
                occurredAt: at, muscleMemoryRules: .default, to: db, for: other)
            try captureInitialEnergyHistory(source: .init(kind: "grant", id: "large", capturedAt: at), in: db, for: other)
            let ownerRows = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id = 'owner'")
            try db.execute(sql: "UPDATE xp_event SET xp = 2 WHERE user_id = 'other' AND workout_id = 'large'")
            try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('other', 'large', 'triceps', 0.1, 'granted', 100)")
            // The same operation ID, source ID and revision coexist across
            // accounts; a newly appearing component starts from implicit zero.
            try reconcileProtectedEnergyHistory(operation: .decay(id: "c", at: at), in: db, for: other)
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id = 'other'")
            #expect(rows.count == 2 && rows.allSatisfy { ($0["revision"] as Int64) == 1 })
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_adjustment WHERE user_id = 'other' AND skill = 'triceps'") == 0.1)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id = 'owner'") == ownerRows)
            try reconcileProtectedEnergyHistory(operation: .decay(id: "c", at: at), in: db, for: other)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id = 'other'") == rows)
            try db.inSavepoint {
                try db.execute(sql: "UPDATE xp_event SET xp = 3 WHERE user_id = 'other' AND skill = 'chest'")
                #expect(throws: (any Error).self) {
                    try reconcileProtectedEnergyHistory(operation: .decay(id: "c", at: at), in: db, for: other)
                }
                return .rollback
            }
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id = 'other'") == rows)
        }
        let reopened = try IronroadDatabase(path: path)
        try await reopened.writer.write { db in
            let before = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY rowid")
            try reconcileProtectedEnergyHistory(operation: .decay(id: "after-reopen", at: Date(timeIntervalSince1970: 500)), in: db, for: .owner)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY rowid") == before)
        }
    }

    @Test("Projection adjustments cannot name another user's run or a mismatched operation key")
    func projectionOwnershipIsScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            let at = Date(timeIntervalSince1970: 100)
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: at), in: db, for: .owner)
            let other = try UserID("other")
            let run = try recordProjectionRun(reason: .devReplay, now: at, workoutsReplayed: 0, levelsChanged: [:], in: db, for: other)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at,
                        projection_run_id, source_kind, source_id, skill, component, amount, after_amount, revision)
                    VALUES ('owner', ?, 'projection', 100, ?, 'balanceClamp', 'chest', 'chest', 'clamp', 1, 1, 1)
                    """, arguments: ["projection:\(run.runID)", run.runID])
            }
            let own = try recordProjectionRun(reason: .devReplay, now: at, workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO energy_history_adjustment (user_id, operation_key, operation_kind, occurred_at,
                        projection_run_id, source_kind, source_id, skill, component, amount, after_amount, revision)
                    VALUES ('owner', 'projection:wrong', 'projection', 100, ?, 'balanceClamp', 'chest', 'chest', 'clamp', 1, 1, 1)
                    """, arguments: [own.runID])
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 0)
        }
    }

    @Test("Payload evidence remains optional and preserves unknown future raw sources")
    func evidenceWireCompatibility() throws {
        let old = RecoveryEnergyXPOutcomePayload(status: .neutralUnavailable, preWorkoutBalance: nil, tier: nil,
            multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1, baseXP: 120, awardedXP: 120)
        let encoded = try JSONEncoder().encode(old)
        #expect(try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self, from: encoded).evidenceSource == nil)
        var fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["evidenceSource"] = "future-source"
        let future = try JSONSerialization.data(withJSONObject: fields)
        #expect(try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self, from: future).evidenceSource == "future-source")
    }

    @Test("Deleted protected sources retain origins and compensate to zero without another account leaking")
    func removedSourceCompensates() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try claimAward(workoutID: "seed", kind: .earned, occurredAt: Date(timeIntervalSince1970: 100), in: db, for: .owner)
            try writeAward(xpBySkill: [.back: 50], workoutID: "seed", kind: .earned,
                occurredAt: Date(timeIntervalSince1970: 100), muscleMemoryRules: .default, to: db, for: .owner)
            try captureInitialEnergyHistory(source: .init(kind: "award", id: "seed", capturedAt: Date(timeIntervalSince1970: 100)), in: db, for: .owner)
            try db.execute(sql: "DELETE FROM xp_event WHERE user_id = 'owner'")
            try reconcileProtectedEnergyHistory(operation: .decay(id: "remove", at: Date(timeIntervalSince1970: 200)), in: db, for: .owner)
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_origin_amount") == 50)
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_adjustment") == -50)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source") == 1)
        }
    }
}
