import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct Templates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
}

private let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                         primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
private let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)

/// The 19 September shape: a 90-minute lifting session whose fifth
/// exercise is a 1,000 m row in 5:00.
private func incidentWorkout(rowSet: HevySet = HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)) -> HevyWorkout {
    HevyWorkout(id: "incident", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [rowSet]),
    ])
}

private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
    ).process(workoutID: workout.id!)
}

@Suite("Activity ingest through the real processor and store")
struct ActivityIngestIntegrationTests {

    @Test func theNineteenSeptemberRowScoresUnderV6() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v6, database: database)
        let base = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE activity_id = 'activity-hevy-incident-4'")
                .reduce(into: [String: Double]()) { $0[$1["skill"]] = $1["base_xp"] }
        }
        #expect(base == ["conditioning": 700, "back": 231, "hamstrings": 231, "core": 231])
        let message = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4")
        }
        #expect(message == IngestCopy.scoredAsSeparateActivity.message)
    }

    @Test func rowStaysUnscoredUnderV5() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4"))
        }
        #expect(state.0 == 0)
        #expect(state.1 == IngestCopy.timedOrMeasuredNotScored.message)
    }

    @Test func liftingIsIdenticalWithOrWithoutTheRow() async throws {
        func chest(_ version: ScoringVersion) async throws -> Double {
            let database = try IronroadDatabase.inMemory()
            try await process(incidentWorkout(), version: version, database: database)
            return try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident' AND skill = 'chest'") ?? 0
            }
        }
        #expect(try await chest(.v5) == chest(.v6))
    }

    @Test func invalidCardioDoesNotPoisonLifting() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(rowSet: HevySet(type: .normal, distanceMeters: -5, durationSeconds: 300)),
                          version: .v6, database: database)
        let state = try await database.writer.read { db in
            (try String.fetchOne(db, sql: "SELECT method FROM activity"),
             try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident'") ?? 0)
        }
        #expect(state.0 == "invalid")
        #expect(state.1 > 0)
    }

    @Test func historicalVersionsRemainStable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before && after.1 == 0)
    }

    // MARK: - Review blocker 2 (PR #187, 28 Sep 2026): a real, non-frozen
    // lifting workout in the database, under the production
    // `immediateNeutral` Energy policy, with a real dated body-mass
    // resolver threaded all the way through. `readProjectionStream`
    // resolves body mass for every such workout on every replay, not only
    // those after its own anchor, so any activity path that used to default
    // to `{ _, _, _ in nil }` threw `bodyMassRequired` here. Reproduces the
    // reviewer's own two probes (`settlementSweepWithLiftingHistory`,
    // `hevyCommitUnderProductionEnergyPolicy`) plus the Health and answer
    // paths the same finding named.

    private func cardioWorkout(id: String, start: String, end: String, metres: Double = 1000, seconds: Double = 300) -> HevyWorkout {
        HevyWorkout(id: id, startTime: start, endTime: end, exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                        sets: [HevySet(type: .normal, distanceMeters: metres, durationSeconds: seconds)]),
        ])
    }

    private func processWithRealResolver(
        _ workout: HevyWorkout, database: IronroadDatabase, resolver: @escaping ProjectionBodyMassResolver, now: Date,
        policy: WorkoutXPFinalizationPolicy = .immediateNeutral, version: ScoringVersion = .v6, user: UserID = .owner,
        alerts: Bool = false
    ) async throws {
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: resolver,
                workoutXPFinalizationPolicy: policy, now: { now }, user: user, deliveryCreationEnabled: alerts, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: workout.id!)
    }

    /// A run, ride or row inside a Hevy workout is paid under an id of its own, and the
    /// Log adds that XP to the workout's row. The notice about the workout must agree.
    @Test("A workout's notice counts the row inside it, as the Log does",
          arguments: [false, true], [false, true])
    func noticeCountsTheActivityInside(energyCounts: Bool, levelsRise: Bool) async throws {
        let end = HevyTimestamp.parse("2026-09-19T11:00:00Z")!
        for workout in [cardioWorkout(id: "row", start: "2026-09-19T10:30:00Z", end: "2026-09-19T11:00:00Z"), incidentWorkout()] {
            let database = try IronroadDatabase.inMemory()
            try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
            if energyCounts {
                // A row in the spring has faded, so muscle memory pays too, and a low reading takes a quarter off.
                try await processWithRealResolver(cardioWorkout(id: "spring", start: "2026-04-19T10:30:00Z", end: "2026-04-19T11:00:00Z"),
                                                  database: database, resolver: { _, _, _ in 80 },
                                                  now: HevyTimestamp.parse("2026-04-19T11:01:00Z")!, policy: .energyEvidence)
                _ = try await SQLiteSkillDecayStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                    .evaluate(at: end.addingTimeInterval(-86_400), for: .owner)
                let start = try #require(workout.startDate)
                let reading = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
                    storeInstanceID: "phone", ledgerRevision: 1, balance: 22,
                    asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
                _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(reading,
                    body: JSONEncoder().encode(reading), receivedAt: start, for: .owner)
            }
            if !levelsRise {
                try await SQLiteSkillXPStore(database: database).append(workoutID: "prior",
                    xpBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 5_000_000) }),
                    kind: .granted, occurredAt: end.addingTimeInterval(-86_400), for: .owner)
            }
            try await processWithRealResolver(workout, database: database, resolver: { _, _, _ in 80 },
                                              now: end.addingTimeInterval(60),
                                              policy: energyCounts ? .energyEvidence : .immediateNeutral)
            let notice = try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchOne(db, sql: """
                    SELECT presentation.title, presentation.body FROM game_event_presentation presentation
                    JOIN game_event event ON event.event_id = presentation.event_id AND event.user_id = presentation.user_id
                    WHERE event.source_workout_id = ?
                    """, arguments: [workout.id!])
            }
            let title: String = try #require(notice)["title"], body: String = try #require(notice)["body"]
            let log = SQLiteWorkoutHistoryStore(database: database)
            let row = try #require(try await log.recentWorkouts(limit: 5, for: .owner).first { $0.id == workout.id })
            #expect(row.totalXPIncludingMuscleMemory > 1_000)
            #expect(body.contains("\(XPFormat.whole(row.totalXPIncludingMuscleMemory)) XP earned"), "\(title): \(body)")
            let (multiplier, memory) = try await database.writer.read { db in
                (try Double.fetchOne(db, sql: "SELECT multiplier_numerator * 1.0 / multiplier_denominator FROM game_event WHERE source_workout_id = ?",
                                     arguments: [workout.id!]),
                 try Double.fetchOne(db, sql: "SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE workout_id LIKE ?",
                                     arguments: ["activity-hevy-\(workout.id!)-%"]) ?? 0)
            }
            #expect(multiplier == (energyCounts ? 0.75 : 1) && (memory > 0) == energyCounts, "\(memory)")
            // A level that had faded is won back, and one never held before is gained.
            let namesLevels = ["Level up!", " gained", " won back", "Back to level "].contains { title.contains($0) }
            #expect(namesLevels == levelsRise, "\(title): \(body)")
            // The row forges Kinetics of its own, before the workout does.
            let (own, inside) = try await database.writer.read { db in
                (try Int.fetchOne(db, sql: "SELECT forged FROM kinetics_forge WHERE workout_id = ?", arguments: [workout.id!]) ?? 0,
                 try Int.fetchOne(db, sql: "SELECT SUM(forged) FROM kinetics_forge WHERE workout_id LIKE ?",
                                  arguments: ["activity-hevy-\(workout.id!)-%"]) ?? 0)
            }
            let share = inside > 0 && workout.id == "incident" ? " (\(inside) from Rowing)" : ""
            #expect(own + inside == 0 ? !body.contains("Forged") : body.hasSuffix(" Forged \(own + inside) Kinetics\(share)."), "\(body)")
            if !levelsRise { #expect(inside > 0) }
        }
    }

    /// Apple Health may send the row before the workout that holds it. The row was paid and
    /// announced then, and on the live policy it keeps a line of its own in the Log, so the
    /// workout's notice is about the rest.
    @Test("A row Apple Health sent first is not counted again in its workout's notice")
    func noticeLeavesOutAnAnnouncedRow() async throws {
        func notice(for workout: HevyWorkout) async throws -> (body: String, alerts: Int, logXP: Double) {
            let database = try IronroadDatabase.inMemory()
            // From the first scored workout on, each outing is saved as it comes.
            try await processWithRealResolver(cardioWorkout(id: "past", start: "2026-09-12T10:00:00Z", end: "2026-09-12T10:05:00Z"),
                                              database: database, resolver: { _, _, _ in 80 },
                                              now: HevyTimestamp.parse("2026-09-12T10:06:00Z")!, policy: .energyEvidence)
            let now = HevyTimestamp.parse("2026-09-19T11:05:00Z")!
            // So that no level rises: those have alerts of their own.
            try await SQLiteSkillXPStore(database: database).append(workoutID: "prior",
                xpBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 5_000_000) }),
                kind: .granted, occurredAt: now.addingTimeInterval(-86_400), for: .owner)
            let row = try await recordEnergyHistoryHealth(database, uuid: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
                                                          start: "2026-09-19T10:50:00Z", end: "2026-09-19T10:55:00Z")
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO device_push_registration
                        (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                    VALUES ('11111111-1111-1111-1111-111111111111', 'ios', 'sandbox', 'uk.co.ollie.ironroad', x'0102', 1, 'test', 1, 1)
                    """)
            }
            try await processWithRealResolver(workout, database: database, resolver: { _, _, _ in 80 }, now: now,
                                              policy: .energyEvidence, alerts: true)
            let log = try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 5, for: .owner)
            #expect(try #require(log.first { $0.id == row }).totalXPIncludingMuscleMemory > 1_000)
            return try await database.writer.read { db in
                (try String.fetchOne(db, sql: """
                    SELECT presentation.body FROM game_event_presentation presentation
                    JOIN game_event event ON event.event_id = presentation.event_id WHERE event.source_workout_id = ?
                    """, arguments: [workout.id!]) ?? "",
                 try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery") ?? -1,
                 try #require(log.first { $0.id == workout.id }).totalXPIncludingMuscleMemory)
            }
        }
        let besideSets = try await notice(for: incidentWorkout())
        #expect(besideSets.logXP > 0 && besideSets.alerts > 0)
        #expect(besideSets.body.hasPrefix("\(XPFormat.whole(besideSets.logXP)) XP earned from Workout. "), "\(besideSets.body)")

        let alone = try await notice(for: cardioWorkout(id: "row", start: "2026-09-19T10:50:00Z", end: "2026-09-19T10:55:00Z"))
        #expect(alone.logXP == 0 && alone.alerts == 0, "\(alone)")
        #expect(alone.body == "Apple Health had already sent the rowing in Workout, so nothing is counted twice.")

        // Twice as far: the Log asks whether it is the same row, and pays Hevy's nothing until then.
        let inQuestion = try await notice(for: cardioWorkout(id: "row", start: "2026-09-19T10:30:00Z", end: "2026-09-19T11:00:00Z",
                                                             metres: 2_000, seconds: 600))
        #expect(inQuestion.logXP == 0 && inQuestion.alerts > 0, "\(inQuestion)")
        #expect(inQuestion.body == "No XP was awarded for Workout. Open the log to see why.")

        // Beside sets that earned nothing, the Log is where to find out why.
        let besideUnpaidSets = try await notice(for: HevyWorkout(
            id: "row", startTime: "2026-09-19T10:45:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
                HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100)]),
                HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                             sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
            ]))
        #expect(besideUnpaidSets.logXP == 0 && besideUnpaidSets.alerts > 0, "\(besideUnpaidSets)")
        #expect(besideUnpaidSets.body == inQuestion.body)
    }

    /// The row inside a workout has no result of its own, so the workout's must name its pet.
    /// One that Apple Health had sent first was named then.
    @Test("A pet won by the row inside a workout is in the workout's result")
    func theRowsPetIsInTheWorkoutsResult() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = incidentWorkout()
        try await processWithRealResolver(workout, database: database, resolver: { _, _, _ in 80 },
                                          now: HevyTimestamp.parse("2026-09-19T11:01:00Z")!)
        let before = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: "incident"))
        #expect(before.petWins.isEmpty)
        try await database.writer.write { db in
            for (skill, source) in [("conditioning", "activity-hevy-incident-4"), ("chest", "incident")] {
                try db.execute(sql: """
                    INSERT INTO skill_pet (user_id, skill, source_workout_id, peak_earned_xp_before,
                                           peak_earned_xp_after, roll, chance, acquired_at)
                    VALUES (?, ?, ?, 0, 700, 0, 0.5, 1)
                    """, arguments: [UserID.owner.rawValue, skill, source])
            }
        }
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: "incident")?.petWins == [.chest, .conditioning])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET link_state = 'linked' WHERE source_workout_id = 'incident'")
        }
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: "incident")?.petWins == [.chest])
    }

    @Test("A lift and its row, rewards and saved rolls commit once after a late failure")
    func workoutSaveIsAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = HevyTimestamp.parse("2026-09-19T11:01:00Z")!
        let sessionRolls = [0.91, 0.92, 0.93, 0, 0.95, 0.96, 0.97, 0.98, 0.99]
        func save(_ failpoint: SQLiteInitialScoreFailpoint = .none) async throws {
            // Equipment, then the chest and triceps pets, then the nine draws saved for replay.
            let rolls = HealthSessionTestSupport.Rolls([0.999, 0, 0] + sessionRolls)
            let store = SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .energyEvidence, now: { now }, user: .owner,
                eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" },
                initialScoreFailpoint: failpoint, pilotDropRoll: { 0.999 })
            try await ScoringWorkoutProcessor(fetchWorkout: { _ in incidentWorkout() },
                templates: Templates(values: ["bench": bench, "0222DB42": rowing]), scoreStore: store,
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .v8,
                dropRoll: rolls.next, gearRoll: { $0 == "stack_pin_dirk" ? 0 : 0.999 },
                outfits: .live, drawOutfit: { $0.draw(findRoll: 0.999, gradeRoll: 0, pickRoll: 0) }
            ).process(workoutID: "incident")
        }
        func rows() async throws -> [String: [SQLiteTestRowSnapshot]] {
            try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
        }

        let before = try await rows()
        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEnergyHistory) { try await save(.afterEnergyHistory) }
        #expect(try await rows() == before)
        try await save()
        try await database.writer.read { db in
            let version = try Int.fetchOne(db, sql: "SELECT scoring_version FROM activity WHERE activity_id = 'activity-hevy-incident-4'")
            let draws = try Double.fetchAll(db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = 'incident' ORDER BY entry_index")
            let unopened = try String.fetchAll(db, sql: """
                SELECT item_id FROM session_drop WHERE workout_id = 'incident' AND opened_at IS NULL ORDER BY item_id
                """)
            #expect(version == ScoringVersion.withOutfits.id)
            #expect(draws == sessionRolls)
            #expect(unopened == ["lamp_lesser", "stack_pin_dirk"])
        }
        let committed = try await rows()
        await #expect(throws: DuplicateXPAppend.self) { try await save() }
        #expect(try await rows() == committed)
    }

    @Test func initialHistoryCapturesFinalNestedReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = HevyTimestamp.parse("2026-09-19T20:00:00Z")!
        try await SQLiteSkillXPStore(database: database).append(workoutID: "prior", xpBySkill: [.chest: 100],
            kind: .granted, occurredAt: now.addingTimeInterval(-86400), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 120, 9000)")
            try captureInitialEnergyHistory(source: .init(kind: "balanceClamp", id: "chest", capturedAt: now), in: db, for: .owner)
        }
        let start = HevyTimestamp.parse("2026-09-19T09:30:00Z")!
        let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 1, balance: 22,
            asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
            body: JSONEncoder().encode(snapshot), receivedAt: start, for: .owner)
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: { _, _, _ in 80 }, now: now, policy: .energyEvidence)
        try await database.writer.write { db in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run")! >= 2)
            let current = try readEnergyHistoryContributions(in: db, for: .owner)
            for row in try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount WHERE source_kind = 'award'") {
                let key = EnergyHistoryKey(sourceKind: row["source_kind"], sourceID: row["source_id"], skill: Skill(rawValue: row["skill"])!, component: row["component"])
                #expect(row["amount"] as Double == current[key]?.amount)
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_id IN ('incident', 'activity-hevy-incident-4')") == 2)
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment WHERE source_kind = 'balanceClamp'") == -20)
            let adjustments = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment")
            for id in ["incident", "activity-hevy-incident-4"] {
                let json = try #require(try String.fetchOne(db, sql: "SELECT display_json FROM energy_history_source WHERE source_id = ?", arguments: [id]))
                let display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(json.utf8))
                #expect(display.journeyBaseXP != nil)
                #expect(display.journeyMultiplierNumerator == 3 && display.journeyMultiplierDenominator == 4)
            }
            let origins = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount")
            _ = try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount") == origins)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment") == adjustments)
        }
    }

    private func recordEnergyHistoryHealth(_ database: IronroadDatabase, uuid: String, start: String, end: String,
                                           version: ScoringVersion = .v6) async throws -> String {
        let startedAt = HevyTimestamp.parse(start)!, endedAt = HevyTimestamp.parse(end)!
        let submission = HealthActivitySubmission(submissionID: "health-" + uuid, workoutUUID: uuid,
            sourceRevision: 1, activity: .rowing, startedAt: startedAt, endedAt: endedAt,
            activeSeconds: 300, distanceMetres: 1000, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: version.id)
        let receivedAt = endedAt.addingTimeInterval(60)
        let record = try HealthActivities.validate(submission, now: receivedAt)
        let store = SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 }, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        _ = try await store.record(submission, record: record, receivedAt: receivedAt, for: .owner)
        return ActivityAwards.activityID(foundingRecordID: record.recordID)
    }

    @Test func projectedDecayReconcilesProtectedCanonicalDays() async throws {
        let database = try IronroadDatabase.inMemory()
        let end = HevyTimestamp.parse("2026-09-19T11:00:00Z")!
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: { _, _, _ in 80 },
            now: end.addingTimeInterval(7 * 3600), policy: .energyEvidence)
        let store = SQLiteSkillDecayStore(database: database, bodyMassResolver: { _, _, _ in 80 })
        let first = end.addingTimeInterval(30 * 86400)
        _ = try await store.evaluate(at: first, for: .owner)
        try await database.writer.write { db in
            let ids = try String.fetchAll(db, sql: "SELECT skill || ':' || evaluated_day FROM skill_decay_event")
            #expect(!ids.isEmpty)
            for id in ids { try captureInitialEnergyHistory(source: .init(kind: "decay", id: id, capturedAt: first), in: db, for: .owner) }
        }
        let later = first.addingTimeInterval(3600)
        _ = try await store.evaluate(at: later, for: .owner)
        let count = try await database.writer.read { db throws -> Int in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE source_kind = 'decay' AND operation_kind = 'projection'")!
            #expect(count > 0)
            let vector = try readEnergyHistoryContributions(in: db, for: .owner)
            for total in try readTotals(in: db, for: .owner) {
                let amount = vector.filter { $0.key.skill == total.skill }.values.reduce(0) { $0 + $1.amount }
                #expect(abs(amount - total.total) <= max(1, total.total) * 1e-12)
            }
            return count
        }
        _ = try await store.evaluate(at: later, for: .owner)
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE source_kind = 'decay' AND operation_kind = 'projection'")
        } == count)
    }

    @Test func laterActivityPublicationCapturesOnceAcrossALink() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: { _, _, _ in 80 },
            now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!, policy: .energyEvidence)
        let activityID = try await recordEnergyHistoryHealth(database, uuid: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z")
        let original = try await database.writer.read { db in
            // Settled as it was recorded (no settlement window since 15 October 2026).
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement WHERE activity_id = ?", arguments: [activityID]) == 1)
            return try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_source WHERE source_id = ?", arguments: [activityID])
        }
        #expect(original.count == 1)
        try await processWithRealResolver(cardioWorkout(id: "link-cached", start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z"),
            database: database, resolver: { _, _, _ in 80 }, now: HevyTimestamp.parse("2026-09-22T06:10:00Z")!, policy: .energyEvidence)
        try await database.writer.read { db throws -> Void in
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_source WHERE source_id = ?", arguments: [activityID]) == original)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement WHERE activity_id = ?", arguments: [activityID]) == 1)
        }
    }

    @Test("An outing in both Hevy and Apple Health is paid under the version of whichever record arrived first",
          arguments: [ScoringVersion.v7, .v8])
    func activityKeepsTheVersionOfItsFirstRecord(_ server: ScoringVersion) async throws {
        let start = "2026-09-22T06:00:00Z", end = "2026-09-22T06:05:00Z"
        let now = HevyTimestamp.parse("2026-09-22T06:10:00Z")!
        /// A 1,000 m row that also feeds back, which is untouched while the
        /// other ten lifting skills stand at level 50. The phone still sends v7.
        func row(hevyFirst: Bool) async throws -> (stamp: Int?, backXP: Double) {
            let database = try IronroadDatabase.inMemory()
            // Under v1, which has no level bonus, so the levels are exact.
            let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            for (index, skill) in Skill.lifting.filter({ $0 != .back }).enumerated() {
                let at = now.addingTimeInterval(-10 * 86_400 + Double(index) * 3_600)
                _ = try await awards.record(
                    DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                        xp: Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                    source: try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance")), receivedAt: at,
                    scoringVersion: 1, for: .owner)
            }
            func hevy() async throws {
                try await processWithRealResolver(cardioWorkout(id: "row", start: start, end: end), database: database,
                                                  resolver: { _, _, _ in 80 }, now: now, version: server)
            }
            if hevyFirst { try await hevy() }
            _ = try await recordEnergyHistoryHealth(database, uuid: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", start: start, end: end, version: .v7)
            if !hevyFirst { try await hevy() }
            func stored() async throws -> (stamp: Int?, backXP: Double) {
                try await database.writer.read { db in
                    #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity") == 1)
                    #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record WHERE link_state IN ('founding', 'linked')") == 2)
                    return (try Int.fetchOne(db, sql: "SELECT scoring_version FROM activity"),
                            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE skill = 'back'") ?? 0)
                }
            }
            let scored = try await stored()
            _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .replay(fromDate: nil, reason: .devReplay, now: now, for: .owner)
            let replayed = try await stored()
            #expect(replayed.stamp == scored.stamp && abs(replayed.backXP - scored.backXP) < 1e-9)
            return scored
        }
        // 231 base XP at P(1), or at the average's P(45.5) with the neglect bonus.
        let plain = 231 * (1 + 1 / 1_089.0), neglected: Double = 231 * (1 + pow(501.0 / 11, 2) / 1_089)
        let healthFirst = try await row(hevyFirst: false), hevyFirst = try await row(hevyFirst: true)
        #expect(healthFirst.stamp == 7 && abs(healthFirst.backXP - plain) < 1e-6, "\(healthFirst)")
        #expect(hevyFirst.stamp == server.id && abs(hevyFirst.backXP - (server == .v8 ? neglected : plain)) < 1e-6, "\(hevyFirst)")
    }

    @Test(arguments: [false, true])
    func initialCachedPublicationProtectsOnlyTheLegacyActivityItPresents(settled: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let linked = try await recordEnergyHistoryHealth(database, uuid: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z")
        let unrelated = try await recordEnergyHistoryHealth(database, uuid: "9f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            start: "2026-09-21T06:00:00Z", end: "2026-09-21T06:05:00Z")
        let publishedAt = HevyTimestamp.parse("2026-09-22T13:10:00Z")!
        if settled {
            _ = try await SQLiteActivitySettlementStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .settleDue(now: publishedAt, for: .owner)
            try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy-backdated-progression",
                xpBySkill: [.back: 10_000], kind: .granted,
                occurredAt: HevyTimestamp.parse("2026-09-20T00:00:00Z")!, for: .owner)
            _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .replay(fromDate: nil, reason: .devReplay, now: publishedAt, for: .owner)
        }
        let oldReceipt = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event_skill_award WHERE event_id IN (SELECT event_id FROM game_event WHERE source_workout_id = ?)", arguments: [linked])
        }
        if settled {
            #expect(!oldReceipt.isEmpty)
            try await database.writer.read { db throws -> Void in
                let current = try readEnergyHistoryContributions(in: db, for: .owner)
                let credited = current.filter { $0.key.sourceID == linked && $0.key.skill == .back }.values.reduce(0) { $0 + $1.amount }
                let originallyAwarded: Double? = oldReceipt.first { ($0["skill"] as String) == "back" }?["xp_awarded"]
                #expect(credited != originallyAwarded)
            }
        }
        try await processWithRealResolver(cardioWorkout(id: "first-cached", start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z"),
            database: database, resolver: { _, _, _ in 80 }, now: publishedAt, policy: .energyEvidence)
        try await database.writer.read { db throws -> Void in
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event_skill_award WHERE event_id IN (SELECT event_id FROM game_event WHERE source_workout_id = ?)", arguments: [linked]) == oldReceipt)
            let current = try readEnergyHistoryContributions(in: db, for: .owner)
            for row in try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount WHERE source_id = ?", arguments: [linked]) {
                let key = EnergyHistoryKey(sourceKind: row["source_kind"], sourceID: linked, skill: Skill(rawValue: row["skill"])!, component: row["component"])
                #expect(row["amount"] as Double == current[key]?.amount)
            }
            let source = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_source WHERE user_id = 'owner' AND source_id = ?", arguments: [linked]))
            #expect(source["capture_reason"] as String == "initialScore")
            #expect(source["energy_workout_id"] as String? == nil)
            let json: String = source["display_json"]
            let display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(json.utf8))
            #expect(display.activity?.parentWorkoutID == "first-cached")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_id = ?", arguments: [unrelated]) == 0)
        }
    }

    @Test(arguments: [false, true])
    func legacyPendingPublicationCapturesOnlyCachedAccounts(timeout: Bool) async throws {
        for mode in ["legacy-only", "cached-owner", "cached-other"] {
            let database = try IronroadDatabase.inMemory()
            let workout = cardioWorkout(id: "legacy-pending", start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z")
            let committedAt = HevyTimestamp.parse("2026-09-22T06:06:00Z")!
            try await ScoringWorkoutProcessor(fetchWorkout: { _ in workout },
                templates: Templates(values: ["0222DB42": rowing]),
                scoreStore: LegacyPendingEnergyScoreStore(database: database, committedAt: committedAt),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .v6, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
                .process(workoutID: "legacy-pending")
            if mode != "legacy-only" {
                let user = try UserID(mode == "cached-owner" ? "owner" : "other")
                try await seedEnergyTestNotificationPreferences(database, user: user)
                try await processWithRealResolver(incidentWorkout(), database: database, resolver: { _, _, _ in 80 },
                    now: committedAt, policy: .energyEvidence, user: user)
            }
            let activityID = "activity-hevy-legacy-pending-0"
            let before = try await database.writer.read { db throws -> [SQLiteTestRowSnapshot] in
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE user_id = 'owner' AND source_id = ?", arguments: [activityID]) == 0)
                return try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT challenge, deadline_at, evidence_source, scored_status, check_closes_at FROM recovery_energy_xp_outcome WHERE user_id = 'owner' AND workout_id = 'legacy-pending'")
            }
            let finalizedAt = committedAt.addingTimeInterval(timeout ? 86401 : 60)
            let energy = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { finalizedAt })
            if timeout {
                #expect(try await energy.finalizeExpired(at: finalizedAt, limit: 50).finalizedCount == 1)
            } else {
                let challenge = try #require(try await energy.pendingChallenges(limit: 50, for: .owner).challenges.first)
                let request = RecoveryEnergyXPAttestationPayload(formulaVersion: challenge.formulaVersion,
                    evidenceVersion: challenge.evidenceVersion, workoutID: challenge.workoutID, challenge: challenge.challenge,
                    preWorkoutBalance: 22, energyRulesVersion: challenge.energyRulesVersion,
                    storeInstanceID: "legacy-phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
                    computedAt: finalizedAt, evidenceStatus: .complete)
                guard case .applied = try await energy.apply(request, for: .owner) else {
                    Issue.record("Expected legacy attestation to publish"); continue
                }
            }
            let original = try await database.writer.read { db throws -> [SQLiteTestRowSnapshot] in
                #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT challenge, deadline_at, evidence_source, scored_status, check_closes_at FROM recovery_energy_xp_outcome WHERE user_id = 'owner' AND workout_id = 'legacy-pending'") == before)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_settlement WHERE user_id = 'owner' AND activity_id = ?", arguments: [activityID]) == 0)
                let origins = try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount WHERE user_id = 'owner' AND source_id = ?", arguments: [activityID])
                #expect(origins.isEmpty == (mode != "cached-owner"))
                if mode == "cached-owner" {
                    let source = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_source WHERE user_id = 'owner' AND source_id = ?", arguments: [activityID]))
                    #expect(source["captured_at"] as Double == finalizedAt.timeIntervalSince1970)
                    #expect(source["energy_workout_id"] as String == "legacy-pending")
                }
                return origins
            }
            _ = try await SQLiteActivitySettlementStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .settleDue(now: finalizedAt.addingTimeInterval(7 * 3600), for: .owner)
            #expect(try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount WHERE user_id = 'owner' AND source_id = ?", arguments: [activityID])
            } == original)
        }
    }

    @Test func directGrantThenReplayTelescopesAndNoOpReplayAddsNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = HevyTimestamp.parse("2026-09-19T20:00:00Z")!
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: { _, _, _ in 80 }, now: now, policy: .energyEvidence)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "backdated-grant", xpBySkill: [.chest: 10000], kind: .granted,
            occurredAt: HevyTimestamp.parse("2026-09-19T08:00:00Z")!, for: .owner)
        try await database.writer.write { db in
            _ = try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
            let current = try readEnergyHistoryContributions(in: db, for: .owner)
            for row in try Row.fetchAll(db, sql: """
                SELECT origin.source_kind, origin.source_id, origin.skill, origin.component,
                    origin.amount + COALESCE((SELECT SUM(a.amount) FROM energy_history_adjustment a
                        WHERE a.user_id = origin.user_id AND a.source_kind = origin.source_kind AND a.source_id = origin.source_id
                          AND a.skill = origin.skill AND a.component = origin.component), 0) AS reconciled
                FROM energy_history_origin_amount origin WHERE user_id = 'owner'
                """) {
                let key = EnergyHistoryKey(sourceKind: row["source_kind"], sourceID: row["source_id"], skill: Skill(rawValue: row["skill"])!, component: row["component"])
                let amount: Double = row["reconciled"]
                #expect(abs(amount - (current[key]?.amount ?? 0)) < max(1, abs(amount)) * 1e-12)
            }
            let adjustments = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment")
            #expect(!adjustments.isEmpty)
            _ = try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment") == adjustments)
        }
    }

    @Test func hevyCommitSettlesAnActivityUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        // Real lifting history: exactly the account shape the reviewer's
        // probe found broken (a non-frozen workout every replay must
        // resolve body mass for).
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)

        // A Health record founds an activity first, its window inside what
        // will become the Hevy workout's window (widened by the 5-minute
        // grace), figures agreeing within 5 per cent -- a sure match.
        let hevyStart = "2026-09-20T12:00:00Z", hevyEnd = "2026-09-20T12:05:20Z"
        let healthRecord = ActivityRecord(
            recordID: "health-commit", source: .health, sourceWorkoutID: "health-commit", activity: .rowing,
            windowStart: HevyTimestamp.parse("2026-09-20T12:00:30Z")!, windowEnd: HevyTimestamp.parse("2026-09-20T12:05:15Z")!,
            windowIsExact: true, occurredAt: HevyTimestamp.parse("2026-09-20T12:05:15Z")!,
            activeSeconds: 285, elapsedSeconds: 285, distanceMetres: 990, averageWatts: nil)
        try await database.writer.write { db in
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: healthRecord, rulesVersion: 6), causeKey: "test:health-commit",
                recordedAt: healthRecord.occurredAt, bodyMassResolver: resolver, in: db, for: .owner)
            guard case .founded = resolution.kind else { Issue.record("expected the Health record to found, got \(resolution.kind)"); return }
            try performReplay(anchor: resolution.replayAnchor, reason: .derivedAward, now: healthRecord.occurredAt,
                              in: db, for: .owner, bodyMassResolver: resolver)
        }
        // ...then the Hevy workout for the same effort commits, seven hours
        // later (`hevyCommitUnderProductionEnergyPolicy`'s exact scenario: a
        // late ingest, under `immediateNeutral` -- production's `fly.toml`
        // policy -- so Energy is already terminal and settlement is not
        // held), links it, and settles inline in that same commit.
        try await processWithRealResolver(
            cardioWorkout(id: "commit-hevy", start: hevyStart, end: hevyEnd),
            database: database, resolver: resolver,
            now: HevyTimestamp.parse("2026-09-20T19:05:20Z")!)

        let activityXP = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'activity-health-commit' AND kind = 'earned'") ?? 0
        }
        #expect(activityXP > 0, "the linked activity, scored under the real resolver, must still credit XP")
        // The lifting history's own activity settles at its own commit now
        // too; what matters is that the linked activity settled exactly once.
        let settlements = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT activity_id, cause FROM activity_settlement WHERE activity_id = 'activity-health-commit'").map(\.description)
        }
        #expect(settlements.count == 1, "exactly the linked activity, settled once: \(settlements)")
    }

    @Test func settlementSweepSucceedsWithRealLiftingHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        // No settlement window (15 October 2026): a single-source Hevy
        // activity settles inline in its own commit.
        try await processWithRealResolver(
            cardioWorkout(id: "sweep-hevy", start: "2026-09-21T06:00:00Z", end: "2026-09-21T06:05:00Z"),
            database: database, resolver: resolver,
            now: HevyTimestamp.parse("2026-09-21T06:06:00Z")!)
        let sweepHevySettledInline = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_settlement WHERE activity_id = 'activity-hevy-sweep-hevy-0')") ?? false
        }
        #expect(sweepHevySettledInline)

        let settlementStore = SQLiteActivitySettlementStore(database: database, bodyMassResolver: resolver)
        #expect(try await settlementStore.settleDue(now: HevyTimestamp.parse("2026-09-21T06:06:01Z")!, for: .owner) == 0)

        // An activity left unsettled (as one held by Energy, or stored
        // under the old six-hour default, would be) is what the sweep is
        // still for: it must settle it through a replay that resolves the
        // real lifting history's body mass.
        let held = ActivityRecord(
            recordID: "health-held", source: .health, sourceWorkoutID: "health-held", activity: .cycling,
            windowStart: HevyTimestamp.parse("2026-09-21T08:00:00Z")!, windowEnd: HevyTimestamp.parse("2026-09-21T08:20:00Z")!,
            windowIsExact: true, occurredAt: HevyTimestamp.parse("2026-09-21T08:20:00Z")!,
            activeSeconds: 1200, elapsedSeconds: 1200, distanceMetres: 8000, averageWatts: nil)
        try await database.writer.write { db in
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: held, rulesVersion: 6), causeKey: "test:health-held",
                recordedAt: held.occurredAt, settleImmediately: false, bodyMassResolver: resolver, in: db, for: .owner)
            try performReplay(anchor: resolution.replayAnchor, reason: .derivedAward, now: held.occurredAt,
                              in: db, for: .owner, bodyMassResolver: resolver)
        }
        let settled = try await settlementStore.settleDue(now: HevyTimestamp.parse("2026-09-21T08:21:00Z")!, for: .owner)
        #expect(settled == 1)
        let heldSettledNow = try await database.writer.read { db in
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_settlement WHERE activity_id = 'activity-health-held')") ?? false
        }
        #expect(heldSettledNow)
    }

    @Test func healthSubmissionCompletesAnActivityUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        try await processWithRealResolver(
            cardioWorkout(id: "health-target-hevy", start: "2026-09-22T06:00:00Z", end: "2026-09-22T06:05:00Z"),
            database: database, resolver: resolver, now: HevyTimestamp.parse("2026-09-22T06:06:00Z")!)

        let submission = HealthActivitySubmission(
            submissionID: "health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", workoutUUID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            sourceRevision: 1, activity: .rowing,
            startedAt: HevyTimestamp.parse("2026-09-22T06:00:30Z")!, endedAt: HevyTimestamp.parse("2026-09-22T06:05:15Z")!,
            activeSeconds: 285, distanceMetres: 995, averageWatts: nil, method: .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        let record = try HealthActivities.validate(submission, now: HevyTimestamp.parse("2026-09-22T06:06:00Z")!)
        let healthStore = SQLiteHealthActivityStore(database: database, bodyMassResolver: resolver, dropRoll: { 0 }, pilotDropRoll: { 0.999 })
        let result = try await healthStore.record(submission, record: record, receivedAt: HevyTimestamp.parse("2026-09-22T06:06:00Z")!, for: .owner)
        guard case .recorded = result else { Issue.record("expected .recorded, got \(result)"); return }
    }

    @Test func answerCompletesUnderProductionEnergyPolicy() async throws {
        let database = try IronroadDatabase.inMemory()
        let resolver: ProjectionBodyMassResolver = { _, _, _ in 80 }
        try await processWithRealResolver(incidentWorkout(), database: database, resolver: resolver,
                                          now: HevyTimestamp.parse("2026-09-19T11:05:00Z")!)
        try await processWithRealResolver(
            cardioWorkout(id: "answer-hevy", start: "2026-09-23T06:00:00Z", end: "2026-09-23T06:05:00Z", metres: 500),
            database: database, resolver: resolver, now: HevyTimestamp.parse("2026-09-23T06:06:00Z")!)

        // Doubtful: the Health record's distance disagrees enough (500 vs
        // 990 m) to ask "Same activity?" rather than auto-link.
        let healthRecord = ActivityRecord(
            recordID: "health-answer", source: .health, sourceWorkoutID: "health-answer", activity: .rowing,
            windowStart: HevyTimestamp.parse("2026-09-23T06:00:30Z")!, windowEnd: HevyTimestamp.parse("2026-09-23T06:05:15Z")!,
            windowIsExact: true, occurredAt: HevyTimestamp.parse("2026-09-23T06:05:15Z")!,
            activeSeconds: 285, elapsedSeconds: 285, distanceMetres: 990, averageWatts: nil)
        try await database.writer.write { db in
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: healthRecord, rulesVersion: 6), causeKey: "test:health-answer",
                recordedAt: healthRecord.occurredAt, bodyMassResolver: resolver, in: db, for: .owner)
            guard case .pending = resolution.kind else { Issue.record("expected a doubtful match, got \(resolution.kind)"); return }
        }

        let answerStore = SQLiteActivityAnswerStore(database: database, bodyMassResolver: resolver)
        let outcome = try await answerStore.answer(
            recordID: "health-answer", ActivityAnswerRequest(answer: .same),
            answeredAt: HevyTimestamp.parse("2026-09-23T06:10:00Z")!, for: .owner)
        guard case .answered = outcome else { Issue.record("expected .answered, got \(outcome)"); return }
    }
}
