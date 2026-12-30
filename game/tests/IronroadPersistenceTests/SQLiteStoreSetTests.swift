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
            let deadline = Self.instant
            #expect(row["deadline_at"] as Double == deadline.timeIntervalSince1970)
        }
        if policy == .energyEvidence {
            let timeout = try await set.workoutEnergyXP.finalizeExpired(
                at: Self.instant.addingTimeInterval(86_400), limit: 50)
            #expect(timeout.finalizedCount == 0)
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
        let readKey = try #require(configuration.readAPIKey)
        try await Application(router: composition.router).test(.router) { client in
            for _ in 0..<2 {
                try await client.execute(uri: configuration.webhookPath, method: .post,
                    headers: [.authorization: configuration.webhookSecret],
                    body: ByteBuffer(string: #"{"workoutId":"realistic-bench-workout"}"#)) { response in
                    #expect(response.status == .ok)
                }
                await runner.drain()
                let skills = try await client.execute(uri: "/skills", method: .get,
                    headers: [.authorization: readKey]) { response in
                    #expect(response.status == .ok)
                    return try APIJSONCoding.decode(SkillsPayload.self, from: Data(buffer: response.body))
                }
                let outcomes = try await client.execute(uri: "/outcomes?state=unseen", method: .get,
                    headers: [.authorization: readKey]) { response in
                    #expect(response.status == .ok)
                    return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: Data(buffer: response.body))
                }
                try await client.execute(uri: "/energy/xp-challenges", method: .get,
                    headers: [.authorization: readKey]) { response in
                    #expect(response.status == .ok)
                    let challenges = try JSONDecoder().decode(RecoveryEnergyXPChallengeListPayload.self, from: Data(buffer: response.body))
                    #expect(challenges.challenges.count == 0)
                }
                #expect(outcomes.outcomes.count == 1)
                #expect(outcomes.unseenCount == 1)
                let outcome = try #require(outcomes.outcomes.first)
                #expect(outcome.totalXP > 0)
                #expect(outcome.totalLevelAfter == skills.totalLevel)
                for award in outcome.skillAwards {
                    let skill = try #require(skills.skills.first { $0.skill == award.skill.rawValue })
                    #expect(abs(skill.totalXP - award.totalXPAfter) < 1e-8)
                    #expect(skill.level == award.levelAfter)
                }
            }
        }
        let reopened = try IronroadDatabase(path: configuration.databasePath)
        let page = try await SQLiteGameEventStore(database: reopened).unseen(limit: 50, for: .owner)
        #expect(page.outcomes.count == 1)
        let count = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award")
        }
        #expect(count == 1)
    }

    @Test("IRONROAD_SCORING_VERSION decides what a new workout is stamped with and paid, and what its skill page says")
    func scoringVersionReachesTheWorkoutAndTheSkillPage() async throws {
        /// One bench session, and one run from the phone, by a player whose
        /// other lifting skills are all at level 50.
        func session(
            _ extra: [String: String], outfits: OutfitLadder? = nil
        ) async throws -> (stamp: Int?, runStamp: Int?, chestXP: Double, effects: [String]) {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("scoring-version-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            let configuration = try ServerConfiguration.fromEnvironment([
                "HEVY_API_KEY": "hevy-test-key", "BODY_MASS_KG": "80",
                "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
                "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
                "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
                "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3",
                "WEBHOOK_ARCHIVE_DIR": directory.path
            ].merging(extra) { _, new in new })
            let database = try IronroadDatabase.inMemory()
            let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
                workoutXPFinalizationPolicy: .immediateNeutral, now: { Self.instant },
                projectionBodyMassResolver: { _, _, _ in 80 }, outfits: outfits, refreshExerciseTemplates: { [Self.benchTemplate] })
            // Under v1, which has no level bonus, so the levels are exact.
            let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            for (index, skill) in Skill.lifting.filter({ $0 != .chest }).enumerated() {
                let at = Date(timeIntervalSince1970: 1_788_000_000 + Double(index) * 3_600)
                _ = try await awards.record(
                    DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                        xp: Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                    source: HealthSessionTestSupport.endurance, receivedAt: at, scoringVersion: 1, for: .owner)
            }
            let readKey = try #require(configuration.readAPIKey), writeKey = try #require(configuration.appWriteAPIKey)
            let settings = ServerSettings(webhookSecret: configuration.webhookSecret, webhookPath: configuration.webhookPath,
                readAPIKey: readKey, appWriteAPIKey: writeKey, bodyMassKilograms: 80,
                failedIngestRetryInterval: .seconds(60), energyXPDeadlinePolicy: .default,
                archiveDirectory: configuration.archiveDirectory, activityScoringEnabled: true,
                scoringVersion: configuration.scoringVersion)
            let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
                fetchWorkout: { _ in Self.benchWorkout }, currentUser: SingleOwnerUserResolver(), now: { Self.instant },
                outfits: outfits, logger: .init(label: "test.scoring-version"))
            let runner = composition.runner
            let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
            let run = HealthActivitySubmission(submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1,
                activity: .running, startedAt: Self.instant.addingTimeInterval(-1_860), endedAt: Self.instant.addingTimeInterval(-60),
                activeSeconds: 1_800, distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance,
                heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id)
            let effects = try await Application(router: composition.router).test(.router) { client in
                try await client.execute(uri: configuration.webhookPath, method: .post,
                    headers: [.authorization: configuration.webhookSecret],
                    body: ByteBuffer(string: #"{"workoutId":"realistic-bench-workout"}"#)) { #expect($0.status == .ok) }
                await runner.drain()
                try await client.execute(uri: "/activities/health", method: .post,
                    headers: [.authorization: writeKey, .contentType: "application/json"],
                    body: ByteBuffer(data: APIJSONCoding.encode(run))) { #expect($0.status == .ok) }
                return try await client.execute(uri: "/skills/chest/ledger", method: .get,
                    headers: [.authorization: readKey]) { response in
                    try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(buffer: response.body)).activeEffects.map(\.id)
                }
            }
            return try await database.writer.read { db in
                (try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'realistic-bench-workout'"),
                 try Int.fetchOne(db, sql: "SELECT scoring_version FROM activity"),
                 try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE skill = 'chest'") ?? 0, effects)
            }
        }
        let unset = try await session([:]), seven = try await session(["IRONROAD_SCORING_VERSION": "7"])
        let eight = try await session(["IRONROAD_SCORING_VERSION": "8"])
        #expect(unset.stamp == 7 && unset.effects.isEmpty)
        #expect(seven.stamp == 7 && seven.effects.isEmpty)
        #expect(seven.chestXP > 0 && seven.chestXP == unset.chestXP)
        #expect(eight.stamp == 8 && eight.effects == ["neglect:chest"])
        // Chest earned level 1 against an average of (10 × 50 + 1) / 11 = 45.5,
        // so P(45.5) over P(1).
        #expect(abs(eight.chestXP / seven.chestXP - (1_089 + pow(501.0 / 11, 2)) / 1_090) < 1e-9)
        // The run keeps the version the phone sent, whatever the server is on.
        #expect([unset.runStamp, seven.runStamp, eight.runStamp] == [7, 7, 7])

        // Outfits put both under version 9, whatever the setting says.
        for setting in ["7", "8"] {
            let nine = try await session(["IRONROAD_SCORING_VERSION": setting], outfits: .live)
            #expect(nine.stamp == ScoringVersion.withOutfits.id && nine.runStamp == ScoringVersion.withOutfits.id && nine.effects == ["neglect:chest"], "\(setting): \(nine)")
        }
    }

    @Test("One mixing switch reaches every store that rolls loot, and the one that spends a drink", arguments: [false, true])
    func mixingSwitchReachesEveryStoreItChanges(mixingEnabled: Bool) async throws {
        let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let mixed = HevyWorkout(id: "bench-and-row", startTime: "2027-01-14T06:00:00Z", endTime: "2027-01-14T07:00:00Z",
            exercises: (Self.benchWorkout.exercises ?? []) + [HevyExercise(title: "Rowing Machine", exerciseTemplateID: rowing.id,
                sets: [HevySet(type: .normal, distanceMeters: 1_000, durationSeconds: 300)])])
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { Self.instant },
            projectionBodyMassResolver: { _, _, _ in 80 }, mixingEnabled: mixingEnabled,
            refreshExerciseTemplates: { [Self.benchTemplate, rowing] }
        )
        let settings = ServerSettings(webhookSecret: "webhook", webhookPath: "/webhook", readAPIKey: "read", appWriteAPIKey: "write",
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(60), energyXPDeadlinePolicy: .default,
            archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("mixing-\(UUID().uuidString)"),
            activityScoringEnabled: true)
        defer { try? FileManager.default.removeItem(at: settings.archiveDirectory) }

        // A shake drunk through the composed server while mixing is on, and
        // one left waiting from before it was switched off.
        try await database.writer.write { db in try bagAdjust(db, item: "creatine_shake", by: 1, at: Self.instant, for: .owner) }
        let shake = ItemDrinkRequest(requestID: UUID().uuidString, itemID: "creatine_shake")
        if !mixingEnabled { _ = try await set.drinking.drink(shake, at: Self.instant, for: .owner) }

        // A Hevy workout through the composed server: its lifting, and the
        // row settled inside the same commit.
        let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in mixed }, currentUser: SingleOwnerUserResolver(), now: { Self.instant },
            mixingEnabled: mixingEnabled, logger: .init(label: "test.mixing-switch"))
        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(uri: "/bag/drink", method: .post, headers: [.authorization: "write"],
                body: ByteBuffer(data: APIJSONCoding.encode(shake))) { #expect($0.status == (mixingEnabled ? .ok : .serviceUnavailable)) }
            try await client.execute(uri: "/webhook", method: .post, headers: [.authorization: "webhook"],
                body: ByteBuffer(string: #"{"workoutId":"bench-and-row"}"#)) { #expect($0.status == .ok) }
        }
        await composition.runner.drain()

        // The two Health routes.
        let source = HealthSessionTestSupport.endurance
        _ = try await set.derivedAwards.record(
            DerivedAwardRequest(awardID: "derived", source: source.id, skill: .endurance, xp: 1_250, occurredAt: Self.instant, formulaVersion: 1),
            source: source, receivedAt: Self.instant, for: .owner)
        let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        let submission = HealthActivitySubmission(submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1,
            activity: .running, startedAt: Self.instant.addingTimeInterval(-1_860), endedAt: Self.instant.addingTimeInterval(-60),
            activeSeconds: 1_800, distanceMetres: 5_000, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await set.healthActivities.record(submission, record: HealthActivities.validate(submission, now: Self.instant),
                                                  receivedAt: Self.instant, for: .owner)

        // An answered question, and an activity left for the sweep.
        try await database.writer.write { db in
            for request in [hevyRow(), healthRow(metres: 800), healthRow("health-late", start: 40_000)] {
                _ = try resolveActivity(request, causeKey: "test:\(request.record.recordID)", recordedAt: request.record.occurredAt,
                                        settleImmediately: false, bodyMassResolver: { _, _, _ in 80 }, in: db, for: .owner)
            }
        }
        guard case .answered = try await set.activityAnswers.answer(
            recordID: "health-a", ActivityAnswerRequest(answer: .same), answeredAt: Self.instant, for: .owner) else {
            Issue.record("Expected the question to be answered"); return
        }
        #expect(try await set.activitySettlement.settleDue(now: Self.instant, for: .owner) == 1)

        let (rolled, tables) = try await database.writer.read { db in
            let rolled = try Row.fetchAll(db, sql: "SELECT workout_id, item_id FROM gear_drop_roll ORDER BY item_id")
                .reduce(into: [String: [String]]()) { $0[$1["workout_id"] as String, default: []].append($1["item_id"]) }
            let tables = try rolled.keys.reduce(into: [String: [String]]()) {
                $0[$1] = try gearRolledFor($1, mixingEnabled: mixingEnabled, in: db).map(\.itemID.rawValue)
            }
            return (rolled, tables)
        }
        #expect(Set(rolled.keys) == ["bench-and-row", "activity-hevy-bench-and-row-1", "derived", "activity-health-\(uuid)",
                                     "activity-hevy-w-4", "activity-health-late"])
        // An award from before activities has no activity row to say what it earned.
        let run = GearDropTable.builtInSkillGear.found(inSessionEarning: [.endurance: 1_250], activity: nil).entries.map(\.itemID.rawValue)
        for (source, items) in rolled {
            let expected = try #require(tables[source]) + (source == "derived" ? run : [])
            #expect(items == expected.sorted(), "\(source)")
        }
        // The drink pays into the workout alone, and waits while mixing is off.
        #expect(try await database.writer.read { try String.fetchAll($0, sql: "SELECT workout_id FROM item_drink_source") }
            == (mixingEnabled ? ["bench-and-row"] : []))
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

        #expect(try await set.workoutEnergyXP.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
        #expect(try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT deadline_at FROM recovery_energy_xp_outcome WHERE workout_id = 'realistic-bench-workout'")
        } == instant.timeIntervalSince1970)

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
        #expect(outcomes.count == 1)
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
