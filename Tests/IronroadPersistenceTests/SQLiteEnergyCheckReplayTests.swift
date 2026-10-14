import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct EnergyCheckTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let values = [
            "bench": HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps", primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false),
            "back": HevyExerciseTemplate(id: "back", title: "Row", type: "weight_reps", primaryMuscleGroup: .upperBack, secondaryMuscleGroups: [], isCustom: false),
            "0222DB42": HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration", primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        ]
        return values.filter { ids.contains($0.key) }
    }
}

@Suite("Energy check whole-account replay")
struct SQLiteEnergyCheckReplayTests {
    let at = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [7, 100])
    func completeVectorIncludesSuffixBonusActivitiesDecayClampAndFloorOnlySkills(balance: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(database, id: "old-peak", at: at.addingTimeInterval(-60 * 86400), sets: 20, back: true)
        try await process(database, id: "checked", at: at.addingTimeInterval(-86400), sets: 3, cardio: true, cached: true)
        try await process(database, id: "later", at: at.addingTimeInterval(-43200), sets: 3)
        try await database.writer.write { db in
            // Historical materialisation drift before the causal anchor:
            // a removed day is recreated and a stale day disappears. This is
            // deliberately not a new workout or check-owned XP adjustment.
            try db.execute(sql: "DELETE FROM skill_decay_event WHERE user_id='owner' AND skill='back'")
            try db.execute(sql: "INSERT INTO skill_decay_event(user_id,skill,evaluated_day,xp_removed,occurred_at) VALUES ('owner','quads','-1',20,0)")
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { at })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first)
        let evidence = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
            challenge: challenge.challenge, preWorkoutBalance: balance, energyRulesVersion: 1, storeInstanceID: "phone",
            ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor, computedAt: at, evidenceStatus: .complete)
        try await database.writer.write { db throws -> Void in
            let before = try readEnergyHistoryContributions(in: db, for: .owner)
            let shown = try readTotals(in: db, for: .owner)
            let receipt = try Row.fetchAll(db, sql: "SELECT * FROM game_event_skill_award ORDER BY event_id,skill")
            let origins = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount ORDER BY source_kind,source_id,skill,component")
            let result = try applyEnergyCheck(workoutID: "checked", evidence: .init(balance: balance, source: .phoneAttestation, attestation: evidence),
                at: at, for: .owner, in: db, bodyMassResolver: { _, _, _ in 80 })
            guard case .changed(let checkID, let floored) = result else { Issue.record("Missing changed check"); return }
            let after = try readEnergyHistoryContributions(in: db, for: .owner)
            let changes = Set(before.keys).union(after.keys).filter { (before[$0]?.amount ?? 0) != (after[$0]?.amount ?? 0) }
            #expect(changes.contains { $0.sourceID == "later" && $0.component == "earned" })
            #expect(changes.contains { $0.sourceID == "later" && $0.component == "muscleMemory" })
            if balance == 100 {
                #expect(changes.contains { $0.sourceID == "later" && $0.component == "muscleMemory" &&
                    (after[$0]?.amount ?? 0) < (before[$0]?.amount ?? 0) }, "An upward check can shrink a later catch-up bonus")
            }
            #expect(changes.contains { $0.sourceID.hasPrefix("activity-") })
            #expect(changes.contains { $0.sourceKind == "decay" && (before[$0]?.occurredAt ?? after[$0]!.occurredAt) < at.addingTimeInterval(-86400) })
            #expect(changes.contains { $0.sourceKind == "balanceClamp" && $0.skill == .quads })
            #expect(floored.contains(.back), "A check protects skills outside its own workout")
            let header = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_check WHERE user_id='owner' AND id=?", arguments: [checkID]))
            let operation: String = header["operation_key"]
            let adjustments = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment WHERE user_id='owner' AND operation_key=?", arguments: [operation])
            #expect(adjustments.count == changes.count)
            for key in changes {
                let saved = try #require(adjustments.first { ($0["source_kind"] as String) == key.sourceKind && ($0["source_id"] as String) == key.sourceID && ($0["skill"] as String) == key.skill.rawValue && ($0["component"] as String) == key.component })
                #expect(saved["amount"] as Double == (after[key]?.amount ?? 0) - (before[key]?.amount ?? 0))
                #expect(saved["after_amount"] as Double == after[key]?.amount ?? 0)
                #expect(saved["revision"] as Int64 > 0)
            }
            let final = try readTotals(in: db, for: .owner)
            let metadata = try JSONDecoder().decode(EnergyCheckTotals.self, from: Data((header["final_totals_json"] as String).utf8))
            let runJSON = try #require(try String.fetchOne(db, sql: "SELECT levels_changed_json FROM projection_run WHERE user_id=? AND id=?", arguments: [UserID.owner.rawValue, header["projection_run_id"] as Int64]))
            let runChanges = try JSONDecoder().decode([String: [String: Int]].self, from: Data(runJSON.utf8))
            #expect(runChanges.contains { ($0.value["after"] ?? 0) < ($0.value["before"] ?? 0) }, "The replay receipt remains uncapped")
            for total in final {
                let saved = try #require(metadata.skills.first { $0.skill == total.skill })
                #expect(saved.afterRaw == total.earned + total.granted + total.muscleMemory - total.decayed)
                #expect(saved.afterTotal == total.total && saved.afterLevel == total.level)
                #expect(saved.affected == changes.contains { $0.skill == total.skill })
                var parts: [Double] = []
                for row in try Row.fetchAll(db, sql: "SELECT amount FROM energy_history_origin_amount WHERE user_id='owner' AND skill=? UNION ALL SELECT amount FROM energy_history_adjustment WHERE user_id='owner' AND skill=?", arguments: [total.skill.rawValue,total.skill.rawValue]) { parts.append(row["amount"]) }
                for (key, value) in after where key.skill == total.skill {
                    if try !energyHistoryHasSource(kind: key.sourceKind, id: key.sourceID, in: db, for: .owner) { parts.append(value.amount) }
                }
                let sum = parts.reduce(0, +)
                // Validation only: every real change was stored by exact comparison.
                // This bound accounts for summing the complete displayed history.
                let scale = max(1, parts.reduce(0) { $0 + abs($1) })
                #expect(abs(sum - total.total) <= scale.ulp * Double(max(1, parts.count * 4)))
            }
            for old in shown { #expect(final.first { $0.skill == old.skill }!.level >= old.level) }
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM game_event_skill_award ORDER BY event_id,skill") == receipt)
            for origin in origins {
                let key: [String] = [origin["source_kind"], origin["source_id"], origin["skill"], origin["component"]]
                let saved = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_origin_amount WHERE user_id='owner' AND source_kind=? AND source_id=? AND skill=? AND component=?", arguments: StatementArguments(key)))
                #expect(saved == origin)
            }
            let immutable = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY source_kind,source_id,skill,component,revision")
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: at, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
            #expect(try readTotals(in: db, for: .owner) == final)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY source_kind,source_id,skill,component,revision") == immutable)
        }
    }

    func process(_ database: IronroadDatabase, id: String, at end: Date, sets: Int,
                         back: Bool = false, cardio: Bool = false, cached: Bool = false, user: UserID = .owner) async throws {
        let format = ISO8601DateFormatter()
        let liftingSets = (0..<sets).map { _ in HevySet(type: .normal, weightKg: 100, reps: 10) }
        var exercises = [HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: liftingSets)]
        if back { exercises.append(.init(title: "Row", exerciseTemplateID: "back", sets: liftingSets)) }
        if cardio { exercises.append(.init(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [.init(type: .normal, distanceMeters: 1000, durationSeconds: 300)])) }
        let workout = HevyWorkout(id: id, title: "Check replay", startTime: format.string(from: end.addingTimeInterval(-1800)),
            endTime: format.string(from: end), exercises: exercises)
        try await ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: EnergyCheckTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: cached ? .energyEvidence : .immediateNeutral, now: { end }, user: user, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .current, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
            .process(workoutID: id)
    }
}
