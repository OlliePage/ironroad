import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadPersistence

@Suite("SQLiteStoreSet")
struct SQLiteStoreSetTests {
    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)

    private static let benchTemplate = HevyExerciseTemplate(
        id: "bench-template",
        title: "Barbell Bench Press",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps, .shoulders],
        isCustom: false
    )

    private static let benchWorkout = HevyWorkout(
        id: "realistic-bench-workout",
        startTime: "2026-09-01T10:00:00Z",
        endTime: "2026-09-01T10:45:00Z",
        exercises: [
            HevyExercise(
                title: "Barbell Bench Press",
                exerciseTemplateID: "bench-template",
                sets: [
                    HevySet(type: .warmup, weightKg: 60, reps: 10),
                    HevySet(type: .normal, weightKg: 100, reps: 5),
                    HevySet(type: .normal, weightKg: 95, reps: 7),
                    HevySet(type: .failure, weightKg: 90, reps: 9)
                ]
            )
        ]
    )

    @Test("Every slot is the SQLite implementation")
    func everySlotIsTheSQLiteImplementation() throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [] }
        )
        let stores = set.stores

        #expect(stores.ingestLedger is SQLiteIngestLedger)
        #expect(stores.skillXP is SQLiteSkillXPStore)
        #expect(stores.workoutScores is SQLiteWorkoutScoreStore)
        #expect(stores.exerciseTemplates is SQLiteExerciseTemplateCache)
        #expect(stores.workoutHistory is SQLiteWorkoutHistoryStore)
        #expect(stores.skillLedger is SQLiteSkillLedgerStore)
        #expect(stores.equipment is SQLiteEquipmentStore)
        #expect(stores.workoutEnergyDebits is SQLiteRecoveryEnergyWorkoutDebitStore)
        #expect(stores.workoutEnergyXP is SQLiteRecoveryEnergyXPStore)
        #expect(stores.workoutEnergyXPTimeouts is SQLiteRecoveryEnergyXPStore)
        #expect(stores.fights is SQLiteFightStore)
        #expect(stores.bag is SQLiteFightStore)
        #expect(stores.collectionLog is SQLiteCollectionLogStore)
        #expect(stores.liftRecords is SQLiteLiftRecordsStore)
        #expect(stores.liftHistoryImport is SQLiteLiftHistoryImportStore)
        #expect(set.stores.strengthStandards is SQLiteStrengthStandardsStore)
    }

    @Test("The store graph forwards policy, deadline and content to both terminal paths", arguments: IronroadCore.WorkoutXPFinalizationPolicy.allCases)
    func workoutPolicyReachesTheScoreTransaction(policy: IronroadCore.WorkoutXPFinalizationPolicy) async throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: policy, now: { Self.instant },
            workoutOutcomeContent: StoreSetContentProvider(),
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [Self.benchTemplate] }
        )
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout }, templates: set.exerciseTemplates,
            scoreStore: set.workoutScores, configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        ).process(workoutID: "realistic-bench-workout")
        try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT finalization_policy, deadline_at FROM recovery_energy_xp_outcome"))
            #expect(row["finalization_policy"] as String == policy.rawValue)
            let deadline = policy == .immediateNeutral ? Self.instant
                : Self.instant.addingTimeInterval(WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds)
            #expect(row["deadline_at"] as Double == deadline.timeIntervalSince1970)
        }
        if policy == .energyEvidence {
            let timeout = try await set.workoutEnergyXP.finalizeExpired(
                at: Self.instant.addingTimeInterval(86_400), limit: 50)
            #expect(timeout.finalizedCount == 1)
        }
        let result = try #require(try await set.workoutOutcomes.unseen(limit: 50, for: .owner).outcomes.first)
        #expect(result.presentation.contentVersion == 2)
        #expect(result.presentation.title == "Configured level copy")
    }

    @Test("Configured policy closes the webhook-to-skills-and-outcome loop", arguments: IronroadCore.WorkoutXPFinalizationPolicy.allCases)
    func configuredPolicyReachesWebhookAndReadRoutes(policy: IronroadCore.WorkoutXPFinalizationPolicy) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("w1-router-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-test-key", "BODY_MASS_KG": "80",
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3",
            "WORKOUT_XP_FINALIZATION_POLICY": policy.rawValue,
            "DATABASE_PATH": directory.appendingPathComponent("server.sqlite").path,
            "WEBHOOK_ARCHIVE_DIR": directory.appendingPathComponent("archive").path
        ])
        let database = try IronroadDatabase(path: configuration.databasePath)
        let deadlinePolicy = WorkoutEnergyXPDeadlinePolicy(gracePeriodSeconds: TimeInterval(configuration.energyXPGracePeriodSeconds))
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: deadlinePolicy,
            workoutXPFinalizationPolicy: configuration.workoutXPFinalizationPolicy, now: { Self.instant },
            deliveryCreationEnabled: configuration.pushEnabled, projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [Self.benchTemplate] })
        let settings = ServerSettings(webhookSecret: configuration.webhookSecret,
            webhookPath: configuration.webhookPath, readAPIKey: configuration.readAPIKey,
            appWriteAPIKey: configuration.appWriteAPIKey, notificationWriteAPIKey: configuration.notificationWriteAPIKey,
            bodyMassKilograms: configuration.bodyMassKilograms,
            failedIngestRetryInterval: .seconds(configuration.failedIngestRetryIntervalSeconds),
            energyXPDeadlinePolicy: deadlinePolicy, archiveDirectory: configuration.archiveDirectory,
            activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in Self.benchWorkout }, currentUser: SingleOwnerUserResolver(), now: { Self.instant },
            logger: .init(label: "test.workout-policy-composition"))
        let runner = composition.runner
        let immediate = policy == .immediateNeutral
        try await Application(router: composition.router).test(.router) { client in
            for _ in 0..<2 {
                try await client.execute(uri: configuration.webhookPath, method: .post,
                    headers: [.authorization: configuration.webhookSecret],
                    body: ByteBuffer(string: #"{"workoutId":"realistic-bench-workout"}"#)) { response in
                    #expect(response.status == .ok)
                }
                await runner.drain()
                let skills = try await client.execute(uri: "/skills", method: .get,
                    headers: [.authorization: configuration.readAPIKey]) { response in
                    #expect(response.status == .ok)
                    return try APIJSONCoding.decode(SkillsPayload.self, from: Data(buffer: response.body))
                }
                let outcomes = try await client.execute(uri: "/outcomes?state=unseen", method: .get,
                    headers: [.authorization: configuration.readAPIKey]) { response in
                    #expect(response.status == .ok)
                    return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
                }
                try await client.execute(uri: "/energy/xp-challenges", method: .get,
                    headers: [.authorization: configuration.readAPIKey]) { response in
                    #expect(response.status == .ok)
                    let challenges = try JSONDecoder().decode(RecoveryEnergyXPChallengeListPayload.self, from: Data(buffer: response.body))
                    #expect(challenges.challenges.count == (immediate ? 0 : 1))
                }
                #expect(outcomes.outcomes.count == (immediate ? 1 : 0))
                #expect(outcomes.unseenCount == (immediate ? 1 : 0))
                if immediate {
                    let outcome = try #require(outcomes.outcomes.first)
                    #expect(outcome.totalXP > 0)
                    #expect(outcome.totalLevelAfter == skills.totalLevel)
                    for award in outcome.skillAwards {
                        let skill = try #require(skills.skills.first { $0.skill == award.skill.rawValue })
                        #expect(abs(skill.totalXP - award.totalXPAfter) < 1e-8)
                        #expect(skill.level == award.levelAfter)
                    }
                } else {
                    #expect(skills.totalLevel == Skill.allCases.count)
                    #expect(skills.skills.allSatisfy { $0.totalXP == 0 })
                }
            }
        }
        let reopened = try IronroadDatabase(path: configuration.databasePath)
        let page = try await SQLiteGameEventStore(database: reopened).unseen(limit: 50, for: .owner)
        #expect(page.outcomes.count == (immediate ? 1 : 0))
        let count = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award")
        }
        #expect(count == 1)
    }

    @Test("With no bodyMass argument, strength standards report no body mass known rather than a fabricated zero")
    func unconfiguredBodyMassIsUnknownRatherThanZero() async throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [] }
        )

        let payload = try await set.strengthStandards.strengthStandards(for: .owner)

        #expect(payload.standards.allSatisfy { $0.bodyMassSource == nil })
    }

    @Test("One clock stamps the ledger, the score deadline and the template cache")
    func oneClockStampsEveryTimestamp() async throws {
        let database = try IronroadDatabase.inMemory()
        let instant = Self.instant
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy(gracePeriodSeconds: 3_600),
            now: { instant },
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [Self.benchTemplate] }
        )

        _ = try await set.ingestLedger.claim(workoutID: "w1")
        let status = try await set.ingestLedger.status(workoutID: "w1")
        #expect(status == .inFlight(since: instant))

        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout },
            templates: set.exerciseTemplates,
            scoreStore: set.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )
        try await processor.process(workoutID: "realistic-bench-workout")

        let challenge = try #require(
            try await set.workoutEnergyXP
                .pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        #expect(challenge.deadlineAt == instant.addingTimeInterval(3_600))

        let fetchedAt = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: "SELECT fetched_at FROM exercise_template WHERE id = 'bench-template'"
            )
        }
        #expect(fetchedAt == instant.timeIntervalSince1970)
    }

    @Test("The user reaches scoring and immediate receipts without leaking to the owner", arguments: IronroadCore.WorkoutXPFinalizationPolicy.allCases)
    func theUserReachesTheLedgerAndTheScoreStore(policy: IronroadCore.WorkoutXPFinalizationPolicy) async throws {
        let database = try IronroadDatabase.inMemory()
        let user = try UserID("qa-second")
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO notification_preference (
                    user_id, singleton_id, schema_version, workout_summaries, level_ups, loot_ready,
                    zero_xp_diagnostics, decay_warnings, bonus_events, revision, updated_at
                ) VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, ?)
                """, arguments: [user.rawValue, Self.instant.timeIntervalSince1970])
        }
        let set = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy(gracePeriodSeconds: 3_600),
            workoutXPFinalizationPolicy: policy,
            now: { Self.instant },
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: { [Self.benchTemplate] }
        )

        _ = try await set.ingestLedger.claim(workoutID: "w1")

        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout },
            templates: set.exerciseTemplates,
            scoreStore: set.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )
        try await processor.process(workoutID: "realistic-bench-workout")

        let ingestUsers = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM ingest")
        }
        let xpAwardUsers = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM xp_award")
        }
        #expect(ingestUsers == ["qa-second"])
        #expect(xpAwardUsers == ["qa-second"])
        #expect(try await set.workoutOutcomes.unseen(limit: 50, for: .owner).outcomes.isEmpty)
        #expect(try await set.skillXP.totals(for: .owner).allSatisfy { $0.total == 0 })
        let outcomes = try await set.workoutOutcomes.unseen(limit: 50, for: user).outcomes
        #expect(outcomes.count == (policy == .immediateNeutral ? 1 : 0))
        if let outcome = outcomes.first {
            #expect(outcome.totalLevelBefore == Skill.allCases.count)
            let totals = try await set.skillXP.totals(for: user)
            #expect(outcome.totalLevelAfter == totals.reduce(0) { $0 + $1.level })
        }
    }
}

private struct StoreSetContentProvider: WorkoutOutcomeContentProviding {
    let contentVersion = 2

    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent {
        WorkoutOutcomeContent(title: "Configured level copy", body: "One provider reaches both finalizers.",
            iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels")
    }
}
