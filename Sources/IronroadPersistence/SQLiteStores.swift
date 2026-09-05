import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteStoreValidationError: Error, Equatable, CustomStringConvertible {
    case invalidRollingBest(exerciseID: String)
    case invalidOccurrenceDate
    case invalidEnergyXPCommitDate
    case invalidWorkoutEventID

    public var description: String {
        switch self {
        case .invalidRollingBest(let exerciseID):
            "Rolling-best state for exercise \(exerciseID) is invalid."
        case .invalidOccurrenceDate:
            "The XP occurrence date is invalid."
        case .invalidEnergyXPCommitDate:
            "The server commit time cannot produce a valid Energy XP deadline."
        case .invalidWorkoutEventID:
            "The generated workout event ID is invalid."
        }
    }
}

enum SQLiteInitialScoreFailpoint: Sendable {
    case none
    case afterEventShell
}

enum SQLiteInitialScoreInjectedFailure: Error, Sendable, Equatable {
    case afterEventShell
}

public struct SQLiteRollingBestStore: RollingBestStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func bests(
        forExerciseIDs ids: [String],
        for user: UserID
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await readBests(ids: ids, from: database, for: user)
    }

    public func save(
        _ bests: [String: LiftingXP.RollingBest],
        for user: UserID
    ) async throws {
        try validate(bests: bests)
        guard !bests.isEmpty else { return }

        try await database.writer.write { db in
            try write(bests: bests, to: db, for: user)
        }
    }
}

public struct SQLiteSkillXPStore: SkillXPStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    /// Records the award marker and all per-skill rows in one transaction.
    ///
    /// The marker is keyed by workout and kind, so even a retry whose skill
    /// set differs from the first attempt is rejected. It is also written for
    /// an empty result, matching the in-memory store's append semantics.
    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        for user: UserID
    ) async throws {
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)

        try await database.writer.write { db in
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try validateFiniteTotals(
                afterAdding: xpBySkill, in: db, for: user
            )
            try write(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                to: db,
                for: user
            )
        }
    }

    public func totals(for user: UserID) async throws -> [SkillTotals] {
        try await readTotals(from: database, for: user)
    }
}

/// The production score store. XP, the award marker, and every rolling best
/// are committed in one SQLite transaction.
public struct SQLiteWorkoutScoreStore: WorkoutScoreStore {
    let database: IronroadDatabase
    private let energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy
    private let now: @Sendable () -> Date
    /// Whose scoring transactions this store commits. `WorkoutScoreStore` is
    /// deliberately not widened: every method on it operates within a single
    /// workout, which belongs to exactly one person, so the identity is a
    /// property of the store rather than an argument repeated on each call.
    private let user: UserID
    private let eventIDGenerator: @Sendable () -> String
    private let initialScoreFailpoint: SQLiteInitialScoreFailpoint

    public init(
        database: IronroadDatabase,
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        user: UserID
    ) {
        self.database = database
        self.energyXPDeadlinePolicy = energyXPDeadlinePolicy
        self.now = now
        self.user = user
        self.eventIDGenerator = {
            "evt_" + UUID().uuidString
                .replacingOccurrences(of: "-", with: "")
                .lowercased()
        }
        self.initialScoreFailpoint = .none
    }

    init(
        database: IronroadDatabase,
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        user: UserID,
        eventIDGenerator: @escaping @Sendable () -> String,
        initialScoreFailpoint: SQLiteInitialScoreFailpoint = .none
    ) {
        self.database = database
        self.energyXPDeadlinePolicy = energyXPDeadlinePolicy
        self.now = now
        self.user = user
        self.eventIDGenerator = eventIDGenerator
        self.initialScoreFailpoint = initialScoreFailpoint
    }

    public func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await readBests(ids: ids, from: database, for: user)
    }

    public func equipmentState() async throws -> EquipmentStatePayload {
        try await database.writer.read { db in
            // Pending drops count as already owned for uniqueness, but cannot be
            // equipped or returned by the public equipment store yet.
            try readEquipmentState(from: db, includePending: true, for: user)
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) async throws {
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)

        try await database.writer.write { db in
            // Claim first. A duplicate cannot move rolling-best state.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try validateFiniteTotals(
                afterAdding: xpBySkill, in: db, for: user
            )
            try write(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                to: db,
                for: user
            )
            try write(bests: rollingBests, to: db, for: user)
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload
    ) async throws {
        if let recoveryEnergyDebit = workout.recoveryEnergyDebit {
            try await commit(
                workoutID: workoutID,
                xpBySkill: xpBySkill,
                kind: kind,
                occurredAt: occurredAt,
                rollingBests: rollingBests,
                workout: workout,
                recoveryEnergyDebit: recoveryEnergyDebit
            )
            return
        }

        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)
        try validateWorkoutHistory(
            workout,
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            occurredAt: occurredAt
        )

        try await database.writer.write { db in
            // The award marker remains first: a duplicate cannot add history
            // rows or move rolling-best state.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try validateFiniteTotals(
                afterAdding: xpBySkill, in: db, for: user
            )
            try write(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                to: db,
                for: user
            )
            try writeWorkoutHistory(workout, to: db, for: user)
            try write(bests: rollingBests, to: db, for: user)
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrop: nil
        )
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrop: WorkoutEquipmentDrop?
    ) async throws {
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)
        try validateWorkoutHistory(
            workout,
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            occurredAt: occurredAt
        )
        try validateRecoveryEnergyWorkoutDebit(
            recoveryEnergyDebit,
            workoutID: workoutID,
            occurredAt: occurredAt,
            workout: workout
        )
        if let equipmentDrop {
            let expectedChance = WorkoutDropTable.ironboundBarbellChance(
                baseWorkoutXP: equipmentDrop.baseWorkoutXP
            )
            guard WorkoutHistoryConstants.default.reconciles(
                equipmentDrop.chance,
                expectedChance
            ), equipmentDrop.acquiredAt == occurredAt else {
                throw SQLiteEquipmentStoreError.invalidDrop
            }
        }

        try await database.writer.write { db in
            let committedAt = now()
            let deadlineAt = committedAt.addingTimeInterval(
                energyXPDeadlinePolicy.gracePeriodSeconds
            )
            guard committedAt.timeIntervalSince1970.isFinite,
                  deadlineAt.timeIntervalSince1970.isFinite else {
                throw SQLiteStoreValidationError.invalidEnergyXPCommitDate
            }

            // Claim first. Any later failure, including the debit insert,
            // rolls this marker and every other score row back together.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try validateFiniteTotals(
                afterAdding: xpBySkill, in: db, for: user
            )
            try write(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                to: db,
                for: user
            )
            try writeWorkoutHistory(workout, to: db, for: user)
            // The debit's parent history row now exists, but this remains the
            // same GRDB writer transaction as the award and rolling bests.
            try writeRecoveryEnergyWorkoutDebit(
                recoveryEnergyDebit,
                pendingXPDeadlineAt: deadlineAt,
                to: db,
                for: user
            )
            if let equipmentDrop {
                try writeEquipmentDrop(
                    equipmentDrop,
                    workoutID: workoutID,
                    to: db,
                    for: user
                )
            }
            try write(bests: rollingBests, to: db, for: user)
            try writePendingWorkoutEventShell(
                eventID: eventIDGenerator(),
                workoutID: workoutID,
                workoutTitle: workout.title,
                occurredAt: occurredAt,
                createdAt: committedAt,
                to: db,
                for: user
            )
            if initialScoreFailpoint == .afterEventShell {
                throw SQLiteInitialScoreInjectedFailure.afterEventShell
            }
        }
    }
}

private func writePendingWorkoutEventShell(
    eventID: String,
    workoutID: String,
    workoutTitle: String,
    occurredAt: Date,
    createdAt: Date,
    to db: Database,
    for user: UserID
) throws {
    guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
        throw SQLiteStoreValidationError.invalidWorkoutEventID
    }
    let title = WorkoutOutcomeText.sanitizedWorkoutTitle(workoutTitle)

    try db.execute(
        sql: """
            UPDATE recovery_energy_xp_outcome
            SET event_schema_version = 1
            WHERE workout_id = ? AND user_id = ? AND event_schema_version IS NULL
            """,
        arguments: [workoutID, user.rawValue]
    )
    guard db.changesCount == 1 else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
    }

    try db.execute(
        sql: """
            INSERT INTO game_event (
                user_id, event_id, schema_version, source, source_workout_id,
                workout_id, workout_title, occurred_at, created_at, state
            ) VALUES (?, ?, 1, 'hevy', ?, ?, ?, ?, ?, 'pending')
            """,
        arguments: [
            user.rawValue,
            eventID,
            workoutID,
            workoutID,
            title,
            occurredAt.timeIntervalSince1970,
            createdAt.timeIntervalSince1970
        ]
    )
}

func claimAward(
    workoutID: String,
    kind: XPKind,
    occurredAt: Date,
    in db: Database,
    for user: UserID
) throws {
    try db.execute(
        sql: """
            INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(workout_id, kind) DO NOTHING
            """,
        arguments: [
            workoutID, kind.rawValue,
            occurredAt.timeIntervalSince1970, user.rawValue
        ]
    )
    guard db.changesCount == 1 else {
        throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
    }
}

func write(
    xpBySkill: [Skill: Double],
    workoutID: String,
    kind: XPKind,
    occurredAt: Date,
    to db: Database,
    for user: UserID
) throws {
    for (skill, xp) in xpBySkill.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
        try db.execute(
            sql: """
                INSERT INTO xp_event
                    (workout_id, skill, xp, kind, occurred_at, user_id)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                workoutID,
                skill.rawValue,
                xp,
                kind.rawValue,
                occurredAt.timeIntervalSince1970,
                user.rawValue
            ]
        )
    }
}

private func readTotals(
    from database: IronroadDatabase,
    for user: UserID
) async throws -> [SkillTotals] {
    // One read transaction for both queries, so a decay row appended by a
    // concurrent evaluation between two separate reads cannot leave `earned`
    // and `decayed` describing two different instants.
    let (sums, decayed): ([String: [String: Double]], [String: Double]) =
        try await database.writer.read { db in
            let sums: [String: [String: Double]] = try Row.fetchAll(
                db,
                sql: """
                    SELECT event.skill, event.kind,
                           SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS total
                    FROM xp_event event
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON outcome.workout_id = event.workout_id
                    WHERE event.user_id = ?
                    GROUP BY event.skill, event.kind
                    """,
                arguments: [user.rawValue]
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                let kind: String = row["kind"]
                result[skill, default: [:]][kind] = row["total"]
            }

            // Atrophy's append-only decay log, summed per skill. Never
            // joined into the query above: it has no `kind` and no
            // relationship to `xp_award`, and folding it in as a third
            // `kind` would make `validateXPForAppend`'s `XPKind` enum lie
            // about what it enumerates.
            let decayed: [String: Double] = try Row.fetchAll(
                db,
                sql: """
                    SELECT skill, SUM(xp_removed) AS total
                    FROM skill_decay_event
                    WHERE user_id = ?
                    GROUP BY skill
                    """,
                arguments: [user.rawValue]
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                result[skill] = row["total"]
            }

            return (sums, decayed)
        }

    return Skill.allCases.map { skill in
        let values = sums[skill.rawValue] ?? [:]
        return SkillTotals(
            skill: skill,
            earned: values[XPKind.earned.rawValue] ?? 0,
            granted: values[XPKind.granted.rawValue] ?? 0,
            decayed: decayed[skill.rawValue] ?? 0
        )
    }
}

private func readBests(
    ids: [String],
    from database: IronroadDatabase,
    for user: UserID
) async throws -> [String: LiftingXP.RollingBest] {
    let ids = Array(Set(ids))
    guard !ids.isEmpty else { return [:] }

    return try await database.writer.read { db in
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT exercise_id, peak, reference_value, last_observation
                FROM rolling_best
                WHERE user_id = ? AND exercise_id IN (\(placeholders))
                """,
            arguments: StatementArguments([user.rawValue] + ids)
        )

        return try rows.reduce(into: [:]) { result, row in
            let exerciseID: String = row["exercise_id"]
            let best = LiftingXP.RollingBest(
                peak: row["peak"],
                referenceValue: row["reference_value"],
                lastObservation: Date(timeIntervalSince1970: row["last_observation"])
            )
            try validate(bests: [exerciseID: best])
            result[exerciseID] = best
        }
    }
}

private func write(
    bests: [String: LiftingXP.RollingBest],
    to db: Database,
    for user: UserID
) throws {
    for (exerciseID, best) in bests.sorted(by: { $0.key < $1.key }) {
        try db.execute(
            sql: """
                INSERT INTO rolling_best
                    (user_id, exercise_id, peak, reference_value, last_observation)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id, exercise_id) DO UPDATE SET
                    peak = excluded.peak,
                    reference_value = excluded.reference_value,
                    last_observation = excluded.last_observation
                """,
            arguments: [
                user.rawValue,
                exerciseID,
                best.peak,
                best.referenceValue,
                best.lastObservation.timeIntervalSince1970
            ]
        )
    }
}

func validate(occurredAt: Date) throws {
    guard occurredAt.timeIntervalSince1970.isFinite else {
        throw SQLiteStoreValidationError.invalidOccurrenceDate
    }
}

func validateFiniteTotals(
    afterAdding xpBySkill: [Skill: Double],
    in db: Database,
    for user: UserID
) throws {
    for (skill, xp) in xpBySkill {
        let existing = try Double.fetchOne(
            db,
            sql: """
                SELECT COALESCE(SUM(xp), 0) FROM xp_event
                WHERE skill = ? AND user_id = ?
                """,
            arguments: [skill.rawValue, user.rawValue]
        ) ?? 0
        guard (existing + xp).isFinite else {
            throw InvalidXPAppend(skill: skill, xp: xp)
        }
    }
}

func validate(bests: [String: LiftingXP.RollingBest]) throws {
    for (exerciseID, best) in bests {
        guard best.peak.isFinite,
              best.peak > 0,
              best.referenceValue.isFinite,
              best.referenceValue > 0,
              best.lastObservation.timeIntervalSince1970.isFinite
        else {
            throw SQLiteStoreValidationError.invalidRollingBest(
                exerciseID: exerciseID
            )
        }
    }
}
