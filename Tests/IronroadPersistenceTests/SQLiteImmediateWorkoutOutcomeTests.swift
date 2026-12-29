import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
import Logging

@testable import IronroadPersistence

@Suite("Immediate workout outcomes")
struct SQLiteImmediateWorkoutOutcomeTests {
    private let start = Date(timeIntervalSince1970: 10_000)
    private let end = Date(timeIntervalSince1970: 10_600)
    private let now = Date(timeIntervalSince1970: 20_000)

    @Test("Energy rollout logs identify the committed account and workout", arguments: ["cached", "provisional", "shadow", "unavailable"])
    func energyRolloutLogsHaveStableIdentity(scenario: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let user = try UserID("rollout-account-" + scenario)
        try await seedEnergyTestNotificationPreferences(database, user: user)
        if scenario != "provisional" {
            let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
                storeInstanceID: "test-phone", ledgerRevision: 1, balance: 22,
                asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
            _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
                body: APIJSONCoding.encode(snapshot), receivedAt: start, for: user)
        }
        if scenario == "unavailable" {
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE recovery_energy_snapshot SET energy_rules_version = 999")
            }
        }
        let recorder = EnergyLogRecorder()
        let store = SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: scenario == "shadow" || scenario == "unavailable" ? .immediateNeutral : .energyEvidence,
            now: { now }, user: user,
            visitorLogger: Logger(label: "test.energy") { _ in EnergyCapturingLogHandler(recorder: recorder) },
            pilotDropRoll: { 0.999 })
        let workoutID = "rollout-" + scenario
        try await score(database: database, id: workoutID, xpBySkill: [.chest: 120], store: store)
        let expected = ["cached": "Workout scored from cached Energy", "provisional": "Workout scored provisionally",
                        "shadow": "Energy shadow estimate", "unavailable": "Energy shadow estimate unavailable"][scenario]!
        let entry = try #require(recorder.entries.first { $0.message == expected })
        #expect(entry.metadata["user_id"] == .string(user.rawValue))
        #expect(entry.metadata["workout_id"] == .string(workoutID))
        let terminalCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event WHERE user_id = ? AND source_workout_id = ? AND state = 'terminal'",
                             arguments: [user.rawValue, workoutID])
        }
        #expect(terminalCount == 1, "Even an unavailable shadow estimate must leave a committed terminal receipt.")
    }

    @Test("History carries each workout's stored XP policy without inferring from the active mode")
    func historyExposesStoredPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database: database, id: "immediate", xpBySkill: [.chest: 120])
        let evidenceStore = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "evidence", xpBySkill: [.back: 120], store: evidenceStore)
        let history = SQLiteWorkoutHistoryStore(database: database)
        let summaries = try await history.recentWorkouts(limit: 20, for: .owner)
        for (id, expected) in [("immediate", "immediateNeutral"), ("evidence", "energyEvidence")] {
            let summary = try #require(summaries.first { $0.id == id })
            let detail = try #require(try await history.workout(id: id, for: .owner))
            for payload in [summary.recoveryEnergyXP, detail.recoveryEnergyXP] {
                let value = try #require(payload)
                let encoded = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
                #expect(encoded["finalizationPolicy"] as? String == expected)
            }
        }
    }

    @Test("Immediate scores expose one terminal outcome before returning", arguments: [0.0, 10, 120])
    func immediateScoreIsTerminalBeforeReturn(xp: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database: database, id: "workout", xpBySkill: [.chest: xp])
        let result = try #require(try await outcome(database: database, id: "workout"))
        #expect(result.energyXP.status == .neutralUnavailable)
        #expect(result.energyXP.multiplierNumerator == 1)
        #expect(result.energyXP.multiplierDenominator == 1)
        #expect(result.energyXP.tier == nil)
        #expect(result.totalXP == xp)
        #expect(result.finalizedAt == now)
        #expect(result.reward == nil)
        #expect(result.presentation.category == (xp == 120 ? .levelUp : .workoutSummary))
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first { $0.skill == .chest }?.total == xp)
        #expect(result.totalLevelAfter == totals.reduce(0) { $0 + $1.level })
        let challenges = try await SQLiteRecoveryEnergyXPStore(database: database)
            .pendingChallenges(limit: 50, for: .owner)
        #expect(challenges.challenges.isEmpty)
        try await database.writer.read { db throws -> Void in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome"))
            #expect(row["evidence_status"] as String == "recoveryUnavailable")
            for field in ["pre_workout_balance", "tier", "energy_rules_version", "store_instance_id",
                          "ledger_revision", "workout_cursor", "computed_at"] {
                #expect(row[field] as DatabaseValue == .null, "Fabricated phone evidence in \(field)")
            }
        }
    }

    @Test("New evidence-policy scores are provisional and terminal without a snapshot")
    func evidenceDefaultScoresProvisionally() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "workout", xpBySkill: [.chest: 120], store: store)
        let receipt = try #require(try await outcome(database: database, id: "workout"))
        #expect(receipt.totalXP == 120)
        #expect(receipt.energyXP.status == .neutralUnavailable)
        try await database.writer.read { db throws -> Void in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome"))
            #expect(row["evidence_source"] as String == "none")
            #expect(row["scored_status"] as String == "neutralUnavailable")
            #expect(row["scored_balance"] as Int? == nil)
            #expect(row["check_closes_at"] as Double == start.timeIntervalSince1970 + 604800)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_id = 'workout'") == 1)
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_origin_amount WHERE source_id = 'workout' AND component = 'earned'") == 120)
        }
        #expect(try await SQLiteRecoveryEnergyXPStore(database: database).pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
    }

    @Test("Cached low Energy is terminal and freezes the actual awarded amount")
    func cachedScoreIsTerminalBeforeReturn() async throws {
        let database = try IronroadDatabase.inMemory()
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, balance: 22,
            asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: JSONEncoder().encode(snapshot), receivedAt: start, for: .owner)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "workout", xpBySkill: [.chest: 120], store: store)
        let receipt = try #require(try await outcome(database: database, id: "workout"))
        #expect(receipt.energyXP.status == .applied)
        #expect(receipt.totalXP == 90)
        try await database.writer.read { db throws -> Void in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome"))
            #expect(row["evidence_source"] as String == "cachedSnapshot")
            #expect(row["scored_balance"] as Int == 22)
            #expect(row["store_instance_id"] as String == snapshot.storeInstanceID)
            #expect(row["ledger_revision"] as Int64 == snapshot.ledgerRevision)
            #expect(row["workout_cursor"] as Int64 == snapshot.workoutCursor)
            #expect(row["computed_at"] as Double == snapshot.asOf.timeIntervalSince1970)
            #expect(row["energy_rules_version"] as Int == snapshot.energyRulesVersion)
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_origin_amount WHERE source_id = 'workout' AND component = 'earned'") == 90)
        }
    }

    @Test("No-input score reconciles a protected clamp only after cached terminalization, including rollback and retry")
    func cachedScoreReconcilesProtectedClampOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: [.chest: 100],
            kind: .granted, occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 120, 9000)")
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: start), in: db, for: .owner)
        }
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, balance: 22,
            asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: JSONEncoder().encode(snapshot), receivedAt: start, for: .owner)
        let before = try await scoreSnapshot(database: database)
        let failing = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner,
            eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }, initialScoreFailpoint: .afterEnergyHistory, pilotDropRoll: { 0.999 })
        await #expect(throws: SQLiteInitialScoreInjectedFailure.self) {
            try await score(database: database, id: "clamped", xpBySkill: [.chest: 10], store: failing)
        }
        #expect(try await scoreSnapshot(database: database) == before)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "clamped", xpBySkill: [.chest: 10], store: store)
        try await database.writer.read { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_adjustment WHERE source_kind = 'balanceClamp'") == -15)
            #expect(try String.fetchOne(db, sql: "SELECT operation_key FROM energy_history_adjustment") == "award:earned:clamped")
        }
        let committed = try await scoreSnapshot(database: database)
        await #expect(throws: DuplicateXPAppend.self) {
            try await score(database: database, id: "clamped", xpBySkill: [.chest: 10], store: store)
        }
        #expect(try await scoreSnapshot(database: database) == committed)
    }

    @Test("Negative raw acceptance stays scoped to cached history and rejects nonfinite components")
    func negativeRawAcceptanceIsScoped() async throws {
        for otherAccountHistory in [false, true] {
            let database = try IronroadDatabase.inMemory()
            try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: [.chest: 100],
                kind: .granted, occurredAt: start.addingTimeInterval(-100), for: .owner)
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 120, 9000)")
                if otherAccountHistory {
                    try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: start), in: db, for: UserID("other"))
                }
            }
            // Default helper uses immediateNeutral and has no own cached marker.
            await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.self) {
                try await score(database: database, id: "legacy", xpBySkill: [.chest: 10])
            }
        }
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: [.chest: 100],
            kind: .granted, occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: start), in: db, for: .owner)
            try db.execute(sql: "UPDATE xp_event SET xp = 1e999 WHERE workout_id = 'seed'")
        }
        await #expect(throws: (any Error).self) {
            try await score(database: database, id: "malformed", xpBySkill: [.chest: 10])
        }
    }

    @Test("Worked example three rolls four passive ticks to Low Energy and scales the bench fixture")
    func cachedScoreUsesWorkedExampleThree() async throws {
        let database = try IronroadDatabase.inMemory()
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 1,
            balance: 18, asOf: start.addingTimeInterval(-34200), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-44400))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot, body: APIJSONCoding.encode(snapshot), receivedAt: snapshot.asOf, for: .owner)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        let xp: [Skill: Double] = [.chest: 340.09717950828417, .triceps: 112.23206923773378]
        try await score(database: database, id: "bench-example", xpBySkill: xp, store: store)
        let receipt = try #require(try await outcome(database: database, id: "bench-example"))
        #expect(abs(receipt.totalXP - xp.values.reduce(0, +) * 0.75) < 1e-10)
        #expect(receipt.energyXP.tier == .lowEnergy)
        try await database.writer.read { db throws -> Void in
            let estimate = try shadowEstimate(workoutID: "bench-example", startedAt: start, at: now, for: .owner, in: db)
            #expect(estimate.balance == 22 && estimate.ticks == 4 && estimate.debits == 0)
        }
    }

    @Test("Initial cached history preserves earned sets, separate bonus and Journey base")
    func cachedInitialBonusAndJourneyAreFrozen() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDecayedChest(database: database)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "returning", xpBySkill: [.chest: 400], store: store)
        let receipt = try #require(try await outcome(database: database, id: "returning"))
        try await database.writer.read { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_origin_amount WHERE source_id = 'returning' AND component = 'earned'") == 400)
            #expect(try Double.fetchOne(db, sql: "SELECT amount FROM energy_history_origin_amount WHERE source_id = 'returning' AND component = 'muscleMemory'") == receipt.skillAwards.first?.muscleMemoryBonusXP)
            let json = try #require(try String.fetchOne(db, sql: "SELECT display_json FROM energy_history_source WHERE source_id = 'returning'"))
            let display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(json.utf8))
            #expect(display.exercises.first?.sets.first?.totalXP == 400)
            #expect(display.journeyMultiplierNumerator == 1)
        }
    }

    @Test("Missing workout start stays provisional with no check window")
    func noStartTimeHasNoCheckWindow() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "no-start", xpBySkill: [.back: 120], store: store, hasStartTime: false)
        try await database.writer.read { db throws -> Void in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_xp_outcome"))
            #expect(row["evidence_source"] as String == "none")
            #expect(row["check_closes_at"] as Double? == nil)
        }
    }

    @Test("Neutral shadow failures do not block scoring or write cached history")
    func neutralShadowFailureIsNonblocking() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO recovery_energy_snapshot (user_id, snapshot_id, schema_version, store_instance_id,
                    ledger_revision, energy_rules_version, balance, as_of, workout_cursor, passive_anchor, received_at, body_sha256)
                VALUES ('owner', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 1, 'phone', 1, 999, 22, 9999, 0, 9900, 10000, ?)
                """, arguments: [String(repeating: "0", count: 64)])
        }
        try await score(database: database, id: "neutral", xpBySkill: [.chest: 120])
        #expect(try await outcome(database: database, id: "neutral")?.totalXP == 120)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source") == 0)
            #expect(try String.fetchOne(db, sql: "SELECT evidence_source FROM recovery_energy_xp_outcome") == nil)
        }
    }

    @Test("Snapshots referenced by an outcome survive ordinary retention")
    func retentionKeepsReferencedSnapshot() async throws {
        let database = try IronroadDatabase.inMemory()
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 1,
            balance: 22, asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        let snapshots = SQLiteRecoveryEnergySnapshotStore(database: database)
        _ = try await snapshots.store(payload, body: APIJSONCoding.encode(payload), receivedAt: start, for: .owner)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        try await score(database: database, id: "cached", xpBySkill: [.chest: 120], store: store)
        let later = start.addingTimeInterval(20 * 86400)
        let latest = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 2,
            balance: 40, asOf: later, workoutCursor: 1, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await snapshots.store(latest, body: APIJSONCoding.encode(latest), receivedAt: later, for: .owner)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM recovery_energy_snapshot") == 2)
        }
    }

    @Test("Initial score failures roll back both policies")
    func immediateEventShellFailureRollsBack() async throws {
        for (policy, cached) in [(WorkoutXPFinalizationPolicy.immediateNeutral, false), (.energyEvidence, false), (.energyEvidence, true)] {
            for failpoint in [SQLiteInitialScoreFailpoint.afterEventShell, .afterEnergyHistory] {
                let database = try IronroadDatabase.inMemory()
                try await seedDecayedChest(database: database)
                if cached { try await seedLowEnergySnapshot(database: database) }
                let before = try await scoreSnapshot(database: database)
                let store = SQLiteWorkoutScoreStore(database: database,
                    workoutXPFinalizationPolicy: policy, now: { now }, user: .owner,
                    eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" },
                    initialScoreFailpoint: failpoint, pilotDropRoll: { 0.999 })
                await #expect(throws: SQLiteInitialScoreInjectedFailure.self) {
                    try await score(database: database, id: "workout", xpBySkill: [.chest: 400],
                        store: store, allStateWrites: true)
                }
                #expect(try await scoreSnapshot(database: database) == before)
                let retry = SQLiteWorkoutScoreStore(database: database,
                    workoutXPFinalizationPolicy: policy, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
                try await score(database: database, id: "workout", xpBySkill: [.chest: 400], store: retry, allStateWrites: true)
                #expect(try await outcome(database: database, id: "workout")?.totalXP == (cached ? 475.875 : 634.5))
            }
        }
    }

    @Test("Immediate terminal failpoints roll every initial-score write back", arguments: SQLiteTerminalOutcomeFailpoint.allCases.filter { $0 != .none })
    func immediateFailureRollsBackWholeScore(failpoint: SQLiteTerminalOutcomeFailpoint) async throws {
        for (policy, cached) in [(WorkoutXPFinalizationPolicy.immediateNeutral, false), (.energyEvidence, false), (.energyEvidence, true)] {
            let database = try IronroadDatabase.inMemory()
            try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
            try await seedDecayedChest(database: database)
            if cached { try await seedLowEnergySnapshot(database: database) }
            try await registerDevice(database: database)
            let before = try await scoreSnapshot(database: database)
            let failing = SQLiteWorkoutScoreStore(database: database,
                workoutXPFinalizationPolicy: policy, now: { now }, user: .owner,
                eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" },
                deliveryCreationEnabled: true, terminalOutcomeFailpoint: failpoint,
                pilotDropRoll: { 0.999 })
            await #expect(throws: SQLiteTerminalOutcomeInjectedFailure.self) {
                try await score(database: database, id: "workout", xpBySkill: [.chest: 400],
                    store: failing, allStateWrites: true)
            }
            #expect(try await scoreSnapshot(database: database) == before)
            let healthy = SQLiteWorkoutScoreStore(database: database,
                workoutXPFinalizationPolicy: policy, now: { now }, user: .owner,
                deliveryCreationEnabled: true,
                pilotDropRoll: { 0.999 })
            try await score(database: database, id: "workout", xpBySkill: [.chest: 400],
                store: healthy, allStateWrites: true)
            let result = try #require(try await outcome(database: database, id: "workout"))
            #expect(result.totalXP == (cached ? 475.875 : 634.5))
            if cached {
                #expect(result.energyXP.status == .applied)
                try await database.writer.read { db throws -> Void in
                    let row = try #require(try Row.fetchOne(db, sql: "SELECT store_instance_id, ledger_revision, computed_at, evidence_source FROM recovery_energy_xp_outcome WHERE workout_id = 'workout'"))
                    #expect(row["evidence_source"] as String == "cachedSnapshot")
                    #expect(row["store_instance_id"] as String == "failpoint-phone")
                    #expect(row["ledger_revision"] as Int64 == 7)
                    #expect(row["computed_at"] as Double == start.addingTimeInterval(-1).timeIntervalSince1970)
                }
            }
            let snapshot = try await scoreSnapshot(database: database)
            for table in ["workout_log", "recovery_energy_xp_outcome", "muscle_memory_event",
                          "equipment_drop", "skill_pet", "session_drop", "clue_scroll",
                          "rolling_best", "event_receipt", "kinetics_forge"] {
                #expect(snapshot[table]?.count == 1, "Missing successful retry write in \(table)")
            }
            #expect(snapshot["workout_level_up_notice"]?.count == 2)
            #expect(snapshot["level_up_push_delivery"]?.count == 2)
            #expect(snapshot["push_delivery"]?.count == 0)
            await #expect(throws: DuplicateXPAppend.self) {
                try await score(database: database, id: "workout", xpBySkill: [.chest: 400],
                    store: healthy, allStateWrites: true)
            }
            #expect(try await scoreSnapshot(database: database) == snapshot)
        }
    }

    @Test("Immediate bench levels and rendered copy include the stored bonus")
    func immediateBonusMatchesStatsAndCopy() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDecayedChest(database: database)
        try await score(database: database, id: "bench", xpBySkill: [
            .chest: 340.09717950828417, .triceps: 112.23206923773378
        ])
        let result = try #require(try await outcome(database: database, id: "bench"))
        #expect(abs(result.totalXP - 686.8292487460179) < 1e-8)
        #expect(result.totalLevelBefore == 19)
        #expect(result.totalLevelAfter == 24)
        #expect(result.presentation.title == "1 level gained, 4 won back")
        #expect(result.presentation.contentVersion == 3)
        #expect(result.presentation.body == "Chest 5 → 9 · Triceps 1 → 2 · 687 XP earned.")
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        for award in result.skillAwards {
            let actual = try #require(totals.first { $0.skill == award.skill })
            #expect(abs(actual.total - award.totalXPAfter) < 1e-8)
            #expect(actual.level == award.levelAfter)
        }
    }

    @Test("A skill's outcome award carries its own muscle-memory bonus, others carry none")
    func outcomeAwardCarriesMuscleMemoryBonus() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDecayedChest(database: database)
        try await score(database: database, id: "bench", xpBySkill: [
            .chest: 340.09717950828417, .triceps: 112.23206923773378
        ])
        let result = try #require(try await outcome(database: database, id: "bench"))
        let chest = try #require(result.skillAwards.first { $0.skill == .chest })
        let triceps = try #require(result.skillAwards.first { $0.skill == .triceps })

        // Only chest carries decayed history to regain; triceps has none, so
        // it earns no bonus. The neutral (immediate) Energy multiplier is
        // 1/1, so the priced bonus equals the raw bonus written to
        // `muscle_memory_event`.
        #expect(triceps.muscleMemoryBonusXP == 0)
        #expect(chest.muscleMemoryBonusXP > 0)
        #expect(abs(chest.muscleMemoryBonusXP - (chest.xpAwarded - 340.09717950828417)) < 1e-8)
        #expect(abs(triceps.muscleMemoryBonusXP - (triceps.xpAwarded - 112.23206923773378)) < 1e-8)

        let bonusRows = try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT skill, xp_bonus FROM muscle_memory_event WHERE user_id = 'owner' AND workout_id = 'bench'
                """).map { ($0["skill"] as String, $0["xp_bonus"] as Double) }
        }
        #expect(bonusRows.count == 1)
        #expect(bonusRows.first?.0 == Skill.chest.rawValue)
        #expect(abs((bonusRows.first?.1 ?? 0) - chest.muscleMemoryBonusXP) < 1e-8)

        // The bonus survives an independent re-read (e.g. reopening the
        // outcome later), not only the finalizer's own return value.
        let reread = try #require(try await outcome(database: database, id: "bench"))
        #expect(reread == result)
        #expect(reread.skillAwards.first { $0.skill == .chest }?.muscleMemoryBonusXP == chest.muscleMemoryBonusXP)
    }

    @Test("Policy switches preserve old evidence and terminal rows despite backdated arrival")
    func policySwitchNeverRewritesTerminalRows() async throws {
        let database = try IronroadDatabase.inMemory()
        let evidenceScore = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        let energyStore = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        try await score(database: database, id: "evidence", xpBySkill: [.chest: 120], legacyPending: true)
        let original = try #require(try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.first)
        try await score(database: database, id: "immediate", xpBySkill: [.chest: 120], endedAt: end.addingTimeInterval(-100))
        let immediate = try #require(try await outcome(database: database, id: "immediate"))
        #expect(immediate.skillAwards[0].totalXPBefore == 0)
        #expect(immediate.skillAwards[0].totalXPAfter == 120)
        let retained = try #require(try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.first)
        #expect(retained.challenge == original.challenge)
        #expect(retained.deadlineAt == original.deadlineAt)
        #expect(try await energyStore.apply(attestation(original), for: .owner) == .stale)
        guard case .applied = try await energyStore.apply(attestation(retained), for: .owner) else {
            Issue.record("Existing evidence workout did not finalise"); return
        }
        let evidence = try #require(try await outcome(database: database, id: "evidence"))
        #expect(evidence.skillAwards[0].totalXPBefore == 120)
        #expect(evidence.skillAwards[0].totalXPAfter == 240)
        try await score(database: database, id: "back-to-evidence", xpBySkill: [.chest: 120], store: evidenceScore)
        #expect(try await outcome(database: database, id: "immediate") == immediate)
        #expect(try await outcome(database: database, id: "evidence") == evidence)
        #expect(try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.map(\.workoutID)
            == ["back-to-evidence"])
        #expect(try await outcome(database: database, id: "back-to-evidence") != nil)
    }

    @Test("Late claims and wrong users cannot rewrite or read an immediate result")
    func lateImmediateAttestationCannotRewrite() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database: database, id: "immediate", xpBySkill: [.chest: 120])
        let before = try await scoreSnapshot(database: database)
        let challenge = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT challenge FROM recovery_energy_xp_outcome")!
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now.addingTimeInterval(1_000) })
        let payload = RecoveryEnergyXPAttestationPayload(workoutID: "immediate", challenge: challenge,
            preWorkoutBalance: 5, energyRulesVersion: 1, storeInstanceID: "late-phone",
            ledgerRevision: 1, workoutCursor: 1, computedAt: now, evidenceStatus: .complete)
        guard case .duplicate(let result) = try await store.apply(payload, for: .owner) else {
            Issue.record("Late immediate claim did not return the neutral result"); return
        }
        #expect(result.status == .neutralUnavailable)
        #expect(result.awardedXP == 120)
        #expect(try await store.apply(payload, for: UserID("someone-else")) == .notFound)
        let incorrect = RecoveryEnergyXPAttestationPayload(workoutID: "immediate", challenge: UUID().uuidString.lowercased(),
            preWorkoutBalance: 100, energyRulesVersion: 1, storeInstanceID: "late-phone",
            ledgerRevision: 1, workoutCursor: 1, computedAt: now, evidenceStatus: .complete)
        #expect(try await store.apply(incorrect, for: .owner) == .conflict)
        #expect(try await store.finalizeExpired(at: now.addingTimeInterval(86_400), limit: 50).finalizedCount == 0)
        #expect(try await scoreSnapshot(database: database) == before)
    }

    @Test("Push gates change deliveries, never the readable immediate result", arguments: [false, true], [false, true])
    func immediatePushGates(enabled: Bool, optedOut: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await registerDevice(database: database)
        if optedOut {
            try await database.writer.write { db in
                try db.execute(sql: """
                    UPDATE notification_preference SET level_ups = 0, workout_summaries = 0,
                        zero_xp_diagnostics = 0 WHERE user_id = 'owner'
                    """)
            }
        }
        let store = SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner,
            deliveryCreationEnabled: enabled,
            pilotDropRoll: { 0.999 })
        try await score(database: database, id: "immediate", xpBySkill: [.chest: 120], store: store)
        let result = try #require(try await outcome(database: database, id: "immediate"))
        #expect(result.totalXP == 120)
        let snapshot = try await scoreSnapshot(database: database)
        #expect(snapshot["event_receipt"]?.count == 1)
        #expect(snapshot["workout_level_up_notice"]?.count == 1)
        #expect(snapshot["level_up_push_delivery"]?.count == (enabled && !optedOut ? 1 : 0))
        #expect(snapshot["push_delivery"]?.count == 0)
    }

    @Test("A raised Fitness level adds one final notice after the skills, delivered like any other")
    func fitnessNoticeFollowsSkills() async throws {
        let database = try IronroadDatabase.inMemory()
        try await registerDevice(database: database)
        let store = SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner,
            deliveryCreationEnabled: true,
            pilotDropRoll: { 0.999 })
        // Chest alone to level 60 lifts weighted Power from 1 to 7.
        try await score(database: database, id: "fitness",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 60))], store: store)
        let result = try #require(try await outcome(database: database, id: "fitness"))
        #expect(result.progression != nil, "Fitness needs the complete schema-2 snapshot")
        #expect(result.progression?.fitnessLevelChange == WorkoutOutcomeFitnessLevelChange(before: 1, after: 7))
        #expect(result.progression?.bests == [.skill(.chest): 1, .fitness: 1])
        #expect(try LevelUpNotificationContent.notices(for: result).map(\.subject) == [.skill(.chest), .fitness])
        let snapshot = try await scoreSnapshot(database: database)
        #expect(snapshot["workout_level_up_notice"]?.count == 2)
        #expect(snapshot["level_up_push_delivery"]?.count == 2)
        #expect(snapshot["push_delivery"]?.count == 0)
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: now, limit: 20, leaseTTL: 30)
        #expect(claims.map(\.levelUpNotification?.subject) == [.skill(.chest), .fitness])
        let fitness = try #require(claims.last)
        #expect(fitness.collapseID == result.id + ".level.fitness")
        #expect(fitness.presentation.iconToken == .fitness)
        #expect(fitness.presentation.category == .levelUp)
        #expect(fitness.presentation.title == "Congratulations!")
        #expect(fitness.presentation.body == "Your Power level is now 7.")
        #expect(fitness.levelUpNotification?.finalLevel == 7)
    }

    @Test("Forged Kinetics no longer reinstate the level-count aggregate push beside the skill notices")
    func forgedKineticsKeepOnlySkillNotices() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        try await registerDevice(database: database)
        let store = SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner,
            deliveryCreationEnabled: true,
            pilotDropRoll: { 0.999 })
        try await score(database: database, id: "forge", xpBySkill: [.chest: 9000], store: store)
        let result = try #require(try await outcome(database: database, id: "forge"))
        #expect(result.kinetics?.forged == 2)
        #expect(result.presentation.category == .levelUp)
        // The stored receipt keeps its frozen aggregate copy for the app.
        #expect(result.presentation.body.hasSuffix("Forged 2 Kinetics."))
        let snapshot = try await scoreSnapshot(database: database)
        #expect(snapshot["workout_level_up_notice"]?.count == 2)
        #expect(snapshot["level_up_push_delivery"]?.count == 2)
        #expect(snapshot["push_delivery"]?.count == 0,
                "A level count beside the congratulations is noise (Ollie, 14 September)")
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: now, limit: 20, leaseTTL: 30)
        #expect(claims.count == 2)
        #expect(claims.first?.presentation.title == "Congratulations!")
    }

    @Test("A duplicate score after reopen preserves original copy and exactly one receipt")
    func immediateDuplicateAfterReopenIsNoOp() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("immediate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("workouts.sqlite").path
        let original: WorkoutOutcomePayload
        do {
            let database = try IronroadDatabase(path: path)
            try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
            try await score(database: database, id: "workout", xpBySkill: [.chest: 120])
            original = try #require(try await outcome(database: database, id: "workout"))
        }
        let reopened = try IronroadDatabase(path: path)
        let before = try await scoreSnapshot(database: reopened)
        // Restart with evidence policy: the existing immediate result is still final.
        let store = SQLiteWorkoutScoreStore(database: reopened, now: { now.addingTimeInterval(100) }, user: .owner, pilotDropRoll: { 0.999 })
        await #expect(throws: DuplicateXPAppend.self) {
            try await score(database: reopened, id: "workout", xpBySkill: [.chest: 999], store: store)
        }
        #expect(try await outcome(database: reopened, id: "workout") == original)
        #expect(try await scoreSnapshot(database: reopened) == before)
    }

    @Test("Kinetics pools skills, retains XP, survives duplicate delivery and excludes old workouts")
    func kineticsForFinalizedWorkouts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 10600") }
        try await score(database: database, id: "older", xpBySkill: [.back: 8000], endedAt: end.addingTimeInterval(-1))
        #expect(try await outcome(database: database, id: "older")?.kinetics == nil)
        try await score(database: database, id: "new", xpBySkill: [.chest: 9000, .back: 9000, .quads: 8000])
        let result = try #require(try await outcome(database: database, id: "new"))
        let receipt = try #require(result.kinetics)
        #expect(receipt.forged == 6 && receipt.remainderAfter == 2_000_000)
        #expect(result.totalXP == 26000)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: .owner) == receipt.walletAfter)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: UserID("other")).balance == 0)
        await #expect(throws: DuplicateXPAppend.self) {
            try await score(database: database, id: "new", xpBySkill: [.chest: 9000])
        }
        #expect(try await outcome(database: database, id: "new")?.kinetics == receipt)
        // Simulate corrected projection rows: replay uses this same reconciliation after materialisation.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM xp_event WHERE user_id = 'owner' AND workout_id = 'new'")
            try reconcileKinetics(in: db, for: .owner)
        }
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: .owner).balance == 0)
        #expect(try await outcome(database: database, id: "new")?.kinetics == receipt)
    }

    private func score(
        database: IronroadDatabase, id: String, xpBySkill: [Skill: Double],
        store: SQLiteWorkoutScoreStore? = nil, endedAt: Date? = nil,
        allStateWrites: Bool = false, legacyPending: Bool = false, hasStartTime: Bool = true
    ) async throws {
        let endedAt = endedAt ?? end
        let attributions = Skill.allCases.compactMap { skill in
            xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: hasStartTime ? start : nil,
            occurredAt: endedAt, title: "Bench", cost: 10, formulaVersion: 1)
        let workout = WorkoutDetailPayload(
            id: id, title: "Bench", startedAt: hasStartTime ? start : nil, endedAt: endedAt, attributions: attributions,
            exercises: [.init(index: 0, title: "Bench", templateID: "bench", sets: [
                .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil, attributions: attributions,
                    isScored: true, message: nil)
            ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit
        )
        if legacyPending {
            try await insertLegacyPendingEnergyFixture(database: database, workout: workout,
                xpBySkill: xpBySkill, committedAt: now)
            return
        }
        let scoreStore = store ?? SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner,
            pilotDropRoll: { 0.999 })
        let total = xpBySkill.values.reduce(0, +)
        _ = try await scoreStore.commit(workoutID: id, xpBySkill: xpBySkill, kind: .earned,
            occurredAt: endedAt,
            rollingBests: allStateWrites ? ["bench": .init(peak: 110, referenceValue: 110, lastObservation: endedAt)] : [:],
            workout: workout, recoveryEnergyDebit: debit,
            equipmentDrops: allStateWrites ? [.init(itemID: .ironboundBarbell, slot: .weapon,
                baseWorkoutXP: total, roll: 0, chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: total), acquiredAt: endedAt)] : [],
            petRolls: allStateWrites ? [.chest: 0] : [:],
            sessionDrops: allStateWrites ? [.init(itemID: "lamp_lesser", quantity: 1, roll: 0, chance: 0.2)] : [],
            clueScrollRoll: allStateWrites ? 0 : nil, clueScrollChance: allStateWrites ? 0.5 : nil)
    }

    private func seedLowEnergySnapshot(database: IronroadDatabase) async throws {
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "failpoint-phone", ledgerRevision: 7, balance: 22,
            asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: JSONEncoder().encode(snapshot), receivedAt: start, for: .owner)
    }

    /// A level is held only from when it was reached until it fades, so the fading comes after the peak.
    private func seedDecayedChest(database: IronroadDatabase) async throws {
        try await SQLiteSkillXPStore(database: database).append(workoutID: "peak", xpBySkill: [.chest: 1_000],
            kind: .earned, occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '1970-01-01', 500, ?)
                """, arguments: [start.addingTimeInterval(-50).timeIntervalSince1970])
        }
    }

    private func registerDevice(database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                """, arguments: [Data([1, 2]), now.timeIntervalSince1970])
        }
    }

    private func attestation(_ challenge: RecoveryEnergyXPChallengePayload) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion, workoutID: challenge.workoutID,
            challenge: challenge.challenge, preWorkoutBalance: 50, energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "evidence-phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: now, evidenceStatus: .complete)
    }

    private func scoreSnapshot(database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: [
                "xp_award", "xp_event", "workout_log", "workout_exercise", "workout_set", "workout_set_xp",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome", "recovery_energy_snapshot", "muscle_memory_event",
                "equipment_drop", "skill_pet", "session_drop", "clue_scroll", "rolling_best",
                "game_event", "game_event_skill_award", "game_event_progression", "game_event_presentation", "event_receipt", "push_delivery",
                "workout_level_up_notice", "level_up_push_delivery", "kinetics_forge",
                "energy_history_source", "energy_history_origin_amount", "energy_history_adjustment"
            ].map { table in (table, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")) })
        }
    }

    private func outcome(database: IronroadDatabase, id: String) async throws -> WorkoutOutcomePayload? {
        try await database.writer.read { db in
            guard let eventID = try String.fetchOne(db,
                sql: "SELECT event_id FROM game_event WHERE source_workout_id = ? AND state = 'terminal'",
                arguments: [id]) else { return nil }
            return try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
        }
    }
}

final class EnergyLogRecorder: @unchecked Sendable {
    struct Entry { let message: String; let metadata: Logger.Metadata }
    private let lock = NSLock()
    private var recorded: [Entry] = []
    var entries: [Entry] { lock.withLock { recorded } }
    func record(_ entry: Entry) { lock.withLock { recorded.append(entry) } }
}

struct EnergyCapturingLogHandler: LogHandler {
    let recorder: EnergyLogRecorder
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace
    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }
    func log(level: Logger.Level, message: Logger.Message, metadata: Logger.Metadata?,
             source: String, file: String, function: String, line: UInt) {
        recorder.record(.init(message: message.description, metadata: self.metadata.merging(metadata ?? [:]) { _, new in new }))
    }
}
