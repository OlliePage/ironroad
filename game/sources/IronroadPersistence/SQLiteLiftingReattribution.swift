import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// How one cached Hevy template's lifting XP divides across skills. Injected
/// so the rule can change (and tests can supply their own) without touching
/// the stored-history rewrite around it.
public typealias LiftingAttributionRule = @Sendable (HevyExerciseTemplate) -> [Skill: Double]

public enum LiftingAttributionRules {
    /// The same mapping ingest writes (`ScoringWorkoutProcessor`), so a
    /// reattribution under the current rule agrees with a fresh import. A
    /// custom exercise that a fresh import would leave out has no split. Only
    /// a version that scores custom exercises ever stored one, so the rules of
    /// such a version decide.
    public static let current: LiftingAttributionRule = { template in
        if template.isCustom == true, case .nothing = template.scoring(under: .init(scoresCustomTemplates: true)) { return [:] }
        return Dictionary(uniqueKeysWithValues: MuscleGroupAttribution.attribution(for: template).shares.map { ($0.skill, $0.share) })
    }
}

public struct LiftingReattributionOffender: Codable, Equatable, Sendable, CustomStringConvertible {
    public let workoutID: String
    public let exerciseIndex: Int
    public let templateID: String?
    public let reason: String

    public var description: String {
        "workout \(workoutID) exercise \(exerciseIndex) (template \(templateID ?? "none")): \(reason)"
    }
}

public enum LiftingReattributionError: Error, Equatable, CustomStringConvertible {
    case invalidOperationID
    /// Nothing is written. Every offending exercise is listed so one rehearsal
    /// names the whole repair rather than the first problem only.
    case refused([LiftingReattributionOffender])

    public var description: String {
        switch self {
        case .invalidOperationID: "Reattribution operation names are 1-128 letters, digits, '.', '_' or '-'."
        case .refused(let offenders):
            "Reattribution refused; nothing was changed:\n" + offenders.map { "  " + $0.description }.joined(separator: "\n")
        }
    }
}

public struct LiftingReattributionReport: Codable, Equatable, Sendable {
    public struct SkillChange: Codable, Equatable, Sendable {
        public let skill: String
        public let xpBefore: Double
        public let xpAfter: Double
        public let levelBefore: Int
        public let levelAfter: Int
    }
    public struct ExerciseChange: Codable, Equatable, Sendable {
        public let exerciseIndex: Int
        public let title: String
        public let templateID: String
        public let sharesBefore: [String: Double]
        public let sharesAfter: [String: Double]
        public let changed: Bool
    }
    public struct WorkoutChange: Codable, Equatable, Sendable {
        public let workoutID: String
        public let title: String
        public let exercises: [ExerciseChange]
    }
    /// A frozen "first shown" copy redrawn from the corrected split, so the
    /// workout page shows the new division rather than a folded adjustment.
    public struct RebasedWorkout: Codable, Equatable, Sendable {
        public let workoutID: String
        public let displayXPBefore: [String: Double]
        public let displayXPAfter: [String: Double]
        public let journeyBaseXPBefore: Double?
        public let journeyBaseXPAfter: Double?
    }
    public struct SkippedRebase: Codable, Equatable, Sendable {
        public let workoutID: String
        public let reason: String
    }

    public let operationID: String
    public let dryRun: Bool
    public let projectionRunID: Int64
    public let workoutsExamined: Int
    public let exercisesExamined: Int
    public let exercisesChanged: Int
    public let skills: [SkillChange]
    public let workouts: [WorkoutChange]
    public let rebasedWorkouts: [RebasedWorkout]
    public let notRebased: [SkippedRebase]
    /// Custom exercises that kept their old split because the player has since
    /// changed them in Hevy to something with none. Reading the workout from
    /// Hevy again settles them. Nil only in a report stored before this list.
    public let customsToReadAgain: [LiftingReattributionOffender]?
    /// Exercises the `exercise_template` cache no longer has, which kept their
    /// old split. Nil only in a report stored before this list.
    public let templatesMissing: [LiftingReattributionOffender]?

    public func printableJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

/// Everything the operation removed, kept so an operator can restore it by
/// hand. Rows are recorded column for column as they stood before the run.
struct LiftingReattributionBefore: Codable {
    struct Share: Codable { let workoutID: String; let exerciseIndex: Int; let skill: String; let share: Double }
    struct Source: Codable {
        let sourceKind: String; let sourceID: String; let schemaVersion: Int; let capturedAt: Double
        let occurredAt: Double; let captureReason: String; let energyWorkoutID: String?; let displayJSON: String
    }
    struct Origin: Codable { let sourceKind: String; let sourceID: String; let skill: String; let component: String; let amount: Double }
    struct Adjustment: Codable {
        let operationKey: String; let operationKind: String; let occurredAt: Double; let projectionRunID: Int64?
        let sourceKind: String; let sourceID: String; let skill: String; let component: String
        let amount: Double; let afterAmount: Double; let revision: Int64
    }
    var shares: [Share] = []
    var sources: [Source] = []
    var origins: [Origin] = []
    var adjustments: [Adjustment] = []
}

private struct LiftingReattributionDryRun: Error { let report: LiftingReattributionReport }

extension SQLiteProjectionStore {
    /// Recomputes every scored lifting exercise's skill shares from its
    /// cached Hevy template, replays all history under them, and redraws the
    /// frozen display copies of the workouts whose split moved. One write
    /// transaction; a dry run builds the same report and rolls it all back.
    public func reattributeLifting(operationID: String, now: Date, dryRun: Bool, for user: UserID,
                                   attribution rule: @escaping LiftingAttributionRule = LiftingAttributionRules.current) async throws -> LiftingReattributionReport {
        guard ProjectionOperations.isValidOperationID(operationID) else { throw LiftingReattributionError.invalidOperationID }
        try validate(occurredAt: now)
        do {
            return try await database.writer.write { db in
                if let stored = try String.fetchOne(db, sql: """
                    SELECT report_json FROM lifting_reattribution_operation WHERE user_id = ? AND operation_id = ?
                    """, arguments: [user.rawValue, operationID]) {
                    return try JSONDecoder().decode(LiftingReattributionReport.self, from: Data(stored.utf8))
                }
                let (report, before) = try performLiftingReattribution(operationID: operationID, now: now, dryRun: dryRun,
                                                                       rule: rule, in: db, for: user)
                // Thrown, not returned, so GRDB rolls the whole transaction back.
                if dryRun { throw LiftingReattributionDryRun(report: report) }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                try db.execute(sql: """
                    INSERT INTO lifting_reattribution_operation
                        (user_id, operation_id, projection_run_id, applied_at, report_json, before_json)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, operationID, report.projectionRunID, now.timeIntervalSince1970,
                                     String(decoding: try report.printableJSON(), as: UTF8.self),
                                     String(decoding: try encoder.encode(before), as: UTF8.self)])
                return report
            }
        } catch let rehearsal as LiftingReattributionDryRun {
            return rehearsal.report
        }
    }

    private func performLiftingReattribution(operationID: String, now: Date, dryRun: Bool, rule: LiftingAttributionRule,
                                             in db: Database, for user: UserID) throws -> (LiftingReattributionReport, LiftingReattributionBefore) {
        let beforeTotals = try readTotals(in: db, for: user)
        // Deleted workouts and those without stored scoring input are left
        // exactly as they are; only exercises that already carry shares are
        // recomputed, so no scored workout can lose all its rows and fall
        // back to frozen replay.
        let rows = try Row.fetchAll(db, sql: """
            SELECT a.workout_id, a.exercise_index, a.skill, a.share, e.template_id, e.title AS exercise_title,
                   log.title AS workout_title
            FROM workout_exercise_attribution a
            JOIN workout_log log ON log.user_id = a.user_id AND log.workout_id = a.workout_id
            JOIN workout_exercise e ON e.user_id = a.user_id AND e.workout_id = a.workout_id
                AND e.exercise_index = a.exercise_index
            WHERE a.user_id = ? AND log.deleted_at IS NULL
              AND EXISTS (SELECT 1 FROM workout_scoring_input input
                          WHERE input.user_id = a.user_id AND input.workout_id = a.workout_id)
            ORDER BY log.ended_at, a.workout_id, a.exercise_index, a.skill
            """, arguments: [user.rawValue])
        struct Exercise { let workoutID: String; let workoutTitle: String; let index: Int; let title: String; let templateID: String?; var shares: [Skill: Double] }
        var exercises: [Exercise] = []
        for row in rows {
            let workoutID: String = row["workout_id"], index: Int = row["exercise_index"]
            guard let skill = Skill(rawValue: row["skill"]) else { throw SQLiteProjectionStoreError.unknownStoredSkill(row["skill"]) }
            if let last = exercises.last, last.workoutID == workoutID, last.index == index {
                exercises[exercises.count - 1].shares[skill] = row["share"]
            } else {
                exercises.append(Exercise(workoutID: workoutID, workoutTitle: row["workout_title"], index: index,
                                          title: row["exercise_title"], templateID: row["template_id"], shares: [skill: row["share"]]))
            }
        }
        let templates = try readCachedExerciseTemplates(ids: Set(exercises.compactMap(\.templateID)), in: db)
        var offenders: [LiftingReattributionOffender] = []
        var customsToReadAgain: [LiftingReattributionOffender] = []
        var templatesMissing: [LiftingReattributionOffender] = []
        var replacements: [Int: [Skill: Double]] = [:]
        for (position, exercise) in exercises.enumerated() {
            func entry(_ reason: String) -> LiftingReattributionOffender {
                .init(workoutID: exercise.workoutID, exerciseIndex: exercise.index, templateID: exercise.templateID, reason: reason)
            }
            func refuse(_ reason: String) { offenders.append(entry(reason)) }
            guard let templateID = exercise.templateID else { refuse("exercise has no Hevy template id"); continue }
            // The player may have changed its muscles since, and that is for
            // the workouts after it.
            guard !OwnExerciseID.isOwn(templateID) else { replacements[position] = exercise.shares; continue }
            guard let template = templates[templateID] else {
                // One old exercise must not hold up the rest of the account.
                templatesMissing.append(entry("template is missing from the exercise_template cache; its old split is kept"))
                replacements[position] = exercise.shares
                continue
            }
            let shares = rule(template)
            guard shares.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { refuse("new attribution has an invalid share"); continue }
            let kept = shares.filter { $0.value > 0 }
            if kept.isEmpty, template.isCustom == true {
                // A player may change their own exercise in Hevy at any time,
                // which must not hold up the rest of the account.
                customsToReadAgain.append(entry("custom exercise has no split any more; its old one is kept until the workout is read from Hevy again"))
                replacements[position] = exercise.shares
                continue
            }
            guard !kept.isEmpty else { refuse("new attribution is empty for a scored exercise"); continue }
            replacements[position] = kept
        }
        guard offenders.isEmpty else { throw LiftingReattributionError.refused(offenders) }

        var before = LiftingReattributionBefore()
        var changedWorkoutIDs: Set<String> = []
        var reportByWorkout: [(id: String, title: String, exercises: [LiftingReattributionReport.ExerciseChange])] = []
        func raw(_ shares: [Skill: Double]) -> [String: Double] {
            Dictionary(uniqueKeysWithValues: shares.map { ($0.key.rawValue, $0.value) })
        }
        for (position, exercise) in exercises.enumerated() {
            let next = replacements[position]!
            let changed = next != exercise.shares
            if changed {
                changedWorkoutIDs.insert(exercise.workoutID)
                for (skill, share) in exercise.shares.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                    before.shares.append(.init(workoutID: exercise.workoutID, exerciseIndex: exercise.index, skill: skill.rawValue, share: share))
                }
                try db.execute(sql: "DELETE FROM workout_exercise_attribution WHERE user_id = ? AND workout_id = ? AND exercise_index = ?",
                               arguments: [user.rawValue, exercise.workoutID, exercise.index])
                try writeWorkoutExerciseAttribution([exercise.index: next], workoutID: exercise.workoutID, to: db, for: user)
            }
            let entry = LiftingReattributionReport.ExerciseChange(exerciseIndex: exercise.index, title: exercise.title,
                templateID: exercise.templateID!, sharesBefore: raw(exercise.shares), sharesAfter: raw(next), changed: changed)
            if reportByWorkout.last?.id == exercise.workoutID { reportByWorkout[reportByWorkout.count - 1].exercises.append(entry) }
            else { reportByWorkout.append((exercise.workoutID, exercise.workoutTitle, [entry])) }
        }

        // `.rescore` already exists in the projection-run and correction
        // CHECK lists, and the player's correction copy ("Scoring was
        // re-run.") is accurate. The distinct cause key keeps it apart from
        // a version rescore.
        let receipt = try performReplay(anchor: nil, reason: .rescore, now: now, in: db, for: user,
                                        bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals,
                                        causeKey: "reattribute:\(operationID)", deliveryCreationEnabled: deliveryCreationEnabled)

        let (rebased, skipped) = try rebaseLiftingDisplayCopies(workoutIDs: changedWorkoutIDs, into: &before, in: db, for: user)
        let afterTotals = try readTotals(in: db, for: user)
        let afterBySkill = Dictionary(uniqueKeysWithValues: afterTotals.map { ($0.skill, $0) })
        let skills = beforeTotals.sorted { $0.skill.rawValue < $1.skill.rawValue }.compactMap { old -> LiftingReattributionReport.SkillChange? in
            guard let new = afterBySkill[old.skill] else { return nil }
            return .init(skill: old.skill.rawValue, xpBefore: old.total, xpAfter: new.total, levelBefore: old.level, levelAfter: new.level)
        }
        let report = LiftingReattributionReport(
            operationID: operationID, dryRun: dryRun, projectionRunID: receipt.runID,
            workoutsExamined: reportByWorkout.count, exercisesExamined: exercises.count,
            exercisesChanged: reportByWorkout.reduce(0) { $0 + $1.exercises.filter(\.changed).count },
            skills: skills,
            workouts: reportByWorkout.map { .init(workoutID: $0.id, title: $0.title, exercises: $0.exercises) },
            rebasedWorkouts: rebased, notRebased: skipped, customsToReadAgain: customsToReadAgain,
            templatesMissing: templatesMissing)
        return (report, before)
    }
}

/// Replaces each changed lifting workout's frozen display copy with one drawn
/// from the post-replay state, keeping its original capture identity. The
/// replay's own reconciliation has just written a folded delta for it; that
/// delta and every earlier one are removed with the old copy, so the new
/// origin equals the current contribution and no adjustment remains.
///
/// A copy that carries Energy-check adjustment rows is left alone: those rows
/// are the only record of what that check changed (the ledger's "Energy
/// check" line sums them), and folding them into a new origin would rewrite
/// another event's history. Such a workout keeps the ordinary adjustment line.
private func rebaseLiftingDisplayCopies(workoutIDs: Set<String>, into before: inout LiftingReattributionBefore,
                                        in db: Database, for user: UserID) throws
    -> ([LiftingReattributionReport.RebasedWorkout], [LiftingReattributionReport.SkippedRebase]) {
    var rebased: [LiftingReattributionReport.RebasedWorkout] = []
    var skipped: [LiftingReattributionReport.SkippedRebase] = []
    for workoutID in workoutIDs.sorted() {
        guard let source = try Row.fetchOne(db, sql: """
            SELECT * FROM energy_history_source WHERE user_id = ? AND source_kind = 'award' AND source_id = ?
            """, arguments: [user.rawValue, workoutID]) else { continue }
        if try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM energy_history_adjustment WHERE user_id = ? AND source_kind = 'award'
                           AND source_id = ? AND operation_kind = 'energyCheck')
            """, arguments: [user.rawValue, workoutID]) == true {
            skipped.append(.init(workoutID: workoutID, reason: "an Energy check adjusted this workout; its record is kept"))
            continue
        }
        let oldDisplayJSON: String = source["display_json"]
        before.sources.append(.init(sourceKind: "award", sourceID: workoutID, schemaVersion: source["schema_version"],
            capturedAt: source["captured_at"], occurredAt: source["occurred_at"], captureReason: source["capture_reason"],
            energyWorkoutID: source["energy_workout_id"], displayJSON: oldDisplayJSON))
        for row in try Row.fetchAll(db, sql: """
            SELECT * FROM energy_history_origin_amount WHERE user_id = ? AND source_kind = 'award' AND source_id = ?
            ORDER BY skill, component
            """, arguments: [user.rawValue, workoutID]) {
            before.origins.append(.init(sourceKind: row["source_kind"], sourceID: row["source_id"], skill: row["skill"],
                                        component: row["component"], amount: row["amount"]))
        }
        for row in try Row.fetchAll(db, sql: """
            SELECT * FROM energy_history_adjustment WHERE user_id = ? AND source_kind = 'award' AND source_id = ?
            ORDER BY skill, component, revision
            """, arguments: [user.rawValue, workoutID]) {
            before.adjustments.append(.init(operationKey: row["operation_key"], operationKind: row["operation_kind"],
                occurredAt: row["occurred_at"], projectionRunID: row["projection_run_id"], sourceKind: row["source_kind"],
                sourceID: row["source_id"], skill: row["skill"], component: row["component"], amount: row["amount"],
                afterAmount: row["after_amount"], revision: row["revision"]))
        }
        // Children first: both reference the source row, without cascade.
        try db.execute(sql: "DELETE FROM energy_history_adjustment WHERE user_id = ? AND source_kind = 'award' AND source_id = ?",
                       arguments: [user.rawValue, workoutID])
        try db.execute(sql: "DELETE FROM energy_history_origin_amount WHERE user_id = ? AND source_kind = 'award' AND source_id = ?",
                       arguments: [user.rawValue, workoutID])
        try db.execute(sql: "DELETE FROM energy_history_source WHERE user_id = ? AND source_kind = 'award' AND source_id = ?",
                       arguments: [user.rawValue, workoutID])
        // The immutable original receipt (game_event_skill_award) still
        // records the old split, so receipt agreement is deliberately off.
        let identity = EnergyHistorySource(kind: "award", id: workoutID,
            capturedAt: Date(timeIntervalSince1970: source["captured_at"]), reason: source["capture_reason"],
            energyWorkoutID: source["energy_workout_id"], requireReceiptAgreement: false)
        let fresh = try readEnergyHistorySnapshot(source: identity, in: db, for: user)
        try insertEnergyHistorySnapshot(EnergyHistorySnapshot(source: identity,
            occurredAt: Date(timeIntervalSince1970: source["occurred_at"]),
            displayJSON: fresh.displayJSON, contributions: fresh.contributions), in: db, for: user)
        let old = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(oldDisplayJSON.utf8))
        let new = try JSONDecoder().decode(EnergyHistoryDisplay.self, from: Data(fresh.displayJSON.utf8))
        rebased.append(.init(workoutID: workoutID, displayXPBefore: try displayXP(old), displayXPAfter: try displayXP(new),
                             journeyBaseXPBefore: old.journeyBaseXP, journeyBaseXPAfter: new.journeyBaseXP))
    }
    return (rebased, skipped)
}

private func displayXP(_ display: EnergyHistoryDisplay) throws -> [String: Double] {
    var amounts: [String: [Double]] = [:]
    for attribution in display.exercises.flatMap(\.sets).flatMap(\.attributions) {
        amounts[attribution.skill, default: []].append(attribution.xp)
    }
    return try amounts.mapValues { try energyHistorySum($0) }
}
