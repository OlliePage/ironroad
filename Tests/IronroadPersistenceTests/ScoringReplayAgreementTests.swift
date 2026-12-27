import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Scoring and replay agreement")
struct ScoringReplayAgreementTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Corrected Move Points can go negative while the played world stays and another spend returns 409")
    func correctedJourneyDebtPreservesWorldAndRefusesSpend() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoring = processor(database: database,
            workout: fixture(id: "spent-session", type: "weight_reps", weight: 80, setCount: 12),
            type: "weight_reps", version: .v1)
        try await scoring.process(workoutID: "spent-session")
        let journey = SQLiteJourneyStore(database: database)
        #expect(try await journey.state(for: .owner).balance == 5)
        guard case .spent = try await journey.spend(regionID: "lowlands", toLeg: 5, ordinal: 1, at: date, for: .owner) else {
            Issue.record("The original earned Move Points must fund the fixture journey")
            return
        }
        let played = try await playedJourneyRows(database)
        let originalReceipt = try await immutableScoringSnapshot(database)
        _ = try await processor(database: database,
            workout: fixture(id: "spent-session", type: "weight_reps", weight: 80, setCount: 7), type: "weight_reps")
            .reingest(workoutID: "spent-session", causeKey: "remove-duplicate-sets", at: date)
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "secret"),
            ledger: InMemoryIngestLedger(), processor: scoring, archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: SQLiteSkillXPStore(database: database), readAPIKey: "read", appWriteAPIKey: "write",
            journey: journey, now: { date })
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/journey", method: .get, headers: [.authorization: "read"]) { response in
                #expect(response.status == .ok)
                let state = try APIJSONCoding.decode(JourneyStatePayload.self, from: Data(response.body.readableBytesView))
                #expect(state.balance == -2 && state.position == 5 && state.spendable == 0)
            }
            try await client.execute(uri: "/journey/spend", method: .post,
                headers: [.authorization: "write", .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":6,"ordinal":2}"#)) { response in
                #expect(response.status == .conflict)
                #expect(String(decoding: response.body.readableBytesView, as: UTF8.self).contains("insufficient_move_points"))
            }
        }
        #expect(try await playedJourneyRows(database) == played)
        #expect(try await immutableScoringSnapshot(database) == originalReceipt)
    }

    private func playedJourneyRows(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["journey_spend", "journey_node_event", "journey_gather", "bag_item",
                "pile_item", "shop_transaction", "fight", "skill_pet", "clue_scroll", "equipment_drop"].map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
    }

    @Test("An anchored source edit preserves canonical interior decay checkpoints and played state")
    func anchoredEditPreservesCanonicalDecayAndWorld() async throws {
        let database = try IronroadDatabase.inMemory()
        let firstDate = date.addingTimeInterval(-60 * 86_400)
        let secondDate = date.addingTimeInterval(-10 * 86_400)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "dated-grant",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))], kind: .granted,
            occurredAt: firstDate.addingTimeInterval(-1), for: .owner)
        try await processor(database: database,
            workout: fixture(id: "decay-first", type: "weight_reps", weight: 80, at: firstDate),
            type: "weight_reps", version: .v1, committedAt: firstDate).process(workoutID: "decay-first")
        let decay = SQLiteSkillDecayStore(database: database, bodyMassResolver: { _, _, _ in 80 })
        for day in 40...50 {
            _ = try await decay.evaluate(at: firstDate.addingTimeInterval(Double(day) * 86_400), for: .owner)
        }
        try await processor(database: database,
            workout: fixture(id: "decay-second", type: "weight_reps", weight: 80, at: secondDate),
            type: "weight_reps", version: .v1, committedAt: secondDate).process(workoutID: "decay-second")
        _ = try await decay.evaluate(at: date, for: .owner)
        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY skill, CAST(evaluated_day AS INTEGER)")
        }
        #expect(!before.isEmpty)
        #expect(before.last?["occurred_at"] as Double? == secondDate.timeIntervalSince1970)
        let immutable = try await immutableScoringSnapshot(database)
        let world = try await rewardWorldRows(database)
        _ = try await processor(database: database,
            workout: fixture(id: "decay-second", type: "weight_reps", weight: 80, at: secondDate, reps: 1),
            type: "weight_reps").reingest(workoutID: "decay-second", causeKey: "decay-source-edit", at: date)
        for _ in 0..<2 {
            let rows = try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY skill, CAST(evaluated_day AS INTEGER)")
            }
            #expect(rows == before)
            #expect(try await immutableScoringSnapshot(database) == immutable)
            #expect(try await rewardWorldRows(database) == world)
            _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .replay(fromDate: secondDate, reason: .devReplay, now: date, for: .owner)
        }
    }

    @Test("Non-neutral Energy preserves real muscle memory and historical equipment through replay", arguments: [ScoringVersion.v1, .v2])
    func historicalModifierAndNonzeroBonusRoundTrip(version: ScoringVersion) async throws {
        let database = try IronroadDatabase.inMemory()
        let oldDate = date.addingTimeInterval(-60 * 86_400)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "held-peak",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))], kind: .granted,
            occurredAt: oldDate.addingTimeInterval(-1), for: .owner)
        // This fixture's base XP (~443) puts the Barbell's new curve chance around 0.0033;
        // a roll of 0.001 keeps it a clear equipment win regardless of the loot-table shape.
        try await processor(database: database,
            workout: fixture(id: "earned-weapon", type: "weight_reps", weight: 80, at: oldDate),
            type: "weight_reps", version: .v1, dropRoll: 0.001).process(workoutID: "earned-weapon")
        let equipment = SQLiteEquipmentStore(database: database)
        guard case .updated = try await equipment.update(slot: .weapon, itemID: .ironboundBarbell, copyID: nil, at: date, for: .owner) else {
            Issue.record("The real earlier workout must have earned the fixture weapon")
            return
        }
        let before = try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest })
        #expect(before.peakLevel == 50 && before.level < 50 && before.decayed > 0)
        try await processor(database: database,
            workout: fixture(id: "return-with-gear", type: "weight_reps", weight: 80),
            type: "weight_reps", version: version, policy: .energyEvidence, templateTitle: "Barbell bench press")
            .process(workoutID: "return-with-gear")
        let components = try await database.writer.read { db -> (Double, Double, Double, Double, String) in
            let base = try #require(try Row.fetchOne(db, sql: "SELECT base_xp_before_p, unmodified_base_xp FROM workout_base_award WHERE workout_id = 'return-with-gear'"))
            return (base["base_xp_before_p"], base["unmodified_base_xp"],
                try #require(try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id = 'return-with-gear' AND skill = 'chest'")),
                try #require(try Double.fetchOne(db, sql: "SELECT xp_bonus FROM muscle_memory_event WHERE workout_id = 'return-with-gear' AND skill = 'chest'")),
                try #require(try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'return-with-gear'")))
        }
        #expect(abs(components.0 - components.1 * 1.05) < 1e-6)
        #expect(abs(components.2 - components.0 * version.levelMultiplier(forLevel: before.level)) < 1e-6)
        let bonus = MuscleMemory.bonus(baseXP: components.0, total: before.total, peakLevel: before.peakLevel,
                                      rules: version.muscleMemory)
        #expect(bonus > 0 && abs(components.3 - bonus) < 1e-6)
        // The stored historical Energy decision is an explicit fixture input;
        // finalizer behavior is covered by the real apply/timeout suites.
        try await applyEnergy(database, workoutID: "return-with-gear", numerator: 3, denominator: 2)
        let recorded = try await snapshot(database)
        let effective = try #require(recorded.totals.first { $0.skill == .chest })
        #expect(abs(effective.total - before.total - 1.5 * (components.2 + components.3)) < 1e-6)
        _ = try await equipment.update(slot: .weapon, itemID: nil, copyID: nil, at: date, for: .owner)
        for _ in 0..<2 {
            _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
                .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
            expectSame(recorded, try await snapshot(database))
            let preserved = try await database.writer.read { db in
                (try Double.fetchOne(db, sql: "SELECT xp_bonus FROM muscle_memory_event WHERE workout_id = 'return-with-gear' AND skill = 'chest'"),
                 try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'return-with-gear'"))
            }
            #expect(preserved.0 == components.3 && preserved.1 == components.4)
        }
    }

    @Test("Real scoring stores luck before replay and edits reroll only unopened rewards")
    func realReplayUsesOriginalLuckAndPreservesOpenedRewards() async throws {
        let database = try IronroadDatabase.inMemory()
        let original = fixture(id: "loot-replay", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: original, type: "weight_reps", version: .v1, dropRoll: 0.04)
            .process(workoutID: "loot-replay")
        let first = try await database.writer.read { db in
            (try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'loot-replay' ORDER BY item_id"),
             try Double.fetchAll(db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = 'loot-replay' ORDER BY entry_index"))
        }
        #expect(first.0.contains("lamp_lesser"))
        #expect(first.1 == Array(repeating: 0.04, count: 9))
        let lower = fixture(id: "loot-replay", type: "weight_reps", weight: 80, reps: 1)
        let editor = processor(database: database, workout: lower, type: "weight_reps")
        _ = try await editor.reingest(workoutID: "loot-replay", causeKey: "lower-loot", at: date)
        let lowered = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'loot-replay' ORDER BY item_id")
        }
        #expect(!lowered.contains("lamp_lesser"))
        _ = try await processor(database: database, workout: original, type: "weight_reps")
            .reingest(workoutID: "loot-replay", causeKey: "restore-loot", at: date)
        let restored = try await database.writer.read { db in
            (try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'loot-replay' ORDER BY item_id"),
             try Double.fetchAll(db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = 'loot-replay' ORDER BY entry_index"))
        }
        #expect(restored.0 == first.0 && restored.1 == first.1)
        _ = try await SQLiteSessionDropStore(database: database).open(workoutID: "loot-replay", at: date, for: .owner)
        let opened = try await rewardWorldRows(database)
        _ = try await editor.reingest(workoutID: "loot-replay", causeKey: "opened-loot", at: date)
        #expect(try await rewardWorldRows(database) == opened)
    }

    private func rewardWorldRows(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["session_drop", "session_drop_roll", "bag_item", "clue_scroll", "skill_pet", "equipment_drop"].map {
                ($0, try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.description))
            })
        }
    }

    @Test("A failure after correction creation rolls source, projection and audit back before retry")
    func correctionAndRevisionRollbackTogether() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "atomic-edit", type: "weight_reps", weight: 80),
                            type: "weight_reps", version: .v1).process(workoutID: "atomic-edit")
        let before = try await allProjectionRows(database)
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER fail_revision_application BEFORE INSERT ON workout_revision_application BEGIN SELECT RAISE(ABORT, 'revision failpoint'); END")
        }
        let editor = processor(database: database, workout: fixture(id: "atomic-edit", type: "weight_reps", weight: 80, reps: 1), type: "weight_reps")
        await #expect(throws: DatabaseError.self) {
            try await editor.reingest(workoutID: "atomic-edit", causeKey: "atomic-edit-cause", at: date)
        }
        #expect(try await allProjectionRows(database) == before)
        try await database.writer.write { db in try db.execute(sql: "DROP TRIGGER fail_revision_application") }
        _ = try #require(try await editor.reingest(workoutID: "atomic-edit", causeKey: "atomic-edit-cause", at: date))
        let correction = try #require(try await SQLiteGameEventStore(database: database).unseen(limit: 20, for: .owner).items.first {
            if case .correction = $0 { return true }; return false
        })
        _ = try await SQLiteGameEventStore(database: database).markCorrectionSeen(eventID: correction.id, at: date, for: .owner)
        let committed = try await allProjectionRows(database)
        #expect(try await editor.reingest(workoutID: "atomic-edit", causeKey: "atomic-edit-cause", at: date) == nil)
        #expect(try await allProjectionRows(database) == committed)
    }

    private func allProjectionRows(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            let tables = ["xp_award", "workout_log", "workout_exercise", "workout_set", "workout_set_xp", "workout_exercise_attribution",
                          "workout_scoring_input", "workout_base_award", "xp_event", "muscle_memory_event", "rolling_best", "skill_decay_event",
                          "projection_run", "workout_revision_application", "correction_event", "correction_push_delivery", "game_event",
                          "game_event_skill_award", "game_event_progression", "game_event_presentation", "event_receipt", "push_delivery",
                          "recovery_energy_xp_outcome", "session_drop", "session_drop_roll", "bag_item", "skill_pet", "clue_scroll", "journey_spend"]
            return try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid").map(\.description))
            })
        }
    }

    @Test("A source edit writes one stable correction and leaves its original receipt frozen")
    func sourceEditCreatesOneStableCorrection() async throws {
        let database = try IronroadDatabase.inMemory()
        let original = fixture(id: "corrected", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: original, type: "weight_reps", version: .v1).process(workoutID: "corrected")
        let immutable = try await immutableScoringSnapshot(database)
        let editor = processor(database: database,
            workout: fixture(id: "corrected", type: "weight_reps", weight: 80, reps: 1), type: "weight_reps")
        let run = try #require(try await editor.reingest(workoutID: "corrected", causeKey: "edit-corrected-1", at: date))
        #expect(!run.levelsChanged.isEmpty)
        let first = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM correction_event ORDER BY event_id")
        }
        #expect(first.count == 1)
        #expect(first.first?["cause"] as String? == "hevy_edit")
        #expect(first.first?["cause_key"] as String? == "edit-corrected-1")
        #expect(try await editor.reingest(workoutID: "corrected", causeKey: "edit-corrected-1", at: date) == nil)
        #expect(try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM correction_event ORDER BY event_id")
        } == first)
        #expect(try await immutableScoringSnapshot(database) == immutable)
    }

    @Test("An edit that grows a workout's muscle-memory bonus still leaves its frozen outcome and the inbox readable")
    func editAfterMuscleMemoryBonusLeavesOutcomeAndInboxReadable() async throws {
        let database = try IronroadDatabase.inMemory()
        let oldDate = date.addingTimeInterval(-60 * 86_400)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "held-peak",
            xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))], kind: .granted,
            occurredAt: oldDate.addingTimeInterval(-1), for: .owner)
        try await processor(database: database,
            workout: fixture(id: "earned-weapon", type: "weight_reps", weight: 80, at: oldDate),
            type: "weight_reps", version: .v1).process(workoutID: "earned-weapon")
        let before = try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest })
        #expect(before.peakLevel == 50 && before.level < 50 && before.decayed > 0)

        // Immediate (neutral) finalization, same as every other immediate
        // outcome test: this workout's terminal receipt is readable the
        // instant it scores.
        try await processor(database: database,
            workout: fixture(id: "return-boosted", type: "weight_reps", weight: 80, setCount: 1),
            type: "weight_reps").process(workoutID: "return-boosted")
        let original = try await storedOutcome(database, workoutID: "return-boosted")
        let originalChest = try #require(original.skillAwards.first { $0.skill == .chest })
        #expect(originalChest.muscleMemoryBonusXP > 0)

        // A Hevy edit that adds sets replays this same workout's own
        // `xp_event`/`muscle_memory_event` rows (it is the most recent
        // workout, never frozen), so the log now disagrees with the
        // already-priced, frozen `xp_awarded` on its terminal receipt.
        _ = try await processor(database: database,
            workout: fixture(id: "return-boosted", type: "weight_reps", weight: 80, setCount: 3),
            type: "weight_reps").reingest(workoutID: "return-boosted", causeKey: "add-sets", at: date)
        let reworkedBonus = try #require(try await database.writer.read { db in
            try Double.fetchOne(db, sql: """
                SELECT xp_bonus FROM muscle_memory_event WHERE workout_id = 'return-boosted' AND skill = 'chest'
                """)
        })
        #expect(reworkedBonus > originalChest.muscleMemoryBonusXP)

        // The terminal receipt itself must stay exactly as it was finalized
        // ("leaves its original receipt frozen"), and reading it again, and
        // reading the inbox page that reads through the same path, must not
        // throw even though the mutable log has since moved past what the
        // frozen `xp_awarded` allows.
        let reread = try await storedOutcome(database, workoutID: "return-boosted")
        #expect(reread == original)
        let unseen = try await SQLiteGameEventStore(database: database).unseen(limit: 20, for: .owner)
        #expect(!unseen.items.isEmpty)
    }

    @Test("A stale edit refetches after another processor commits a raw replacement", arguments: [false, true])
    func concurrentReingestRefetchesInsteadOfOverwriting(repsOnly: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let original = fixture(id: "race", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: original, type: "weight_reps").process(workoutID: "race")
        let newer = fixture(id: "race", type: "weight_reps", weight: repsOnly ? 80 : 200, reps: repsOnly ? 12 : 8)
        let source = PausedRevisionSource(first: fixture(id: "race", type: "weight_reps", weight: repsOnly ? 80 : 150,
                                                        reps: repsOnly ? 10 : 8), latest: newer)
        let slow = processor(database: database, workout: original, type: "weight_reps", fetchWorkout: { _ in await source.fetch() })
        let operation = Task { try await slow.reingest(workoutID: "race", causeKey: "slow-source", at: date) }
        await source.waitUntilPaused()
        _ = try await processor(database: database, workout: newer, type: "weight_reps")
            .reingest(workoutID: "race", causeKey: "newer-source", at: date)
        await source.resume()
        _ = try await operation.value
        let stored = try await database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT weight_kg FROM workout_set WHERE workout_id = 'race'"),
             try Double.fetchOne(db, sql: "SELECT repetitions FROM workout_set WHERE workout_id = 'race'"))
        }
        #expect(stored.0 == (repsOnly ? 80 : 200) && stored.1 == (repsOnly ? 12 : 8))
        #expect(await source.count == 2)
    }

    @Test("The composed reconciliation service applies durable edits and deletions, ignoring unscored rows", arguments: [0, 1, 2])
    func composedReconciliationAppliesDurableRevisions(mode: Int) async throws {
        let retryAfterFailure = mode == 1
        let database = try IronroadDatabase.inMemory()
        let original = fixture(id: "edited", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: original, type: "weight_reps", version: .v1).process(workoutID: "edited")
        let updated = fixture(id: "edited", type: "weight_reps", weight: 200)
        let feedWorkout = HevyWorkout(id: updated.id, title: updated.title, startTime: updated.startTime,
            endTime: updated.endTime, updatedAt: ISO8601DateFormatter().string(from: date.addingTimeInterval(1)),
            exercises: updated.exercises)
        let source = FailOnceRevisionSource(workout: updated, failFirst: retryAfterFailure)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            projectionBodyMassResolver: { _, _, _ in 80 }, refreshExerciseTemplates: {
                [HevyExerciseTemplate(id: "exercise", title: "Exercise", type: "weight_reps", primaryMuscleGroup: .chest)]
            })
        let settings = ServerSettings(webhookSecret: "test", webhookPath: "/webhook", readAPIKey: "read", appWriteAPIKey: "write",
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(60), energyXPDeadlinePolicy: .default,
            archiveDirectory: FileManager.default.temporaryDirectory, workoutReconciliationInterval: .seconds(60),
            activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in try await source.fetch() }, currentUser: SingleOwnerUserResolver(),
            fetchWorkoutEvents: { _, page, _ in
                if retryAfterFailure { throw RevisionFixtureFailure.unavailable }
                return HevyPage(page: page, pageCount: page, items: mode == 2 ? [.updated(feedWorkout)] : [])
            },
            now: { date.addingTimeInterval(10) }, logger: .init(label: "test.reconciliation"))
        let service = try #require(composition.services.compactMap { $0 as? WorkoutReconciliationService }.first)
        let reconciliation = SQLiteReconciliationStore(database: database)
        var revisions = [WorkoutRevision(workoutID: "never-imported", kind: .unscored, hevyUpdatedAt: date, scoredAt: nil)]
        if mode != 2 { revisions.append(.init(workoutID: "edited", kind: .edited, hevyUpdatedAt: date.addingTimeInterval(1), scoredAt: date)) }
        try await reconciliation.record(revisions, observedAt: date.addingTimeInterval(2), for: .owner)
        try await reconciliation.advanceCursor(to: date.addingTimeInterval(5), lastPassAt: date.addingTimeInterval(5), for: .owner)
        await service.runOnePass()
        if retryAfterFailure {
            #expect(try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT weight_kg FROM workout_set WHERE workout_id = 'edited'")
            } == 80)
            #expect(try await database.writer.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_revision_application")
            } == 0)
            await service.runOnePass()
        }
        #expect(try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT weight_kg FROM workout_set WHERE workout_id = 'edited'")
        } == 200)
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_revision_application")
        } == 1)
        let once = try await snapshot(database)
        await service.runOnePass()
        expectSame(once, try await snapshot(database))
        #expect(await source.count == (retryAfterFailure ? 2 : 1))
        try await reconciliation.record([
            .init(workoutID: "edited", kind: .deleted, hevyUpdatedAt: date.addingTimeInterval(3), scoredAt: date)
        ], observedAt: date.addingTimeInterval(4), for: .owner)
        await service.runOnePass()
        let rows = try await database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT deleted_at FROM workout_log WHERE workout_id = 'edited'"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'edited'"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = 'edited'"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_log WHERE workout_id = 'never-imported'"),
             try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'edited'"))
        }
        #expect(rows.0 != nil && rows.1 == 0 && rows.2 == 1 && rows.3 == 0 && rows.4 == 1)
    }

    @Test("Historical receipt keeps workout XP and the actual decayed current snapshot separate")
    func historicalReceiptMatchesCurrentStats() async throws {
        let database = try IronroadDatabase.inMemory()
        let oldDate = date.addingTimeInterval(-60 * 86_400)
        try await processor(database: database, workout: fixture(id: "old", type: "weight_reps", weight: 80, at: oldDate),
                            type: "weight_reps", version: .v1).process(workoutID: "old")
        let outcome = try await storedOutcome(database, workoutID: "old")
        let raw = 8.0 * 100 * pow(1 / (1 + 8.0 / 30), 2.5)
        let expectedCurrent = raw * pow(0.5, 39.0 / 28)
        let stats = try #require(outcome.progression?.skills.first { $0.skill == .chest })
        #expect(outcome.schemaVersion == 2 && outcome.presentation.contentVersion == 3)
        #expect(abs(outcome.totalXP - raw) < 1e-9)
        #expect(stats.totalXPBefore == 0)
        #expect(abs(stats.totalXPAfter - expectedCurrent) < 1e-9)
        #expect(stats.totalXPAfter != outcome.totalXP)
        #expect(outcome.progression?.asOf == date)
        let current = try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .chest })
        #expect(stats.totalXPAfter == current.total && stats.levelAfter == current.level)
        #expect(try APIJSONCoding.decode(WorkoutOutcomePayload.self, from: APIJSONCoding.encode(outcome)) == outcome)
    }

    @Test("A stronger older import can lower current levels and preserves collateral snapshots")
    func lateImportReceiptShowsSignedCollateralProgression() async throws {
        let database = try IronroadDatabase.inMemory()
        for index in 1...5 {
            let workout = fixture(id: "later-\(index)", type: "weight_reps", weight: 80,
                                  at: date.addingTimeInterval(Double(index - 6)))
            try await processor(database: database, workout: workout, type: "weight_reps", version: .v1,
                                muscle: .biceps).process(workoutID: "later-\(index)")
        }
        let before = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let oldReceipts = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event ORDER BY event_id")
        }
        try await processor(database: database,
            workout: fixture(id: "stronger-old", type: "weight_reps", weight: 400, at: date.addingTimeInterval(-10)),
            type: "weight_reps", version: .v1).process(workoutID: "stronger-old")
        let outcome = try await storedOutcome(database, workoutID: "stronger-old")
        let after = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(outcome.totalXP > 0)
        #expect(outcome.skillAwards.map(\.skill) == [.chest])
        #expect(outcome.totalLevelAfter < outcome.totalLevelBefore)
        let collateral = try #require(outcome.progression?.skills.first { $0.skill == .biceps })
        #expect(collateral.xpChange < 0 && collateral.levelChange < 0)
        #expect(outcome.totalLevelBefore == before.reduce(0) { $0 + $1.level })
        #expect(outcome.totalLevelAfter == after.reduce(0) { $0 + $1.level })
        for (progression, old) in zip(try #require(outcome.progression).skills, before) {
            #expect(progression.totalXPBefore == old.total)
        }
        #expect(try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event WHERE workout_id <> 'stronger-old' ORDER BY event_id")
        } == oldReceipts)
    }

    @Test("A workout's result says which fading skills it saved and which it left, as things stood when it ended")
    func whatAWorkoutSaved() async throws {
        let database = try IronroadDatabase.inMemory()
        let rested = date.addingTimeInterval(-40 * 86_400)
        _ = try await SQLiteDecaySpeedStore(database: database).choose(.normal, at: rested, for: .owner)
        for (id, muscle, day) in [("chest-day", HevyMuscleGroup.chest, -40.0), ("arm-day", .biceps, -39), ("yesterday", .quadriceps, -1), ("push", .chest, 0)] {
            try await processor(database: database, workout: fixture(id: id, type: "weight_reps", weight: 80, at: date.addingTimeInterval(day * 86_400), setCount: 5),
                                type: "weight_reps", muscle: muscle).process(workoutID: id)
        }
        let eventID = try await storedOutcome(database, workoutID: "push").id
        let digest = SQLiteDecayDigestStore(database: database, enabled: true, bodyMassResolver: { _, _, _ in 80 })

        let found = try #require(try await digest.saved(eventID: eventID, for: .owner))
        #expect(found.workoutTitle == "Replay fixture" && found.endedAt == date)
        // Quads were trained yesterday: neither saved nor fading.
        #expect(found.payload.saved.map(\.skill) == [.chest])
        #expect(found.payload.stillFading.map(\.skill) == [.biceps])
        let chest = try #require(found.payload.saved.first)
        #expect(chest.levelBefore < chest.bestLevel && chest.levelAfter >= chest.levelBefore)
        #expect(try #require(found.payload.stillFading.first).levelsLost > 0)

        // A later workout changes nothing about what this one saved.
        try await processor(database: database, workout: fixture(id: "later", type: "weight_reps", weight: 80, at: date.addingTimeInterval(86_400)),
                            type: "weight_reps", muscle: .biceps, committedAt: date.addingTimeInterval(86_400)).process(workoutID: "later")
        #expect(try await digest.saved(eventID: eventID, for: .owner) == found)
        #expect(try await digest.saved(eventID: eventID, for: UserID("somebody-else")) == nil)
        #expect(try await SQLiteDecayDigestStore(database: database).saved(eventID: eventID, for: .owner) == nil)
    }

    private func storedOutcome(_ database: IronroadDatabase, workoutID: String) async throws -> WorkoutOutcomePayload {
        try await database.writer.read { db in
            let id = try #require(try String.fetchOne(db, sql: "SELECT event_id FROM game_event WHERE user_id = 'owner' AND workout_id = ?", arguments: [workoutID]))
            return try #require(try readStoredWorkoutOutcome(eventID: id, for: .owner, from: db))
        }
    }

    @Test("The real v2 processor applies P at the prior level and a no-change replay preserves it")
    func ingestThenReplaySameVersionV2() async throws {
        let database = try IronroadDatabase.inMemory()
        let xp = SQLiteSkillXPStore(database: database)
        let grant = Double(LevelCurve.xp(forLevel: 50))
        try await xp.append(
            workoutID: "prior-lamp", xpBySkill: [.chest: grant], kind: .granted,
            occurredAt: date.addingTimeInterval(-1), for: .owner
        )
        let workout = fixture(id: "level-50", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps")
            .process(workoutID: "level-50")
        let before = try await snapshot(database)
        // First-session denominator is the set's own Epley estimate. This
        // expected amount does not call the shared scorer being verified.
        let unmodified = 8.0 * 250 * pow(1 / (1 + 8.0 / 30), 2.5) * sqrt(1 + 8.0 / 30)
        let expected = unmodified * (1 + 9 * pow(50.0 / 99, 2))
        #expect(abs((before.xp["level-50/chest/earned"] ?? -1) - expected) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        let after = try await snapshot(database)
        expectSame(before, after)
    }

    @Test("Bodyweight replay uses effective load while history retains Hevy's raw weight", arguments: [
        LoadCase(type: "reps_only", weight: nil, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: nil, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: 0, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: 20, effective: 100),
        LoadCase(type: "bodyweight_assisted", weight: 0, effective: 80),
        LoadCase(type: "bodyweight_assisted", weight: 20, effective: 60)
    ])
    func bodyweightReplayUsesResolvedLoad(_ input: LoadCase) async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "bodyweight", type: input.type, weight: input.weight)
        try await processor(database: database, workout: workout, type: input.type)
            .process(workoutID: "bodyweight")
        let before = try await snapshot(database)
        #expect(abs((before.bests["exercise"]?.peak ?? -1) - input.effective * (1 + 8.0 / 30)) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        let after = try await snapshot(database)
        expectSame(before, after)
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "bodyweight", for: .owner))
        #expect(detail.exercises[0].sets[0].weightKilograms == input.weight)
    }

    @Test("A timed hold replays to the same XP from its stored seconds")
    func timedHoldReplaysFromStoredSeconds() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "hold", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", muscle: .abdominals)
            .process(workoutID: "hold")
        let before = try await snapshot(database)
        #expect((before.xp["hold/core/earned"] ?? 0) > 0)
        let expectedPeak = 80.0 * (1.0 + 17.0 / 30.0)
        #expect(abs((before.bests["exercise"]?.peak ?? -1) - expectedPeak) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "hold", for: .owner))
        let set = try #require(detail.exercises.first?.sets.first)
        #expect(set.weightKilograms == nil)
        #expect(set.repetitions == nil)
        #expect(set.durationSeconds == 51)
        #expect(set.isScored)

        // Task-review finding: the guard that keeps a hold out of a v1/v2
        // ingest's stored input has no test that fails if it is deleted. Pin
        // the mirror image here — under v3 the `duration` exercise and its
        // core attribution ARE stored, so a v3 workout's replay input really
        // does carry the hold rather than reconstructing it from nothing.
        let (json, attributionCount) = try await database.writer.read { db in
            (try #require(try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'hold'")),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise_attribution WHERE workout_id = 'hold'") ?? 0)
        }
        let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8))
        #expect(input.exercises.count == 1)
        let exercise = try #require(input.exercises.first)
        #expect(exercise.exerciseType == "duration")
        #expect(exercise.sets.count == 1)
        #expect(exercise.sets.first?.effectiveLoadAtIngest == 80)
        #expect(attributionCount == 1)
        let attribution = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT skill, share FROM workout_exercise_attribution WHERE workout_id = 'hold'")
        }
        #expect(attribution?["skill"] as String? == "core")
        #expect(attribution?["share"] as Double? == 1)
    }

    @Test("A hold ingested under version 2 scores nothing and replays unchanged")
    func timedHoldUnderV2StaysUnscored() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "hold-v2", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", version: .v2, muscle: .abdominals)
            .process(workoutID: "hold-v2")
        let before = try await snapshot(database)
        #expect((before.xp["hold-v2/core/earned"] ?? 0) == 0)
        #expect(before.bests["exercise"] == nil)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "hold-v2", for: .owner))
        let set = try #require(detail.exercises.first?.sets.first)
        #expect(!set.isScored)
        #expect(set.message == IngestCopy.timedOrMeasuredNotScored.message)

        // Task-review finding: without the `.timed where ... == nil: return
        // nil` guard in `makeScoringInput`, a v2 ingest would still store the
        // `duration` exercise (and an attribution row for it) even though it
        // scores nothing — stored-state divergence on a stamped v2 workout,
        // which decision 5 forbids. Neither the XP/message assertions above
        // nor `expectSame` can see that: both stay green with the guard
        // deleted. Assert directly on the stored input and attribution rows.
        let (json, attributionCount) = try await database.writer.read { db in
            (try #require(try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'hold-v2'")),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise_attribution WHERE workout_id = 'hold-v2'") ?? 0)
        }
        let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8))
        #expect(input.exercises.isEmpty)
        #expect(attributionCount == 0)
    }

    @Test("A named rescore to v3 changes nothing until a re-ingest fetches the hold again")
    func rescoreThenReingestScoresTheDroppedHold() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "dropped", type: "duration", weight: nil, durationSeconds: 51)
        try await processor(database: database, workout: workout, type: "duration", version: .v2, muscle: .abdominals)
            .process(workoutID: "dropped")
        let ingested = try await snapshot(database)
        #expect((ingested.xp["dropped/core/earned"] ?? 0) == 0)

        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .rescore(toScoringVersion: 3, operationID: "timed-holds-v3", now: date, for: .owner)
        expectSame(ingested, try await snapshot(database))
        let stamp = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'dropped'")
        }
        #expect(stamp == 3)

        _ = try await processor(database: database, workout: workout, type: "duration", muscle: .abdominals)
            .reingest(workoutID: "dropped", causeKey: "hevy-edit-after-v3", at: date)
        let reingested = try await snapshot(database)
        #expect((reingested.xp["dropped/core/earned"] ?? 0) > 0)
        let expectedPeak = 80.0 * (1.0 + 17.0 / 30.0)
        #expect(abs((reingested.bests["exercise"]?.peak ?? -1) - expectedPeak) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(reingested, try await snapshot(database))
    }

    // MARK: - v8: custom templates

    private func replayEverything(_ database: IronroadDatabase) async throws {
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
    }

    private func rescore(_ database: IronroadDatabase, to version: Int) async throws {
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .rescore(toScoringVersion: version, operationID: "customs-v\(version)", now: date, for: .owner)
    }

    private func storedInput(
        _ database: IronroadDatabase, _ workoutID: String
    ) async throws -> (json: String, input: WorkoutScoringInput, attributionCount: Int) {
        let (json, count) = try await database.writer.read { db in
            (try #require(try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = ?", arguments: [workoutID])),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_exercise_attribution WHERE workout_id = ?", arguments: [workoutID]) ?? 0)
        }
        return (json, try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8)), count)
    }

    private func onlySet(_ database: IronroadDatabase, _ workoutID: String) async throws -> WorkoutSetPayload {
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: workoutID, for: .owner))
        return try #require(detail.exercises.first?.sets.first)
    }

    @Test("A custom template scored under v8 replays to the same XP from its stored input")
    func customTemplateReplaysUnderV8() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "custom", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v8, isCustom: true)
            .process(workoutID: "custom")
        let before = try await snapshot(database)
        #expect((before.xp["custom/chest/earned"] ?? 0) > 0)
        #expect(before.bests["exercise"] != nil)
        try await replayEverything(database)
        expectSame(before, try await snapshot(database))
        #expect(try await onlySet(database, "custom").isScored)

        // The stored input says whose template it was, so a replay never has
        // to ask a template cache that may have moved on.
        let stored = try await storedInput(database, "custom")
        #expect(stored.input.exercises.map(\.isCustomTemplate) == [true])
        #expect(stored.attributionCount == 1)
    }

    @Test("A custom template ingested under v7 scores nothing, stores nothing to score and replays unchanged")
    func customTemplateUnderV7StaysUnscored() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "custom-v7", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v7, isCustom: true)
            .process(workoutID: "custom-v7")
        let before = try await snapshot(database)
        #expect(before.xp.isEmpty)
        #expect(before.bests["exercise"] == nil)
        try await replayEverything(database)
        expectSame(before, try await snapshot(database))
        let set = try await onlySet(database, "custom-v7")
        #expect(!set.isScored)
        #expect(set.message == IngestCopy.customExerciseNotScored.message)
        // As for the timed holds above: only the stored rows can show that a
        // v7 workout is still stamped with exactly what v7 always stored.
        let stored = try await storedInput(database, "custom-v7")
        #expect(stored.input.exercises.isEmpty)
        #expect(stored.attributionCount == 0)
    }

    @Test("A built-in template's stored input is what it always was, custom flag and all", arguments: [ScoringVersion.v7, .v8])
    func builtInInputNeverMentionsTheFlag(_ version: ScoringVersion) async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "built-in", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps", version: version)
            .process(workoutID: "built-in")
        let stored = try await storedInput(database, "built-in")
        #expect(!stored.json.contains("isCustomTemplate"))
        #expect(stored.input.exercises.map(\.isCustomTemplate) == [nil])
        #expect(stored.attributionCount == 1)
    }

    @Test("Taking a v8 workout back to v7 drops its custom sets with v7's own reason, and v8 restores them")
    func rescoringDownDropsCustomsAndUpRestoresThem() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "custom", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v8, isCustom: true)
            .process(workoutID: "custom")
        let scored = try await snapshot(database)
        #expect((scored.xp["custom/chest/earned"] ?? 0) > 0)

        try await rescore(database, to: 7)
        let dropped = try await snapshot(database)
        #expect((dropped.xp["custom/chest/earned"] ?? 0) == 0)
        #expect(dropped.sets.isEmpty)
        #expect(dropped.bests["exercise"] == nil)
        let set = try await onlySet(database, "custom")
        #expect(!set.isScored)
        #expect(set.message == IngestCopy.customExerciseNotScored.message)

        try await rescore(database, to: 8)
        expectSame(scored, try await snapshot(database))
        let restored = try await onlySet(database, "custom")
        #expect(restored.isScored)
        #expect(restored.message == nil)
    }

    @Test("A named rescore to v8 adds no custom XP until a re-ingest reads the workout again")
    func rescoreThenReingestScoresTheSkippedCustom() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "custom", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v7, isCustom: true)
            .process(workoutID: "custom")
        let ingested = try await snapshot(database)
        try await rescore(database, to: 8)
        expectSame(ingested, try await snapshot(database))

        _ = try await processor(database: database, workout: workout, type: "weight_reps", isCustom: true)
            .reingest(workoutID: "custom", causeKey: "hevy-edit-after-v8", at: date)
        let reingested = try await snapshot(database)
        #expect((reingested.xp["custom/chest/earned"] ?? 0) > 0)
        try await replayEverything(database)
        expectSame(reingested, try await snapshot(database))
    }

    @Test("An unreviewed custom pays only its weighted sets, and neither a replay nor a rescore finds a load for the rest")
    func unreviewedCustomKeepsItsBareSetsUnscored() async throws {
        let database = try IronroadDatabase.inMemory()
        let formatter = ISO8601DateFormatter()
        let workout = HevyWorkout(
            id: "vest", title: "Vest", startTime: formatter.string(from: date.addingTimeInterval(-1_800)),
            endTime: formatter.string(from: date), exercises: [HevyExercise(
                title: "Mine", exerciseTemplateID: "exercise",
                sets: [HevySet(type: .normal, weightKg: 20, reps: 8), HevySet(type: .normal, reps: 8)])])
        try await processor(database: database, workout: workout, type: "bodyweight_weighted", version: .v8, isCustom: true)
            .process(workoutID: "vest")
        func sets() async throws -> [WorkoutSetPayload] {
            try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "vest", for: .owner)?.exercises.first).sets
        }
        // Three more sets the next day, none of them with a weight.
        try await processor(database: database, workout: fixture(id: "bare", type: "bodyweight_weighted", weight: nil,
                                                                 at: date.addingTimeInterval(86_400), setCount: 3),
                            type: "bodyweight_weighted", version: .v8, isCustom: true,
                            committedAt: date.addingTimeInterval(86_400)).process(workoutID: "bare")
        let before = try await snapshot(database), scored = try await sets()
        #expect((before.sets["vest/0/0/chest"] ?? 0) > 0)
        #expect(before.sets.count == 1)
        #expect(before.xp.keys.sorted() == ["vest/chest/earned"])
        #expect(scored.map(\.isScored) == [true, false])
        #expect(scored[1].message == IngestCopy.customExerciseNeedsWeight.message)

        try await replayEverything(database)
        expectSame(before, try await snapshot(database))
        #expect(try await sets() == scored)
        try await rescore(database, to: 7)
        #expect(try await snapshot(database).sets.isEmpty)
        try await rescore(database, to: 8)
        expectSame(before, try await snapshot(database))
        #expect(try await sets() == scored)
    }

    struct UnloadedCustom: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let type: String
        let muscle: HevyMuscleGroup
        var others: [HevyMuscleGroup] = []
        /// The first session's hold or repetitions, then the second's.
        var seconds: [Double]?
        var reps = 8.0
    }

    @Test("Mobility and home cardio the player adds to Hevy earn nothing, at ingest or on replay", arguments: [
        UnloadedCustom(testDescription: "Hamstring stretch", type: "duration", muscle: .hamstrings, seconds: [30, 30]),
        UnloadedCustom(testDescription: "Ankle circles", type: "reps_only", muscle: .calves, reps: 20),
        UnloadedCustom(testDescription: "Evening yoga", type: "duration", muscle: .fullBody, others: [.hamstrings], seconds: [300, 2_700]),
        UnloadedCustom(testDescription: "Home bike", type: "duration", muscle: .cardio, others: [.quadriceps], seconds: [60, 2_700])
    ])
    func unloadedCustomEarnsNothing(_ custom: UnloadedCustom) async throws {
        let database = try IronroadDatabase.inMemory()
        for night in 0..<2 {
            let id = "night-\(night)", endedAt = date.addingTimeInterval(Double(night - 1) * 86_400)
            try await processor(database: database, workout: fixture(id: id, type: custom.type, weight: nil, at: endedAt, reps: custom.reps,
                                                                    setCount: 3, durationSeconds: custom.seconds?[night]),
                                type: custom.type, version: .v8, muscle: custom.muscle, others: custom.others, isCustom: true)
                .process(workoutID: id)
        }
        let before = try await snapshot(database)
        #expect(before.xp.isEmpty)
        #expect(before.sets.isEmpty)
        try await replayEverything(database)
        expectSame(before, try await snapshot(database))
        let set = try await onlySet(database, "night-1")
        #expect(!set.isScored)
        #expect(set.message == IngestCopy.customExerciseNotReviewed.message)
        let stored = try await storedInput(database, "night-1")
        #expect(stored.input.exercises.isEmpty)
        #expect(stored.attributionCount == 0)
    }

    // MARK: - v8: the repetition cap

    /// A session of one hold at 80 kg of body weight, `day` days after `date`.
    private func hold(_ id: String, seconds: Double, day: Double) -> HevyWorkout {
        fixture(id: id, type: "duration", weight: nil, at: date.addingTimeInterval(day * 86_400), durationSeconds: seconds)
    }

    private func holdProcessor(_ database: IronroadDatabase, _ workout: HevyWorkout, _ version: ScoringVersion) -> ScoringWorkoutProcessor {
        processor(database: database, workout: workout, type: "duration", version: version, muscle: .abdominals)
    }

    @Test("A hold far past the best pays for 90 seconds of it under v8, and a full replay agrees", arguments: [
        (ScoringVersion.v7, 25_351.5), (.v8, 5_166.9)
    ])
    func cappedHoldReplaysAsIngested(_ version: ScoringVersion, _ jump: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        for (index, seconds) in [30.0, 300, 90].enumerated() {
            let workout = hold("hold-\(index)", seconds: seconds, day: Double(index) - 2)
            try await holdProcessor(database, workout, version).process(workoutID: workout.id!)
        }
        let before = try await snapshot(database)
        for (id, expected) in [("hold-0", 1_406.25), ("hold-1", jump), ("hold-2", 271.3)] {
            let paid = try await baseXP(database, id)
            #expect(abs(paid - expected) < 0.05, "\(id): \(paid)")
        }
        // The hold is still recorded in full: it is the best the third session
        // was measured against, and what the history shows.
        let expectedPeak = 80.0 * (1.0 + 100.0 / 30.0)
        #expect(abs((before.bests["exercise"]?.peak ?? -1) - expectedPeak) < 1e-9)
        #expect(try await onlySet(database, "hold-1").durationSeconds == 300)
        try await replayEverything(database)
        expectSame(before, try await snapshot(database))
    }

    @Test("A history of 7s and 8s replays each under its own stamp, and an edited 7 is still paid as a 7")
    func mixedVersionsKeepTheirStamps() async throws {
        let database = try IronroadDatabase.inMemory()
        for (id, seconds, day, version) in [("a", 30.0, -3.0, ScoringVersion.v7), ("b", 300, -2, .v7), ("c", 90, -1, .v8), ("d", 1_200, 0, .v8)] {
            try await holdProcessor(database, hold(id, seconds: seconds, day: day), version).process(workoutID: id)
        }
        func expectPaid(_ expected: [String: Double]) async throws {
            for (id, xp) in expected {
                let paid = try await baseXP(database, id)
                #expect(abs(paid - xp) < 0.05, "\(id): \(paid)")
            }
            let stamps = try await database.writer.read { db in
                try Int.fetchAll(db, sql: "SELECT scoring_version FROM workout_log ORDER BY workout_id")
            }
            #expect(stamps == [7, 7, 8, 8])
        }
        // 1,200 seconds against a best of 300 counts for the 300.
        try await expectPaid(["a": 1_406.25, "b": 25_351.5, "c": 271.3, "d": 1_331.4])
        let before = try await snapshot(database)
        try await replayEverything(database)
        expectSame(before, try await snapshot(database))

        // The server has moved to 8 by the time the second hold is corrected
        // to 240 seconds: it keeps its 7, and all 80 of its repetitions.
        let edited = hold("b", seconds: 240, day: -2)
        #expect(try await holdProcessor(database, edited, .v8).reingest(workoutID: "b", causeKey: "edit-b", at: date) != nil)
        try await expectPaid(["a": 1_406.25, "b": 18_656.0, "c": 412.0, "d": 1_487.6])
        let corrected = try await snapshot(database)
        try await replayEverything(database)
        expectSame(corrected, try await snapshot(database))
    }

    // MARK: - v8: neglect

    /// Ten sessions, one for each lifting skill but quads, each worth level 20.
    /// Under v1, which has no `P`, so the levels are easy to state.
    private func levelEverythingButQuads(_ database: IronroadDatabase) async throws {
        let muscles: [HevyMuscleGroup] = [.chest, .shoulders, .biceps, .triceps, .forearms,
                                          .hamstrings, .glutes, .calves, .abdominals, .lats]
        for (index, muscle) in muscles.enumerated() {
            let id = "past-\(muscle.rawValue)"
            let endedAt = date.addingTimeInterval(Double(index - 100) * 3_600)
            try await processor(database: database,
                                workout: fixture(id: id, type: "weight_reps", weight: 80, at: endedAt, setCount: 11),
                                type: "weight_reps", version: .v1, muscle: muscle).process(workoutID: id)
        }
        let levels = Dictionary(uniqueKeysWithValues: try await snapshot(database).totals.map { ($0.skill, $0.level) })
        #expect(Skill.lifting.filter { $0 != .quads }.allSatisfy { levels[$0] == 20 })
        #expect((levels[.quads] ?? 1) == 1)
    }

    /// (10 × 20 + 1) / 11 = 18.27…, ten below which is 8.27…: the first level
    /// back inside is 9, and quads start from nothing.
    private let average = 201.0 / 11
    private let line = Double(LevelCurve.xp(forLevel: 9))
    private func p(_ level: Double) -> Double { (1_089 + level * level) / 1_089 }

    /// What quads are credited for one session's base at this Energy: P(average)
    /// as far as the line, which credited XP reaches, and their own P(1) after it.
    private func credited(_ base: Double, atEnergy energy: Double) -> Double {
        let rate = p(average) * energy
        return base * rate <= line ? base * rate : line + (base - line / rate) * p(1) * energy
    }

    private func earnedQuads(_ database: IronroadDatabase) async throws -> Double {
        try #require(try await snapshot(database).totals.first { $0.skill == .quads }).earned
    }

    private func baseXP(_ database: IronroadDatabase, _ workoutID: String) async throws -> Double {
        try #require(try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT base_xp_before_p FROM workout_base_award WHERE workout_id = ?", arguments: [workoutID])
        })
    }

    /// One skill's session, so its XP over its base is the multiplier it took.
    private func multiplier(_ database: IronroadDatabase, _ workoutID: String) async throws -> Double {
        try await database.writer.read { db in
            let xp = try #require(try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = ? AND kind = 'earned'", arguments: [workoutID]))
            let base = try #require(try Double.fetchOne(db, sql: "SELECT base_xp_before_p FROM workout_base_award WHERE workout_id = ?", arguments: [workoutID]))
            return xp / base
        }
    }

    @Test("A neglected muscle's ingest and full replay agree, including the session that closes the gap part-way")
    func neglectReplaysAsIngested() async throws {
        let database = try IronroadDatabase.inMemory()
        try await levelEverythingButQuads(database)
        func ingest(_ id: String, _ muscle: HevyMuscleGroup, at endedAt: Date, sets: Int) async throws {
            try await processor(database: database,
                                workout: fixture(id: id, type: "weight_reps", weight: 80, at: endedAt, setCount: sets),
                                type: "weight_reps", version: .v8, muscle: muscle,
                                committedAt: date.addingTimeInterval(86_400)).process(workoutID: id)
        }

        try await ingest("over", .quadriceps, at: date, sets: 4)
        try await ingest("next", .quadriceps, at: date.addingTimeInterval(86_400), sets: 2)
        let before = try await snapshot(database)

        // Every set takes the session's one multiplier: P(average) up to the
        // line and quads' own P(1) for the rest of the base.
        let sets = (0..<4).compactMap { before.sets["over/0/\($0)/quads"] }
        #expect(sets.count == 4)
        #expect(sets.allSatisfy { abs($0 - sets[0]) < 1e-9 })
        let base = try await baseXP(database, "over")
        #expect(base * p(average) > line, "The session must cross the line")
        #expect(abs(sets.reduce(0, +) - (line + (base - line / p(average)) * p(1))) < 1e-6)
        // Back within ten levels, the next session pays its own rate.
        let level = Double(LevelCurve.level(forXP: Int(sets.reduce(0, +))))
        #expect(abs(try await multiplier(database, "next") - p(level)) < 1e-9)

        try await replayEverything(database)
        expectSame(before, try await snapshot(database))

        // A chest session that arrives late, dated before both, moves the
        // average they were graded at. The ingest's own replay and a full one
        // still agree.
        try await ingest("late", .chest, at: date.addingTimeInterval(-3_600), sets: 8)
        let moved = try await snapshot(database)
        #expect((moved.xp["over/quads/earned"] ?? 0) > (before.xp["over/quads/earned"] ?? 0))
        try await replayEverything(database)
        expectSame(moved, try await snapshot(database))
    }

    @Test("A session graded before its Energy is known closes the gap again when it is, with more or less of its base")
    func energyClosesTheGapAgain() async throws {
        let database = try IronroadDatabase.inMemory()
        try await levelEverythingButQuads(database)
        try await processor(database: database, workout: fixture(id: "over", type: "weight_reps", weight: 80, setCount: 4),
                            type: "weight_reps", version: .v8, legacyPending: true, muscle: .quadriceps).process(workoutID: "over")
        let base = try await baseXP(database, "over")
        // Pending: graded as at normal Energy, and nothing credited yet.
        #expect(abs((try await snapshot(database).xp["over/quads/earned"] ?? 0) - credited(base, atEnergy: 1)) < 1e-6)
        #expect(try await earnedQuads(database) == 0)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .finalizeExpired(at: date.addingTimeInterval(86_400), limit: 10)
        #expect(abs(try await earnedQuads(database) - credited(base, atEnergy: 1)) < 1e-6)

        for (numerator, denominator) in [(3, 4), (1, 4), (11, 10)] {
            try await applyEnergy(database, workoutID: "over", numerator: numerator, denominator: denominator)
            try await replayEverything(database)
            let expected = credited(base, atEnergy: Double(numerator) / Double(denominator))
            #expect(abs(try await earnedQuads(database) - expected) < 1e-6, "\(numerator)/\(denominator)")
        }
    }

    @Test("A phone's Energy check on that session closes the gap again too, and a replay agrees", arguments: [(7, 0.25), (100, 1.1)])
    func energyCheckClosesTheGapAgain(balance: Int, energy: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        try await levelEverythingButQuads(database)
        try await processor(database: database, workout: fixture(id: "over", type: "weight_reps", weight: 80, setCount: 4),
                            type: "weight_reps", version: .v8, policy: .energyEvidence, muscle: .quadriceps).process(workoutID: "over")
        let base = try await baseXP(database, "over")
        // Nothing was known about Energy, so it was scored as normal.
        #expect(abs(try await earnedQuads(database) - credited(base, atEnergy: 1)) < 1e-6)

        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { date })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first { $0.workoutID == "over" })
        let reading = RecoveryEnergyXPAttestationPayload(
            formulaVersion: 1, evidenceVersion: 1, workoutID: "over", challenge: challenge.challenge, preWorkoutBalance: balance,
            energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: date, evidenceStatus: .complete)
        try await database.writer.write { db in
            guard case .changed = try applyEnergyCheck(
                workoutID: "over", evidence: .init(balance: balance, source: .phoneAttestation, attestation: reading),
                at: date, for: .owner, in: db, bodyMassResolver: { _, _, _ in 80 }) else { Issue.record("The check changed nothing"); return }
        }
        #expect(abs(try await earnedQuads(database) - credited(base, atEnergy: energy)) < 1e-6)
        let checked = try await snapshot(database)
        try await replayEverything(database)
        expectSame(checked, try await snapshot(database))
    }

    /// Cardio keeps its own time when an edit moves its workout's end later, but
    /// it takes the workout's Energy, so its rows have to be rewritten as well.
    @Test("Energy known after a workout's end moved later still grades the run logged in it, as a full replay does",
          arguments: [ScoringVersion.v7, .v8], [false, true])
    func energyAfterALaterEndRegradesTheCardio(_ version: ScoringVersion, _ legacyPending: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), id = "f00dcafe-0000-4000-8000-000000000001"
        let run = HevyExerciseTemplate(id: "AC1BB830", title: "Running", type: "distance_duration",
                                       primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        // Ten lifting skills at 60, so quads' line is level 49, and quads 2,000 XP short of it.
        let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        let short = Double(LevelCurve.xp(forLevel: 49)) - 2_000
        for (index, skill) in Skill.lifting.enumerated() {
            let at = date.addingTimeInterval(Double(index - 400) * 3_600)
            _ = try await awards.record(
                DerivedAwardRequest(awardID: "past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                    xp: skill == .quads ? short : Double(LevelCurve.xp(forLevel: 60)), occurredAt: at, formulaVersion: 1),
                source: try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance")), receivedAt: at,
                scoringVersion: 1, for: .owner)
        }
        func processor(endedAt: Date, legacyPending: Bool = false) -> ScoringWorkoutProcessor {
            let formatter = ISO8601DateFormatter()
            let workout = HevyWorkout(
                id: id, title: "A run", startTime: formatter.string(from: date.addingTimeInterval(-5_400)),
                endTime: formatter.string(from: endedAt), exercises: [HevyExercise(title: "Running", exerciseTemplateID: "AC1BB830",
                    sets: [HevySet(type: .normal, distanceMeters: 10_000, durationSeconds: 3_300)])])
            return ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout }, templates: AgreementTemplates(values: ["AC1BB830": run]),
                scoreStore: legacyPending ? LegacyPendingEnergyScoreStore(database: database, committedAt: date) as any WorkoutScoreStore
                    : SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                        workoutXPFinalizationPolicy: .energyEvidence, now: { date }, user: .owner, pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
                dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
        }
        try await processor(endedAt: date, legacyPending: legacyPending).process(workoutID: id)
        // The player had stopped the timer half an hour early.
        #expect(try await processor(endedAt: date.addingTimeInterval(1_800))
            .reingest(workoutID: id, causeKey: "hevy-revision:1", at: date.addingTimeInterval(3_600)) != nil)

        let now = date.addingTimeInterval(7_200)
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first { $0.workoutID == id })
        let result = try await store.apply(RecoveryEnergyXPAttestationPayload(
            formulaVersion: 1, evidenceVersion: 1, workoutID: id, challenge: challenge.challenge, preWorkoutBalance: 7,
            energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: date, evidenceStatus: .complete), for: .owner)
        guard case .applied = result else { Issue.record("The reading was not used: \(result)"); return }
        let checked = try await earnedQuads(database) - short
        try await replayEverything(database)
        let full = try await earnedQuads(database) - short
        #expect(checked > 0 && abs(checked - full) < 1e-6, "stored \(checked), a full replay gives \(full)")
    }

    /// Which part is graded first can matter more than this where it lifts the
    /// average past a whole number, and with it the line the other part finds.
    @Test("Squats and a run in one workout close quads' gap in either order: never less than under v7, and here no further apart")
    func sessionPaysTheSameWhateverItsID() async throws {
        let squat = HevyExerciseTemplate(id: "D04AC939", title: "Squat (Barbell)", type: "weight_reps",
                                         primaryMuscleGroup: .quadriceps, secondaryMuscleGroups: [.glutes], isCustom: false)
        let run = HevyExerciseTemplate(id: "AC1BB830", title: "Running", type: "distance_duration",
                                       primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let formatter = ISO8601DateFormatter()
        /// What the two pay quads that stand 100 XP short of level 39, against
        /// ten other lifting skills at 50.
        func quads(_ id: String, _ version: ScoringVersion) async throws -> Double {
            let database = try IronroadDatabase.inMemory()
            let awards = SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            let short = Double(LevelCurve.xp(forLevel: 39)) - 100
            for (index, skill) in Skill.lifting.enumerated() {
                let at = date.addingTimeInterval(Double(index - 40) * 3_600)
                _ = try await awards.record(
                    DerivedAwardRequest(awardID: "derived-past-\(skill.rawValue)", source: "healthkit.workout.endurance", skill: skill,
                                        xp: skill == .quads ? short : Double(LevelCurve.xp(forLevel: 50)), occurredAt: at, formulaVersion: 1),
                    source: try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance")), receivedAt: at,
                    scoringVersion: 1, for: .owner)
            }
            let workout = HevyWorkout(
                id: id, title: "Legs and a run", startTime: formatter.string(from: date.addingTimeInterval(-3_600)),
                endTime: formatter.string(from: date), exercises: [
                    HevyExercise(title: "Squat (Barbell)", exerciseTemplateID: "D04AC939",
                                 sets: Array(repeating: HevySet(type: .normal, weightKg: 100, reps: 5), count: 5)),
                    HevyExercise(title: "Running", exerciseTemplateID: "AC1BB830",
                                 sets: [HevySet(type: .normal, distanceMeters: 5_000, durationSeconds: 1_500)])
                ])
            try await ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout }, templates: AgreementTemplates(values: ["D04AC939": squat, "AC1BB830": run]),
                scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                    workoutXPFinalizationPolicy: .immediateNeutral, now: { date }, user: .owner, pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
                dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }).process(workoutID: id)
            return try #require(try await snapshot(database).totals.first { $0.skill == .quads }).earned - short
        }
        // Both land at the same second, so their ids decide which is graded
        // first: a digit sorts before `activity-…`, an f after it.
        let ids = ["1c0c4c5e-0000-4000-8000-000000000001", "f00dcafe-0000-4000-8000-000000000001"]
        let v7 = [try await quads(ids[0], .v7), try await quads(ids[1], .v7)]
        let v8 = [try await quads(ids[0], .v8), try await quads(ids[1], .v8)]
        let gap7 = abs(v7[1] / v7[0] - 1), gap8 = abs(v8[1] / v8[0] - 1)
        #expect(v8[0] >= v7[0] && v8[1] >= v7[1])
        #expect(gap8 <= gap7, "v8 \(gap8), v7 \(gap7)")
    }

    @Test("The calculation receipt names the average and the base XP each muscle earned at it; an earlier version's receipt is untouched")
    func receiptNamesTheNeglectedSkills() async throws {
        func context(_ version: ScoringVersion, _ muscle: HevyMuscleGroup, weight: Double = 80) async throws -> [String: Any] {
            let database = try IronroadDatabase.inMemory()
            try await levelEverythingButQuads(database)
            try await processor(database: database, workout: fixture(id: "session", type: "weight_reps", weight: weight),
                                type: "weight_reps", version: version, muscle: muscle).process(workoutID: "session")
            let json = try #require(try await database.writer.read { db in
                try String.fetchOne(db, sql: "SELECT calculation_context_json FROM workout_calculation_receipt WHERE workout_id = 'session'")
            })
            return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        }
        func xp(_ context: [String: Any], _ result: String, _ skill: String) throws -> Double {
            try #require(((context[result] as? [String: Any])?["xp_by_skill"] as? [String: Double])?[skill])
        }
        let before: Set<String> = [
            "schema_version", "scoring_version", "training_multiplier", "body_mass_kilograms", "totals_before",
            "adapted_exercises", "source_coordinates", "modifiers_by_exercise_id", "unmodified",
            "base_before_level_multiplier", "progression_before_energy", "raw_muscle_memory_bonus"
        ]
        #expect(Set(try await context(.v7, .quadriceps).keys) == before)

        // One heavy set closes the gap part-way: the line's XP at P(average),
        // and the rest of the base at quads' own P(1).
        let heavy = try await context(.v8, .quadriceps)
        #expect(Set(heavy.keys) == before.union(["neglect"]))
        let neglect = try #require(heavy["neglect"] as? [String: Any])
        #expect(Set(neglect.keys) == ["lifting_average", "base_xp_at_average"])
        #expect(abs((neglect["lifting_average"] as? Double ?? 0) - average) < 1e-9)
        let atAverage = try #require(neglect["base_xp_at_average"] as? [String: Double])
        #expect(atAverage.keys.sorted() == ["quads"])
        let base = try xp(heavy, "base_before_level_multiplier", "quads")
        #expect(atAverage["quads"]! < base)
        #expect(abs(atAverage["quads"]! - line / p(average)) < 1e-9)
        // The two parts add up to what the receipt says was paid.
        #expect(abs(atAverage["quads"]! * p(average) + (base - atAverage["quads"]!) * p(1)
                    - (try xp(heavy, "progression_before_energy", "quads"))) < 1e-6)

        // One light set does not reach the line, so all of it is at the average.
        let light = try await context(.v8, .quadriceps, weight: 20)
        let all = try #require((light["neglect"] as? [String: Any])?["base_xp_at_average"] as? [String: Double])
        #expect(all == ["quads": try xp(light, "base_before_level_multiplier", "quads")])

        // The average is on every v8 receipt, so one that names nobody can
        // still say why.
        let chest = try #require(try await context(.v8, .chest)["neglect"] as? [String: Any])
        #expect(abs((chest["lifting_average"] as? Double ?? 0) - average) < 1e-9)
        #expect(chest["base_xp_at_average"] as? [String: Double] == [:])
    }

    @Test("A pending replay retains its source XP until a real timeout makes that XP effective")
    func pendingSourceRowsSurviveReplayAndTimeout() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "pending", type: "weight_reps", weight: 80),
                            type: "weight_reps", legacyPending: true).process(workoutID: "pending")
        let before = try await snapshot(database)
        #expect((before.xp["pending/chest/earned"] ?? 0) > 0)
        #expect(before.totals.first { $0.skill == .chest }?.total == 0)
        let shell = try await database.writer.read { db -> SQLiteTestRowSnapshot in
            return try #require(try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT event_id, schema_version FROM game_event WHERE workout_id = 'pending'"))
        }
        let energyIdentity = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT challenge, deadline_at, finalization_policy FROM recovery_energy_xp_outcome WHERE workout_id = 'pending'")
        }
        #expect(shell["schema_version"] as Int == 1)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let timeout = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 })
        _ = try await timeout.finalizeExpired(at: date.addingTimeInterval(86_400), limit: 10)
        let after = try await snapshot(database)
        #expect(after.xp == before.xp)
        #expect(after.totals.first { $0.skill == .chest }?.total == before.xp["pending/chest/earned"])
        let receipt = try await storedOutcome(database, workoutID: "pending")
        #expect(receipt.id == shell["event_id"] as String && receipt.schemaVersion == 2)
        #expect(receipt.progression?.skills.count == Skill.allCases.count)
        #expect(try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT challenge, deadline_at, finalization_policy FROM recovery_energy_xp_outcome WHERE workout_id = 'pending'")
        } == energyIdentity)
    }

    @Test("Frozen awards, bonuses and source coordinates survive independently of the set trace")
    func provenFrozenInputsPreserveIndependentRecordedAmounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let ordinary = fixture(id: "frozen", type: "weight_reps", weight: 80)
        let workout = HevyWorkout(id: ordinary.id, title: ordinary.title, startTime: ordinary.startTime,
                                  endTime: ordinary.endTime, exercises: [
            HevyExercise(title: "First", exerciseTemplateID: "exercise", sets: [
                HevySet(type: .normal, weightKg: nil, reps: 8),
                HevySet(type: .normal, weightKg: 80, reps: 8)
            ]),
            HevyExercise(title: "Repeated", exerciseTemplateID: "exercise", sets: [
                HevySet(type: .normal, weightKg: 80, reps: 8)
            ])
        ])
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v1)
            .process(workoutID: "frozen")
        try await database.writer.write { db in
            // Proven adaptation is retained from real ingestion; absence of
            // attribution makes awards frozen without guessing old loads.
            try db.execute(sql: "DELETE FROM workout_exercise_attribution WHERE workout_id = 'frozen'")
            try db.execute(sql: "UPDATE xp_event SET xp = 900 WHERE workout_id = 'frozen'")
            try db.execute(sql: "INSERT INTO muscle_memory_event (user_id, workout_id, skill, xp_bonus, occurred_at) VALUES ('owner', 'frozen', 'chest', 123, ?)", arguments: [date.timeIntervalSince1970])
        }
        try await applyEnergy(database, workoutID: "frozen", numerator: 3, denominator: 2)
        let before = try await snapshot(database)
        #expect(before.sets.keys.sorted() == ["frozen/0/1/chest", "frozen/1/0/chest"])
        #expect(before.sets.values.reduce(0, +) != 900)
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let after = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(after.first { $0.skill == .chest }?.earned == 1_350)
        #expect(after.first { $0.skill == .chest }?.muscleMemory == 184.5)
    }

    @Test("Deleting the only workout removes its best and preserves another user's best")
    func deletedOnlyWorkoutRemovesBest() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "deleted", type: "weight_reps", weight: 500),
                            type: "weight_reps", version: .v1).process(workoutID: "deleted")
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'deleted'", arguments: [date.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO rolling_best (user_id, exercise_id, peak, reference_value, last_observation) VALUES ('other', 'exercise', 999, 999, ?)", arguments: [date.timeIntervalSince1970])
        }
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: date, reason: .hevyDelete, now: date, causeKey: "remove-only-best", sourceWorkoutID: "only", for: .owner)
        let deleted = try await snapshot(database)
        #expect(deleted.bests.isEmpty)
        #expect(deleted.xp.isEmpty)
        let other = try await SQLiteRollingBestStore(database: database).bests(forExerciseIDs: ["exercise"], for: UserID("other"))
        #expect(other["exercise"]?.peak == 999)
        try await processor(database: database, workout: fixture(id: "next", type: "weight_reps", weight: 80),
                            type: "weight_reps", version: .v1).process(workoutID: "next")
        let next = try await snapshot(database)
        #expect(abs((next.xp["next/chest/earned"] ?? 0) - 8.0 * 100 * pow(1 / (1 + 8.0 / 30), 2.5)) < 1e-9)
    }

    @Test("Move Points use the same base at levels 1, 50 and 99", arguments: [1, 50, 99])
    func movePointsExcludeProgressionMultiplier(_ level: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        if level > 1 {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "lamp", xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: level))], kind: .granted, occurredAt: date.addingTimeInterval(-1), for: .owner)
        }
        try await processor(database: database, workout: fixture(id: "move", type: "weight_reps", weight: 80),
                            type: "weight_reps").process(workoutID: "move")
        let state = try await SQLiteJourneyStore(database: database).state(for: .owner)
        let base = 8.0 * 250 * pow(1 / (1 + 8.0 / 30), 2.5)
        #expect(state.balance == Journey.movePoints(baseSessionXP: base, multiplier: 1))
    }

    @Test("Late imports and equal-date ties agree with chronological ingestion", arguments: [false, true])
    func lateImportReplaysCausalSuffix(_ sameDate: Bool) async throws {
        let chronological = try IronroadDatabase.inMemory()
        let reversed = try IronroadDatabase.inMemory()
        let a = fixture(id: "a", type: "weight_reps", weight: 100, at: sameDate ? date : date.addingTimeInterval(-3_600))
        let b = fixture(id: "b", type: "weight_reps", weight: 80)
        for workout in [a, b] {
            try await processor(database: chronological, workout: workout, type: "weight_reps").process(workoutID: workout.id!)
        }
        try await processor(database: reversed, workout: b, type: "weight_reps").process(workoutID: "b")
        let terminalBefore = try await reversed.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event WHERE workout_id = 'b'")
        }
        try await processor(database: reversed, workout: a, type: "weight_reps").process(workoutID: "a")
        expectSame(try await snapshot(chronological), try await snapshot(reversed))
        let terminalAfter = try await reversed.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event WHERE workout_id = 'b'")
        }
        #expect(terminalBefore == terminalAfter)
    }

    @Test("A grant after a workout cannot raise that workout's pre-entry level")
    func grantAfterWorkoutDoesNotAffectItsGrade() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "later-lamp", xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))], kind: .granted, occurredAt: date, for: .owner)
        try await processor(database: database, workout: fixture(id: "earlier", type: "weight_reps", weight: 80, at: date.addingTimeInterval(-3_600)), type: "weight_reps").process(workoutID: "earlier")
        let before = try await snapshot(database)
        let expected = 8.0 * 250 * pow(1 / (1 + 8.0 / 30), 2.5) * sqrt(1 + 8.0 / 30) * (1 + 9 / pow(99.0, 2))
        #expect(abs((before.xp["earlier/chest/earned"] ?? 0) - expected) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 }).replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
    }

    @Test("Derived client base remains immutable while server P matches replay", arguments: [Skill.prayer, .flexibility, .endurance, .conditioning])
    func derivedServerGradeMatchesReplay(_ skill: Skill) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "prior-lamp", xpBySkill: [skill: Double(LevelCurve.xp(forLevel: 50))], kind: .granted, occurredAt: date.addingTimeInterval(-1), for: .owner)
        let source = try #require(DerivedAwardSources.all.first { $0.skills.contains(skill) })
        let request = DerivedAwardRequest(awardID: "derived-test", source: source.id, skill: skill, xp: 100, occurredAt: date, formulaVersion: 1)
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        _ = try await store.record(request, source: source, receivedAt: date, scoringVersion: 2, for: .owner)
        let before = try await snapshot(database)
        let expected: Double = 100 * ([Skill.prayer, .flexibility].contains(skill) ? (1 + 9 * pow(50.0 / 99, 2)) : 1)
        #expect(abs((before.xp["derived-test/\(skill.rawValue)/earned"] ?? 0) - expected) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let recorded = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT xp, formula_version, scoring_version FROM derived_award WHERE award_id = 'derived-test'")
        }
        #expect(recorded?["xp"] as Double? == 100)
        #expect(recorded?["formula_version"] as Int? == 1)
        #expect(recorded?["scoring_version"] as Int? == 2)
        guard case .duplicate = try await store.record(request, source: source, receivedAt: date, scoringVersion: 2, for: .owner) else {
            Issue.record("Expected duplicate after a no-change replay")
            return
        }
    }

    @Test("An older pending Energy result regrades the later suffix before committing")
    func olderEnergyFinalizationReplaysLaterProgression() async throws {
        let expectedDB = try IronroadDatabase.inMemory()
        let pendingDB = try IronroadDatabase.inMemory()
        let a = fixture(id: "a", type: "weight_reps", weight: 100, at: date.addingTimeInterval(-3_600))
        let b = fixture(id: "b", type: "weight_reps", weight: 80)
        for workout in [a, b] {
            try await processor(database: expectedDB, workout: workout, type: "weight_reps").process(workoutID: workout.id!)
        }
        try await processor(database: pendingDB, workout: a, type: "weight_reps", legacyPending: true).process(workoutID: "a")
        try await processor(database: pendingDB, workout: b, type: "weight_reps").process(workoutID: "b")
        let pending = try await snapshot(pendingDB)
        let expected = try await snapshot(expectedDB)
        #expect(pending.xp["b/chest/earned"] != expected.xp["b/chest/earned"])
        let timeout = SQLiteRecoveryEnergyXPStore(database: pendingDB, bodyMassResolver: { _, _, _ in 80 })
        _ = try await timeout.finalizeExpired(at: date.addingTimeInterval(86_400), limit: 10)
        expectSame(expected, try await snapshot(pendingDB))
        let repeated = try await timeout.finalizeExpired(at: date.addingTimeInterval(86_400), limit: 10)
        #expect(repeated.finalizedCount == 0)
        expectSame(expected, try await snapshot(pendingDB))
    }

    @Test("Dated body mass can include and exclude an assisted set without changing its raw history")
    func bodyMassReplayUpdatesSetEligibility() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "assisted", type: "bodyweight_assisted", weight: 90),
                            type: "bodyweight_assisted").process(workoutID: "assisted")
        let history = SQLiteWorkoutHistoryStore(database: database)
        let original = try #require(try await history.workout(id: "assisted", for: .owner))
        #expect(original.exercises[0].sets[0].isScored == false)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 100 })
            .replay(fromDate: date, reason: .weighIn, now: date, causeKey: "mass-100", for: .owner)
        let included = try #require(try await history.workout(id: "assisted", for: .owner))
        #expect(included.exercises[0].sets[0].isScored)
        #expect(included.exercises[0].sets[0].message == nil)
        #expect(included.exercises[0].sets[0].weightKilograms == 90)
        #expect(included.exercises[0].sets[0].attributions.first?.xp ?? 0 > 0)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: date, reason: .weighIn, now: date, causeKey: "mass-80", for: .owner)
        let excluded = try #require(try await history.workout(id: "assisted", for: .owner))
        #expect(excluded.exercises[0].sets[0].isScored == false)
        #expect(excluded.exercises[0].sets[0].message == original.exercises[0].sets[0].message)
        #expect(excluded.exercises[0].sets[0].attributions.isEmpty)
        #expect(excluded.exercises[0].sets[0].weightKilograms == 90)
        let input = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT input_json FROM workout_scoring_input WHERE workout_id = 'assisted'")
        }
        let provenance = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(try #require(input).utf8))
        #expect(provenance.bodyMassAtIngestKilograms == 80)
        #expect(provenance.exercises[0].sets[0].effectiveLoadAtIngest == nil)
    }

    @Test("A real re-ingest keeps its version and award identity while correcting the suffix")
    func editedWorkoutReplaysUnderItsStampedVersion() async throws {
        let database = try IronroadDatabase.inMemory()
        let a = fixture(id: "a", type: "weight_reps", weight: 100, at: date.addingTimeInterval(-3_600))
        let b = fixture(id: "b", type: "weight_reps", weight: 80)
        for workout in [a, b] {
            try await processor(database: database, workout: workout, type: "weight_reps", version: .v1).process(workoutID: workout.id!)
        }
        let before = try await snapshot(database)
        let immutable = try await immutableScoringSnapshot(database)
        let edited = fixture(id: "a", type: "weight_reps", weight: 200, at: date.addingTimeInterval(-3_600))
        let editor = processor(database: database, workout: edited, type: "weight_reps")
        let receipt = try #require(try await editor.reingest(workoutID: "a", causeKey: "edit-a-1", at: date))
        #expect(receipt.workoutsReplayed == 2)
        let after = try await snapshot(database)
        #expect((after.xp["b/chest/earned"] ?? 0) < (before.xp["b/chest/earned"] ?? 0))
        #expect(try await immutableScoringSnapshot(database) == immutable)
        let raw = try await database.writer.read { db in
            (try Double.fetchOne(db, sql: "SELECT weight_kg FROM workout_set WHERE workout_id = 'a'"),
             try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'a'"),
             try String.fetchOne(db, sql: "SELECT reason FROM projection_run ORDER BY id DESC LIMIT 1"))
        }
        #expect(raw.0 == 200 && raw.1 == 1 && raw.2 == "hevy_edit")
        #expect(try await editor.reingest(workoutID: "a", causeKey: "edit-a-1", at: date) == nil)
        expectSame(after, try await snapshot(database))
        #expect(try await editor.markDeleted(workoutID: "a", causeKey: "delete-a", at: date) != nil)
        let deleted = try await snapshot(database)
        #expect(deleted.xp["a/chest/earned"] == nil)
        #expect((deleted.xp["b/chest/earned"] ?? 0) > (after.xp["b/chest/earned"] ?? 0))
        #expect(try await immutableScoringSnapshot(database) == immutable)
        #expect(try await editor.markDeleted(workoutID: "a", causeKey: "delete-a", at: date) == nil)
    }

    @Test("In-app removal is scoped, idempotent and cannot be undone by source refresh")
    func userRemovalCorrectsProgressAndStaysRemoved() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        let source = fixture(id: "remove-me", type: "weight_reps", weight: 100, setCount: 12)
        let scorer = processor(database: database, workout: source, type: "weight_reps", version: .v1)
        try await scorer.process(workoutID: "remove-me")
        let history = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { date })
        let before = try await immutableScoringSnapshot(database)
        let world = try await playedJourneyRows(database)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: .owner).balance > 0)
        #expect(try await history.removeWorkout(id: "remove-me", for: UserID("other")) == false)
        #expect(try await history.workout(id: "remove-me", for: .owner) != nil)
        #expect(try await history.removeWorkout(id: "remove-me", for: .owner))
        #expect(try await history.workout(id: "remove-me", for: .owner) == nil)
        #expect(try await history.recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: .owner) == .init(balance: 0, remainderUnits: 0))
        #expect(try await history.removeWorkout(id: "remove-me", for: .owner))
        await #expect(throws: DuplicateXPAppend.self) { try await scorer.process(workoutID: "remove-me") }
        #expect(try await scorer.reingest(workoutID: "remove-me", causeKey: "late-source-edit", at: date) == nil)
        #expect(try await history.recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await snapshot(database).xp["remove-me/chest/earned"] == nil)
        #expect(try await immutableScoringSnapshot(database) == before)
        #expect(try await playedJourneyRows(database) == world)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_revision_application WHERE cause_key = 'user-remove:remove-me'") } == 1)
    }

    @Test("An aggregate-only zero-XP test workout can be removed and stays absent")
    func removeZeroXPWorkout() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'zero', 'earned', ?)", arguments: [date.timeIntervalSince1970])
        }
        let history = SQLiteWorkoutHistoryStore(database: database, now: { date })
        #expect(try await history.recentWorkouts(limit: 50, for: .owner).map(\.id) == ["zero"])
        #expect(try await history.removeWorkout(id: "zero", for: .owner))
        #expect(try await history.recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await history.removeWorkout(id: "unknown", for: .owner) == false)
    }

    @Test("A failed correction rolls back the tombstone and preserves the workout")
    func userRemovalRollsBackWhenSuffixCannotReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        for (id, at) in [("first", date.addingTimeInterval(-3600)), ("later", date)] {
            try await processor(database: database, workout: fixture(id: id, type: "weight_reps", weight: 100, at: at),
                                type: "weight_reps", version: .v1).process(workoutID: id)
        }
        try await database.writer.write { try $0.execute(sql: "DELETE FROM workout_scoring_input WHERE workout_id = 'later'") }
        let history = SQLiteWorkoutHistoryStore(database: database, now: { date })
        await #expect(throws: SQLiteProjectionStoreError.self) { try await history.removeWorkout(id: "first", for: .owner) }
        #expect(try await history.workout(id: "first", for: .owner) != nil)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_log WHERE deleted_at IS NOT NULL") } == 0)
    }

    private func immutableScoringSnapshot(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            var result: [String: [String]] = [:]
            for table in ["xp_award", "recovery_energy_workout_debit", "recovery_energy_xp_outcome", "game_event", "game_event_skill_award", "game_event_progression", "game_event_presentation", "event_receipt"] {
                result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid").map(\.description)
            }
            return result
        }
    }

    struct LoadCase: Sendable {
        let type: String
        let weight: Double?
        let effective: Double
    }

    private func fixture(id: String, type: String, weight: Double?, at endedAt: Date? = nil, reps: Double = 8,
                         setCount: Int = 1, durationSeconds: Double? = nil) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        let date = endedAt ?? date
        return HevyWorkout(
            id: id, title: "Replay fixture", startTime: formatter.string(from: date.addingTimeInterval(-1800)),
            endTime: formatter.string(from: date), exercises: [
                HevyExercise(title: "Recorded exercise", exerciseTemplateID: "exercise", sets: (0..<setCount).map { _ in
                    HevySet(type: .normal, weightKg: weight, reps: durationSeconds == nil ? reps : nil,
                            durationSeconds: durationSeconds)
                })
            ]
        )
    }

    private func processor(database: IronroadDatabase, workout: HevyWorkout, type: String,
                           version: ScoringVersion = .current,
                           policy: WorkoutXPFinalizationPolicy = .immediateNeutral,
                           legacyPending: Bool = false,
                           muscle: HevyMuscleGroup = .chest,
                           others: [HevyMuscleGroup] = [],
                           dropRoll: Double = 0.999,
                           templateTitle: String = "Recorded exercise",
                           isCustom: Bool? = false,
                           committedAt: Date? = nil,
                           fetchWorkout: (@Sendable (String) async throws -> HevyWorkout)? = nil) -> ScoringWorkoutProcessor {
        let committedAt = committedAt ?? date
        return ScoringWorkoutProcessor(
            fetchWorkout: fetchWorkout ?? { _ in workout },
            templates: AgreementTemplates(values: ["exercise": HevyExerciseTemplate(
                id: "exercise", title: templateTitle, type: type,
                primaryMuscleGroup: muscle, secondaryMuscleGroups: others, isCustom: isCustom
            )]),
            scoreStore: legacyPending ? LegacyPendingEnergyScoreStore(database: database, committedAt: committedAt) as any WorkoutScoreStore : SQLiteWorkoutScoreStore(
                database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: policy,
                now: { committedAt }, user: .owner,
                pilotDropRoll: { 0.999 }
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
            dropRoll: { dropRoll }, gearRoll: { _ in 0.999 }
        )
    }

    private func applyEnergy(_ database: IronroadDatabase, workoutID: String, numerator: Int, denominator: Int) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome
                SET status = 'applied', pre_workout_balance = 100, tier = 'freshLegs',
                    multiplier_numerator = ?, multiplier_denominator = ?, energy_rules_version = 1,
                    store_instance_id = 'agreement-test', ledger_revision = 1, workout_cursor = 1,
                    computed_at = ?, evidence_status = 'complete', finalized_at = ?
                WHERE user_id = 'owner' AND workout_id = ?
                """, arguments: [numerator, denominator, date.timeIntervalSince1970, date.timeIntervalSince1970, workoutID])
        }
    }

    private struct Snapshot {
        let xp: [String: Double]
        let sets: [String: Double]
        let bests: [String: LiftingXP.RollingBest]
        let totals: [SkillTotals]
    }

    private func snapshot(_ database: IronroadDatabase) async throws -> Snapshot {
        let (xp, sets) = try await database.writer.read { db in
            let xpRows = try Row.fetchAll(db, sql: "SELECT workout_id, skill, kind, xp FROM xp_event WHERE user_id = 'owner'")
            let setRows = try Row.fetchAll(db, sql: "SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp WHERE user_id = 'owner'")
            return (
                Dictionary(uniqueKeysWithValues: xpRows.map { row in
                    ("\(row["workout_id"] as String)/\(row["skill"] as String)/\(row["kind"] as String)", row["xp"] as Double)
                }),
                Dictionary(uniqueKeysWithValues: setRows.map { row in
                    ("\(row["workout_id"] as String)/\(row["exercise_index"] as Int)/\(row["set_index"] as Int)/\(row["skill"] as String)", row["xp"] as Double)
                })
            )
        }
        return Snapshot(
            xp: xp, sets: sets,
            bests: try await SQLiteRollingBestStore(database: database).bests(forExerciseIDs: ["exercise"], for: .owner),
            totals: try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        )
    }

    private func expectSame(_ before: Snapshot, _ after: Snapshot) {
        #expect(before.xp.keys.sorted() == after.xp.keys.sorted())
        for (key, value) in before.xp { #expect(abs(value - (after.xp[key] ?? -1)) < 1e-9) }
        #expect(before.sets.keys.sorted() == after.sets.keys.sorted())
        for (key, value) in before.sets { #expect(abs(value - (after.sets[key] ?? -1)) < 1e-9) }
        #expect(before.bests == after.bests)
        #expect(before.totals == after.totals)
    }
}

private struct AgreementTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}

private actor PausedRevisionSource {
    let first: HevyWorkout
    let latest: HevyWorkout
    private(set) var count = 0
    private var paused = false
    private var ready: CheckedContinuation<Void, Never>?
    private var blocked: CheckedContinuation<Void, Never>?

    init(first: HevyWorkout, latest: HevyWorkout) { self.first = first; self.latest = latest }
    func fetch() async -> HevyWorkout {
        count += 1
        guard count == 1 else { return latest }
        paused = true
        ready?.resume()
        ready = nil
        await withCheckedContinuation { blocked = $0 }
        return first
    }
    func waitUntilPaused() async {
        if paused { return }
        await withCheckedContinuation { ready = $0 }
    }
    func resume() { blocked?.resume(); blocked = nil }
}

private enum RevisionFixtureFailure: Error { case unavailable }

private actor FailOnceRevisionSource {
    let workout: HevyWorkout
    let failFirst: Bool
    private(set) var count = 0
    init(workout: HevyWorkout, failFirst: Bool) { self.workout = workout; self.failFirst = failFirst }
    func fetch() throws -> HevyWorkout {
        count += 1
        if count == 1 && failFirst { throw RevisionFixtureFailure.unavailable }
        return workout
    }
}
