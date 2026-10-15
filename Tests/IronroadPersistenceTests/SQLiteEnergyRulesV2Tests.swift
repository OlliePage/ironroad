import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct BenchTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let bench = HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps", primaryMuscleGroup: .chest,
                                         secondaryMuscleGroups: [.triceps], isCustom: false)
        return ids.contains("bench") ? ["bench": bench] : [:]
    }
}

@Suite("SQLite Energy rules v2")
struct SQLiteEnergyRulesV2Tests {
    private let switchAt = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ days: Double) -> Date { switchAt.addingTimeInterval(days * 86_400) }

    private func workout(_ id: String, end: Date, sets: Int, weight: Double = 100) -> HevyWorkout {
        let format = ISO8601DateFormatter()
        return HevyWorkout(id: id, title: "Session \(id)", startTime: format.string(from: end.addingTimeInterval(-1_800)),
                           endTime: format.string(from: end), exercises: [
                               HevyExercise(title: "Bench", exerciseTemplateID: "bench",
                                            sets: (0..<sets).map { _ in HevySet(type: .normal, weightKg: weight, reps: 10) })
                           ])
    }

    private func processor(_ database: IronroadDatabase, _ workout: HevyWorkout, now: Date) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: BenchTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .current, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
    }

    private func process(_ database: IronroadDatabase, _ id: String, end: Date, sets: Int) async throws {
        try await processor(database, workout(id, end: end, sets: sets), now: end).process(workoutID: id)
    }

    private func debit(_ id: String, in database: IronroadDatabase) async throws -> SQLiteTestRowSnapshot? {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: """
                SELECT debit.cost, debit.formula_version, debit.effort_xp, debit.effort_reference_xp,
                       outcome.issued_energy_rules_version, award.unmodified_base_xp
                FROM recovery_energy_workout_debit debit
                JOIN recovery_energy_xp_outcome outcome ON outcome.user_id = debit.user_id AND outcome.workout_id = debit.workout_id
                JOIN workout_base_award award ON award.user_id = debit.user_id AND award.workout_id = debit.workout_id
                WHERE debit.user_id = 'owner' AND debit.workout_id = ?
                """, arguments: [id])
        }
    }

    @Test func recordingIsIdempotentAppendOnlyAndRefusesUnsupportedVersions() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await SQLiteRecoveryEnergyRules.schedule(in: database) == .v1Only)
        #expect(try await SQLiteRecoveryEnergyRules.record(version: 1, at: day(-1), in: database) == .v1Only)
        let v2 = try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        #expect(v2.epochs == [.init(schemaVersion: 2, effectiveFrom: switchAt)])
        // A restart with the same version keeps the original switch time.
        #expect(try await SQLiteRecoveryEnergyRules.record(version: 2, at: day(1), in: database) == v2)
        // Rolling back is another dated epoch; history is never rewritten.
        let rolledBack = try await SQLiteRecoveryEnergyRules.record(version: 1, at: day(2), in: database)
        #expect(rolledBack.epochs.map(\.schemaVersion) == [2, 1])
        await #expect(throws: RecoveryEnergyValidationError.self) {
            try await SQLiteRecoveryEnergyRules.record(version: 9, at: day(3), in: database)
        }
    }

    @Test func debitPagesPublishTheRulesHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let page = try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database).debits(after: 0, limit: 10, for: .owner)
        #expect(page.energyRulesEpochs == [])
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        let after = try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database).debits(after: 0, limit: 10, for: .owner)
        #expect(after.energyRulesSchedule?.rules(at: day(1)) == .v2)
        #expect((try? after.validated(after: 0)) != nil)
    }

    @Test func aWorkoutAfterTheSwitchCostsItsEffortRelativeToTheOwnMedianAndKeepsItWhenEdited() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        for (index, id) in ["ref-1", "ref-2", "ref-3"].enumerated() {
            try await process(database, id, end: day(Double(index) + 1), sets: 10)
        }
        // Too few previous sessions: the reference sessions themselves fall back to duration.
        let first = try #require(try await debit("ref-1", in: database))
        #expect(first["cost"] as Int == 14)
        #expect(first["formula_version"] as Int == 2)
        #expect(first.optional("effort_reference_xp") as Double? == nil)
        #expect(first["issued_energy_rules_version"] as Int == 2)

        try await process(database, "hard", end: day(4), sets: 20)
        let hard = try #require(try await debit("hard", in: database))
        let effort = try #require(hard.optional("effort_xp") as Double?)
        let reference = try #require(hard.optional("effort_reference_xp") as Double?)
        #expect(effort == hard["unmodified_base_xp"] as Double)
        var references: [Double] = []
        for id in ["ref-1", "ref-2", "ref-3"] {
            references.append(try #require(try await debit(id, in: database))["unmodified_base_xp"])
        }
        #expect(reference == references.sorted()[1])
        let expected = RecoveryEnergyCalculator.workoutCost(effortXP: effort, referenceEfforts: references,
                                                            startedAt: nil, endedAt: nil, rules: .v2).cost
        #expect(hard["cost"] as Int == expected)
        #expect(expected > 35, "a harder-than-median session costs more than any v1 debit")

        // An edit rescores the sets but never reprices the stored debit.
        try await processor(database, workout("hard", end: day(4), sets: 5), now: day(4.5))
            .reingest(workoutID: "hard", causeKey: "hard-edit", at: day(4.5))
        let edited = try #require(try await debit("hard", in: database))
        #expect(edited["cost"] as Int == hard["cost"] as Int)
        #expect(edited.optional("effort_xp") as Double? == effort)
    }

    @Test func workoutsBeforeTheSwitchKeepTheV1DurationCost() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(database, "before", end: day(-1), sets: 20)
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        let before = try #require(try await debit("before", in: database))
        #expect(before["cost"] as Int == 14)
        #expect(before["formula_version"] as Int == 1)
        #expect(before.optional("effort_xp") as Double? == nil)
        #expect(before["issued_energy_rules_version"] as Int == 1)
    }

    /// The phone attests only when the challenge names the rules its own
    /// schedule has in force at the workout's start. Rules v3 prices with
    /// formula 1, so the formula version cannot say which era issued it.
    @Test func eachChallengeNamesTheRulesInForceAtItsWorkoutsStart() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(database, "in-v1", end: day(-1), sets: 5)
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        try await process(database, "in-v2", end: day(1), sets: 5)
        try await SQLiteRecoveryEnergyRules.record(version: 3, at: day(2), in: database)
        try await process(database, "in-v3", end: day(3), sets: 5)
        var issued: [Int] = []
        for (id, formula) in [("in-v1", 1), ("in-v2", 2), ("in-v3", 1)] {
            let row = try #require(try await debit(id, in: database))
            #expect(row["formula_version"] as Int == formula, "\(id) priced by formula \(formula)")
            issued.append(row["issued_energy_rules_version"])
        }
        #expect(issued == [1, 2, 3])
        let schedule = try await SQLiteRecoveryEnergyRules.schedule(in: database)
        #expect(schedule.rules(at: day(3).addingTimeInterval(-1_800)).schemaVersion == issued[2])
    }

    @Test func aNegativeSnapshotIsStoredAndProjectedAcrossTheSwitch() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteRecoveryEnergyRules.record(version: 2, at: switchAt, in: database)
        let snapshots = SQLiteRecoveryEnergySnapshotStore(database: database)
        let payload = RecoveryEnergySnapshotUploadPayload(
            snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 4,
            energyRulesVersion: 2, balance: -20, asOf: day(1), workoutCursor: 0, passiveAnchor: switchAt)
        let result = try await snapshots.store(payload, body: APIJSONCoding.encode(payload), receivedAt: day(1), for: .owner)
        guard case .stored = result else { Issue.record("negative v2 snapshot refused: \(result)"); return }
        let estimate = try await database.writer.read { db in
            try shadowEstimate(workoutID: "next", startedAt: day(1).addingTimeInterval(13 * 3_600), at: day(2),
                               for: .owner, in: db)
        }
        // Ticks at 30 h and 36 h after the switch anchor: -20 + 2.
        #expect(estimate.balance == -18)
        #expect(estimate.ticks == 2)
        #expect(estimate.tier == .exhausted)
    }
}
