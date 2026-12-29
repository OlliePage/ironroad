import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// Per-lift records as a projection over the scored trace ingest already
/// keeps, unioned with the counting-only Hevy history (plan 2026-09-27,
/// decision D6) when the caller says history is enabled. Nothing here is
/// ever written; disabling history simply drops the union's second half, so
/// a disabled importer never leaves stale rows visible.
public struct SQLiteLiftRecordsStore: LiftRecordsStore {
    private let database: IronroadDatabase
    private let epleyRepetitionDivisor: Double
    /// For the records of lifts done with the body. They are measured by one
    /// weight for all sets, so that a weigh-in never makes a record.
    private let bodyMass: ProjectionBodyMassResolver
    private let now: @Sendable () -> Date
    /// Whether the server reads the owner's Hevy. Every other player has the
    /// Hevy they connected themselves, or none.
    private let hasHevy: Bool

    public init(database: IronroadDatabase, liftingConstants: LiftingXP.Constants = .default,
                bodyMass: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }, now: @escaping @Sendable () -> Date = { Date() },
                hasHevy: Bool = true) {
        self.hasHevy = hasHevy
        self.bodyMass = bodyMass
        self.now = now
        self.database = database
        self.epleyRepetitionDivisor = liftingConstants.epleyRepetitionDivisor
    }

    public func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) async throws -> SkillLiftsPayload {
        let (templates, observations, history, recordHistory, body) = try await database.writer.read { db in
            (
                try Self.readTemplates(from: db, for: user),
                try Self.readObservations(historyEnabled: historyEnabled, from: db, for: user),
                try readHistoryStatus(historyEnabled: historyEnabled, from: db, for: user),
                try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user),
                try bodyMass(db, now(), user)
            )
        }
        return LiftRecords.skillLifts(
            skill: skill, templates: templates, observations: observations, history: history, recordHistory: recordHistory,
            bodyKilograms: body, epleyRepetitionDivisor: epleyRepetitionDivisor
        )
    }

    public func liftSessions(
        _ skill: Skill, key: String, historyEnabled: Bool, for user: UserID
    ) async throws -> LiftSessionsPayload? {
        let (templates, observations, history) = try await database.writer.read { db in
            (
                try Self.readTemplates(from: db, for: user),
                try Self.readObservations(historyEnabled: historyEnabled, from: db, for: user),
                try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user)
            )
        }
        return LiftRecords.liftSessions(
            skill: skill, key: key, templates: templates, observations: observations, history: history,
            epleyRepetitionDivisor: epleyRepetitionDivisor
        )
    }

    public func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) async throws -> WorkoutLiftCountsPayload? {
        try await database.writer.read { db in
            let known = try Bool.fetchOne(
                db,
                sql: """
                    SELECT EXISTS(
                        SELECT 1 FROM workout_log WHERE user_id = ? AND workout_id = ? AND deleted_at IS NULL
                    )
                    """,
                arguments: [user.rawValue, workoutID]
            ) ?? false
            guard known else { return nil }

            let templates = try Self.readTemplates(from: db, for: user)
            let observations = try Self.readObservations(historyEnabled: historyEnabled, from: db, for: user)
            return LiftRecords.workoutCounts(workoutID: workoutID, templates: templates, observations: observations,
                history: try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user),
                epleyRepetitionDivisor: epleyRepetitionDivisor)
        }
    }

    public func newBests(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutNewBestPayload]] {
        guard !workoutIDs.isEmpty, historyEnabled else { return [:] }
        return try await database.writer.read { db in
            let history = try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user)
            guard history.state == .complete else { return [:] }
            let all = LiftRecords.newBests(templates: try Self.readTemplates(from: db, for: user),
                observations: try Self.readObservations(historyEnabled: historyEnabled, from: db, for: user),
                history: history, epleyRepetitionDivisor: epleyRepetitionDivisor)
            let requested = Set(workoutIDs)
            return all.filter { requested.contains($0.key) }
        }
    }

    public func workoutRecords(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutRecordPayload]] {
        guard !workoutIDs.isEmpty, historyEnabled else { return [:] }
        return try await database.writer.read { db in
            let history = try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user)
            guard history.state == .complete else { return [:] }
            let templates = try Self.readTemplates(from: db, for: user)
            let observations = try Self.readObservations(historyEnabled: historyEnabled, from: db, for: user)
            var records: [String: [WorkoutRecordPayload]] = [:]
            // Each by the player's weight on its own day, or one would come and
            // go from the Log with the scales. Those of one weight share a reading.
            let ends = Dictionary(observations.map { ($0.workoutID, $0.endedAt) }) { first, _ in first }
            let bodies = try Dictionary(uniqueKeysWithValues: Set(workoutIDs).compactMap { id in ends[id].map { (id, $0) } }
                .map { id, endedAt in (id, try bodyMass(db, endedAt, user)) })
            for (body, workouts) in Dictionary(grouping: bodies, by: \.value) {
                let all = LiftRecords.workoutRecords(templates: templates, observations: observations, history: history, bodyKilograms: body)
                for (id, _) in workouts { records[id] = all[id] }
            }
            return records
        }
    }

    public func recordMarks(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: LiftRecordMarks] {
        guard historyEnabled else { return [:] }
        return try await database.writer.read { db in try marks(of: templateIDs, at: now(), in: db, for: user) }
    }

    /// The marks of these exercises, from every set there is.
    func marks(of templateIDs: Set<String>, at date: Date, in db: Database, for user: UserID) throws -> [String: LiftRecordMarks] {
        guard !templateIDs.isEmpty else { return [:] }
        let history = try readPersonalBestHistoryStatus(historyEnabled: true, from: db, for: user)
        guard history.state == .complete else { return [:] }
        return LiftRecords.marks(templateIDs: templateIDs, templates: try Self.readTemplates(from: db, for: user),
            observations: try Self.readObservations(historyEnabled: true, from: db, for: user), history: history,
            bodyKilograms: try bodyMass(db, date, user))
    }

    public func pastSets(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: [LiftSessionPayload]] {
        guard !templateIDs.isEmpty, historyEnabled else { return [:] }
        let observations = try await database.writer.read { db -> [LiftObservation] in
            guard try readPersonalBestHistoryStatus(historyEnabled: historyEnabled, from: db, for: user).state == .complete else { return [] }
            return try Self.readObservations(of: templateIDs, historyEnabled: historyEnabled, from: db, for: user)
        }
        return Dictionary(grouping: observations.filter { $0.setType != "warmup" }) { $0.templateID ?? "" }.mapValues { sets in
            Dictionary(grouping: sets, by: \.workoutID).map { workoutID, sets in
                LiftSessionPayload(workoutID: workoutID, endedAt: sets[0].endedAt, sets: sets
                    .sorted { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
                    .map { LiftSessionSetPayload(mark: nil, loadKind: .load, weightKilograms: $0.weightKilograms, repetitions: $0.repetitions) })
            }
        }
    }

    private func readPersonalBestHistoryStatus(historyEnabled: Bool, from db: Database, for user: UserID) throws -> LiftHistoryStatusPayload {
        let status = try readHistoryStatus(historyEnabled: historyEnabled, from: db, for: user)
        let hevy = try hevyState(of: user, in: db)
        guard historyEnabled, hevy != .none else { return status }
        let row = try Row.fetchOne(db, sql: "SELECT scan_completed_at, failure_code FROM lift_history_import WHERE user_id = ?", arguments: [user.rawValue])
        guard row != nil || hevy == .refused else { return status }
        let completed: Double? = row?["scan_completed_at"]
        // A player's own readers stop when their key is refused, and may stop
        // before the count has written down why.
        let failure: String? = hevy == .refused ? "unauthorised" : row?["failure_code"]
        // Hevy has stopped answering this key, perhaps for good, and records
        // must not wait for it. A whole history counted before still stands, and
        // so does none at all; only a first count cut short is known to lack some.
        let isRefused = failure == "unauthorised" && (status.state == .complete || status.workoutsCounted == 0)
        guard status.state == .complete || isRefused else { return status }
        let state: LiftHistoryState = isRefused ? .complete : failure != nil ? .failed : (completed == nil ? .counting : .complete)
        return .init(state: state, workoutsCounted: status.workoutsCounted, countedFrom: status.countedFrom)
    }

    /// The exercises are everyone's, but one somebody made up is theirs alone:
    /// any other player gets those only from a Hevy account or workouts of their
    /// own. The owner gets every one that came from no other player's Hevy, since
    /// it then came from the owner's. An exercise that does not say whether it was
    /// made up counts as if it was.
    static let isVisibleTemplate = """
        ((? AND id NOT IN (SELECT template_id FROM hevy_custom_exercise)) OR is_custom = 0
            OR id IN (SELECT template_id FROM hevy_custom_exercise WHERE user_id = ?)
            OR id IN (SELECT template_id FROM workout_exercise WHERE user_id = ?)
            OR id IN (SELECT template_id FROM lift_history_exercise WHERE user_id = ?))
        """
    static func visibleTemplateArguments(for user: UserID) -> StatementArguments {
        [user == .owner, user.rawValue, user.rawValue, user.rawValue]
    }

    private static func readTemplates(from db: Database, for user: UserID) throws -> [LiftTemplate] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT id, title, type, primary_muscle_group, is_custom FROM exercise_template
            WHERE \(isVisibleTemplate) ORDER BY id
            """, arguments: visibleTemplateArguments(for: user))
        // Those made in Ironroad count as Hevy's custom ones do, removed or not:
        // what was lifted in one still stands.
        let own = try SQLiteOwnExerciseStore.kept(withRemoved: true, in: db, for: user).map(\.exercise).map {
            LiftTemplate(id: $0.id, title: $0.name, type: $0.template.type, skill: $0.main, isCustom: true)
        }
        return own + rows.map { row in
            let id: String = row["id"]
            let title: String? = row["title"]
            let type: String? = row["type"]
            let groupRaw: String? = row["primary_muscle_group"]
            let skill = groupRaw
                .map(HevyMuscleGroup.init(rawValue:))
                .flatMap(MuscleGroupAttribution.skill(for:))
            return LiftTemplate(id: id, title: (title?.isEmpty == false ? title : nil) ?? id, type: type,
                                skill: skill, isCustom: (row["is_custom"] as Bool?) ?? false)
        }
    }

    /// Of every exercise, or of `templateIDs` alone.
    private static func readObservations(
        of templateIDs: Set<String>? = nil, historyEnabled: Bool, from db: Database, for user: UserID
    ) throws -> [LiftObservation] {
        let asked = templateIDs.map { ids in "AND e.template_id IN (\(ids.map { _ in "?" }.joined(separator: ", ")))" } ?? ""
        let scoredSQL = """
            SELECT e.workout_id AS workout_id, l.ended_at AS ended_at, e.exercise_index AS exercise_index,
                   e.title AS title, e.template_id AS template_id,
                   s.set_index AS set_index, s.set_type AS set_type, s.weight_kg AS weight_kg, s.repetitions AS repetitions
            FROM workout_exercise e
            JOIN workout_log l ON l.workout_id = e.workout_id AND l.user_id = e.user_id AND l.deleted_at IS NULL
            JOIN workout_set s ON s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index AND s.user_id = e.user_id
            WHERE e.user_id = ? AND e.template_id IS NOT NULL \(asked)
            """
        let historySQL = """
            UNION ALL
            SELECT e.workout_id AS workout_id, w.ended_at AS ended_at, e.exercise_index AS exercise_index,
                   e.title AS title, e.template_id AS template_id,
                   s.set_index AS set_index, s.set_type AS set_type, s.weight_kg AS weight_kg, s.repetitions AS repetitions
            FROM lift_history_workout w
            JOIN lift_history_exercise e ON e.user_id = w.user_id AND e.workout_id = w.workout_id
            JOIN lift_history_set s ON s.user_id = e.user_id AND s.workout_id = e.workout_id AND s.exercise_index = e.exercise_index
            WHERE w.user_id = ? AND e.template_id IS NOT NULL \(asked)
              AND NOT EXISTS (SELECT 1 FROM workout_log l WHERE l.user_id = w.user_id AND l.workout_id = w.workout_id)
            """
        let sql = historyEnabled ? scoredSQL + "\n" + historySQL : scoredSQL
        let one = [user.rawValue] + Array(templateIDs ?? [])
        let arguments = StatementArguments(historyEnabled ? one + one : one)
        let rows = try Row.fetchAll(db, sql: sql, arguments: arguments)
        return rows.map { row in
            LiftObservation(
                workoutID: row["workout_id"],
                endedAt: Date(timeIntervalSince1970: row["ended_at"]),
                exerciseIndex: row["exercise_index"],
                setIndex: row["set_index"],
                templateID: row["template_id"],
                exerciseTitle: row["title"] ?? "",
                setType: row["set_type"] ?? "normal",
                weightKilograms: row["weight_kg"],
                repetitions: row["repetitions"]
            )
        }
    }

    private enum Hevy { case none, refused, read }

    /// Older history only ever comes from the player's own Hevy. Without one,
    /// what is here is all there is, and their records wait for nothing.
    private func hevyState(of user: UserID, in db: Database) throws -> Hevy {
        guard user != .owner else { return hasHevy ? .read : .none }
        let state = try String.fetchOne(db, sql: "SELECT state FROM hevy_connection WHERE user_id = ?", arguments: [user.rawValue])
        guard let state else { return .none }
        return state == HevyConnection.State.refused.rawValue ? .refused : .read
    }

    private func readHistoryStatus(
        historyEnabled: Bool, from db: Database, for user: UserID
    ) throws -> LiftHistoryStatusPayload {
        guard historyEnabled else {
            return LiftHistoryStatusPayload(state: .disabled, workoutsCounted: 0, countedFrom: nil)
        }
        let workoutsCounted = try Int.fetchOne(
            db, sql: "SELECT COUNT(*) FROM lift_history_workout WHERE user_id = ?", arguments: [user.rawValue]
        ) ?? 0
        let countedFrom = try Double.fetchOne(
            db, sql: "SELECT MIN(ended_at) FROM lift_history_workout WHERE user_id = ?", arguments: [user.rawValue]
        ).map(Date.init(timeIntervalSince1970:))

        guard try hevyState(of: user, in: db) != .none else {
            return LiftHistoryStatusPayload(state: .complete, workoutsCounted: workoutsCounted, countedFrom: countedFrom)
        }
        guard let row = try Row.fetchOne(
            db, sql: "SELECT completed_at, failure_code FROM lift_history_import WHERE user_id = ?", arguments: [user.rawValue]
        ) else {
            return LiftHistoryStatusPayload(state: .waiting, workoutsCounted: workoutsCounted, countedFrom: countedFrom)
        }

        let completedAt: Double? = row["completed_at"]
        let failureCode: String? = row["failure_code"]
        let state: LiftHistoryState = completedAt != nil ? .complete : (failureCode != nil ? .failed : .counting)
        return LiftHistoryStatusPayload(state: state, workoutsCounted: workoutsCounted, countedFrom: countedFrom)
    }
}
