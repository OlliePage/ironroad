import HevyKit
import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite equipment")
struct SQLiteEquipmentStoreTests {
    private static let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)
    private static let later = Date(timeIntervalSince1970: 1_788_270_500)
    private static let pendingWorkoutID = "equipment-workout-pending"

    @Test("A drop is atomic, hidden while XP is pending, then equippable")
    func terminalVisibilityAndEquip() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(
            database: database,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            pilotDropRoll: { 0.999 }
        )
        let equipmentStore = SQLiteEquipmentStore(database: database)
        let workout = Self.workout()
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0.0001,
            chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 100),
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
            copyID: nil,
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
            copyID: nil,
            at: Date(timeIntervalSince1970: 1_788_270_400),
            for: .owner
        ) else {
            Issue.record("Expected unequipped state")
            return
        }
        #expect(unequipped.equippedItemIDs.isEmpty)
    }

    @Test("Equipping a named copy wears that copy, not another")
    func equipNamedCopy() async throws {
        let (store, first, second) = try await twoTerminalBarbells()
        guard case .updated(let state) = try await store.update(
            slot: .weapon, itemID: .ironboundBarbell,
            copyID: second, at: Self.later, for: .owner
        ) else { Issue.record("expected update"); return }
        #expect(state.items.first { $0.isEquipped }?.copyID == second)
        #expect(state.items.first { $0.copyID == first }?.isEquipped == false)
    }

    @Test("An item-only request equips the oldest held copy")
    func legacyEquipsOldest() async throws {
        let (store, first, _) = try await twoTerminalBarbells()
        guard case .updated(let state) = try await store.update(
            slot: .weapon, itemID: .ironboundBarbell,
            copyID: nil, at: Self.later, for: .owner
        ) else { Issue.record("expected update"); return }
        #expect(state.items.first { $0.isEquipped }?.copyID == first)
    }

    @Test("Discarding the worn copy unequips it in the same transaction and keeps its record")
    func discardWorn() async throws {
        let (store, first, second) = try await twoTerminalBarbells()
        _ = try await store.update(
            slot: .weapon, itemID: .ironboundBarbell,
            copyID: first, at: Self.later, for: .owner
        )
        guard case .discarded(let state) = try await store.discard(
            copyID: first, at: Self.later, for: .owner
        ) else { Issue.record("expected discard"); return }
        #expect(state.items.map(\.copyID) == [second])
        #expect(state.equippedItemIDs.isEmpty)
    }

    @Test("Discarding twice is harmless, and unknown or pending copies are not found")
    func discardIdempotentAndBounded() async throws {
        let (store, first, _) = try await twoTerminalBarbells()
        guard case .discarded(let once) = try await store.discard(copyID: first, at: Self.later, for: .owner),
              case .discarded(let twice) = try await store.discard(copyID: first, at: Self.later, for: .owner)
        else { Issue.record("expected discards"); return }
        #expect(once == twice)
        #expect(try await store.discard(copyID: "ironbound_barbell@nope", at: Self.later, for: .owner) == .notFound)
        #expect(try await store.discard(copyID: pendingBarbellCopyID(), at: Self.later, for: .owner) == .notFound)
    }

    @Test("A discarded copy cannot be equipped")
    func discardedNotEquippable() async throws {
        let (store, first, _) = try await twoTerminalBarbells()
        _ = try await store.discard(copyID: first, at: Self.later, for: .owner)
        #expect(try await store.update(
            slot: .weapon, itemID: .ironboundBarbell, copyID: first,
            at: Self.later, for: .owner
        ) == .itemNotOwned)
    }

    @Test("Dropping the worn copy removes the XP boost on the next workout")
    func discardWornRemovesXPBoost() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteEquipmentStore(database: database)
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let copyID = try await ownTerminalBarbell(workoutID: "equipment-workout-boost", in: database)

        guard case .updated = try await store.update(
            slot: .weapon, itemID: .ironboundBarbell, copyID: copyID,
            at: Self.later, for: .owner
        ) else { Issue.record("expected update"); return }
        #expect(try await scoreStore.equipmentState().equippedItemIDs == [.ironboundBarbell])

        guard case .discarded = try await store.discard(copyID: copyID, at: Self.later, for: .owner) else {
            Issue.record("expected discard"); return
        }
        #expect(try await scoreStore.equipmentState().equippedItemIDs.isEmpty)
    }

    /// Commits a Barbell drop tied to `workoutID` and finalizes its Energy XP
    /// outcome so the copy becomes terminal (owned, app-visible). Mirrors the
    /// setup in `terminalVisibilityAndEquip`. Returns the copy id.
    @discardableResult
    private func ownTerminalBarbell(
        workoutID: String,
        acquiredAt: Date? = nil,
        in database: IronroadDatabase
    ) async throws -> String {
        let dropAt = acquiredAt ?? Self.occurredAt
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: workoutID, occurredAt: dropAt)
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0.0001,
            chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 100),
            acquiredAt: dropAt
        )
        try await scoreStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: dropAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [drop]
        )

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
            computedAt: dropAt.addingTimeInterval(200),
            evidenceStatus: .complete
        ), for: .owner)

        return "\(EquipmentItemID.ironboundBarbell.rawValue)@\(workoutID)"
    }

    /// Commits a Barbell drop tied to `Self.pendingWorkoutID` and leaves its
    /// Energy XP outcome pending, so the copy exists but stays invisible
    /// (`readEquipmentState` hides pending-workout copies).
    private func ownPendingBarbell(in database: IronroadDatabase) async throws {
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: Self.pendingWorkoutID, occurredAt: Self.occurredAt)
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0.0001,
            chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 100),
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
    }

    /// Two terminal (owned, equippable) Barbell copies from two different
    /// workouts, plus one pending copy (`pendingBarbellCopyID()`) that stays
    /// hidden. Returns the store and the copy ids in acquisition order.
    private func twoTerminalBarbells() async throws -> (SQLiteEquipmentStore, String, String) {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteEquipmentStore(database: database)
        let first = try await ownTerminalBarbell(
            workoutID: "equipment-workout-first",
            acquiredAt: Self.occurredAt,
            in: database
        )
        let second = try await ownTerminalBarbell(
            workoutID: "equipment-workout-second",
            acquiredAt: Self.occurredAt.addingTimeInterval(60),
            in: database
        )
        try await ownPendingBarbell(in: database)
        return (store, first, second)
    }

    /// A copy id whose source workout's Energy XP outcome is still pending,
    /// so it must never be equippable, discardable, or visible. Deterministic
    /// from `Self.pendingWorkoutID`, which `twoTerminalBarbells` seeds.
    private func pendingBarbellCopyID() -> String {
        "\(EquipmentItemID.ironboundBarbell.rawValue)@\(Self.pendingWorkoutID)"
    }

    @Test("A discarded copy stays discarded after its workout is replayed or corrected")
    func discardedCopyStaysDiscardedAfterReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        let workoutID = "equipment-workout-replay"
        let processor = Self.replayProcessor(database: database, workoutID: workoutID)

        try await processor.process(workoutID: workoutID)

        let energyStore = SQLiteRecoveryEnergyXPStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }
        )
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
            storeInstanceID: "equipment-replay-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: Self.occurredAt.addingTimeInterval(200),
            evidenceStatus: .complete
        ), for: .owner)

        let equipmentStore = SQLiteEquipmentStore(database: database)
        let copyID = "\(EquipmentItemID.ironboundBarbell.rawValue)@\(workoutID)"
        guard case .discarded = try await equipmentStore.discard(
            copyID: copyID, at: Self.later, for: .owner
        ) else {
            Issue.record("expected discard")
            return
        }

        // Replay/correction: the same source workout, re-ingested exactly the
        // way a Hevy edit reaches the store (`ScoringWorkoutProcessor
        // .reingest`), never a hand-written second INSERT.
        _ = try await processor.reingest(
            workoutID: workoutID,
            causeKey: "equipment-replay-correction",
            at: Self.later.addingTimeInterval(100)
        )

        #expect(try await equipmentStore.state(for: .owner).items.isEmpty)
        let discardedAt = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: """
                    SELECT discarded_at FROM equipment_drop
                    WHERE user_id = ? AND source_workout_id = ? AND item_id = ?
                    """,
                arguments: [UserID.owner.rawValue, workoutID, EquipmentItemID.ironboundBarbell.rawValue]
            )
        }
        #expect(discardedAt != nil)
    }

    /// A full `ScoringWorkoutProcessor` over a real Hevy fixture, forced to
    /// always drop the Barbell (`dropRoll` near zero), so `reingest` below
    /// exercises the actual replay path rather than a second hand-rolled
    /// `commit`.
    private static func replayProcessor(
        database: IronroadDatabase,
        workoutID: String
    ) -> ScoringWorkoutProcessor {
        let formatter = ISO8601DateFormatter()
        let workout = HevyWorkout(
            id: workoutID,
            title: "Replay fixture",
            startTime: formatter.string(from: occurredAt.addingTimeInterval(-1_800)),
            endTime: formatter.string(from: occurredAt),
            exercises: [
                HevyExercise(
                    title: "Recorded exercise",
                    exerciseTemplateID: "exercise",
                    sets: (0..<12).map { _ in HevySet(type: .normal, weightKg: 80, reps: 8) }
                )
            ]
        )
        return ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: EquipmentReplayTemplates(values: ["exercise": HevyExerciseTemplate(
                id: "exercise", title: "Recorded exercise", type: "weight_reps",
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false
            )]),
            scoreStore: SQLiteWorkoutScoreStore(
                database: database,
                bodyMassResolver: { _, _, _ in 80 },
                now: { occurredAt },
                user: .owner,
                pilotDropRoll: { 0.999 }
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.0001 }
        )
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
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout()
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0,
            chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 100),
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
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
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

    private static func workout(
        id: String = "equipment-workout",
        occurredAt: Date = occurredAt
    ) -> WorkoutDetailPayload {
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

private struct EquipmentReplayTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}
