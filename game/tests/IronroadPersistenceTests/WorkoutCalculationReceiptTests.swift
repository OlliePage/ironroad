import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Immutable workout calculation receipts")
struct WorkoutCalculationReceiptTests {
    @Test func initialReceiptFreezesSnapshotAndActualResults() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 44)
        let before = try await receipt(database)
        #expect(before.contains("cachedSnapshot"))
        #expect(before.contains("44"))
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            .apply(fixture.attestation(balance: 7), for: .owner)
        #expect(try await receipt(database) == before)
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM recovery_energy_snapshot")
            #expect(try String.fetchOne(db, sql: "SELECT snapshot_json FROM workout_calculation_receipt")?.contains("44") == true)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_skill WHERE user_id='owner'") == Skill.allCases.count)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_set WHERE user_id='owner'") == 2)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_receipt WHERE user_id='other'") == 0)
        }
    }

    @Test func completeProductionInputsSurviveReplayAndEdit() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        try await fixture.process(database, id: "first", at: fixture.at, sets: 2, cached: true)
        let before = try await receipt(database)
        try await database.writer.write { db in
            #expect(try String.fetchOne(db, sql: "SELECT completeness FROM workout_calculation_receipt") == "complete")
            let earned = try #require(try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE kind='earned'"))
            let captured = try #require(try Double.fetchOne(db, sql: "SELECT SUM(earned_xp_before_energy) FROM workout_calculation_skill"))
            #expect(abs(earned - captured) < 0.000001)
            #expect(captured > 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_skill WHERE account_total_after > account_total_before") == 2)
            #expect(try String.fetchOne(db, sql: "SELECT calculation_context_json FROM workout_calculation_receipt")?.contains("totals_before") == true)
            try db.execute(sql: "UPDATE workout_scoring_input SET source_revision=2")
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: fixture.at, in: db, for: .owner,
                                  bodyMassResolver: { _, _, _ in 80 })
        }
        #expect(try await receipt(database) == before)
        let other = try UserID("other")
        try await database.writer.write { db in
            try provisionDefaultNotificationPreferences(for: other, at: fixture.at, in: db)
        }
        // Existing operational workout ids are globally unique; receipts also bind the owner.
        try await fixture.process(database, id: "other-workout", at: fixture.at, sets: 3, cached: true, user: other)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_calculation_receipt") } == 2)
        await #expect(throws: (any Error).self) {
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO workout_calculation_set VALUES ('other','first',99,99,'chest',1,1)")
            }
        }
    }

    @Test func receiptTablesRejectMutationAndReplacement() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 44)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_calculation_receipt") } == 1)
        for table in ["workout_calculation_receipt", "workout_calculation_skill", "workout_calculation_set"] {
            for sql in ["DELETE FROM \(table)", "UPDATE \(table) SET workout_id=workout_id", "INSERT OR REPLACE INTO \(table) SELECT * FROM \(table)"] {
                await #expect(throws: (any Error).self) { try await database.writer.write { try $0.execute(sql: sql) } }
            }
        }
    }

    @Test func migrationDoesNotInventHistoricalReceipts() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v71-energy-checks")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES ('owner','legacy','earned',100)")
            try db.execute(sql: "INSERT INTO workout_log(user_id,workout_id,title,ended_at) VALUES ('owner','legacy','Legacy',100)")
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_calculation_receipt") == 0)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    @Test(arguments: ["neutral", "backdated", "nestedActivity"])
    func capturedTraceReconcilesWithCommittedCausalResult(_ scenario: String) async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        try await fixture.process(database, id: "prefix", at: fixture.at.addingTimeInterval(-86400), sets: 4)
        if scenario == "backdated" {
            try await fixture.process(database, id: "suffix", at: fixture.at.addingTimeInterval(86400), sets: 3)
        }
        try await fixture.process(database, id: "target", at: fixture.at, sets: 3,
            cardio: scenario == "nestedActivity", cached: scenario != "neutral")
        try await database.writer.read { db in
            let json = try #require(try String.fetchOne(db, sql: "SELECT calculation_context_json FROM workout_calculation_receipt WHERE workout_id='target'"))
            let context = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            let progression = try #require(context["progression_before_energy"] as? [String: Any])
            let traceXP = try #require(progression["xp_by_skill"] as? [String: Double])
            let totals = try #require(context["totals_before"] as? [[String: Any]])
            #expect(totals.contains { ($0["total"] as? Double ?? 0) > 0 })
            for row in try Row.fetchAll(db, sql: "SELECT * FROM workout_calculation_skill WHERE workout_id='target'") {
                let skill: String = row["skill"]
                let captured: Double = row["earned_xp_before_energy"]
                #expect(abs(captured - (traceXP[skill] ?? 0)) < 0.000001)
                let stored = try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE user_id='owner' AND workout_id='target' AND skill=? AND kind='earned'", arguments: [skill]) ?? 0
                #expect(abs(captured - stored) < 0.000001)
            }
            let traceSets = try #require(progression["sets"] as? [[String: Any]])
            var traceSetXP: [String: Double] = [:]
            for set in traceSets {
                for (skill, xp) in try #require(set["xp_by_skill"] as? [String: Double]) {
                    traceSetXP[skill, default: 0] += xp
                }
            }
            for row in try Row.fetchAll(db, sql: "SELECT skill,SUM(xp_before_energy) AS xp FROM workout_calculation_set WHERE workout_id='target' GROUP BY skill") {
                #expect(abs((row["xp"] as Double) - (traceSetXP[row["skill"] as String] ?? 0)) < 0.000001)
            }
            if scenario == "nestedActivity" {
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record WHERE source_workout_id='target'")! > 0)
            }
        }
    }

    @Test func cachedEnergyReceiptRetainsExactRollForwardInputs() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        let anchor = fixture.at.addingTimeInterval(-25000)
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, balance: 44, asOf: anchor,
            workoutCursor: 0, passiveAnchor: anchor)
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: APIJSONCoding.encode(snapshot), receivedAt: anchor, for: .owner)
        try await fixture.process(database, id: "prefix", at: fixture.at.addingTimeInterval(-10000), sets: 2, cached: true)
        try await fixture.process(database, id: "target", at: fixture.at, sets: 3, cached: true)
        try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM workout_calculation_receipt WHERE workout_id='target'"))
            #expect(row["snapshot_age_seconds"] as Double == 25000)
            #expect(row["recovery_tick_count"] as Int == 2)
            #expect(row["assumed_night_count"] as Int? == 0)
            #expect(row["intervening_debit_count"] as Int == 1)
            #expect(row["debit_high_water"] as Int == 2)
            let debits = try #require(try JSONSerialization.jsonObject(with: Data((row["intervening_debits_json"] as String).utf8)) as? [[String: Any]])
            #expect(debits.count == 1)
            #expect(debits.first?["workout_id"] as? String == "prefix")
            let amount = try #require(debits.first?["cost"] as? Int)
            let balance = try RecoveryEnergyRollForward.balance(from: .init(balance: 44, asOf: anchor,
                workoutCursor: 0, passiveAnchor: anchor), debits: [.init(sequence: 1, workoutID: "prefix",
                occurredAt: fixture.at.addingTimeInterval(-10000), cost: amount)], excludingWorkoutID: "target",
                workoutStartedAt: fixture.at.addingTimeInterval(-1800), rules: .default)
            #expect(row["energy_balance"] as Int == balance)
            #expect(row["energy_tier"] as String == RecoveryEnergyXPCalculator.tier(for: balance).rawValue)
        }
    }

    /// Rules v3: a reading from a phone with Sleep recovery off rolls forward
    /// with the standard nights after it, so the receipt names how many, or
    /// the frozen inputs could not reproduce the balance.
    @Test func v3ReceiptRecordsTheStandardNightsTheEstimateAdded() async throws {
        let fixture = SQLiteEnergyCheckReplayTests()
        let database = try IronroadDatabase.inMemory()
        let anchor = fixture.at.addingTimeInterval(-50000) // 14 Jan 18:06 UTC; the workout starts 15 Jan 07:30
        try await SQLiteRecoveryEnergyRules.record(version: 3, at: anchor.addingTimeInterval(-60), in: database)
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, energyRulesVersion: 3, balance: 30, asOf: anchor,
            workoutCursor: 0, passiveAnchor: anchor, sleepSource: .assumed, timeZoneIdentifier: "UTC",
            costRevisionCursor: 0)
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: APIJSONCoding.encode(snapshot), receivedAt: anchor, for: .owner)
        try await fixture.process(database, id: "target", at: fixture.at, sets: 3, cached: true)
        try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM workout_calculation_receipt WHERE workout_id='target'"))
            #expect(row["assumed_night_count"] as Int? == 1)
            let snapshotJSON = try #require(try JSONSerialization.jsonObject(
                with: Data((row["snapshot_json"] as String).utf8)) as? [String: Any])
            #expect(snapshotJSON["sleep_source"] as? String == "assumed" && snapshotJSON["time_zone_identifier"] as? String == "UTC")
            // The frozen inputs rebuild the balance.
            let rebuilt = try RecoveryEnergyRollForward.projection(
                from: .init(balance: 30, asOf: anchor, workoutCursor: 0, passiveAnchor: anchor,
                            assumedNightTimeZone: TimeZone(identifier: "UTC")),
                debits: [], excludingWorkoutID: "target", workoutStartedAt: fixture.at.addingTimeInterval(-1800),
                schedule: readRecoveryEnergyRulesSchedule(from: db))
            #expect(rebuilt.assumedNights == 1 && rebuilt.passiveTicks == row["recovery_tick_count"] as Int)
            #expect(row["energy_balance"] as Int == rebuilt.balance)
        }
    }

    @Test func exportAnalystSchema() throws {
        guard let path = ProcessInfo.processInfo.environment["IRONROAD_SCHEMA_EXPORT_PATH"] else { return }
        // New schema-only file; refuse to touch an existing database.
        guard !FileManager.default.fileExists(atPath: path) else { throw CocoaError(.fileWriteFileExists) }
        _ = try IronroadDatabase(path: path)
    }

    private func receipt(_ database: IronroadDatabase) async throws -> String {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM workout_calculation_receipt ORDER BY user_id,workout_id").description
        }
    }
}
