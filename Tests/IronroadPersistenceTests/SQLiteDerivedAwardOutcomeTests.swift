import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Stage 1 of `nt-source-neutral-outcomes`, Decision B: `SQLiteDerivedAwardStore.record`
/// (`POST /awards/derived`) opens and finishes a Health session's result inside its
/// own write transaction — the same per-skill level-up congratulations and pushes a
/// Hevy workout gets, under the same preference switches. Every fetch happens inside
/// a database closure; every assertion happens outside it.
@Suite("SQLite derived award store opens and finishes a Health result")
struct SQLiteDerivedAwardOutcomeTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private func request(xp: Double = 600, occurredAt: Date? = nil) -> DerivedAwardRequest {
        DerivedAwardRequest(awardID: awardID, source: HealthSessionTestSupport.mindful.id, skill: .prayer,
            xp: xp, occurredAt: occurredAt ?? self.occurredAt, formulaVersion: 1)
    }

    /// The internal init a plain `SQLiteDerivedAwardStore()` cannot reach: a
    /// fixed event id (Task 4/5's `eventID(1)`) and, when `delivery` is on, a
    /// shared counter feeding both the delivery id and the apns id — exactly
    /// as `HevyOutcomeCharacterizationTests`'s `GoldenSequence` does for the
    /// Hevy path.
    private func store(
        _ database: IronroadDatabase, delivery: Bool = false,
        failpoint: SQLiteTerminalOutcomeFailpoint = .none,
        dropRoll: (@Sendable () -> Double)? = nil
    ) -> SQLiteDerivedAwardStore {
        let counter = HealthSessionTestSupport.Counter()
        return SQLiteDerivedAwardStore(
            database: database, deliveryCreationEnabled: delivery,
            dropRoll: dropRoll ?? { Double.random(in: 0..<1) }, gearRoll: { _ in 0.999 },
            pilotDropRoll: { 0.999 },
            eventIDGenerator: { HealthSessionTestSupport.eventID(1) },
            deliveryIDGenerator: { "delivery_\(counter.take())" },
            apnsIDGenerator: { HealthSessionTestSupport.uuid(counter.take()) },
            terminalOutcomeFailpoint: failpoint
        )
    }

    @Test("Recording a Health session opens and finishes its own result, with neutral Energy and no Energy rows")
    func mindfulSessionHasOneResult() async throws {
        let database = try IronroadDatabase.inMemory()
        let req = request()
        let result = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        let counts = try await HealthSessionTestSupport.counts(database, tables: [
            "game_event", "event_receipt", "recovery_energy_workout_debit", "recovery_energy_xp_outcome"
        ])

        #expect(outcome.source == .healthKit)
        #expect(outcome.id == HealthSessionTestSupport.eventID(1))
        #expect(outcome.workoutTitle == "Mindful minutes")
        #expect(outcome.schemaVersion == 2)
        #expect(outcome.energyXP == WorkoutOutcomeEnergyXP(status: .neutralUnavailable, tier: nil,
                                                            multiplierNumerator: 1, multiplierDenominator: 1))
        #expect(outcome.finalizedAt == occurredAt)
        #expect(outcome.presentation.category == .levelUp)
        #expect(outcome.presentation.body.hasSuffix("XP earned from Mindful minutes."))
        #expect(counts == [1, 1, 0, 0])
    }

    @Test("Stored level-up notices and their deliveries match the outcome's own computed notices")
    func levelGainNoticesAndDeliveries() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in try HealthSessionTestSupport.registerDevices(db, at: occurredAt) }
        let req = request()
        let result = try await store(database, delivery: true).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded(let totals, _) = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        let expected = try LevelUpNotificationContent.notices(for: outcome)
        let storedNoticeIDs = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT notification_id FROM workout_level_up_notice ORDER BY rowid")
        }
        let storedPrayerFinalLevel = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT final_level FROM workout_level_up_notice WHERE skill = ?",
                              arguments: [Skill.prayer.rawValue])
        }
        let storedPrayerPresentationJSON = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT presentation_json FROM workout_level_up_notice WHERE skill = ?",
                                 arguments: [Skill.prayer.rawValue])
        }
        let counts = try await HealthSessionTestSupport.counts(database, tables: ["level_up_push_delivery", "push_delivery"])

        #expect(storedNoticeIDs == expected.map(\.notificationID))
        // `totals.level` comes from the recorded totals the store itself
        // returned, independently of the notice content `expected` was
        // built from, so this is not circular against `expected`'s own body.
        let prayerNotice = try #require(expected.first { $0.subject == .skill(.prayer) })
        #expect(prayerNotice.finalLevel == totals.level)
        #expect(storedPrayerFinalLevel == totals.level)
        let storedPrayerPresentation = try JSONDecoder().decode(
            WorkoutOutcomePresentationPayload.self,
            from: Data(try #require(storedPrayerPresentationJSON).utf8)
        )
        #expect(storedPrayerPresentation.title == "Congratulations!")
        #expect(storedPrayerPresentation.body == "Your Prayer level is now \(totals.level).")
        #expect(counts == [expected.count * 2, 0])
    }

    @Test("Preferences govern which pushes a Health result creates", arguments: [
        (levelUps: true, summaries: true), (levelUps: true, summaries: false),
        (levelUps: false, summaries: true), (levelUps: false, summaries: false)
    ])
    func preferencesGovernPushes(levelUps: Bool, summaries: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try HealthSessionTestSupport.registerDevices(db, at: occurredAt)
            try db.execute(sql: "UPDATE notification_preference SET level_ups = ?, workout_summaries = ? WHERE user_id = 'owner'",
                           arguments: [levelUps ? 1 : 0, summaries ? 1 : 0])
        }
        let req = request()
        // Every roll loses, so no drop is sealed and the loot rung, which
        // outranks the summary, never takes part (`nt-reward-reveal`).
        let result = try await store(database, delivery: true, dropRoll: { 0.999 }).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        #expect(outcome.reward == nil)
        let expected = try LevelUpNotificationContent.notices(for: outcome)
        let counts = try await HealthSessionTestSupport.counts(database, tables: [
            "workout_level_up_notice", "level_up_push_delivery", "push_delivery"
        ])

        // Prayer always levels up from this award, in every one of the four
        // preference combinations, so `expected` is never empty here — the
        // (false, false) case cannot pass vacuously with all counts at zero.
        #expect(!expected.isEmpty)
        #expect(counts[0] == expected.count)
        #expect(counts[1] == (levelUps ? expected.count * 2 : 0))
        #expect(counts[2] == (!levelUps && summaries ? 2 : 0))
    }

    @Test("A Health result that leaves a drop pushes the loot headline when level-ups are off")
    func sealedDropPushesLootHeadline() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try HealthSessionTestSupport.registerDevices(db, at: occurredAt)
            try db.execute(sql: "UPDATE notification_preference SET level_ups = 0, workout_summaries = 0 WHERE user_id = 'owner'")
        }
        let req = request()
        let result = try await store(database, delivery: true, dropRoll: { 0 }).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        let counts = try await HealthSessionTestSupport.counts(database, tables: ["level_up_push_delivery", "push_delivery"])
        #expect(outcome.reward == .sealed(dropID: req.awardID, clueCasket: false))
        #expect(outcome.presentation.category == .rewardReady)
        #expect(counts == [0, 2])
    }

    @Test("A retried request answers .duplicate and writes nothing new")
    func retryCreatesNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let req = request()
        let first = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = first else { Issue.record("Expected .recorded, got \(first)"); return }
        let before = try await HealthSessionTestSupport.snapshot(database)
        let second = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt.addingTimeInterval(600), for: .owner
        )
        guard case .duplicate = second else { Issue.record("Expected .duplicate, got \(second)"); return }
        let after = try await HealthSessionTestSupport.snapshot(database)
        #expect(after == before)
    }

    @Test("A failure after deliveries rolls back the whole transaction; a healthy retry finishes it")
    func finishFailureRollsBack() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in try HealthSessionTestSupport.registerDevices(db, at: occurredAt) }
        let empty = try await HealthSessionTestSupport.snapshot(database)
        let req = request()
        await #expect(throws: SQLiteTerminalOutcomeInjectedFailure.afterDeliveries) {
            _ = try await store(database, delivery: true, failpoint: .afterDeliveries).record(
                req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
            )
        }
        let afterFailure = try await HealthSessionTestSupport.snapshot(database)
        #expect(afterFailure == empty)

        let retried = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = retried else { Issue.record("Expected .recorded, got \(retried)"); return }
        let outcome = try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID)
        #expect(outcome != nil)
    }

    @Test("A pre-release award stays silent; only the new, non-duplicate award opens a result")
    func legacyAwardsStaySilent() async throws {
        let database = try IronroadDatabase.inMemory()
        let legacyID = "derived-11111111-1111-4111-8111-111111111111"
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: legacyID, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 400, occurredAt: occurredAt.addingTimeInterval(-86_400))
        }
        let req = request()
        let result = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let sourceWorkoutIDs = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT source_workout_id FROM game_event")
        }
        #expect(sourceWorkoutIDs == [req.awardID])
    }

    @Test("A session reported ahead of the server clock is finished at its own time")
    func futureSkewFinishesAtSessionTime() async throws {
        let database = try IronroadDatabase.inMemory()
        let req = request()
        let receivedAt = occurredAt.addingTimeInterval(-120)
        let result = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: receivedAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        #expect(outcome.finalizedAt == occurredAt)
    }

    @Test("Kinetics forges exactly once for a Health result, even though record() forges before the finaliser")
    func kineticsForgesOnceWhenPolicyIsActive() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        let req = request(xp: Double(Kinetics.xpPerCoin))
        let result = try await store(database).record(
            req, source: HealthSessionTestSupport.mindful, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let outcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: req.awardID))
        let forgeCountForAward = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_forge WHERE workout_id = ?", arguments: [req.awardID]) ?? 0
        }

        #expect(outcome.presentation.body.hasSuffix("XP earned from Mindful minutes. Forged 1 Kinetics."), "\(outcome.presentation.body)")
        #expect(forgeCountForAward == 1)
    }
}
