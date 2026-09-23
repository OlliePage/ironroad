import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite equipment")
struct SQLiteEquipmentStoreTests {
    private static let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)

    @Test("A drop is atomic, hidden while XP is pending, then equippable")
    func terminalVisibilityAndEquip() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(
            database: database,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner
        )
        let equipmentStore = SQLiteEquipmentStore(database: database)
        let workout = Self.workout()
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0.01,
            chance: 0.02,
            acquiredAt: Self.occurredAt
        )

        try await scoreStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [drop]
        )

        #expect(try await equipmentStore.state(for: .owner).items.isEmpty)
        #expect(try await scoreStore.equipmentState().ownedItemIDs == [.ironboundBarbell])

        let energyStore = SQLiteRecoveryEnergyXPStore(database: database)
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
            storeInstanceID: "equipment-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: Date(timeIntervalSince1970: 1_788_270_200),
            evidenceStatus: .complete
        ), for: .owner)

        let owned = try await equipmentStore.state(for: .owner)
        #expect(owned.items.count == 1)
        #expect(owned.items.first?.item == EquipmentCatalog.ironboundBarbell)
        #expect(owned.items.first?.isEquipped == false)

        let update = try await equipmentStore.update(
            slot: .weapon,
            itemID: .ironboundBarbell,
            at: Date(timeIntervalSince1970: 1_788_270_300),
            for: .owner
        )
        guard case .updated(let equipped) = update else {
            Issue.record("Expected equipped state, got \(update)")
            return
        }
        #expect(equipped.equippedItemIDs == [.ironboundBarbell])
        #expect(try await scoreStore.equipmentState().equippedItemIDs == [.ironboundBarbell])

        guard case .updated(let unequipped) = try await equipmentStore.update(
            slot: .weapon,
            itemID: nil,
            at: Date(timeIntervalSince1970: 1_788_270_400),
            for: .owner
        ) else {
            Issue.record("Expected unequipped state")
            return
        }
        #expect(unequipped.equippedItemIDs.isEmpty)
    }

    @Test("A failed drop insert rolls back XP, trace, debit and award key")
    func dropFailureRollsBackScore() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER reject_equipment_drop
                BEFORE INSERT ON equipment_drop
                BEGIN
                    SELECT RAISE(ABORT, 'injected equipment failure');
                END
                """)
        }
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workout()
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0,
            chance: 0.02,
            acquiredAt: Self.occurredAt
        )

        await #expect(throws: (any Error).self) {
            try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [drop]
            )
        }

        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            .allSatisfy { $0.total == 0 })
        #expect(try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 10, for: .owner).isEmpty)

        try await database.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_equipment_drop")
        }
        try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [drop]
        )
    }

    @Test("A forged drop chance is rejected before any score is written")
    func forgedChanceIsRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workout()
        let forged = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0,
            chance: 0.25,
            acquiredAt: Self.occurredAt
        )

        await #expect(throws: SQLiteEquipmentStoreError.invalidDrop) {
            try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [forged]
            )
        }
        #expect(try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 10, for: .owner).isEmpty)
    }

    private static func workout() -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: "equipment-workout",
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Chest Day",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: "equipment-workout",
            title: "Chest Day",
            startedAt: occurredAt.addingTimeInterval(-3_600),
            endedAt: occurredAt,
            attributions: [
                WorkoutXPAttributionPayload(skill: .chest, xp: 100)
            ],
            exercises: [
                WorkoutExercisePayload(
                    index: 0,
                    title: "Bench Press (Barbell)",
                    templateID: "bench-barbell",
                    sets: [WorkoutSetPayload(
                        index: 0,
                        type: "normal",
                        weightKilograms: 100,
                        repetitions: 5,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [
                            WorkoutXPAttributionPayload(skill: .chest, xp: 100)
                        ],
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
}
