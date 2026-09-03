import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let storeDate = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("SQLite stores")
struct SQLiteStoresTests {
    @Test("Rolling bests round-trip and overwrite")
    func rollingBestsRoundTrip() async throws {
        let store = SQLiteRollingBestStore(database: try IronroadDatabase.inMemory())
        try await store.save([
            "bench": .init(peak: 120, referenceValue: 118, lastObservation: storeDate)
        ], for: .owner)
        try await store.save([
            "bench": .init(peak: 125, referenceValue: 125, lastObservation: storeDate)
        ], for: .owner)

        let best = try #require(try await store.bests(forExerciseIDs: ["bench"], for: .owner)["bench"])
        #expect(best.peak == 125)
        #expect(best.referenceValue == 125)
        #expect(best.lastObservation == storeDate)
    }

    @Test("XP totals accumulate in fixed skill order")
    func xpAccumulates() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 1_000, .triceps: 330],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        let totals = try await store.totals(for: .owner)
        #expect(totals.map(\.skill) == Skill.allCases)
        #expect(totals.first { $0.skill == .chest }?.earned == 1_500)
        #expect(totals.first { $0.skill == .triceps }?.earned == 330)
    }

    @Test("A disjoint-skill retry is rejected by the award marker")
    func disjointDuplicateIsRejected() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.back: 999],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }
        #expect(try await store.totals(for: .owner).first { $0.skill == .back }?.earned == 0)
    }

    @Test("An empty append is recorded and rejects a retry")
    func emptyAppendIsRecorded() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [:],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }
    }

    @Test("Earned and granted awards remain distinct")
    func kindsAreDistinct() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 50],
            kind: .granted,
            occurredAt: storeDate,
            for: .owner
        )

        let quads = try #require(try await store.totals(for: .owner).first { $0.skill == .quads })
        #expect(quads.earned == 100)
        #expect(quads.granted == 50)
    }

    @Test("Invalid XP is rejected before claiming the award")
    func invalidXPIsRejected() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        await #expect(throws: InvalidXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.chest: -.infinity],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }

        // The invalid attempt did not consume the immutable award key.
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
    }

    @Test("XP survives reopening the database")
    func xpPersists() async throws {
        let path = NSTemporaryDirectory() + "xp-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let first = SQLiteSkillXPStore(database: try IronroadDatabase(path: path))
        try await first.append(
            workoutID: "w1",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        let second = SQLiteSkillXPStore(database: try IronroadDatabase(path: path))
        #expect(try await second.totals(for: .owner).first { $0.skill == .chest }?.earned == 1_000)
    }

    @Test("Atomic score commit cannot move bests on a duplicate")
    func scoreCommitIsAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        try await store.commit(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [
                "bench": .init(peak: 120, referenceValue: 120, lastObservation: storeDate)
            ]
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.commit(
                workoutID: "w1",
                xpBySkill: [.back: 999],
                kind: .earned,
                occurredAt: storeDate,
                rollingBests: [
                    "bench": .init(peak: 999, referenceValue: 999, lastObservation: storeDate)
                ]
            )
        }

        let best = try #require(try await store.bests(forExerciseIDs: ["bench"])["bench"])
        #expect(best.peak == 120)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first { $0.skill == .back }?.earned == 0)
    }

    @Test("An invalid Energy debit is rejected before the award key is claimed")
    func invalidEnergyDebitDoesNotConsumeAward() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let validDebit = RecoveryEnergyWorkoutDebit(
            workoutID: "w-energy",
            startedAt: storeDate.addingTimeInterval(-3_600),
            occurredAt: storeDate,
            title: "Mobility",
            cost: 20,
            formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: "w-energy",
            title: "Mobility",
            startedAt: storeDate.addingTimeInterval(-3_600),
            endedAt: storeDate,
            attributions: [],
            exercises: [],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: validDebit
        )

        await #expect(
            throws: SQLiteRecoveryEnergyWorkoutDebitError.invalidTitle
        ) {
            try await store.commit(
                workoutID: "w-energy",
                xpBySkill: [:],
                kind: .earned,
                occurredAt: storeDate,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                    workoutID: "w-energy",
                    startedAt: storeDate.addingTimeInterval(-3_600),
                    occurredAt: storeDate,
                    title: "Different title",
                    cost: 20,
                    formulaVersion: 1
                )
            )
        }

        try await store.commit(
            workoutID: "w-energy",
            xpBySkill: [:],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [:],
            workout: workout
        )
        let page = try await SQLiteRecoveryEnergyWorkoutDebitStore(
            database: database
        ).debits(after: 0, limit: 50, for: .owner)
        #expect(page.debits.map(\.debit) == [validDebit])
    }

    @Test("A failure after event-shell insertion rolls the entire initial score back")
    func testEventShellFailureRollsBackEntireInitialScore() async throws {
        let path = NSTemporaryDirectory() + "event-shell-rollback-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)
        let workout = Self.workoutWithEnergy(id: "event-shell-rollback", at: occurredAt)
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0,
            chance: WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 100),
            acquiredAt: occurredAt
        )
        let firstDatabase = try IronroadDatabase(path: path)
        let failingStore = SQLiteWorkoutScoreStore(
            database: firstDatabase,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" },
            initialScoreFailpoint: .afterEventShell
        )

        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEventShell) {
            try await failingStore.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: occurredAt,
                rollingBests: [
                    "bench": .init(
                        peak: 120,
                        referenceValue: 120,
                        lastObservation: occurredAt
                    )
                ],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrop: drop
            )
        }

        let reopened = try IronroadDatabase(path: path)
        try await reopened.writer.read { db in
            for table in [
                "xp_award", "xp_event", "workout_log", "rolling_best",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
                "equipment_drop", "game_event"
            ] {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                #expect(count == 0)
            }
        }

        let retryStore = SQLiteWorkoutScoreStore(
            database: reopened,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_cccccccccccccccccccccccccccccccc" }
        )
        try await retryStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: [
                "bench": .init(
                    peak: 120,
                    referenceValue: 120,
                    lastObservation: occurredAt
                )
            ],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: drop
        )
        try await reopened.writer.read { db in
            for table in [
                "xp_award", "xp_event", "workout_log", "rolling_best",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
                "equipment_drop", "game_event"
            ] {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                #expect(count == 1)
            }
            let eventID = try String.fetchOne(
                db,
                sql: "SELECT event_id FROM game_event"
            )
            #expect(eventID == "evt_cccccccccccccccccccccccccccccccc")
        }
    }

    private static func workoutWithEnergy(id: String, at occurredAt: Date) -> WorkoutDetailPayload {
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
