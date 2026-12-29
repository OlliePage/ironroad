import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit
import Testing

@testable import IronroadPersistence

@Suite("Production scoring persistence")
struct ScoringPersistenceIntegrationTests {
    @Test("A historical pending score finalises with its original Energy protocol and complete receipt")
    func historicalPendingScoreFinalizes() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_0123456789abcdef0123456789abcdef"
        let committedAt = Date(timeIntervalSince1970: 1_788_270_100)
        let scoreStore = LegacyPendingEnergyScoreStore(database: database, committedAt: committedAt, eventID: eventID)
        let xpStore = SQLiteSkillXPStore(database: database)
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: "realistic-bench-workout",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T10:45:00Z",
            exercises: [
                HevyExercise(
                    title: "Barbell Bench Press",
                    exerciseTemplateID: "bench-template",
                    sets: [
                        HevySet(type: .normal, weightKg: 100, reps: 5)
                    ]
                )
            ]
        )
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { id in
                #expect(id == "realistic-bench-workout")
                return workout
            },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: scoreStore,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "realistic-bench-workout")
        let pendingTotals = try await xpStore.totals(for: .owner)
        #expect(pendingTotals.allSatisfy { $0.total == 0 })
        let pendingLevels = Dictionary(uniqueKeysWithValues: pendingTotals.map {
            ($0.skill, $0.level)
        })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: pendingLevels) == 15)

        let pendingHistory = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "realistic-bench-workout", for: .owner)
        )
        #expect(pendingHistory.detailsAvailable)
        #expect(pendingHistory.recoveryEnergyXP?.status == .pending)
        #expect(pendingHistory.exercises.map(\.title) == ["Barbell Bench Press"])
        #expect(pendingHistory.exercises[0].sets.count == 1)
        #expect(pendingHistory.exercises.flatMap(\.sets)
            .flatMap(\.attributions).reduce(0) { $0 + $1.xp } > 0)

        let workoutEndDate = try #require(workout.endDate)
        try await database.writer.read { (db: Database) throws -> Void in
            let baseXP = try Row.fetchAll(
                db,
                sql: """
                    SELECT skill, xp FROM xp_event
                    WHERE workout_id = ? AND kind = 'earned'
                    ORDER BY skill
                    """,
                arguments: ["realistic-bench-workout"]
            )
            let bySkill: [String: Double] = Dictionary(uniqueKeysWithValues: baseXP.map {
                ($0["skill"] as String, $0["xp"] as Double)
            })
            // S1-projection ruling B (2026-09-06): `ScoringWorkoutProcessor`
            // now scores with the constants of whichever version it stamps
            // (`ScoringVersion.current`, `v3` since 2026-09-14) instead
            // of an independent `.default` (`v1`'s), so the stamp always
            // describes how the row was actually scored. P now applies at the prior level,
            // using the same scorer as replay. These are pre-Energy values.
            let strength: Double = sqrt((100 * (1 + 5.0 / 30)) / 80)
            let progression: Double = 1 + 9 / pow(99.0, 2)
            let expectedChest = 850.2429487707104 * strength * progression
            let expectedTriceps = 280.58017309433444 * strength * progression
            #expect(abs((bySkill[Skill.chest.rawValue] ?? 0) - expectedChest) < 1e-10)
            #expect(abs((bySkill[Skill.triceps.rawValue] ?? 0) - expectedTriceps) < 1e-10)

            let fetchedShell = try Row.fetchOne(
                db,
                sql: "SELECT * FROM game_event WHERE event_id = ?",
                arguments: [eventID]
            )
            let shell = try #require(fetchedShell)
            #expect(shell["source"] as String == "hevy")
            #expect(shell["source_workout_id"] as String == "realistic-bench-workout")
            #expect(shell["workout_id"] as String == "realistic-bench-workout")
            #expect(shell["workout_title"] as String == "Workout")
            #expect(shell["state"] as String == "pending")
            #expect(shell["occurred_at"] as Double == workoutEndDate.timeIntervalSince1970)
            #expect(shell["created_at"] as Double == committedAt.timeIntervalSince1970)
            #expect(shell["finalized_at"] as Double? == nil)
            #expect(shell["total_xp"] as Double? == nil)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT event_schema_version FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: ["realistic-bench-workout"]
            ) == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event_skill_award") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event_presentation") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM event_receipt") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery") == 0)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event WHERE state = 'terminal'"
            ) == 0)

            // `v23-scoring-version`: what the real processor, through the
            // historical fixture store, preserves for later replay.
            // `session_drop_roll` carries all nine
            // rolls this commit drew (the seven `SessionDropTable
            // .default.entries` rolls, the fragment pick, then the
            // clue-scroll roll), win or lose, in entry order, regardless of
            // this test's unscripted `dropRoll()`.
            let rollRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT entry_index, roll FROM session_drop_roll
                    WHERE workout_id = ? ORDER BY entry_index
                    """,
                arguments: ["realistic-bench-workout"]
            )
            #expect(rollRows.map { $0["entry_index"] as Int } == Array(0..<9))
            #expect(rollRows.allSatisfy {
                let roll = $0["roll"] as Double
                return roll.isFinite && (0..<1).contains(roll)
            })

            // `workout_exercise_attribution` carries the fixture template's
            // muscle groups (chest primary, triceps secondary) with
            // absolute shares, exactly as `MuscleGroupAttribution.Constants
            // .default` computed them — 1.0 for the primary, 0.33 for the
            // secondary, not a normalised split of the two.
            let attributionRows = try Row.fetchAll(
                db,
                sql: """
                    SELECT exercise_index, skill, share
                    FROM workout_exercise_attribution
                    WHERE workout_id = ?
                    ORDER BY skill
                    """,
                arguments: ["realistic-bench-workout"]
            )
            #expect(attributionRows.allSatisfy { $0["exercise_index"] as Int == 0 })
            let sharesBySkill = Dictionary(uniqueKeysWithValues: attributionRows.map {
                ($0["skill"] as String, $0["share"] as Double)
            })
            #expect(sharesBySkill[Skill.chest.rawValue] == 1.0)
            #expect(sharesBySkill[Skill.triceps.rawValue] == 0.33)
        }

        let debitStore = SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
        let debitPage = try await debitStore.debits(after: 0, limit: 50, for: .owner)
        let debit = try #require(debitPage.debits.only)
        #expect(debit.workoutID == "realistic-bench-workout")
        #expect(debit.occurredAt == workout.endDate)
        #expect(debit.title == "Workout")
        #expect(debit.cost == 17)
        #expect(debit.formulaVersion == 1)
        #expect(pendingHistory.recoveryEnergyDebit == debit.debit)

        // The two platform installations are deliberately given the same UUID
        // and revision. Platform is part of registration identity, so both
        // must receive the one logical event without a uniqueness collision.
        try await database.writer.write { db in
            for registration in [
                ("ios", "uk.co.ollie.ironroad", Data([0x01, 0x02])),
                ("watchos", "uk.co.ollie.ironroad.watch", Data([0x03, 0x04]))
            ] {
                try db.execute(
                    sql: """
                        INSERT INTO device_push_registration (
                            installation_id, platform, environment, topic,
                            token, revision, app_version, enabled, updated_at
                        ) VALUES (?, ?, 'sandbox', ?, ?, 1, '1.0', 1, ?)
                        """,
                    arguments: [
                        "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
                        registration.0,
                        registration.1,
                        registration.2,
                        committedAt.timeIntervalSince1970
                    ]
                )
            }
        }

        let energyXPStore = SQLiteRecoveryEnergyXPStore(
            database: database, bodyMassResolver: { _, _, _ in 80 },
            now: { committedAt.addingTimeInterval(1) },
            deliveryCreationEnabled: true
        )
        let challenge = try #require(
            try await energyXPStore.pendingChallenges(limit: 50, for: .owner)
                .challenges.only
        )
        let attestation = RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: 100,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "integration-store",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: committedAt.addingTimeInterval(0.5),
            evidenceStatus: .complete
        )
        let result = try await energyXPStore.apply(attestation, for: .owner)
        guard case .applied(let outcome) = result else {
            Issue.record("Expected applied Fresh-legs outcome, got \(result)")
            return
        }
        #expect(outcome.tier == .freshLegs)

        let beforeRetry = try await xpStore.totals(for: .owner)
        let levels = Dictionary(uniqueKeysWithValues: beforeRetry.map {
            ($0.skill, $0.level)
        })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels) > 15)
        #expect(beforeRetry.first { $0.skill == .chest }?.earned ?? 0 > 0)

        let history = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "realistic-bench-workout", for: .owner)
        )
        #expect(history.recoveryEnergyXP == outcome)
        for skill in [Skill.chest, .shoulders, .triceps] {
            let fromSets = history.exercises
                .flatMap(\.sets)
                .flatMap(\.attributions)
                .filter { $0.skill == skill.rawValue }
                .reduce(0) { $0 + $1.xp }
            let awarded = beforeRetry.first { $0.skill == skill }?.earned ?? 0
            #expect(abs(fromSets - awarded) < 1e-8)
        }

        guard case .duplicate(let duplicateOutcome) = try await energyXPStore
            .apply(attestation, for: .owner) else {
            Issue.record("Expected the repeated Energy submission to be a duplicate")
            return
        }
        #expect(duplicateOutcome == outcome)

        // Only the initial historical row uses the fixture adapter. Retry
        // through production with both winning and losing reward rolls.
        for roll in [0.0, 0.999] {
            let retryProcessor = ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout },
                templates: IntegrationTemplates(values: ["bench-template": template]),
                scoreStore: SQLiteWorkoutScoreStore(database: database,
                    bodyMassResolver: { _, _, _ in 80 },
                    workoutXPFinalizationPolicy: .energyEvidence, now: { committedAt }, user: .owner),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80),
                dropRoll: { roll }, gearRoll: { _ in 0.999 }
            )
            await #expect(throws: DuplicateXPAppend.self) {
                try await retryProcessor.process(workoutID: "realistic-bench-workout")
            }
        }
        #expect(try await xpStore.totals(for: .owner) == beforeRetry)
        #expect(try await debitStore.debits(after: 0, limit: 50, for: .owner) == debitPage)

        try await database.writer.read { db in
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = ?",
                arguments: ["realistic-bench-workout"]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: ["realistic-bench-workout"]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event_presentation WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM event_receipt WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)

            // The parent keeps its frozen aggregate receipt while transport
            // uses one final-level notice per increased skill and own device.
            let canonical = try #require(try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db))
            #expect(canonical.presentation.title == "11 levels gained!")
            #expect(canonical.presentation.body == "Chest 1 → 9 · Triceps 1 → 4 · 1,504 XP earned.")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery WHERE event_id = ?", arguments: [eventID]) == 0)
            let deliveries = try Row.fetchAll(db, sql: """
                SELECT delivery.event_id, delivery.notification_id, delivery.platform,
                    delivery.registration_revision, registration.environment, registration.topic,
                    notice.skill, notice.final_level, notice.presentation_json
                FROM level_up_push_delivery delivery
                JOIN device_push_registration registration
                  ON registration.installation_id = delivery.installation_id
                 AND registration.platform = delivery.platform
                 AND registration.revision = delivery.registration_revision
                 AND registration.user_id = delivery.user_id
                JOIN workout_level_up_notice notice
                  ON notice.notification_id = delivery.notification_id
                 AND notice.event_id = delivery.event_id AND notice.user_id = delivery.user_id
                WHERE delivery.event_id = ? AND delivery.user_id = 'owner'
                ORDER BY notice.skill, delivery.platform
                """, arguments: [eventID])
            #expect(deliveries.count == 6)
            #expect(deliveries.map { $0["platform"] as String } == ["ios", "watchos", "ios", "watchos", "ios", "watchos"])
            #expect(deliveries.map { $0["topic"] as String } == [
                "uk.co.ollie.ironroad", "uk.co.ollie.ironroad.watch",
                "uk.co.ollie.ironroad", "uk.co.ollie.ironroad.watch",
                "uk.co.ollie.ironroad", "uk.co.ollie.ironroad.watch"])
            #expect(deliveries.map { $0["final_level"] as Int } == [9, 9, 2, 2, 4, 4])
            for delivery in deliveries {
                let skill = try #require(LevelUpSubject(rawValue: delivery["skill"]))
                let presentation = try JSONDecoder().decode(WorkoutOutcomePresentationPayload.self,
                    from: Data((delivery["presentation_json"] as String).utf8))
                #expect((delivery["event_id"] as String) == eventID)
                #expect((delivery["notification_id"] as String) == eventID + ".level." + skill.rawValue)
                #expect((delivery["registration_revision"] as Int) == 1)
                #expect((delivery["environment"] as String) == "sandbox")
                #expect(presentation.title == "Congratulations!")
                #expect(presentation.body == "Your \(skill.displayName) level is now \(delivery["final_level"] as Int).")
                #expect(presentation.iconToken == skill.iconToken)
            }
        }
    }

    @Test("Production dispatch through `any WorkoutScoreStore` reaches the SQLite pet path, not the protocol-extension fallback")
    func productionDispatchReachesSQLitePetPath() async throws {
        let database = try IronroadDatabase.inMemory()
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: "pet-dispatch-workout",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T10:45:00Z",
            exercises: [
                HevyExercise(
                    title: "Barbell Bench Press",
                    exerciseTemplateID: "bench-template",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                )
            ]
        )
        // `scoreStore:` is typed `SQLiteWorkoutScoreStore` here but received by
        // `ScoringWorkoutProcessor` through its `any WorkoutScoreStore` seam, the
        // same one production composition uses. A roll of 0 wins every pet the
        // gate offers, so a `skill_pet` row surviving this path (rather than
        // silently vanishing into the protocol extension's non-rolling default
        // `commit` overload) proves the dispatch reaches `SQLiteWorkoutScoreStore`'s
        // override rather than falling back to a discarded roll.
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0 }, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "pet-dispatch-workout")

        let chestPetExists = try await database.writer.read { db in
            try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS (SELECT 1 FROM skill_pet WHERE skill = ?)",
                arguments: [Skill.chest.rawValue]
            ) ?? false
        }
        #expect(chestPetExists)
    }

    @Test("Production dispatch through `any WorkoutScoreStore` reaches the SQLite session drop path")
    func productionDispatchWritesSessionDrop() async throws {
        let database = try IronroadDatabase.inMemory()
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: "drop-dispatch-workout",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T10:45:00Z",
            exercises: [
                HevyExercise(
                    title: "Barbell Bench Press",
                    exerciseTemplateID: "bench-template",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                )
            ]
        )
        // Same proof as the pet test above, for `it-drop-table`: a roll of 0
        // wins every entry of `SessionDropTable.default` that can still drop, so `session_drop`
        // rows surviving this path (rather than vanishing into the
        // protocol-extension fallback that writes nothing) prove dispatch
        // reaches `SQLiteWorkoutScoreStore`'s full production `commit`
        // overload (the one carrying `sessionDrops:` and `clueScrollRoll:`).
        // A roll of 0 also wins `it-quests`'s extra roll, so a `clue_scroll`
        // row surviving this path proves the same thing for that step.
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0 }, gearRoll: { _ in 0.999 }
        )

        try await processor.process(workoutID: "drop-dispatch-workout")

        let sessionDropItems = try await database.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT item_id FROM session_drop WHERE workout_id = ? ORDER BY item_id",
                arguments: ["drop-dispatch-workout"]
            )
        }
        // Every row wins at roll 0 but the Preservation Potion's, which stopped dropping.
        #expect(sessionDropItems == [
            "bonus_xp_potion", FragmentSets.all[0].itemID.rawValue,
            "lamp_greater", "lamp_lesser", "lamp_radiant", "lamp_standard"
        ])

        let clueScrollCount = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM clue_scroll WHERE source_ref = ?",
                arguments: ["drop-dispatch-workout"]
            ) ?? 0
        }
        #expect(clueScrollCount == 1)
    }

    @Test("A recovered duplicate retains one award, event identity, and Energy deadline")
    func testRecoveredDuplicateHasOneAwardAndOneEventIdentity() async throws {
        let database = try IronroadDatabase.inMemory()
        let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)
        let eventID = "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        let store = SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 },
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { eventID },
            pilotDropRoll: { 0.999 }
        )
        let workout = Self.singleSkillWorkout(id: "duplicate-workout", at: occurredAt)

        try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit)
        )
        let originalDeadline = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: "SELECT deadline_at FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workout.id]
            )
        }

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit)
            )
        }

        try await database.writer.read { db in
            let awardCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = ?",
                arguments: [workout.id]
            )
            let storedEventID = try String.fetchOne(
                db,
                sql: "SELECT event_id FROM game_event WHERE workout_id = ?",
                arguments: [workout.id]
            )
            let eventCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event WHERE workout_id = ?",
                arguments: [workout.id]
            )
            let deadline = try Double.fetchOne(
                db,
                sql: "SELECT deadline_at FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workout.id]
            )
            #expect(awardCount == 1)
            #expect(storedEventID == eventID)
            #expect(eventCount == 1)
            #expect(deadline == originalDeadline)
        }
    }

    @Test("A zero-XP workout still commits one duration-based Energy debit")
    func zeroXPWorkoutStillHasDebit() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = HevyWorkout(
            id: "restorative-mobility",
            title: "  Mobility  ",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T11:00:00Z",
            exercises: []
        )
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: [:]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        try await processor.process(workoutID: "restorative-mobility")

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.allSatisfy { $0.total == 0 })
        let page = try await SQLiteRecoveryEnergyWorkoutDebitStore(
            database: database
        ).debits(after: 0, limit: 50, for: .owner)
        let debit = try #require(page.debits.only)
        #expect(debit.workoutID == "restorative-mobility")
        #expect(debit.title == "Mobility")
        #expect(debit.cost == 20)
    }

    @Test("A debit insert failure rolls the complete score transaction back")
    func debitFailureRollsBackScoreTransaction() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER reject_recovery_energy_debit
                BEFORE INSERT ON recovery_energy_workout_debit
                BEGIN
                    SELECT RAISE(ABORT, 'injected debit failure');
                END
                """)
        }
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: "rollback-workout",
            title: "Rollback Push",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T11:00:00Z",
            exercises: [HevyExercise(
                title: "Barbell Bench Press",
                exerciseTemplateID: "bench-template",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
            )]
        )
        let scoreStore = SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner, pilotDropRoll: { 0.999 })
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: scoreStore,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        await #expect(throws: (any Error).self) {
            try await processor.process(workoutID: "rollback-workout")
        }

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.allSatisfy { $0.total == 0 })
        #expect(try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await scoreStore.bests(forExerciseIDs: ["bench-template"]).isEmpty)
        #expect(try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
            .debits(after: 0, limit: 50, for: .owner).debits.isEmpty)

        try await database.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_recovery_energy_debit")
        }
        try await processor.process(workoutID: "rollback-workout")
        #expect(try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
            .debits(after: 0, limit: 50, for: .owner).debits.count == 1)
    }

    private static func singleSkillWorkout(id: String, at occurredAt: Date) -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Chest Day",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Chest Day",
            startedAt: debit.startedAt,
            endedAt: occurredAt,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [.init(
                index: 0,
                title: "Bench Press",
                templateID: "bench",
                sets: [.init(
                    index: 0,
                    type: "normal",
                    weightKilograms: 100,
                    repetitions: 5,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: [.init(skill: .chest, xp: 100)],
                    isScored: true,
                    message: nil
                )]
            )],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }
}

private struct IntegrationTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let requested = Set(ids)
        return values.filter { requested.contains($0.key) }
    }
}

private extension Collection {
    var only: Element? { count == 1 ? first : nil }
}
