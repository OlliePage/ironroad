import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite skill pets")
struct SQLiteSkillPetTests {
    private static let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)

    @Test("A winning roll writes the pet atomically with the award; a later failure rolls it back")
    func winningRollIsAtomicWithAward() async throws {
        let path = NSTemporaryDirectory() + "skill-pet-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let workout = Self.workout(id: "pet-workout", skill: .chest, xp: 500, at: Self.occurredAt)

        let firstDatabase = try IronroadDatabase(path: path)
        let failingStore = SQLiteWorkoutScoreStore(
            database: firstDatabase,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_dddddddddddddddddddddddddddddddd" },
            initialScoreFailpoint: .afterEventShell,
            pilotDropRoll: { 0.999 }
        )

        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEventShell) {
            _ = try await failingStore.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [.chest: 0]
            )
        }

        let reopened = try IronroadDatabase(path: path)
        let countAfterFailure = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")
        }
        #expect(countAfterFailure == 0)

        let retryStore = SQLiteWorkoutScoreStore(
            database: reopened,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" },
            pilotDropRoll: { 0.999 }
        )
        let won = try await retryStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )
        #expect(won == [.chest])

        let countAfterRetry = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")
        }
        #expect(countAfterRetry == 1)
    }

    @Test("Terminal event pet wins come only from the accepted account and workout; deletion preserves them")
    func terminalEventPetWinEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = Self.occurredAt.addingTimeInterval(100)
        let store = SQLiteWorkoutScoreStore(database: database, now: { now }, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "pet-event", skill: .chest, xp: 500, at: Self.occurredAt)
        let won = try await store.commit(workoutID: workout.id, xpBySkill: [.chest: 500], kind: .earned,
            occurredAt: Self.occurredAt, rollingBests: [:], workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit), equipmentDrops: [], petRolls: [.chest: 0])
        #expect(won == [.chest])
        let original = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id))
        #expect(original.petWins == [.chest])
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id) == original)
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id,
            user: UserID("pet-other-account")) == nil)
        _ = try await store.markDeleted(workoutID: workout.id, causeKey: "pet-soft-delete", at: now.addingTimeInterval(10))
        let deleted = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id))
        #expect(deleted.petWins == original.petWins)
        let counts = try await database.writer.read { db in
            try [Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet"),
                 Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_log WHERE deleted_at IS NOT NULL")]
        }
        #expect(counts == [1, 1])
        let later = Self.workout(id: "already-owned-event", skill: .chest, xp: 500,
            at: Self.occurredAt.addingTimeInterval(10))
        let repeated = try await store.commit(workoutID: later.id, xpBySkill: [.chest: 500], kind: .earned,
            occurredAt: later.endedAt, rollingBests: [:], workout: later,
            recoveryEnergyDebit: try #require(later.recoveryEnergyDebit), equipmentDrops: [], petRolls: [.chest: 0])
        #expect(repeated.isEmpty)
        let laterOutcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: later.id))
        #expect(laterOutcome.petWins.isEmpty, "Owned pets are not wins from a different workout.")
    }

    @Test("A losing roll writes no pet")
    func losingRollWritesNoPet() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)

        let won = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0.999]
        )
        #expect(won.isEmpty)
        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")
        }
        #expect(count == 0)
    }

    @Test("A pet roll for a skill with no XP in this session wins nothing, even at roll 0")
    func noXPSkillNeverWinsEvenAtZeroRoll() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)

        let won = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0, .back: 0]
        )
        #expect(won == [.chest])
        let backCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet WHERE skill = 'back'")
        }
        #expect(backCount == 0)
    }

    @Test("An owned pet is never rolled again")
    func ownedPetNeverRolledAgain() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let first = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)
        let won1 = try await store.commit(
            workoutID: first.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: first,
            recoveryEnergyDebit: try #require(first.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )
        #expect(won1 == [.chest])

        let secondAt = Self.occurredAt.addingTimeInterval(3_600)
        let second = Self.workout(id: "w2", skill: .chest, xp: 200, at: secondAt)
        let won2 = try await store.commit(
            workoutID: second.id,
            xpBySkill: [.chest: 200],
            kind: .earned,
            occurredAt: secondAt,
            rollingBests: [:],
            workout: second,
            recoveryEnergyDebit: try #require(second.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )
        #expect(won2.isEmpty)

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet WHERE skill = 'chest'")
        }
        #expect(count == 1)
    }

    @Test("A retry of the same workout writes no second pet row")
    func retrySameWorkoutWritesNoSecondRow() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )

        await #expect(throws: DuplicateXPAppend.self) {
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [.chest: 0]
            )
        }

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")
        }
        #expect(count == 1)
    }

    @Test("A won pet is hidden while its workout's Energy outcome is pending, then appears")
    func hiddenUntilTerminal() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await insertLegacyPendingEnergyFixture(database: database, workout: workout,
            xpBySkill: [.chest: 500], committedAt: Self.occurredAt, petRolls: [.chest: 0])

        let petStore = SQLiteSkillPetStore(database: database)
        let pending = try await petStore.pets(for: .owner)
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id) == nil)
        #expect(pending.owned == 0)
        #expect(pending.pets.first { $0.skill == "chest" }?.owned == false)

        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let terminal = try await petStore.pets(for: .owner)
        #expect(terminal.owned == 1)
        let terminalEvent = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: workout.id))
        #expect(terminalEvent.petWins == [.chest])
        let chest = try #require(terminal.pets.first { $0.skill == "chest" })
        #expect(chest.owned == true)
        #expect(chest.sourceWorkoutID == "w1")
        #expect(chest.acquiredAt == Self.occurredAt)
    }

    @Test("cumulativeProbability reflects peak earned XP only, ignoring granted XP and decay")
    func cumulativeProbabilityIgnoresGrantedAndDecay() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)

        try await xpStore.append(
            workoutID: "earned-1",
            xpBySkill: [.chest: 1_000_000],
            kind: .earned,
            occurredAt: Self.occurredAt,
            for: .owner
        )
        try await xpStore.append(
            workoutID: "granted-1",
            xpBySkill: [.chest: 5_000_000],
            kind: .granted,
            occurredAt: Self.occurredAt,
            for: .owner
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO skill_decay_event
                        (user_id, skill, evaluated_day, xp_removed, occurred_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    UserID.owner.rawValue, "chest", "2026-09-01", 500_000,
                    Self.occurredAt.timeIntervalSince1970
                ]
            )
        }

        let petStore = SQLiteSkillPetStore(database: database)
        let payload = try await petStore.pets(for: .owner)
        let chest = try #require(payload.pets.first { $0.skill == "chest" })
        let expected = SkillPets.cumulativeProbability(peakEarnedXP: 1_000_000)
        #expect(abs(chest.cumulativeProbability - expected) < 1e-9)
    }

    @Test("A second account sees neither the pet nor its probability")
    func secondAccountIsIsolated() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 5_000_000, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 5_000_000],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )
        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let other = try UserID("second")
        let petStore = SQLiteSkillPetStore(database: database)
        let otherPayload = try await petStore.pets(for: other)
        let chest = try #require(otherPayload.pets.first { $0.skill == "chest" })
        #expect(chest.owned == false)
        #expect(chest.cumulativeProbability == 0)
        #expect(otherPayload.owned == 0)

        // The owning account is unaffected by the read for the other one.
        let ownerPayload = try await petStore.pets(for: .owner)
        #expect(ownerPayload.owned == 1)
    }

    @Test("A skill_pet row with no outcome row at all is treated as terminal and listed")
    func legacyShapedRowWithNoOutcomeIsListed() async throws {
        // No production path leaves a `skill_pet` row without a parent
        // `recovery_energy_xp_outcome` row -- production always writes one
        // for the same workout -- but the read side's `LEFT JOIN` must not
        // silently drop a legacy-shaped row like this one behind the count.
        // `COALESCE(outcome.status, 'terminal')` is what makes a missing
        // match visible rather than excluded, so this test removes a real
        // outcome row after the fact to reach that shape honestly, rather
        // than hand-inserting a `skill_pet` row that would violate its own
        // foreign key.
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0]
        )
        try await database.writer.write { db in
            try db.execute(
                sql: "DELETE FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workout.id]
            )
        }

        let petStore = SQLiteSkillPetStore(database: database)
        let payload = try await petStore.pets(for: .owner)
        #expect(payload.owned == 1)
        let chest = try #require(payload.pets.first { $0.skill == "chest" })
        #expect(chest.owned == true)
        #expect(chest.sourceWorkoutID == "w1")
    }

    @Test("A roll outside [0, 1) is refused before the award marker is claimed")
    func invalidRollRejectedBeforeClaim() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 100, at: Self.occurredAt)

        await #expect(throws: SQLiteStoreValidationError.invalidPetRoll(skill: .chest)) {
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [.chest: 1.0]
            )
        }

        // The award marker was never claimed: an exact retry with a valid
        // roll succeeds rather than being rejected as a duplicate.
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [.chest: 0.5]
        )
    }

    // MARK: - Fixtures

    private static func workout(
        id: String,
        skill: Skill,
        xp: Double,
        at occurredAt: Date
    ) -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Session",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Session",
            startedAt: occurredAt.addingTimeInterval(-3_600),
            endedAt: occurredAt,
            attributions: [WorkoutXPAttributionPayload(skill: skill, xp: xp)],
            exercises: [
                WorkoutExercisePayload(
                    index: 0,
                    title: "Exercise",
                    templateID: "template",
                    sets: [WorkoutSetPayload(
                        index: 0,
                        type: "normal",
                        weightKilograms: 100,
                        repetitions: 5,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [WorkoutXPAttributionPayload(skill: skill, xp: xp)],
                        isScored: true,
                        message: nil
                    )]
                )
            ],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    /// Finalises the one pending Energy outcome the score commit above
    /// created, the way `SQLiteEquipmentStoreTests` does, so a won pet
    /// becomes visible.
    private static func finalizeOutcome(database: IronroadDatabase, at occurredAt: Date) async throws {
        let energyStore = SQLiteRecoveryEnergyXPStore(database: database)
        // New ingestion is terminal on return; only historical fixtures need attestation.
        if try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty { return }
        let challenge = try #require(
            try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        _ = try await energyStore.apply(RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: 50,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "skill-pet-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: occurredAt.addingTimeInterval(100),
            evidenceStatus: .complete
        ), for: .owner)
    }
}
