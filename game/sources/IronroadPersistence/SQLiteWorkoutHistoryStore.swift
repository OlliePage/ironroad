import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteWorkoutHistoryError: Error, Equatable, CustomStringConvertible {
    case invalidWorkoutID
    case invalidDate
    case invalidIndex
    case invalidMetric
    case invalidAttribution
    case missingUnscoredReason
    case attributionMismatch(skill: Skill)
    case unknownStoredSkill(String)

    public var description: String {
        switch self {
        case .invalidWorkoutID:
            "Workout history has an invalid or mismatched ID."
        case .invalidDate:
            "Workout history has an invalid date."
        case .invalidIndex:
            "Workout history has a duplicate or invalid row index."
        case .invalidMetric:
            "Workout history contains a non-finite set metric."
        case .invalidAttribution:
            "Workout history contains an invalid XP attribution."
        case .missingUnscoredReason:
            "An unscored set must retain the reason it was not scored."
        case .attributionMismatch(let skill):
            "Set XP does not reconcile with the \(skill.displayName) workout award."
        case .unknownStoredSkill(let raw):
            "Stored workout history contains unknown skill ‘\(raw)’."
        }
    }
}

/// GRDB-backed read path for the Adventure Log.
public struct SQLiteWorkoutHistoryStore: WorkoutHistoryStore {
    private let database: IronroadDatabase
    private let constants: WorkoutHistoryConstants
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let now: @Sendable () -> Date
    private let deliveryCreationEnabled: Bool

    public init(
        database: IronroadDatabase,
        constants: WorkoutHistoryConstants = .default,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        now: @escaping @Sendable () -> Date = Date.init,
        deliveryCreationEnabled: Bool = false
    ) {
        self.database = database
        self.constants = constants
        self.bodyMassResolver = bodyMassResolver
        self.now = now
        self.deliveryCreationEnabled = deliveryCreationEnabled
    }

    public func removeWorkout(id: String, for user: UserID) async throws -> Bool {
        guard !id.isEmpty, id.utf8.count <= constants.maximumWorkoutIDLength else {
            throw SQLiteWorkoutHistoryError.invalidWorkoutID
        }
        let date = now()
        try validate(occurredAt: date)
        return try await database.writer.write { db in
            guard let occurredAt = try Double.fetchOne(db,
                sql: "SELECT occurred_at FROM xp_award WHERE user_id = ? AND workout_id = ? AND kind = 'earned'",
                arguments: [user.rawValue, id]) else { return false }
            // Old aggregate-only history also needs a durable tombstone.
            try db.execute(sql: """
                INSERT OR IGNORE INTO workout_log (user_id, workout_id, title, ended_at)
                VALUES (?, ?, 'Workout', ?)
                """, arguments: [user.rawValue, id, occurredAt])
            guard let row = try Row.fetchOne(db,
                sql: "SELECT ended_at, deleted_at FROM workout_log WHERE user_id = ? AND workout_id = ?",
                arguments: [user.rawValue, id]) else { return false }
            if (row["deleted_at"] as Double?) != nil { return true }
            _ = try excludeWorkout(workoutID: id, endedAt: row["ended_at"], causeKey: "user-remove:\(id)",
                at: date, in: db, for: user, bodyMassResolver: bodyMassResolver,
                deliveryCreationEnabled: deliveryCreationEnabled)
            return true
        }
    }

    public func recentWorkouts(
        limit: Int,
        for user: UserID
    ) async throws -> [WorkoutSummaryPayload] {
        try await workoutHistoryPage(limit: limit, for: user).workouts
    }

    public func workoutHistoryPage(limit: Int, for user: UserID) async throws -> WorkoutHistoryPage {
        guard limit > 0 else {
            return WorkoutHistoryPage(workouts: [], classify: { _ in [] }, previousTotals: { _ in [:] })
        }
        let boundedLimit = min(limit, constants.recentWorkoutLimit)

        return try await database.writer.read { db in
            // Genuine pre-v70 schemas retain the live activity placement path.
            // A modern partial schema still fails instead of masking corruption.
            let historySources = try db.tableExists("energy_history_source")
                ? "SELECT user_id, source_kind, source_id, display_json FROM energy_history_source"
                : "SELECT NULL AS user_id, NULL AS source_kind, NULL AS source_id, NULL AS display_json WHERE 0"
            let effective = try EffectiveDebitCostSQL(in: db)
            let waiting = try logEntriesWithAShutBundle(in: db, for: user)
            let rows = try Row.fetchAll(
                db,
                sql: """
                    WITH historical_source AS (\(historySources)),
                    entry AS (
                    SELECT
                        award.workout_id,
                        award.occurred_at,
                        history.title,
                        history.started_at,
                        history.ended_at,
                        debit.sequence AS energy_debit_sequence,
                        debit.started_at AS energy_debit_started_at,
                        debit.occurred_at AS energy_debit_occurred_at,
                        debit.title AS energy_debit_title,
                        \(effective.cost) AS energy_debit_cost,
                        \(effective.formulaVersion) AS energy_debit_formula_version,
                        CASE WHEN history.workout_id IS NULL THEN 0 ELSE 1 END
                            AS details_available,
                        COALESCE((
                            SELECT COUNT(*)
                            FROM workout_exercise exercise
                            WHERE exercise.workout_id = award.workout_id
                              AND exercise.user_id = award.user_id
                        ), 0) AS exercise_count,
                        ROW_NUMBER() OVER (ORDER BY award.occurred_at DESC, award.workout_id ASC) AS place
                    FROM xp_award award
                    LEFT JOIN workout_log history
                        ON history.workout_id = award.workout_id AND history.user_id = award.user_id
                    LEFT JOIN recovery_energy_workout_debit debit
                        ON debit.workout_id = award.workout_id AND debit.user_id = award.user_id
                    \(effective.join)
                    WHERE award.kind = 'earned' AND award.user_id = ? AND history.deleted_at IS NULL
                      -- Review fix (findings 2 and 6, PR #228, 28 Sep
                      -- 2026): a Hevy-touched activity's receipt sits
                      -- inside its parent Hevy workout's own row (owner
                      -- decision 6, folded in below by
                      -- readHevyWorkoutActivities) — its own synthetic
                      -- "activity-…" award must not also list separately,
                      -- or the same XP is shown, and counted into skill
                      -- totals, twice. A still-`pending` Hevy record counts
                      -- as a touch too (its receipt and question belong
                      -- under that same exercise, finding 6), so an
                      -- activity a `.deadline` settlement pays before its
                      -- question is answered does not list twice either. An
                      -- activity with no Hevy record at all (Health-only)
                      -- keeps its own row; the exclusion mirrors
                      -- activityHasAHevyRecord's own check exactly, right
                      -- down to requiring the Hevy workout that touch names
                      -- to still exist and carry no deleted_at (finding 5,
                      -- PR #228 re-review) — once it is deleted, this
                      -- activity's own row is the only place left to show
                      -- XP that skill totals still (correctly, per D4:
                      -- "Hevy edits and deletions remain detection-only")
                      -- keep counting.
                      AND NOT (
                          award.workout_id LIKE 'activity-%' AND (
                            EXISTS (SELECT 1 FROM historical_source source
                              JOIN workout_log parent_workout ON parent_workout.user_id = source.user_id
                                AND parent_workout.workout_id = json_extract(source.display_json, '$.activity.parentWorkoutID')
                              WHERE source.user_id = award.user_id AND source.source_kind = 'award'
                                AND source.source_id = award.workout_id AND parent_workout.deleted_at IS NULL)
                            OR (NOT EXISTS (SELECT 1 FROM historical_source source
                              WHERE source.user_id = award.user_id AND source.source_kind = 'award' AND source.source_id = award.workout_id)
                              AND EXISTS (SELECT 1 FROM activity_record record
                                JOIN workout_log parent_workout ON parent_workout.user_id = record.user_id
                                  AND parent_workout.workout_id = record.source_workout_id
                                WHERE record.user_id = award.user_id AND record.activity_id = award.workout_id
                                  AND record.source = 'hevy' AND record.link_state IN ('founding', 'linked', 'pending', 'separated')
                                  AND parent_workout.deleted_at IS NULL))
                          )
                      )
                    )
                    SELECT * FROM entry
                    WHERE place <= ? OR workout_id IN (\(waiting.map { _ in "?" }.joined(separator: ", ")))
                    ORDER BY place
                    """,
                arguments: [user.rawValue, boundedLimit] + StatementArguments(waiting)
            )
            // An entry with a stored original shows that; the figures below are
            // for those scored before originals were stored.
            let stored = try StoredEnergyHistory(in: db, for: user)
            let workoutIDs = rows.map { $0["workout_id"] as String }.filter { stored.award($0) == nil }
            let attributions = try readWorkoutAttributions(
                workoutIDs: workoutIDs,
                for: user,
                from: db
            )
            // Review fix (finding 1, PR #187, 28 Sep 2026): a Hevy-held
            // activity's credited XP lives under its own ledger id
            // (`SQLiteActivitySettlement`'s `awardID: activityID`), so the
            // raw workout attributions above exclude it — fold it back in
            // here, or the Adventure Log list row for that workout
            // contradicts its own detail screen.
            let activities = try readHevyWorkoutActivities(
                workoutIDs: workoutIDs,
                stored: stored,
                for: user,
                from: db
            )
            let energyXP = try readRecoveryEnergyXPOutcomes(
                workoutIDs: workoutIDs,
                stored: stored,
                for: user,
                from: db
            )

            let workouts = try rows.map { row in
                let workoutID: String = row["workout_id"]
                if let original = try readFrozenWorkout(id: workoutID, stored: stored, in: db, for: user) {
                    return WorkoutSummaryPayload(
                        id: original.id, title: original.title, startedAt: original.startedAt,
                        endedAt: original.endedAt, exerciseCount: original.exercises.count,
                        attributions: mergeAttributions(original.attributions, (original.activities ?? []).flatMap(\.credited)),
                        detailsAvailable: original.detailsAvailable, recoveryEnergyDebit: original.recoveryEnergyDebit,
                        recoveryEnergyXP: original.recoveryEnergyXP, bonusWeekend: original.bonusWeekend, comeback: original.comeback,
                        drinks: original.drinks, bonusAttributions: original.bonusAttributions,
                        historyAdjustments: original.historyAdjustments, badge: original.badge,
                        pictureTemplateID: try pictureTemplateID(ofEntry: workoutID, exercises: original.exercises, in: db, for: user))
                }
                let occurredAt: Double = row["occurred_at"]
                let endedAt: Double? = row["ended_at"]
                let startedAt: Double? = row["started_at"]
                let title: String? = row["title"]
                let detailsAvailable: Int = row["details_available"]
                let exerciseCount: Int = row["exercise_count"]
                let recoveryEnergyDebit = try readRecoveryEnergyWorkoutDebit(
                    from: row,
                    workoutID: workoutID
                )
                let inside = activities[workoutID] ?? []
                return WorkoutSummaryPayload(
                    id: workoutID,
                    title: try shownTitle(title ?? "Workout", ofEntry: workoutID, in: db, for: user),
                    startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
                    endedAt: Date(timeIntervalSince1970: endedAt ?? occurredAt),
                    exerciseCount: exerciseCount,
                    attributions: mergeAttributions(attributions[workoutID] ?? [], inside.flatMap(\.credited)),
                    detailsAvailable: detailsAvailable == 1,
                    recoveryEnergyDebit: recoveryEnergyDebit,
                    recoveryEnergyXP: energyXP[workoutID],
                    bonusWeekend: try readBonusWeekend(workoutID: workoutID, in: db, for: user),
                    comeback: try readComeback(sourceID: workoutID, in: db, for: user),
                    drinks: try readUsedDrinks(workoutID: workoutID, in: db, for: user),
                    bonusAttributions: try readWorkoutBonus(id: workoutID, activities: inside, stored: stored, in: db, for: user),
                    badge: try logBadge(ofEntry: workoutID, in: db, for: user).rawValue,
                    pictureTemplateID: try pictureTemplateID(ofEntry: workoutID, in: db, for: user)
                )
            }

            // Only the immutable originals travel with this player's page.
            // Each later check reads live rows on its own database connection.
            return WorkoutHistoryPage(workouts: workouts, classify: { ids in
                try await database.writer.read { db in
                    try readFrozenWorkoutIDs(among: ids, stored: stored, in: db, for: user)
                }
            }, previousTotals: { ids in
                try await database.writer.read { db in
                    var totals: [String: Double] = [:]
                    for id in ids {
                        totals[id] = try readWorkout(id: id, stored: stored, in: db, for: user)?.totalXPIncludingMuscleMemory
                    }
                    return totals
                }
            })
        }
    }

    public func workout(
        id: String,
        for user: UserID
    ) async throws -> WorkoutDetailPayload? {
        try await workout(id: id, frozenOriginal: false, for: user)
    }

    public func frozenWorkoutIDs(among ids: [String], for user: UserID) async throws -> Set<String> {
        guard !ids.isEmpty else { return [] }
        return try await database.writer.read { db in
            try readFrozenWorkoutIDs(among: ids, stored: StoredEnergyHistory(in: db, for: user), in: db, for: user)
        }
    }

    public func workout(id: String, frozenOriginal: Bool, for user: UserID) async throws -> WorkoutDetailPayload? {
        try await database.writer.read { db in
            let stored = try StoredEnergyHistory(in: db, for: user)
            if frozenOriginal { return try readFrozenWorkout(id: id, stored: stored, in: db, for: user) }
            return try readWorkout(id: id, stored: stored, in: db, for: user)
        }
    }

    private func readWorkout(id: String, stored: StoredEnergyHistory, in db: Database, for user: UserID) throws -> WorkoutDetailPayload? {
        let effective = try EffectiveDebitCostSQL(in: db)
        guard let row = try Row.fetchOne(
            db,
            sql: """
                SELECT
                    award.workout_id,
                    award.occurred_at,
                    history.title,
                    history.started_at,
                    history.ended_at,
                    debit.sequence AS energy_debit_sequence,
                    debit.started_at AS energy_debit_started_at,
                    debit.occurred_at AS energy_debit_occurred_at,
                    debit.title AS energy_debit_title,
                    \(effective.cost) AS energy_debit_cost,
                    \(effective.formulaVersion) AS energy_debit_formula_version,
                    CASE WHEN history.workout_id IS NULL THEN 0 ELSE 1 END
                        AS details_available
                FROM xp_award award
                LEFT JOIN workout_log history
                    ON history.workout_id = award.workout_id AND history.user_id = award.user_id
                LEFT JOIN recovery_energy_workout_debit debit
                    ON debit.workout_id = award.workout_id AND debit.user_id = award.user_id
                \(effective.join)
                WHERE award.kind = 'earned' AND award.workout_id = ?
                  AND award.user_id = ? AND history.deleted_at IS NULL
                """,
            arguments: [id, user.rawValue]
        ) else { return nil }

        let workoutID: String = row["workout_id"]
        if let original = try readFrozenWorkout(id: workoutID, stored: stored, in: db, for: user,
                                               classifyCurrentSource: true) { return original }
        let occurredAt: Double = row["occurred_at"]
        let endedAt: Double? = row["ended_at"]
        let startedAt: Double? = row["started_at"]
        let title: String? = row["title"]
        let detailsAvailable: Int = row["details_available"]
        let attributions = try readWorkoutAttributions(
            workoutIDs: [workoutID],
            for: user,
            from: db
        )[workoutID] ?? []
        let recoveryEnergyDebit = try readRecoveryEnergyWorkoutDebit(
            from: row,
            workoutID: workoutID
        )
        let energyXP = try readRecoveryEnergyXPOutcome(
            workoutID: workoutID,
            for: user,
            from: db
        )

        guard detailsAvailable == 1 else {
            // This award predates trace persistence. Returning the known
            // aggregate is useful; inventing set XP would not be.
            return WorkoutDetailPayload(
                id: workoutID,
                title: "Workout",
                startedAt: nil,
                endedAt: Date(timeIntervalSince1970: occurredAt),
                attributions: attributions,
                exercises: [],
                detailsAvailable: false,
                detailMessage: IngestCopy.earlierResultDetailUnavailable.message,
                recoveryEnergyDebit: recoveryEnergyDebit,
                recoveryEnergyXP: energyXP,
                bonusWeekend: try readBonusWeekend(workoutID: workoutID, in: db, for: user),
                comeback: try readComeback(sourceID: workoutID, in: db, for: user),
                drinks: try readUsedDrinks(workoutID: workoutID, in: db, for: user),
                badge: try logBadge(ofEntry: workoutID, in: db, for: user).rawValue
            )
        }

        let exercises = try readEnergyHistoryExercises(workoutID: workoutID, for: user, from: db)
        // A derived award (`SQLiteDerivedAwardStore`) is a `workout_log`
        // row with its earned XP recorded but deliberately no exercise
        // trace — Decision 1 of the derived-awards plan: Move Points
        // read `workout_set_xp`, which it has none of, on purpose. The
        // bypass below is keyed on that (the award id carries
        // `DerivedAwardConstants.awardIDPrefix`), never merely on "no
        // exercise rows" — a Hevy workout with a title and earned XP but
        // zero trace rows is corruption, not a derived award, and must
        // still throw `attributionMismatch` below. `detailsAvailable` is
        // false for a derived award, agreeing with the skill ledger's
        // untraced branch: there is no trace to open.
        let isDerivedAward = DerivedAwards.isDerivedAwardID(workoutID) || ActivityAwards.isActivityAwardID(workoutID)
        // Stage 5, Task 2 (owner decision 6): a Hevy-held activity's
        // receipt sits only under its own workout's exercise, never on
        // an entry of its own — so `workout(id:)` on the activity's own
        // synthetic id attaches `activity` only when it has no Hevy
        // record, and `workout(id:)` on a real Hevy workout attaches
        // `activities`, one per activity whose Hevy record came from it.
        var activity: ActivityReceiptPayload?
        var activities: [ActivityReceiptPayload]?
        if ActivityAwards.isActivityAwardID(workoutID) {
            if try !activityHasAHevyRecord(activityID: workoutID, in: db, for: user) {
                activity = try readActivityReceipt(activityID: workoutID, stored: stored, in: db, for: user)
            }
        } else if !DerivedAwards.isDerivedAwardID(workoutID) {
            let receipts = try readHistoricalActivityReceiptsForWorkout(id: workoutID, stored: stored, in: db, for: user)
            if !receipts.isEmpty { activities = receipts }
        }
        let detail = WorkoutDetailPayload(
            id: workoutID,
            title: try shownTitle(title ?? "Workout", ofEntry: workoutID, in: db, for: user),
            startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
            endedAt: Date(timeIntervalSince1970: endedAt ?? occurredAt),
            attributions: attributions,
            exercises: exercises,
            detailsAvailable: !isDerivedAward,
            detailMessage: nil,
            recoveryEnergyDebit: recoveryEnergyDebit,
            recoveryEnergyXP: energyXP,
            bonusWeekend: try readBonusWeekend(workoutID: workoutID, in: db, for: user),
            comeback: try readComeback(sourceID: workoutID, in: db, for: user),
            drinks: try readUsedDrinks(workoutID: workoutID, in: db, for: user),
            activity: activity,
            activities: activities,
            bonusAttributions: try readWorkoutBonus(id: workoutID, activities: activities ?? [], stored: stored, in: db, for: user),
            badge: try logBadge(ofEntry: workoutID, in: db, for: user).rawValue
        )
        if !isDerivedAward {
            try validateReconciliation(detail, constants: constants)
        }
        return detail
    }
}

private func readRecoveryEnergyWorkoutDebit(
    from row: Row,
    workoutID: String
) throws -> RecoveryEnergyWorkoutDebit? {
    let sequence: Int64? = row["energy_debit_sequence"]
    guard let sequence else { return nil }
    guard sequence > 0 else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStoredDebit(
            sequence: sequence
        )
    }
    let occurredAt: Double? = row["energy_debit_occurred_at"]
    let startedAt: Double? = row["energy_debit_started_at"]
    let title: String? = row["energy_debit_title"]
    let cost: Int? = row["energy_debit_cost"]
    let formulaVersion: Int? = row["energy_debit_formula_version"]
    guard let occurredAt, let title, let cost, let formulaVersion else {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStoredDebit(
            sequence: sequence
        )
    }

    let debit = RecoveryEnergyWorkoutDebit(
        workoutID: workoutID,
        startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
        occurredAt: Date(timeIntervalSince1970: occurredAt),
        title: title,
        cost: cost,
        formulaVersion: formulaVersion
    )
    do {
        return try debit.validated()
    } catch {
        throw SQLiteRecoveryEnergyWorkoutDebitError.invalidStoredDebit(
            sequence: sequence
        )
    }
}

func validateWorkoutHistory(
    _ workout: WorkoutDetailPayload,
    workoutID: String,
    xpBySkill: [Skill: Double],
    occurredAt: Date,
    constants: WorkoutHistoryConstants = .default
) throws {
    guard !workoutID.isEmpty,
          workout.id == workoutID,
          workout.detailsAvailable,
          workoutID.utf8.count <= constants.maximumWorkoutIDLength
    else { throw SQLiteWorkoutHistoryError.invalidWorkoutID }
    guard occurredAt.timeIntervalSince1970.isFinite,
          workout.endedAt.timeIntervalSince1970.isFinite,
          workout.endedAt == occurredAt,
          workout.startedAt?.timeIntervalSince1970.isFinite != false
    else { throw SQLiteWorkoutHistoryError.invalidDate }

    var exerciseIndices = Set<Int>()
    var tracedTotals: [Skill: Double] = [:]
    var declaredTotals: [Skill: Double] = [:]
    for attribution in workout.attributions {
        guard let skill = Skill(rawValue: attribution.skill),
              declaredTotals[skill] == nil,
              attribution.xp.isFinite,
              attribution.xp >= 0
        else { throw SQLiteWorkoutHistoryError.invalidAttribution }
        declaredTotals[skill] = attribution.xp
    }
    for exercise in workout.exercises {
        guard exercise.index >= 0,
              exerciseIndices.insert(exercise.index).inserted
        else { throw SQLiteWorkoutHistoryError.invalidIndex }
        var setIndices = Set<Int>()
        for set in exercise.sets {
            guard set.index >= 0, setIndices.insert(set.index).inserted else {
                throw SQLiteWorkoutHistoryError.invalidIndex
            }
            let metrics = [
                set.weightKilograms,
                set.repetitions,
                set.distanceMetres,
                set.durationSeconds,
                set.rpe
            ].compactMap { $0 }
            guard metrics.allSatisfy(\.isFinite) else {
                throw SQLiteWorkoutHistoryError.invalidMetric
            }
            if !set.isScored {
                let reason = set.message?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !reason.isEmpty else {
                    throw SQLiteWorkoutHistoryError.missingUnscoredReason
                }
                guard set.attributions.isEmpty else {
                    throw SQLiteWorkoutHistoryError.invalidAttribution
                }
            }
            var skills = Set<Skill>()
            for attribution in set.attributions {
                guard let skill = Skill(rawValue: attribution.skill),
                      skills.insert(skill).inserted,
                      attribution.xp.isFinite,
                      attribution.xp >= 0
                else { throw SQLiteWorkoutHistoryError.invalidAttribution }
                tracedTotals[skill, default: 0] += attribution.xp
            }
        }
    }

    for skill in Skill.allCases {
        guard constants.reconciles(
            declaredTotals[skill] ?? 0,
            xpBySkill[skill] ?? 0
        ) else {
            throw SQLiteWorkoutHistoryError.attributionMismatch(skill: skill)
        }
        guard constants.reconciles(
            tracedTotals[skill] ?? 0,
            xpBySkill[skill] ?? 0
        ) else {
            throw SQLiteWorkoutHistoryError.attributionMismatch(skill: skill)
        }
    }
}

/// `scoringVersion` is `workout_log.scoring_version` (`v23-scoring-version`):
/// the rules this workout was scored under, so a later replay (S1) can score
/// it under exactly those rules rather than whatever is current when it
/// replays. Every caller passes one explicitly — `SQLiteWorkoutScoreStore`'s
/// production commit threads the version the processor scored under;
/// `SQLiteDerivedAwardStore` and this store's own non-versioned `commit`
/// overload thread `ScoringVersion.current.id`, since neither carries a more
/// specific version of its own.
func writeWorkoutHistory(
    _ workout: WorkoutDetailPayload,
    scoringVersion: Int,
    replacingExisting: Bool = false,
    to db: Database,
    for user: UserID
) throws {
    if replacingExisting {
        try db.execute(sql: "UPDATE workout_log SET title = ?, started_at = ?, ended_at = ?, scoring_version = ? WHERE user_id = ? AND workout_id = ?",
                       arguments: [workout.title, workout.startedAt?.timeIntervalSince1970, workout.endedAt.timeIntervalSince1970, scoringVersion, user.rawValue, workout.id])
        for table in ["workout_set_xp", "workout_set", "workout_exercise"] {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workout.id])
        }
    } else {
        try db.execute(
        sql: """
            INSERT INTO workout_log (
                workout_id, title, started_at, ended_at, user_id, scoring_version
            )
            VALUES (?, ?, ?, ?, ?, ?)
            """,
        arguments: [
            workout.id,
            workout.title,
            workout.startedAt?.timeIntervalSince1970,
            workout.endedAt.timeIntervalSince1970,
            user.rawValue,
            scoringVersion
        ]
        )
    }

    for exercise in workout.exercises.sorted(by: { $0.index < $1.index }) {
        try db.execute(
            sql: """
                INSERT INTO workout_exercise
                    (workout_id, exercise_index, title, template_id, user_id)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [workout.id, exercise.index, exercise.title, exercise.templateID, user.rawValue]
        )
        for set in exercise.sets.sorted(by: { $0.index < $1.index }) {
            try db.execute(
                sql: """
                    INSERT INTO workout_set (
                        workout_id, exercise_index, set_index, set_type,
                        weight_kg, repetitions, distance_metres,
                        duration_seconds, rpe, is_scored, message, user_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    workout.id,
                    exercise.index,
                    set.index,
                    set.type,
                    set.weightKilograms,
                    set.repetitions,
                    set.distanceMetres,
                    set.durationSeconds,
                    set.rpe,
                    set.isScored ? 1 : 0,
                    set.message,
                    user.rawValue
                ]
            )
            for attribution in set.attributions {
                try db.execute(
                    sql: """
                        INSERT INTO workout_set_xp (
                            workout_id, exercise_index, set_index, skill, xp, user_id
                        ) VALUES (?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        workout.id,
                        exercise.index,
                        set.index,
                        attribution.skill,
                        attribution.xp,
                        user.rawValue
                    ]
                )
            }
        }
    }
}

private struct StoredSetKey: Hashable {
    let exerciseIndex: Int
    let setIndex: Int
}

private func readWorkoutAttributions(
    workoutIDs: [String],
    for user: UserID,
    from db: Database
) throws -> [String: [WorkoutXPAttributionPayload]] {
    guard !workoutIDs.isEmpty else { return [:] }
    let placeholders = Array(repeating: "?", count: workoutIDs.count)
        .joined(separator: ", ")
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT event.workout_id, event.skill,
                   SUM(event.xp * (\(recoveryEnergyXPProjectionSQL))) AS xp
            FROM xp_event event
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON \(activityAwareEnergyOutcomeJoinSQL())
            WHERE event.kind = 'earned' AND event.user_id = ?
              AND event.workout_id IN (\(placeholders))
            GROUP BY event.workout_id, event.skill
            """,
        arguments: StatementArguments([user.rawValue] + workoutIDs)
    )
    var totals: [String: [Skill: Double]] = [:]
    for row in rows {
        let workoutID: String = row["workout_id"]
        let rawSkill: String = row["skill"]
        guard let skill = Skill(rawValue: rawSkill) else {
            throw SQLiteWorkoutHistoryError.unknownStoredSkill(rawSkill)
        }
        totals[workoutID, default: [:]][skill] = row["xp"]
    }
    return totals.mapValues { values in
        Skill.allCases.compactMap { skill in
            values[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
    }
}

/// Review fix (finding 1, PR #187, 28 Sep 2026): the settled activities a
/// Hevy workout holds, for a page of workouts in the Adventure Log list,
/// whose credited XP and muscle memory its row adds to the workout's own.
/// A Hevy-sourced touch — founding,
/// linked, still-`pending` (finding 6, PR #228) or separated — counts,
/// matching `activityHasAHevyRecord` exactly; an activity founded and paid
/// by Health with no Hevy record at all never reaches a Hevy workout's own
/// list row.
private func readHevyWorkoutActivities(
    workoutIDs: [String],
    stored: StoredEnergyHistory,
    for user: UserID,
    from db: Database
) throws -> [String: [ActivityReceiptPayload]] {
    try Dictionary(uniqueKeysWithValues: workoutIDs.map { id in
        (id, try readHistoricalActivityReceiptsForWorkout(id: id, stored: stored, in: db, for: user))
    })
}

/// `base` with `extra` folded in per skill — the same shape
/// `WorkoutExercisePayload`'s own `summedAttributions` produces, kept
/// separate here since this file merges two already-built attribution
/// lists rather than raw set rows.
func mergeAttributions(
    _ base: [WorkoutXPAttributionPayload], _ extra: [WorkoutXPAttributionPayload]
) -> [WorkoutXPAttributionPayload] {
    var totals: [Skill: Double] = [:]
    for attribution in base + extra {
        guard let skill = Skill(rawValue: attribution.skill) else { continue }
        totals[skill, default: 0] += attribution.xp
    }
    return Skill.allCases.compactMap { skill in
        totals[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
    }
}

func readEnergyHistoryExercises(
    workoutID: String,
    for user: UserID,
    from db: Database,
    includeAttributions: Bool = true
) throws -> [WorkoutExercisePayload] {
    let exerciseRows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise_index, title, template_id
            FROM workout_exercise
            WHERE workout_id = ? AND user_id = ?
            ORDER BY exercise_index ASC
            """,
        arguments: [workoutID, user.rawValue]
    )
    let setRows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise_index, set_index, set_type, weight_kg,
                   repetitions, distance_metres, duration_seconds, rpe,
                   is_scored, message
            FROM workout_set
            WHERE workout_id = ? AND user_id = ?
            ORDER BY exercise_index ASC, set_index ASC
            """,
        arguments: [workoutID, user.rawValue]
    )
    // Classification needs source facts only; unknown or repriced live XP
    // cannot break an otherwise readable protected receipt.
    let attributionRows: [Row] = includeAttributions ? try Row.fetchAll(
        db,
        sql: """
            SELECT set_xp.exercise_index, set_xp.set_index, set_xp.skill,
                   set_xp.xp * (\(recoveryEnergyXPMultiplierSQL)) AS xp
            FROM workout_set_xp set_xp
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = set_xp.workout_id
             AND outcome.user_id = set_xp.user_id
            WHERE set_xp.workout_id = ? AND set_xp.user_id = ?
            """,
        arguments: [workoutID, user.rawValue]
    ) : []

    var attributionsBySet: [StoredSetKey: [Skill: Double]] = [:]
    for row in attributionRows {
        let rawSkill: String = row["skill"]
        guard let skill = Skill(rawValue: rawSkill) else {
            throw SQLiteWorkoutHistoryError.unknownStoredSkill(rawSkill)
        }
        let key = StoredSetKey(
            exerciseIndex: row["exercise_index"],
            setIndex: row["set_index"]
        )
        attributionsBySet[key, default: [:]][skill] = row["xp"]
    }

    var setsByExercise: [Int: [WorkoutSetPayload]] = [:]
    for row in setRows {
        let exerciseIndex: Int = row["exercise_index"]
        let setIndex: Int = row["set_index"]
        let key = StoredSetKey(exerciseIndex: exerciseIndex, setIndex: setIndex)
        let values = attributionsBySet[key] ?? [:]
        let attributions = Skill.allCases.compactMap { skill in
            values[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let isScored: Int = row["is_scored"]
        setsByExercise[exerciseIndex, default: []].append(WorkoutSetPayload(
            index: setIndex,
            type: row["set_type"],
            weightKilograms: row["weight_kg"],
            repetitions: row["repetitions"],
            distanceMetres: row["distance_metres"],
            durationSeconds: row["duration_seconds"],
            rpe: row["rpe"],
            attributions: attributions,
            isScored: isScored == 1,
            message: row["message"]
        ))
    }

    return exerciseRows.map { row in
        let index: Int = row["exercise_index"]
        return WorkoutExercisePayload(
            index: index,
            title: row["title"],
            templateID: row["template_id"],
            sets: setsByExercise[index] ?? []
        )
    }
}

private func validateReconciliation(
    _ workout: WorkoutDetailPayload,
    constants: WorkoutHistoryConstants
) throws {
    var workoutTotals: [Skill: Double] = [:]
    for attribution in workout.attributions {
        guard let skill = Skill(rawValue: attribution.skill) else {
            throw SQLiteWorkoutHistoryError.unknownStoredSkill(attribution.skill)
        }
        workoutTotals[skill] = attribution.xp
    }
    var exerciseTotals: [Skill: Double] = [:]
    for attribution in workout.exercises.flatMap(\.attributions) {
        guard let skill = Skill(rawValue: attribution.skill) else {
            throw SQLiteWorkoutHistoryError.unknownStoredSkill(attribution.skill)
        }
        exerciseTotals[skill, default: 0] += attribution.xp
    }
    for skill in Skill.allCases {
        guard constants.reconciles(
            workoutTotals[skill] ?? 0,
            exerciseTotals[skill] ?? 0
        ) else {
            throw SQLiteWorkoutHistoryError.attributionMismatch(skill: skill)
        }
    }
}
