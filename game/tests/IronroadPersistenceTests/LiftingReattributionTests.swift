import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct ReattributionTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}

@Suite("Lifting reattribution of stored history")
struct LiftingReattributionTests {
    let at = Date(timeIntervalSince1970: 1_800_000_000)

    static let chestOnlyBench = HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps",
        primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)
    static let evidenceBench = HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps",
        primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)
    static let row = HevyExerciseTemplate(id: "row", title: "Row", type: "weight_reps",
        primaryMuscleGroup: .upperBack, secondaryMuscleGroups: [.biceps], isCustom: false)
    static let rowingMachine = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
        primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
    static let oldTemplates = ["bench": chestOnlyBench, "row": row, "0222DB42": rowingMachine]
    static let newTemplates = ["bench": evidenceBench, "row": row, "0222DB42": rowingMachine]

    @Test("Reattributing to new cached templates agrees with a fresh import under them")
    func agreesWithFreshIngest() async throws {
        let reattributed = try IronroadDatabase.inMemory()
        try await history(reattributed, templates: Self.oldTemplates)
        try await cache(Self.newTemplates, in: reattributed)
        let report = try await store(reattributed).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)

        let fresh = try IronroadDatabase.inMemory()
        try await history(fresh, templates: Self.newTemplates)

        expectSame(try await projection(reattributed), try await projection(fresh))
        #expect(report.workoutsExamined == 2 && report.exercisesExamined == 5 && report.exercisesChanged == 3)
        let bench = try #require(report.workouts.first?.exercises.first)
        #expect(bench.templateID == "bench" && bench.changed)
        #expect(bench.sharesBefore == ["chest": 1.0])
        #expect(bench.sharesAfter == ["chest": 1.0, "triceps": 0.33, "shoulders": 0.33])
        let triceps = try #require(report.skills.first { $0.skill == "triceps" })
        #expect(triceps.xpBefore == 0 && triceps.xpAfter > 0)
        #expect(report.projectionRunID > 0)
    }

    @Test("An injected split is what replay scores, and repeated templates share one split")
    func injectedSplitDrivesReplay() async throws {
        let rule: LiftingAttributionRule = { template in
            template.id == "bench" ? [.chest: 0.5, .triceps: 0.5, .shoulders: 0.25] : [.back: 0.8, .biceps: 0.4]
        }
        let reattributed = try IronroadDatabase.inMemory()
        try await history(reattributed, templates: Self.oldTemplates)
        try await cache(Self.oldTemplates, in: reattributed)
        _ = try await store(reattributed).reattributeLifting(operationID: "injected", now: at, dryRun: false, for: .owner,
                                                            attribution: rule)
        let shares = try await reattributed.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT exercise_index, skill, share FROM workout_exercise_attribution WHERE workout_id = 'first' ORDER BY exercise_index, skill")
                .reduce(into: [Int: [String: Double]]()) { $0[$1["exercise_index"], default: [:]][$1["skill"]] = $1["share"] }
        }
        #expect(shares[0] == ["chest": 0.5, "triceps": 0.5, "shoulders": 0.25])
        #expect(shares[2] == shares[0], "A template used twice in one workout keeps one split")
        #expect(shares[1] == ["back": 0.8, "biceps": 0.4])

        // The same split written by hand and replayed from scratch.
        let expected = try IronroadDatabase.inMemory()
        try await history(expected, templates: Self.oldTemplates)
        try await expected.writer.write { db in
            for workout in ["first", "second"] {
                for (index, template) in try Row.fetchAll(db, sql: "SELECT exercise_index, template_id FROM workout_exercise WHERE workout_id = ?", arguments: [workout])
                    .map({ ($0["exercise_index"] as Int, $0["template_id"] as String) }) {
                    try db.execute(sql: "DELETE FROM workout_exercise_attribution WHERE workout_id = ? AND exercise_index = ?", arguments: [workout, index])
                    try writeWorkoutExerciseAttribution([index: rule(Self.oldTemplates[template]!)], workoutID: workout, to: db, for: .owner)
                }
            }
            _ = try performReplay(anchor: nil, reason: .devReplay, now: at, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
        }
        expectSame(try await projection(reattributed), try await projection(expected))
    }

    @Test("A second run under the same operation name changes nothing and returns the first report")
    func operationIsIdempotent() async throws {
        let database = try IronroadDatabase.inMemory()
        try await history(database, templates: Self.oldTemplates)
        try await cache(Self.newTemplates, in: database)
        let first = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)
        let applied = try await everyTable(database)
        let again = try await store(database).reattributeLifting(operationID: "evidence-split", now: at.addingTimeInterval(60),
                                                                dryRun: false, for: .owner, attribution: { _ in [.core: 1] })
        #expect(again == first)
        #expect(try await everyTable(database) == applied)
        let before = try await database.writer.read { db in
            try #require(try String.fetchOne(db, sql: "SELECT before_json FROM lifting_reattribution_operation WHERE operation_id = 'evidence-split'"))
        }
        let restored = try JSONDecoder().decode(LiftingReattributionBefore.self, from: Data(before.utf8))
        #expect(restored.shares.filter { $0.exerciseIndex == 0 && $0.workoutID == "first" }.map(\.skill) == ["chest"])
    }

    @Test("A dry run reports the change and leaves every table exactly as it was")
    func dryRunRollsBack() async throws {
        let database = try IronroadDatabase.inMemory()
        try await history(database, templates: Self.oldTemplates, policy: .energyEvidence)
        try await cache(Self.newTemplates, in: database)
        let before = try await everyTable(database)
        let rehearsal = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: true, for: .owner)
        #expect(try await everyTable(database) == before)
        #expect(rehearsal.dryRun && rehearsal.exercisesChanged == 3 && rehearsal.rebasedWorkouts.count == 2)
        let applied = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)
        #expect(!applied.dryRun)
        // Replay sums per-skill dictionaries, so a repeat can differ in the
        // last bit; everything else in the rehearsal must match the real run.
        let rehearsed = try JSONSerialization.jsonObject(with: try rehearsal.printableJSON())
        let committed = try JSONSerialization.jsonObject(with: try applied.printableJSON())
        #expect(sameJSON(committed, rehearsed, ignoring: "dryRun"))
    }

    @Test("A frozen display copy is redrawn with the new split and needs no adjustment; activity copies are untouched")
    func frozenCopiesAreRebased() async throws {
        let database = try IronroadDatabase.inMemory()
        try await history(database, templates: Self.oldTemplates, policy: .energyEvidence, cardio: true)
        try await cache(Self.newTemplates, in: database)
        let identity = ["captured_at", "occurred_at", "capture_reason", "energy_workout_id", "schema_version"]
        let original = try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_source WHERE source_kind = 'award' AND source_id = 'first'"))
            return identity.map { (row[$0] as DatabaseValue).description }
        }
        let activity = try await activityHistory(database)
        #expect(!activity.sources.isEmpty, "The fixture must publish a frozen activity copy")
        let report = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)
        #expect(report.rebasedWorkouts.map(\.workoutID) == ["first", "second"])
        #expect(report.notRebased.isEmpty)
        let rebased = try #require(report.rebasedWorkouts.first)
        #expect(rebased.displayXPBefore["triceps"] == nil && (rebased.displayXPAfter["triceps"] ?? 0) > 0)

        try await database.writer.write { db in
            let source = try #require(try Row.fetchOne(db, sql: "SELECT * FROM energy_history_source WHERE source_kind = 'award' AND source_id = 'first'"))
            #expect(identity.map { (source[$0] as DatabaseValue).description } == original)
            let display = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data((source["display_json"] as String).utf8))
            var shown: [String: Double] = [:]
            for exercise in display.exercises {
                for set in exercise.sets {
                    for share in set.attributions { shown["\(exercise.index)/\(set.index)/\(share.skill)"] = share.xp }
                }
            }
            // Neutral Energy (1/1): the frozen per-set split is the replayed trace.
            let trace = try Row.fetchAll(db, sql: "SELECT exercise_index, set_index, skill, xp FROM workout_set_xp WHERE workout_id = 'first'")
            #expect(Set(shown.keys) == Set(trace.map { "\($0["exercise_index"] as Int)/\($0["set_index"] as Int)/\($0["skill"] as String)" }))
            for row in trace {
                let key = "\(row["exercise_index"] as Int)/\(row["set_index"] as Int)/\(row["skill"] as String)"
                #expect(abs((shown[key] ?? -1) - (row["xp"] as Double)) < 1e-9)
            }
            #expect(shown.keys.contains { $0.hasSuffix("/triceps") })
            let current = try readEnergyHistoryContributions(in: db, for: .owner).filter { $0.key.sourceKind == "award" && $0.key.sourceID == "first" }
            let origins = try Row.fetchAll(db, sql: "SELECT skill, component, amount FROM energy_history_origin_amount WHERE source_kind = 'award' AND source_id = 'first'")
            #expect(origins.count == current.count)
            for row in origins {
                let key = EnergyHistoryKey(sourceKind: "award", sourceID: "first", skill: Skill(rawValue: row["skill"])!, component: row["component"])
                #expect(current[key]?.amount == row["amount"] as Double)
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE source_id IN ('first', 'second')") == 0)
            _ = try performReplay(anchor: nil, reason: .devReplay, now: at.addingTimeInterval(60), in: db, for: .owner,
                                  bodyMassResolver: { _, _, _ in 80 })
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE source_id IN ('first', 'second')") == 0)
        }
        // The skill page shows the corrected split per exercise, not a folded line.
        let ledger = try await SQLiteSkillLedgerStore(database: database).entries(for: .triceps, awardLimit: 100, user: .owner).entries
        #expect(ledger.contains { $0.workoutID == "first" && $0.exerciseIndex == 0 && $0.xp > 0 })
        #expect(!ledger.contains { $0.kind == SkillLedgerEntryKind.projectionAdjustment })
        let after = try await activityHistory(database)
        #expect(after.sources == activity.sources && after.origins == activity.origins)
        #expect(Set(activity.adjustments).isSubset(of: Set(after.adjustments)))
        #expect(after.adjustments.count == activity.adjustments.count, "Reattribution leaves an activity's credit unchanged")
    }

    @Test("A workout an Energy check adjusted keeps its check record and gets an ordinary adjustment instead")
    func energyCheckedCopyIsNotRebased() async throws {
        let database = try IronroadDatabase.inMemory()
        // The checked workout is the latest, so its check alters no other
        // workout's contributions and the earlier copy has no check rows.
        try await process(database, id: "earlier", at: at.addingTimeInterval(-2 * 86_400), templates: Self.oldTemplates, policy: .energyEvidence)
        try await process(database, id: "checked", at: at.addingTimeInterval(-86_400), templates: Self.oldTemplates, policy: .energyEvidence)
        let energy = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { at })
        let challenge = try #require(try await energy.pendingChallenges(limit: 50, for: .owner).challenges.first { $0.workoutID == "checked" })
        let evidence = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
            challenge: challenge.challenge, preWorkoutBalance: 7, energyRulesVersion: 1, storeInstanceID: "phone",
            ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor, computedAt: at, evidenceStatus: .complete)
        try await database.writer.write { db in
            let result = try applyEnergyCheck(workoutID: "checked", evidence: .init(balance: 7, source: .phoneAttestation, attestation: evidence),
                                              at: at, for: .owner, in: db, bodyMassResolver: { _, _, _ in 80 })
            guard case .changed = result else { Issue.record("The fixture check must change the workout"); return }
        }
        let checkRows = try await rows(database, "SELECT * FROM energy_history_adjustment WHERE source_id = 'checked' AND operation_kind = 'energyCheck'")
        let source = try await rows(database, "SELECT * FROM energy_history_source WHERE source_id = 'checked'")
        #expect(!checkRows.isEmpty)
        try await cache(Self.newTemplates, in: database)
        let report = try await store(database).reattributeLifting(operationID: "evidence-split", now: at.addingTimeInterval(60), dryRun: false, for: .owner)
        #expect(report.notRebased.map(\.workoutID) == ["checked"])
        #expect(report.rebasedWorkouts.map(\.workoutID) == ["earlier"])
        #expect(try await rows(database, "SELECT * FROM energy_history_adjustment WHERE source_id = 'checked' AND operation_kind = 'energyCheck'") == checkRows)
        #expect(try await rows(database, "SELECT * FROM energy_history_source WHERE source_id = 'checked'") == source)
        let folded = try await rows(database, """
            SELECT * FROM energy_history_adjustment WHERE source_id = 'checked' AND skill = 'triceps'
              AND operation_key = 'projection:\(report.projectionRunID)'
            """)
        #expect(folded.count == 1)
    }

    private func shares(_ database: IronroadDatabase, of templateID: String) async throws -> [[String: Double]] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT a.workout_id || ' ' || a.exercise_index AS place, a.skill, a.share
                FROM workout_exercise_attribution a
                JOIN workout_exercise e ON e.workout_id = a.workout_id AND e.exercise_index = a.exercise_index
                WHERE e.template_id = ?
                """, arguments: [templateID])
            return Dictionary(grouping: rows) { $0["place"] as String }.sorted { $0.key < $1.key }.map { _, rows in
                Dictionary(uniqueKeysWithValues: rows.map { ($0["skill"] as String, $0["share"] as Double) })
            }
        }
    }

    @Test("A template missing from the cache keeps its split and is listed, and the rest is divided again")
    func missingTemplateKeepsItsSplit() async throws {
        let database = try IronroadDatabase.inMemory()
        try await history(database, templates: Self.oldTemplates)
        try await cache(["bench": Self.evidenceBench], in: database)
        let rows = try await shares(database, of: "row")
        #expect(rows.count == 2)
        func run(dryRun: Bool = false) async throws -> LiftingReattributionReport {
            try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: dryRun, for: .owner)
        }
        #expect(try await run(dryRun: true).templatesMissing?.count == 2, "The operator sees it before anything is written")
        let report = try await run()
        #expect(try await shares(database, of: "bench") == Array(repeating: ["chest": 1.0, "triceps": 0.33, "shoulders": 0.33], count: 3))
        #expect(try await shares(database, of: "row") == rows)
        #expect(report.templatesMissing?.map(\.workoutID) == ["first", "second"])
        #expect(report.templatesMissing?.map(\.exerciseIndex) == [1, 1] && report.templatesMissing?.map(\.templateID) == ["row", "row"])

        // A report stored before there was a list still reads.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE lifting_reattribution_operation SET report_json = json_remove(report_json, '$.templatesMissing')")
        }
        #expect(try await run().templatesMissing == nil)
    }

    @Test("An exercise made in Ironroad is never looked up: it keeps the split its workout was paid with")
    func ownExerciseKeepsItsSplit() async throws {
        let id = "own-3f2504e0-4f89-41d3-9a0c-0305e82c33aa"
        let database = try IronroadDatabase.inMemory()
        var old = Self.oldTemplates
        old[id] = HevyExerciseTemplate(id: id, title: "Zercher Carry", type: "weight_reps", primaryMuscleGroup: .abdominals,
                                       secondaryMuscleGroups: [.lats], isCustom: false)
        try await process(database, id: "own", at: at.addingTimeInterval(-86_400), templates: old, exercises: [
            HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 80, reps: 8)]),
            HevyExercise(title: "Zercher Carry", exerciseTemplateID: id, sets: [HevySet(type: .normal, weightKg: 60, reps: 8)])
        ])
        try await cache(Self.newTemplates, in: database)
        let report = try await store(database).reattributeLifting(operationID: "own", now: at, dryRun: false, for: .owner)
        #expect(try await shares(database, of: "bench") == [["chest": 1.0, "triceps": 0.33, "shoulders": 0.33]])
        #expect(try await shares(database, of: id) == [["core": 1.0, "back": 0.33]])
        #expect(report.templatesMissing == [])
    }

    @Test("An empty new split for a scored exercise refuses the whole run")
    func emptySplitRefuses() async throws {
        let database = try IronroadDatabase.inMemory()
        try await history(database, templates: Self.oldTemplates)
        try await cache(Self.oldTemplates, in: database)
        let before = try await everyTable(database)
        await #expect(throws: LiftingReattributionError.refused([
            .init(workoutID: "first", exerciseIndex: 1, templateID: "row", reason: "new attribution is empty for a scored exercise"),
            .init(workoutID: "second", exerciseIndex: 1, templateID: "row", reason: "new attribution is empty for a scored exercise")
        ])) {
            try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner,
                                                         attribution: { $0.id == "row" ? [:] : [.chest: 1] })
        }
        #expect(try await everyTable(database) == before)
    }

    /// A custom exercise of the player's own, and what they may turn it into in
    /// Hevy, which the daily refresh of the template cache then stores.
    static func mine(type: String = "weight_reps", _ main: HevyMuscleGroup, _ others: [HevyMuscleGroup] = []) -> HevyExerciseTemplate {
        HevyExerciseTemplate(id: "mine", title: "Mine", type: type, primaryMuscleGroup: main, secondaryMuscleGroups: others, isCustom: true)
    }

    struct Retagged: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let template: HevyExerciseTemplate
    }

    @Test("A custom exercise with nothing left to split keeps its split, is named to be read from Hevy again, and holds nobody else up", arguments: [
        Retagged(testDescription: "Main muscle now Other", template: mine(.other)),
        Retagged(testDescription: "Main muscle now Full Body beside one that scores", template: mine(.fullBody, [.quadriceps])),
        Retagged(testDescription: "Now timed", template: mine(type: "duration", .shoulders))
    ])
    func emptyCustomSplitIsKept(_ retagged: Retagged) async throws {
        let database = try IronroadDatabase.inMemory()
        var old = Self.oldTemplates
        old["mine"] = Self.mine(.shoulders, [.triceps])
        try await customHistory(database, templates: old)
        let shoulders = "SELECT exercise_index, skill, share FROM workout_exercise_attribution WHERE workout_id = 'custom' AND exercise_index = 1"
        let before = try await rows(database, shoulders)
        #expect(before.count == 2)
        let paid = "SELECT set_index, skill, xp FROM workout_set_xp WHERE workout_id = 'custom' AND exercise_index = 1 AND skill = 'shoulders'"
        let xp = try await rows(database, paid)
        #expect(!xp.isEmpty)

        var new = Self.newTemplates
        new["mine"] = retagged.template
        try await cache(new, in: database)
        let report = try await store(database).reattributeLifting(operationID: "retagged", now: at, dryRun: false, for: .owner)
        // The custom keeps what it had, and Hevy's own bench beside it moved.
        #expect(try await rows(database, shoulders) == before)
        #expect(try await rows(database, paid) == xp)
        let workout = try #require(report.workouts.first { $0.workoutID == "custom" })
        #expect(workout.exercises.map(\.changed) == [true, false])
        #expect(workout.exercises[0].sharesAfter == ["chest": 1.0, "triceps": 0.33, "shoulders": 0.33])
        #expect(workout.exercises[1].sharesAfter == workout.exercises[1].sharesBefore)

        let printed = try #require(try JSONSerialization.jsonObject(with: try report.printableJSON()) as? [String: Any])
        let again = try #require(printed["customsToReadAgain"] as? [[String: Any]])
        #expect(again.map { $0["workoutID"] as? String } == ["custom"])
        #expect(again.map { $0["exerciseIndex"] as? Int } == [1])
        #expect(again.map { $0["templateID"] as? String } == ["mine"])

        // The same name again returns the stored report with its list, and a
        // report stored before there was a list still reads.
        func repeated() async throws -> LiftingReattributionReport {
            try await store(database).reattributeLifting(operationID: "retagged", now: at, dryRun: false, for: .owner)
        }
        #expect(try await repeated() == report)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE lifting_reattribution_operation SET report_json = json_remove(report_json, '$.customsToReadAgain')")
        }
        #expect(try await repeated().customsToReadAgain == nil)
    }

    @Test("An empty split for one of Hevy's own exercises still refuses the run, and names only that exercise")
    func builtInStillRefusesBesideACustom() async throws {
        let database = try IronroadDatabase.inMemory()
        var templates = Self.oldTemplates
        templates["mine"] = Self.mine(.shoulders)
        try await customHistory(database, templates: templates)
        templates["mine"] = Self.mine(.other)
        templates["bench"] = HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps", primaryMuscleGroup: .other,
                                                  secondaryMuscleGroups: [], isCustom: false)
        try await cache(templates, in: database)
        let before = try await everyTable(database)
        await #expect(throws: LiftingReattributionError.refused([
            .init(workoutID: "custom", exerciseIndex: 0, templateID: "bench", reason: "new attribution is empty for a scored exercise")
        ])) {
            try await store(database).reattributeLifting(operationID: "retagged", now: at, dryRun: false, for: .owner)
        }
        #expect(try await everyTable(database) == before)
    }

    @Test("A deleted workout is left exactly as it was")
    func deletedWorkoutIsUntouched() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(database, id: "removed", at: at.addingTimeInterval(-5 * 86_400), templates: Self.oldTemplates)
        try await history(database, templates: Self.oldTemplates)
        #expect(try await SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { at })
            .removeWorkout(id: "removed", for: .owner))
        let removed = """
            SELECT 'attribution', exercise_index, skill, share FROM workout_exercise_attribution WHERE workout_id = 'removed'
            UNION ALL SELECT 'set', exercise_index, skill, xp FROM workout_set_xp WHERE workout_id = 'removed'
            UNION ALL SELECT 'event', kind, skill, xp FROM xp_event WHERE workout_id = 'removed'
            """
        let before = try await rows(database, removed)
        #expect(try await rows(database, "SELECT * FROM workout_exercise_attribution WHERE workout_id = 'removed'").count == 3)
        try await cache(Self.newTemplates, in: database)
        let report = try await store(database).reattributeLifting(operationID: "evidence-split", now: at.addingTimeInterval(60), dryRun: false, for: .owner)
        #expect(!report.workouts.contains { $0.workoutID == "removed" })
        #expect(try await rows(database, removed) == before)
    }

    @Test("A workout deleted for good leaves the report and what was kept to undo it, and the others stay in both")
    func deletedForGoodLeavesTheReport() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "a-read-key", at: at.addingTimeInterval(-90 * 86_400))
        try await history(database, templates: Self.oldTemplates, policy: .energyEvidence)
        try await cache(Self.newTemplates, in: database)
        let first = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)
        #expect(first.workouts.map(\.workoutID) == ["first", "second"] && first.rebasedWorkouts.map(\.workoutID) == ["first", "second"])
        func kept() async throws -> [String] {
            try await database.writer.read { db in
                let row = try #require(try Row.fetchOne(db, sql: "SELECT report_json, before_json FROM lifting_reattribution_operation"))
                return [row["report_json"], row["before_json"]]
            }
        }
        let whole = try await kept()
        #expect(whole.allSatisfy { $0.contains("Session first") })

        let data = SQLitePlayerDataStore(database: database, provider: SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 }))
        let asked = try await data.previewWorkout("first", at: at, for: .owner)
        #expect(try await kept() == whole, "asking changes nothing")
        _ = try await data.deleteWorkout("first", stamp: asked.stamp, at: at, for: .owner)

        let left = try await kept()
        #expect(!left.contains { $0.contains("Session first") || $0.contains(#""first""#) })
        #expect(left.allSatisfy { $0.contains("Session second") })
        let again = try await store(database).reattributeLifting(operationID: "evidence-split", now: at, dryRun: false, for: .owner)
        #expect(again.workouts == first.workouts.filter { $0.workoutID == "second" })
        #expect(again.rebasedWorkouts == first.rebasedWorkouts.filter { $0.workoutID == "second" })
        #expect(again.skills == first.skills && again.projectionRunID == first.projectionRunID)
        let (undo, had) = try (JSONDecoder().decode(LiftingReattributionBefore.self, from: Data(left[1].utf8)),
                               JSONDecoder().decode(LiftingReattributionBefore.self, from: Data(whole[1].utf8)))
        #expect(!undo.shares.isEmpty && undo.shares.map(\.share) == had.shares.filter { $0.workoutID == "second" }.map(\.share))
        #expect(undo.sources.map(\.displayJSON) == had.sources.filter { $0.sourceID == "second" }.map(\.displayJSON))
    }

    // MARK: Fixtures

    private func store(_ database: IronroadDatabase) -> SQLiteProjectionStore {
        SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
    }

    /// Two sessions: the first uses the bench twice around a row, so one
    /// template appears at two exercise indices.
    private func history(_ database: IronroadDatabase, templates: [String: HevyExerciseTemplate],
                         policy: WorkoutXPFinalizationPolicy = .immediateNeutral, cardio: Bool = false) async throws {
        try await process(database, id: "first", at: at.addingTimeInterval(-3 * 86_400), templates: templates,
                          policy: policy, repeatBench: true, cardio: cardio)
        try await process(database, id: "second", at: at.addingTimeInterval(-86_400), templates: templates, policy: policy)
    }

    /// One v8 session of the bench and then the player's own exercise.
    private func customHistory(_ database: IronroadDatabase, templates: [String: HevyExerciseTemplate]) async throws {
        try await process(database, id: "custom", at: at.addingTimeInterval(-86_400), templates: templates, version: .v8, exercises: [
            HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 80, reps: 8)]),
            HevyExercise(title: "Mine", exerciseTemplateID: "mine", sets: [HevySet(type: .normal, weightKg: 30, reps: 8)])
        ])
    }

    private func process(_ database: IronroadDatabase, id: String, at end: Date, templates: [String: HevyExerciseTemplate],
                         policy: WorkoutXPFinalizationPolicy = .immediateNeutral, repeatBench: Bool = false, cardio: Bool = false,
                         version: ScoringVersion = .current, exercises given: [HevyExercise]? = nil) async throws {
        let format = ISO8601DateFormatter()
        func sets(_ count: Int, _ weight: Double) -> [HevySet] { (0..<count).map { _ in HevySet(type: .normal, weightKg: weight, reps: 8) } }
        var exercises = [HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: sets(3, 80)),
                         HevyExercise(title: "Row", exerciseTemplateID: "row", sets: sets(3, 60))]
        if repeatBench { exercises.append(HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: sets(2, 70))) }
        if cardio { exercises.append(.init(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [.init(type: .normal, distanceMeters: 1000, durationSeconds: 300)])) }
        let workout = HevyWorkout(id: id, title: "Session \(id)", startTime: format.string(from: end.addingTimeInterval(-1800)),
                                  endTime: format.string(from: end), exercises: given ?? exercises)
        try await ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: ReattributionTemplates(values: templates),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: policy, now: { end }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
            .process(workoutID: id)
    }

    private func cache(_ templates: [String: HevyExerciseTemplate], in database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM exercise_template")
            for template in templates.values {
                let secondary = String(decoding: try JSONEncoder().encode((template.secondaryMuscleGroups ?? []).map(\.rawValue)), as: UTF8.self)
                try db.execute(sql: """
                    INSERT INTO exercise_template (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [template.id, template.title, template.type, template.primaryMuscleGroup?.rawValue,
                                     secondary, template.isCustom, at.timeIntervalSince1970])
            }
        }
    }

    private struct Projected {
        var values: [String: Double] = [:]
        var levels: [Skill: Int] = [:]
    }

    private func projection(_ database: IronroadDatabase) async throws -> Projected {
        try await database.writer.read { db in
            var result = Projected()
            for (prefix, sql) in [
                ("share", "SELECT workout_id || '/' || exercise_index || '/' || skill AS key, share AS value FROM workout_exercise_attribution"),
                ("event", "SELECT workout_id || '/' || skill || '/' || kind AS key, xp AS value FROM xp_event"),
                ("set", "SELECT workout_id || '/' || exercise_index || '/' || set_index || '/' || skill AS key, xp AS value FROM workout_set_xp"),
                ("memory", "SELECT workout_id || '/' || skill AS key, xp_bonus AS value FROM muscle_memory_event"),
                ("base", "SELECT workout_id AS key, base_xp_before_p AS value FROM workout_base_award"),
                ("unmodified", "SELECT workout_id AS key, unmodified_base_xp AS value FROM workout_base_award"),
                ("best", "SELECT exercise_id AS key, peak AS value FROM rolling_best")
            ] {
                for row in try Row.fetchAll(db, sql: sql) { result.values["\(prefix):\(row["key"] as String)"] = row["value"] }
            }
            for total in try readTotals(in: db, for: .owner) {
                result.values["total:\(total.skill.rawValue)"] = total.total
                result.levels[total.skill] = total.level
            }
            return result
        }
    }

    private func expectSame(_ actual: Projected, _ expected: Projected) {
        #expect(actual.values.keys.sorted() == expected.values.keys.sorted())
        for (key, value) in expected.values {
            #expect(abs((actual.values[key] ?? .nan) - value) <= 1e-9 * max(1, abs(value)), "\(key)")
        }
        #expect(actual.levels == expected.levels)
    }

    private func sameJSON(_ lhs: Any, _ rhs: Any, ignoring ignored: String) -> Bool {
        switch (lhs, rhs) {
        case let (left as [String: Any], right as [String: Any]):
            let keys = Set(left.keys).union(right.keys).subtracting([ignored])
            return keys.allSatisfy { key in
                guard let l = left[key], let r = right[key] else { return false }
                return sameJSON(l, r, ignoring: ignored)
            }
        case let (left as [Any], right as [Any]):
            return left.count == right.count && zip(left, right).allSatisfy { sameJSON($0, $1, ignoring: ignored) }
        case let (left as String, right as String):
            return left == right
        case let (left as NSNumber, right as NSNumber):
            return abs(left.doubleValue - right.doubleValue) <= 1e-9 * max(1, abs(left.doubleValue))
        default:
            return false
        }
    }

    private func everyTable(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_schema WHERE type = 'table' ORDER BY name").reduce(into: [:]) { result, table in
                result[table] = try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map(\.description).sorted()
            }
        }
    }

    private func rows(_ database: IronroadDatabase, _ sql: String) async throws -> [String] {
        try await database.writer.read { db in try Row.fetchAll(db, sql: sql).map(\.description).sorted() }
    }

    private func activityHistory(_ database: IronroadDatabase) async throws -> (sources: [String], origins: [String], adjustments: [String]) {
        (try await rows(database, "SELECT * FROM energy_history_source WHERE source_id LIKE 'activity-%'"),
         try await rows(database, "SELECT * FROM energy_history_origin_amount WHERE source_id LIKE 'activity-%'"),
         try await rows(database, "SELECT * FROM energy_history_adjustment WHERE source_id LIKE 'activity-%'"))
    }
}
