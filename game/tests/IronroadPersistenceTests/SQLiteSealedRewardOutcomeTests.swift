import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `nt-reward-reveal`: the terminal writer freezes a reference to the
/// workout's unopened drop bundle into its outcome, and nothing about opening
/// that bundle changes the stored result.
@Suite("Sealed reward in the workout outcome")
struct SQLiteSealedRewardOutcomeTests {
    private let start = Date(timeIntervalSince1970: 10_000)
    private let end = Date(timeIntervalSince1970: 10_600)
    private let now = Date(timeIntervalSince1970: 20_000)
    private static let lamp = SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 0, chance: 0.2)

    @Test("A workout that leaves a drop finalises a sealed reference and the loot headline")
    func lootFinalisesSealedReference() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await score(database, id: "legs", sessionDrops: [Self.lamp])
        let result = try #require(try await outcome(database, id: "legs"))
        #expect(result.reward == .sealed(dropID: "legs", clueCasket: false))
        #expect(result.presentation.contentVersion == 3)
        #expect(result.presentation.category == .rewardReady)
        #expect(result.presentation.title == "Loot found")
        #expect(result.presentation.body == "120 XP earned from Bench. A loot box is waiting.")
        #expect(result.presentation.actionIdentifier == .openLoot)
    }

    @Test("A workout with no drop carries no reward and keeps the summary headline")
    func noDropNoReward() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await score(database, id: "legs", sessionDrops: [])
        let result = try #require(try await outcome(database, id: "legs"))
        #expect(result.reward == nil)
        #expect(result.presentation.category == .workoutSummary)
        #expect(result.presentation.body == "120 XP earned from Bench. Current stats updated.")
    }

    @Test("A level-up keeps its headline and the outcome still carries the sealed reward")
    func levelUpKeepsHeadlineAndReward() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database, id: "legs", sessionDrops: [Self.lamp])
        let result = try #require(try await outcome(database, id: "legs"))
        #expect(result.presentation.category == .levelUp)
        #expect(result.reward == .sealed(dropID: "legs", clueCasket: false))
    }

    @Test("The workout that completes a clue scroll announces its casket")
    func clueCasket() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        let (ref, generated) = try Self.findSessionCountScroll()
        _ = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(db: db, user: .owner, at: start, source: .event, sourceRef: ref)
        }
        for session in 0..<generated.target {
            try await score(database, id: "w\(session)", sessionDrops: [],
                            endedAt: end.addingTimeInterval(Double(session) * 10))
        }
        let last = "w\(generated.target - 1)"
        let completing = try #require(try await outcome(database, id: last))
        #expect(completing.reward == .sealed(dropID: last, clueCasket: true))
        #expect(completing.presentation.title == "Clue scroll complete")
        #expect(completing.presentation.body == "120 XP earned from Bench. A clue casket is waiting.")
        if generated.target > 1 {
            #expect(try await outcome(database, id: "w0")?.reward == nil)
        }
    }

    @Test("On the Energy path the reward appears only when the result is final")
    func energyPathWaitsForFinality() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await score(database, id: "legs", sessionDrops: [Self.lamp], legacyPending: true)
        #expect(try await outcome(database, id: "legs") == nil)
        #expect(try await SQLiteSessionDropStore(database: database).open(workoutID: "legs", at: now, for: .owner)
                == .pending)

        let energyStore = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let challenge = try #require(try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.first)
        guard case .applied = try await energyStore.apply(attestation(challenge), for: .owner) else {
            Issue.record("Complete evidence did not finalise the workout"); return
        }
        let result = try #require(try await outcome(database, id: "legs"))
        #expect(result.reward == .sealed(dropID: "legs", clueCasket: false))
        #expect(result.presentation.category == .rewardReady)
    }

    @Test("Opening twice returns the stored items once and leaves the outcome byte-identical")
    func testOpenRetryReturnsStoredDropWithoutReroll() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await score(database, id: "legs", sessionDrops: [Self.lamp])
        let before = try #require(try await outcome(database, id: "legs"))
        let drops = SQLiteSessionDropStore(database: database)
        let items = [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)]
        #expect(try await drops.open(workoutID: "legs", at: now, for: .owner)
                == .opened(.init(workoutID: "legs", items: items, opened: true, duplicate: false, newItemIDs: ["lamp_lesser"])))
        #expect(try await drops.open(workoutID: "legs", at: now.addingTimeInterval(60), for: .owner)
                == .opened(.init(workoutID: "legs", items: items, opened: true, duplicate: true, newItemIDs: [])))
        let after = try #require(try await outcome(database, id: "legs"))
        #expect(try APIJSONCoding.encode(after) == APIJSONCoding.encode(before))
        let held = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = 'owner' AND item_id = 'lamp_lesser'")
        }
        #expect(held == 1)
    }

    @Test("An outcome finalised before this change keeps no reward and its frozen copy")
    func legacyOutcomeKeepsItsFrozenResult() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await score(database, id: "legs", sessionDrops: [Self.lamp])
        // The state `v55` leaves an earlier outcome in: no reward row, and the
        // version-two copy it was frozen with, although its bundle is unopened.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM game_event_reward")
            try db.execute(sql: """
                UPDATE game_event_presentation
                SET content_version = 2, category = 'workoutSummary',
                    category_identifier = 'IRONROAD_WORKOUT_SUMMARY_V1',
                    title = 'Scored', body = '120 XP earned from Bench. Current stats updated.',
                    action_identifier = 'VIEW_WORKOUT', action_title = 'View the log'
                """)
        }
        let result = try #require(try await outcome(database, id: "legs"))
        #expect(result.reward == nil)
        #expect(result.presentation.contentVersion == 2)
        #expect(result.presentation.body == "120 XP earned from Bench. Current stats updated.")
    }

    @Test("A loot headline queues the push exactly as a summary does")
    func lootHeadlineQueuesOnePush() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedChestWithinOneLevel(database)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                """, arguments: [Data([1, 2]), now.timeIntervalSince1970])
        }
        let store = SQLiteWorkoutScoreStore(database: database, workoutXPFinalizationPolicy: .immediateNeutral,
                                            now: { now }, user: .owner, deliveryCreationEnabled: true)
        try await score(database, id: "legs", sessionDrops: [Self.lamp], store: store)
        let result = try #require(try await outcome(database, id: "legs"))
        let deliveries = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery WHERE event_id = ?", arguments: [result.id])
        }
        #expect(result.presentation.category == .rewardReady)
        #expect(deliveries == 1)
    }

    // MARK: - Fixtures

    /// Chest well inside level 50, so 120 more XP levels nothing and the
    /// headline ladder falls through to the loot or summary rung.
    private func seedChestWithinOneLevel(_ database: IronroadDatabase) async throws {
        try await SQLiteSkillXPStore(database: database).append(workoutID: "peak", xpBySkill: [.chest: 102_000],
            kind: .earned, occurredAt: start.addingTimeInterval(-100), for: .owner)
    }

    private func score(
        _ database: IronroadDatabase, id: String, sessionDrops: [SessionDropRoll],
        store: SQLiteWorkoutScoreStore? = nil, endedAt: Date? = nil, legacyPending: Bool = false
    ) async throws {
        let endedAt = endedAt ?? end
        let xpBySkill: [Skill: Double] = [.chest: 120]
        let attributions = [WorkoutXPAttributionPayload(skill: .chest, xp: 120)]
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: start,
            occurredAt: endedAt, title: "Bench", cost: 10, formulaVersion: 1)
        let workout = WorkoutDetailPayload(
            id: id, title: "Bench", startedAt: start, endedAt: endedAt, attributions: attributions,
            exercises: [.init(index: 0, title: "Bench", templateID: "bench", sets: [
                .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5,
                    distanceMetres: nil, durationSeconds: nil, rpe: nil, attributions: attributions,
                    isScored: true, message: nil)
            ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit
        )
        if legacyPending {
            try await insertLegacyPendingEnergyFixture(database: database, workout: workout,
                xpBySkill: xpBySkill, committedAt: now, sessionDrops: sessionDrops)
            return
        }
        let scoreStore = store ?? SQLiteWorkoutScoreStore(database: database,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner)
        _ = try await scoreStore.commit(workoutID: id, xpBySkill: xpBySkill, kind: .earned,
            occurredAt: endedAt, rollingBests: [:], workout: workout, recoveryEnergyDebit: debit,
            equipmentDrops: [], petRolls: [:], sessionDrops: sessionDrops,
            clueScrollRoll: nil, clueScrollChance: nil)
    }

    private func outcome(_ database: IronroadDatabase, id: String) async throws -> WorkoutOutcomePayload? {
        try await database.writer.read { db in
            guard let eventID = try String.fetchOne(db,
                sql: "SELECT event_id FROM game_event WHERE source_workout_id = ? AND state = 'terminal'",
                arguments: [id]) else { return nil }
            return try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
        }
    }

    private func attestation(_ challenge: RecoveryEnergyXPChallengePayload) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion, workoutID: challenge.workoutID,
            challenge: challenge.challenge, preWorkoutBalance: 50, energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "evidence-phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
            computedAt: now, evidenceStatus: .complete)
    }

    /// A source ref whose generated scroll is "log N sittings", with a small N,
    /// found the same way `SQLiteClueScrollTests` finds one.
    private static func findSessionCountScroll() throws -> (ref: String, generated: GeneratedClueScroll) {
        let seed = FNV1a64.hash(UserID.owner.rawValue.utf8)
        let history = ClueScrollHistory(liftingSkills: [], trainedRecentlySkills: [], sessionCount: 0)
        for index in 0..<1_000 {
            let ref = "probe-\(index)"
            if let generated = ClueScrollGenerator.generate(seed: seed, sourceRef: ref, history: history, rules: .default),
               generated.templateID == .sessionsSinceIssue, generated.target <= 3 {
                return (ref, generated)
            }
        }
        Issue.record("No source ref generates a short sittings scroll")
        throw SQLiteClueScrollStoreError.invalidDate
    }
}
