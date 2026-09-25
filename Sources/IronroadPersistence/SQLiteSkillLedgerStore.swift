import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteSkillLedgerError: Error, Equatable, CustomStringConvertible {
    case invalidStoredAward(id: Int64)
    case attributionMismatch(workoutID: String, skill: Skill)

    public var description: String {
        switch self {
        case .invalidStoredAward(let id):
            "Stored XP event \(id) contains invalid numeric data."
        case .attributionMismatch(let workoutID, let skill):
            "Exercise XP in workout \(workoutID) does not reconcile with its \(skill.displayName) award."
        }
    }
}

/// GRDB-backed read path for one skill's immutable XP ledger.
public struct SQLiteSkillLedgerStore: SkillLedgerStore {
    private let database: IronroadDatabase
    private let constants: SkillLedgerConstants
    private let historyConstants: WorkoutHistoryConstants

    public init(
        database: IronroadDatabase,
        constants: SkillLedgerConstants = .default,
        historyConstants: WorkoutHistoryConstants = .default
    ) {
        self.database = database
        self.constants = constants
        self.historyConstants = historyConstants
    }

    public func entries(
        for skill: Skill,
        awardLimit: Int,
        user: UserID
    ) async throws -> SkillLedgerPage {
        guard awardLimit > 0 else {
            return SkillLedgerPage(entries: [], hasMore: false)
        }
        let boundedLimit = min(awardLimit, constants.maximumAwardLimit)

        return try await database.writer.read { db in
            var awards = try readAwards(
                user: user,
                for: skill,
                limit: boundedLimit + 1,
                from: db
            )
            let hasMore = awards.count > boundedLimit
            if hasMore { awards.removeLast(awards.count - boundedLimit) }

            let detailedWorkoutIDs = awards.compactMap { award in
                award.kind == XPKind.earned.rawValue && award.workoutTitle != nil
                    ? award.workoutID
                    : nil
            }
            let contributions = try readExerciseContributions(
                user: user,
                for: skill,
                workoutIDs: detailedWorkoutIDs,
                from: db
            )

            var entries: [SkillLedgerEntryPayload] = []
            for award in awards {
                let occurredAt = Date(timeIntervalSince1970: award.occurredAt)
                guard award.xp.isFinite,
                      award.xp >= 0,
                      award.occurredAt.isFinite
                else {
                    throw SQLiteSkillLedgerError.invalidStoredAward(id: award.id)
                }

                let exerciseRows = contributions[award.workoutID] ?? []
                // `workoutTitle` alone is not proof of an exercise trace: a
                // derived award (`SQLiteDerivedAwardStore`) writes a
                // `workout_log` title beside its earned XP but deliberately
                // no `workout_set_xp` rows (Decision 1 of the derived-awards
                // plan), so it must fall to the untraced branch below rather
                // than be compared against an empty trace. The bypass is
                // keyed on the award actually being a derived award — its id
                // carries `DerivedAwardConstants.awardIDPrefix` — never
                // merely on "no exercise rows", so a titled Hevy earned
                // award with XP but zero trace rows (corruption) still takes
                // the traced branch below and throws `attributionMismatch`.
                if award.kind == XPKind.earned.rawValue,
                   let workoutTitle = award.workoutTitle,
                   !DerivedAwards.isDerivedAwardID(award.workoutID)
                {
                    let tracedXP = exerciseRows.reduce(0) { $0 + $1.xp }
                    guard historyConstants.reconciles(tracedXP, award.xp) else {
                        throw SQLiteSkillLedgerError.attributionMismatch(
                            workoutID: award.workoutID,
                            skill: skill
                        )
                    }

                    for exercise in exerciseRows {
                        entries.append(SkillLedgerEntryPayload(
                            id: "xp-\(award.id)-exercise-\(exercise.index)",
                            workoutID: award.workoutID,
                            workoutTitle: workoutTitle,
                            occurredAt: occurredAt,
                            exerciseIndex: exercise.index,
                            exerciseTitle: exercise.title,
                            exerciseTemplateID: exercise.templateID,
                            setCount: exercise.setCount,
                            xp: exercise.xp,
                            kind: award.kind,
                            detailsAvailable: true
                        ))
                    }
                } else {
                    entries.append(SkillLedgerEntryPayload(
                        id: "xp-\(award.id)",
                        workoutID: award.workoutID,
                        workoutTitle: award.workoutTitle ?? fallbackTitle(for: award.kind, workoutID: award.workoutID),
                        occurredAt: occurredAt,
                        exerciseIndex: nil,
                        exerciseTitle: nil,
                        setCount: 0,
                        xp: award.xp,
                        kind: award.kind,
                        detailsAvailable: false
                    ))
                }
            }

            return SkillLedgerPage(entries: entries, hasMore: hasMore)
        }
    }
}

private struct StoredSkillAward {
    let id: Int64
    let workoutID: String
    let workoutTitle: String?
    let occurredAt: Double
    let xp: Double
    let kind: String
}

private struct StoredExerciseContribution {
    let index: Int
    let title: String
    let templateID: String?
    let setCount: Int
    let xp: Double
}

private func readAwards(
    user: UserID,
    for skill: Skill,
    limit: Int,
    from db: Database
) throws -> [StoredSkillAward] {
    try Row.fetchAll(
        db,
        sql: """
            SELECT event.id, event.workout_id, event.occurred_at,
                   event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp,
                   event.kind, history.title AS workout_title
            FROM xp_event event
            LEFT JOIN workout_log history
                ON history.workout_id = event.workout_id
               AND history.user_id = event.user_id
            LEFT JOIN recovery_energy_xp_outcome outcome
                ON outcome.workout_id = event.workout_id
               AND outcome.user_id = event.user_id
            WHERE event.user_id = ? AND event.skill = ? AND event.xp > 0
              AND (
                  event.kind != 'earned'
                  OR outcome.status IS NULL
                  OR outcome.status != 'pending'
              )
            ORDER BY event.occurred_at DESC, event.id DESC
            LIMIT ?
            """,
        arguments: [user.rawValue, skill.rawValue, limit]
    ).map { row in
        StoredSkillAward(
            id: row["id"],
            workoutID: row["workout_id"],
            workoutTitle: row["workout_title"],
            occurredAt: row["occurred_at"],
            xp: row["xp"],
            kind: row["kind"]
        )
    }
}

private func readExerciseContributions(
    user: UserID,
    for skill: Skill,
    workoutIDs: [String],
    from db: Database
) throws -> [String: [StoredExerciseContribution]] {
    let workoutIDs = Array(Set(workoutIDs))
    guard !workoutIDs.isEmpty else { return [:] }

    let placeholders = Array(repeating: "?", count: workoutIDs.count)
        .joined(separator: ", ")
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT set_xp.workout_id, exercise.exercise_index, exercise.title,
                   exercise.template_id, COUNT(*) AS set_count,
                   SUM(set_xp.xp * (\(recoveryEnergyXPMultiplierSQL))) AS xp
            FROM workout_set_xp set_xp
            JOIN workout_exercise exercise
              ON exercise.workout_id = set_xp.workout_id
             AND exercise.exercise_index = set_xp.exercise_index
             AND exercise.user_id = set_xp.user_id
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = set_xp.workout_id
             AND outcome.user_id = set_xp.user_id
            WHERE set_xp.user_id = ? AND set_xp.skill = ?
              AND set_xp.workout_id IN (\(placeholders))
            GROUP BY set_xp.workout_id, exercise.exercise_index, exercise.title,
                     exercise.template_id
            HAVING SUM(set_xp.xp) > 0
            ORDER BY exercise.exercise_index ASC
            """,
        arguments: StatementArguments([user.rawValue, skill.rawValue] + workoutIDs)
    )

    var result: [String: [StoredExerciseContribution]] = [:]
    for row in rows {
        let workoutID: String = row["workout_id"]
        let contribution = StoredExerciseContribution(
            index: row["exercise_index"],
            title: row["title"],
            templateID: row["template_id"],
            setCount: row["set_count"],
            xp: row["xp"]
        )
        guard contribution.xp.isFinite, contribution.xp >= 0 else {
            // The owning award is validated separately; use its mismatch error
            // rather than allowing a non-JSON number through the read API.
            throw SQLiteSkillLedgerError.attributionMismatch(
                workoutID: workoutID,
                skill: skill
            )
        }
        result[workoutID, default: []].append(contribution)
    }
    return result
}

/// A lamp's award id names its grade (`LampSpend.awardID`), so its row reads
/// as the lamp rather than as anonymous granted XP.
private func fallbackTitle(for kind: String, workoutID: String) -> String {
    guard kind == XPKind.granted.rawValue else { return "Workout" }
    guard let grade = LampSpend.grade(fromAwardID: workoutID) else { return "Granted XP" }
    return ItemCatalog.item(grade.itemID)?.name ?? "Granted XP"
}
