import Foundation
import GRDB
@testable import IronroadCore
@testable import IronroadPersistence
import IronroadServer
import Testing

@Suite("Multi-user scoping migration")
struct MultiUserScopingTests {
    /// Every table whose rows belong to one person. `exercise_template` is
    /// deliberately absent: it caches Hevy's global library and is shared.
    private static let scopedTables = [
        "ingest", "rolling_best", "xp_award", "xp_event",
        "workout_log", "workout_exercise", "workout_set", "workout_set_xp",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
        "equipment_drop",
        "workout_exercise_attribution", "session_drop_roll", "projection_run",
        "item_drink_operation", "item_drink_source"
    ]

    private func queue(upTo migration: String? = nil) throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
        }
        let queue = try DatabaseQueue(configuration: configuration)
        if let migration {
            try IronroadDatabase.migrator.migrate(queue, upTo: migration)
        } else {
            try IronroadDatabase.migrator.migrate(queue)
        }
        return queue
    }

    /// equipment_drop -> workout_log -> xp_award, so seed the whole chain.
    private func seedWorkout(_ db: Database, id: String, user: String? = nil) throws {
        let scoped = try db.columns(in: "workout_log").map(\.name).contains("user_id")
        if scoped, let user {
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES (?, 'earned', 0.0, ?)
                """, arguments: [id, user])
            try db.execute(sql: """
                INSERT INTO workout_log
                  (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'W', 0.0, 1.0, ?)
                """, arguments: [id, user])
        } else {
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at)
                VALUES (?, 'earned', 0.0)
                """, arguments: [id])
            try db.execute(sql: """
                INSERT INTO workout_log
                  (workout_id, kind, title, started_at, ended_at)
                VALUES (?, 'earned', 'W', 0.0, 1.0)
                """, arguments: [id])
        }
    }

    private func insertDrop(
        _ db: Database, user: String, itemID: String, workoutID: String,
        slot: String = "weapon", equipped: Bool = false
    ) throws {
        try db.execute(sql: """
            INSERT INTO equipment_drop
              (item_id, slot, source_workout_id, base_workout_xp, roll, chance,
               acquired_at, equipped_at, user_id)
            VALUES (?, ?, ?, 100.0, 0.1, 0.2, 0.0, ?, ?)
            """, arguments: [itemID, slot, workoutID, equipped ? 1.0 : nil, user])
    }

    private func insertBest(
        _ db: Database, user: String, exerciseID: String, peak: Double
    ) throws {
        try db.execute(sql: """
            INSERT INTO rolling_best
              (exercise_id, peak, reference_value, last_observation, user_id)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [exerciseID, peak, peak, peak, user])
    }

    // MARK: - Shape

    @Test("Every user-scoped table carries a user_id after v9")
    func scopedTablesGainTheColumn() throws {
        let db = try queue()
        try db.read { db in
            for table in Self.scopedTables {
                let columns = try db.columns(in: table).map(\.name)
                #expect(columns.contains("user_id"), "\(table) is missing user_id")
            }
        }
    }

    @Test("The shared exercise template cache is deliberately not scoped")
    func templateCacheStaysShared() throws {
        let db = try queue()
        try db.read { db in
            let columns = try db.columns(in: "exercise_template").map(\.name)
            #expect(!columns.contains("user_id"))
        }
    }

    @Test("user_id is never nullable, so a row can never be unowned")
    func userIDIsNotNull() throws {
        let db = try queue()
        try db.read { db in
            for table in Self.scopedTables {
                let column = try db.columns(in: table).first { $0.name == "user_id" }
                #expect(column?.isNotNull == true, "\(table).user_id is nullable")
            }
        }
    }

    // MARK: - Migrating a populated v8 database

    @Test("Existing rows are backfilled to the owner rather than left blank")
    func existingRowsBackfillToOwner() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            try seedWorkout(db, id: "w1")
            try db.execute(sql: """
                INSERT INTO rolling_best
                  (exercise_id, peak, reference_value, last_observation)
                VALUES ('bench', 100.0, 100.0, 100.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(db)

        try db.read { db in
            for table in ["workout_log", "rolling_best"] {
                let unowned = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM \(table) WHERE user_id <> ?",
                    arguments: [UserID.owner.rawValue]
                ) ?? -1
                #expect(unowned == 0, "\(table) has rows not owned by the owner")
            }
        }
    }

    @Test("The migration alters no existing value")
    func migrationPreservesData() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            try db.execute(sql: """
                INSERT INTO rolling_best
                  (exercise_id, peak, reference_value, last_observation)
                VALUES ('bench', 137.5, 130.25, 128.0)
                """)
        }
        try IronroadDatabase.migrator.migrate(db)

        let row = try db.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM rolling_best WHERE exercise_id = 'bench'")
        }
        #expect(row?["peak"] == 137.5)
        #expect(row?["reference_value"] == 130.25)
        #expect(row?["last_observation"] == 128.0)
    }

    @Test("A rebuilt table keeps every row it had")
    func rebuildLosesNoRows() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            for i in 0..<25 {
                try db.execute(sql: """
                    INSERT INTO rolling_best
                      (exercise_id, peak, reference_value, last_observation)
                    VALUES (?, ?, ?, ?)
                    """, arguments: ["ex\(i)", Double(i), Double(i), Double(i)])
            }
        }
        try IronroadDatabase.migrator.migrate(db)
        let count = try db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rolling_best") ?? -1
        }
        #expect(count == 25)
    }

    @Test("The equipment rebuild preserves every row and every column value")
    func equipmentRebuildPreservesData() throws {
        let db = try queue(upTo: "v8-equipment-drops")
        try db.write { db in
            for i in 0..<12 {
                try seedWorkout(db, id: "w\(i)")
                try db.execute(sql: """
                    INSERT INTO equipment_drop
                      (item_id, slot, source_workout_id, base_workout_xp, roll,
                       chance, acquired_at, equipped_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        "item\(i)", "slot\(i)", "w\(i)",
                        Double(i + 1), 0.25, 0.5, Double(i), i == 3 ? 99.0 : nil
                    ])
            }
        }
        try IronroadDatabase.migrator.migrate(db)

        try db.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? -1
            #expect(count == 12, "the rebuild lost rows")

            let row = try Row.fetchOne(
                db, sql: "SELECT * FROM equipment_drop WHERE item_id = 'item3'"
            )
            #expect(row?["base_workout_xp"] == 4.0)
            #expect(row?["roll"] == 0.25)
            #expect(row?["chance"] == 0.5)
            #expect(row?["acquired_at"] == 3.0)
            #expect(row?["equipped_at"] == 99.0, "the equipped item was not preserved")
            #expect(row?["source_workout_id"] == "w3")
            #expect(row?["user_id"] == UserID.owner.rawValue)

            // The foreign key onto workout_log must survive the rebuild.
            let violations = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM equipment_drop d
                LEFT JOIN workout_log w ON w.workout_id = d.source_workout_id
                WHERE w.workout_id IS NULL
                """) ?? -1
            #expect(violations == 0)
        }
    }

    // MARK: - The two tables that genuinely break with a second user

    @Test("Two users can each hold the same catalogue item")
    func equipmentIsNoLongerGloballyUnique() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "second")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
            try insertDrop(db, user: "second", itemID: "ironbound_barbell", workoutID: "w2")
        }
        let count = try db.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? -1
        }
        #expect(count == 2)
    }

    @Test("A user can now hold the same catalogue item more than once, from different workouts")
    func equipmentCanRepeatFromDifferentWorkouts() throws {
        // `it-repeat-drops` Task 2's `v43-repeat-equipment-drops` migration widened
        // the primary key from (user_id, item_id) to (user_id, source_workout_id,
        // item_id): "one ever" is now "one per find". This replaces the old
        // "cannot hold the same item twice" expectation below with its opposite.
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "owner")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w2")
        }
        let count = try db.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM equipment_drop WHERE user_id = 'owner' AND item_id = 'ironbound_barbell'"
            ) ?? -1
        }
        #expect(count == 2)
    }

    @Test("The same workout still cannot drop the same item twice")
    func equipmentStaysUniquePerWorkout() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
            }
        }
    }

    @Test("Two users can each be equipped in the same slot")
    func equippedSlotUniquenessIsPerUser() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "second")
            try insertDrop(db, user: "owner", itemID: "a", workoutID: "w1", equipped: true)
            try insertDrop(db, user: "second", itemID: "b", workoutID: "w2", equipped: true)
        }
        let equipped = try db.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM equipment_drop WHERE equipped_at IS NOT NULL"
            ) ?? -1
        }
        #expect(equipped == 2)
    }

    @Test("One user still cannot equip two items in the same slot")
    func equippedSlotStaysUniqueWithinAUser() throws {
        let db = try queue()
        try db.write { db in
            try seedWorkout(db, id: "w1", user: "owner")
            try seedWorkout(db, id: "w2", user: "owner")
            try insertDrop(db, user: "owner", itemID: "a", workoutID: "w1", equipped: true)
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertDrop(db, user: "owner", itemID: "b", workoutID: "w2", equipped: true)
            }
        }
    }

    @Test("Two users can each hold a rolling best for the same exercise")
    func rollingBestIsNoLongerGloballyUnique() throws {
        let db = try queue()
        try db.write { db in
            try insertBest(db, user: "owner", exerciseID: "bench", peak: 100)
            try insertBest(db, user: "second", exerciseID: "bench", peak: 60)
        }
        let peaks = try db.read { db in
            try Double.fetchAll(db, sql: "SELECT peak FROM rolling_best ORDER BY user_id")
        }
        #expect(peaks == [100, 60])
    }

    @Test("One user still cannot hold two bests for the same exercise")
    func rollingBestStaysUniqueWithinAUser() throws {
        let db = try queue()
        try db.write { db in
            try insertBest(db, user: "owner", exerciseID: "bench", peak: 100)
        }
        #expect(throws: (any Error).self) {
            try db.write { db in
                try insertBest(db, user: "owner", exerciseID: "bench", peak: 110)
            }
        }
    }

    // MARK: - Awards

    @Test("Two users can each hold an award for the same skill")
    func xpEventUniquenessIsPerUser() throws {
        let db = try queue()
        try db.read { db in
            let sql = try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE name = 'idx_xp_event_unique'"
            ) ?? ""
            #expect(sql.contains("user_id"), "the award uniqueness index is not user-scoped")
        }
    }

    // MARK: - The five notification stores (HANDOVER.md, "Multi-user seams")

    @Test("The game event store does not leak another user's workout outcomes")
    func gameEventStoreIsScopedOnRead() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        let ownerEventID = "evt_a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0"
        let secondEventID = "evt_b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0"

        // Each user's workout is scored and finalized before the next
        // begins: the Energy debit cursor `apply` checks is a single global
        // sequence (a pre-existing, narrower gap outside this seam's five
        // stores), so interleaving two users' pending claims would collide
        // on it. Completing one user's flow before the next starts keeps
        // this test about the five stores' own scoping.
        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: "scope-owner", eventID: ownerEventID, user: .owner
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database, workoutID: "scope-owner",
            finalizedAt: Date(timeIntervalSince1970: 20_000), user: .owner
        )
        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: "scope-second", eventID: secondEventID, user: second
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database, workoutID: "scope-second",
            finalizedAt: Date(timeIntervalSince1970: 20_000), user: second
        )

        let store = SQLiteGameEventStore(database: database)
        let ownerPage = try await store.unseen(limit: 20, for: .owner)
        #expect(ownerPage.outcomes.map(\.id) == [ownerEventID],
            "owner's unseen list must not include another user's event")
        #expect(
            try await store.outcome(eventID: secondEventID, for: .owner) == nil,
            "owner must not read another user's outcome by ID"
        )
        #expect(
            try await store.outcome(eventID: ownerEventID, for: second) == nil,
            "second must not read owner's outcome by ID"
        )
        #expect(
            try await store.markSeen(
                eventID: secondEventID,
                at: Date(timeIntervalSince1970: 200),
                for: .owner
            ) == nil,
            "owner must not be able to acknowledge another user's outcome"
        )
    }

    @Test("Notification preferences are scoped by user")
    func notificationPreferencesAreScopedByUser() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO notification_preference (
                        user_id, singleton_id, schema_version,
                        workout_summaries, level_ups, loot_ready,
                        zero_xp_diagnostics, decay_warnings, bonus_events,
                        revision, updated_at
                    ) VALUES (?, 1, 1, 0, 0, 0, 0, 0, 0, 1, 0)
                    """,
                arguments: [second.rawValue]
            )
        }

        let store = SQLiteNotificationPreferenceStore(database: database)
        let ownerBefore = try await store.current(for: .owner)
        let secondBefore = try await store.current(for: second)
        #expect(ownerBefore.preferences.workoutSummaries == true, "owner keeps the migration's defaults")
        #expect(secondBefore.preferences.workoutSummaries == false, "second's seeded row was not read")

        guard case .updated = try await store.replace(
            .defaults, expectedRevision: secondBefore.revision,
            at: Date(timeIntervalSince1970: 1), for: second
        ) else {
            Issue.record("second's replacement did not apply")
            return
        }
        let ownerAfter = try await store.current(for: .owner)
        #expect(ownerAfter.revision == ownerBefore.revision,
            "second's write must not change owner's preferences")
    }

    @Test("Device push registrations are scoped by user")
    func devicePushRegistrationsAreScopedByUser() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let installationID = "cccccccc-cccc-cccc-cccc-cccccccccccc"
        let token = try PushToken(hexadecimal: "0a0b0c0d")

        guard case .updated(let created) = try await store.register(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 0),
            for: .owner
        ) else {
            Issue.record("Owner's registration was not created")
            return
        }
        #expect(created.enabled)

        // second asserts the same installation ID (which belongs to owner);
        // scoped by user, it must not be found, let alone disabled.
        let result = try await store.disable(
            installationID: installationID,
            platform: .ios,
            token: token,
            expectedRevision: 1,
            at: Date(timeIntervalSince1970: 1),
            for: second
        )
        #expect(result == .notFound, "second must not be able to disable owner's registration")
        #expect(try await store.status(installationID: installationID, platform: .ios, for: second) == nil,
            "second must not be able to read owner's registration")

        let stillEnabled = try await database.writer.read { db in
            try readPushRegistration(installationID: installationID, platform: .ios, for: .owner, from: db)
        }
        #expect(stillEnabled?.enabled == true, "owner's registration must be untouched by second's attempt")
    }

    @Test("A finalized workout only creates push deliveries for its own user's devices")
    func pushDeliveryCreationIsScopedByUser() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        let registrations = SQLiteDevicePushRegistrationStore(database: database)
        guard case .updated = try await registrations.register(
            installationID: "dddddddd-dddd-dddd-dddd-dddddddddddd",
            platform: .ios, environment: .sandbox,
            token: try PushToken(hexadecimal: "01010101"),
            expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 0), for: .owner
        ) else {
            Issue.record("Owner's device was not registered")
            return
        }
        guard case .updated = try await registrations.register(
            installationID: "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee",
            platform: .ios, environment: .sandbox,
            token: try PushToken(hexadecimal: "02020202"),
            expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 0), for: second
        ) else {
            Issue.record("Second's device was not registered")
            return
        }

        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: "push-scope-owner",
            eventID: "evt_e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0", user: .owner
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database, workoutID: "push-scope-owner",
            finalizedAt: Date(timeIntervalSince1970: 20_000),
            deliveryCreationEnabled: true, user: .owner
        )

        let stored = try await database.writer.read { db in
            (
                installations: try String.fetchAll(db, sql: "SELECT installation_id FROM level_up_push_delivery"),
                deliveryOwners: try String.fetchAll(db, sql: "SELECT user_id FROM level_up_push_delivery"),
                skills: try String.fetchAll(db, sql: "SELECT skill FROM workout_level_up_notice"),
                noticeOwners: try String.fetchAll(db, sql: "SELECT user_id FROM workout_level_up_notice"),
                aggregates: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery"),
                registrations: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM device_push_registration WHERE enabled = 1")
            )
        }
        #expect(stored.installations == ["dddddddd-dddd-dddd-dddd-dddddddddddd"],
            "a skill notification about owner's workout must not reach second's device")
        #expect(stored.deliveryOwners == ["owner"])
        #expect(stored.skills == ["chest"] && stored.noticeOwners == ["owner"])
        #expect(stored.aggregates == 0 && stored.registrations == 2)
        let claims = try await SQLiteProgressionNotificationOutbox(database: database)
            .claimDue(at: Date(timeIntervalSince1970: 20_000), limit: 20, leaseTTL: 30)
        #expect(claims.count == 1)
        let claim = try #require(claims.first)
        #expect(claim.installationID == "dddddddd-dddd-dddd-dddd-dddddddddddd")
        #expect(claim.eventID == "evt_e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0")
        #expect(claim.levelUpNotification?.subject == .skill(.chest))
        #expect(claim.levelUpNotification?.finalLevel == 2)
    }

    @Test("Finalizing a workout computes level progression from only that user's XP")
    func finalizerComputesLevelsFromOnlyItsOwnUser() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")

        // Give 'second' a very large chest XP total through their own,
        // separately finalized workout.
        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: "second-big", eventID: "evt_c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0",
            xpBySkill: [.chest: 50_000], user: second
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database, workoutID: "second-big",
            finalizedAt: Date(timeIntervalSince1970: 20_000), user: second
        )

        // owner does a small chest workout of their own.
        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: "owner-small", eventID: "evt_d0d0d0d0d0d0d0d0d0d0d0d0d0d0d0d0",
            xpBySkill: [.chest: 100], user: .owner
        )
        let ownerOutcome = try await NotificationPersistenceTestSupport.finalize(
            database: database, workoutID: "owner-small",
            finalizedAt: Date(timeIntervalSince1970: 20_001), user: .owner
        )

        let chestAward = try #require(
            ownerOutcome.skillAwards.first { $0.skill == .chest }
        )
        #expect(chestAward.totalXPBefore == 0,
            "another user's XP leaked into this user's level computation")
    }

    @Test("The scored workout's history rows carry the committing user, not the column default")
    func workoutHistoryRowsCarryTheCommittingUser() async throws {
        // The workout trace (workout_log, workout_exercise, workout_set,
        // workout_set_xp) is what the journey read-model sums per account.
        // Before this was fixed the writer omitted user_id and every row fell
        // to the v9 column default, so a second account's sessions would
        // have credited the owner's Move Points.
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("someone-else")
        try await seedEnergyTestNotificationPreferences(database, user: other)
        let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)
        let attributions = [WorkoutXPAttributionPayload(skill: .chest, xp: 1_500)]
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: "other-w1", startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt, title: "Workout", cost: 10, formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: "other-w1", title: "Workout", startedAt: debit.startedAt, endedAt: occurredAt,
            attributions: attributions,
            exercises: [.init(
                index: 0, title: "Bench Press", templateID: "fixture",
                sets: [.init(
                    index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil,
                    attributions: attributions, isScored: true, message: nil
                )]
            )],
            detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit
        )
        try await SQLiteWorkoutScoreStore(
            database: database, now: { occurredAt }, user: other, eventIDGenerator: { "evt_a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1" },
            pilotDropRoll: { 0.999 }
        ).commit(
            workoutID: "other-w1", xpBySkill: [.chest: 1_500], kind: .earned,
            occurredAt: occurredAt, rollingBests: [:], workout: workout, recoveryEnergyDebit: debit
        )

        let counts = try await database.writer.read { db -> [String: (own: Int, leaked: Int)] in
            var result: [String: (own: Int, leaked: Int)] = [:]
            for table in ["workout_log", "workout_exercise", "workout_set", "workout_set_xp"] {
                let own = try Int.fetchOne(
                    db, sql: "SELECT COUNT(*) FROM \(table) WHERE user_id = ?", arguments: [other.rawValue]
                ) ?? 0
                let leaked = try Int.fetchOne(
                    db, sql: "SELECT COUNT(*) FROM \(table) WHERE user_id <> ?", arguments: [other.rawValue]
                ) ?? 0
                result[table] = (own, leaked)
            }
            return result
        }
        for (table, count) in counts {
            #expect(count.own == 1, "\(table) did not record the committing user")
            #expect(count.leaked == 0, "\(table) fell to the column default")
        }
    }
}
