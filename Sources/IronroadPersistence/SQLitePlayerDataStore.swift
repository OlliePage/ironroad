import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

enum SQLitePlayerDataStoreError: Error, Equatable {
    /// A session about to be cleared still has XP, so the replay missed it.
    case stillPaid
    /// It touched something it must not. Undone, and says what.
    case undone(String)
}

/// `pl-data-deletion`: deletes one kind of a player's information, and works the
/// XP out again as if it had never been given.
///
/// Every statement names the player, and `DeletionGuards` compares every other
/// account's tables before and after. All of it is one transaction. A preview is
/// the same transaction, undone at the end.
public struct SQLitePlayerDataStore: PlayerDataStore {
    private let database: IronroadDatabase
    private let provider: SQLiteBodyMassProvider

    public init(database: IronroadDatabase, provider: SQLiteBodyMassProvider) {
        self.database = database
        self.provider = provider
    }

    public func weighIns(for user: UserID) async throws -> WeighInsPayload {
        try await database.writer.read { db in
            WeighInsPayload(weighIns: try Row.fetchAll(db, sql: """
                SELECT reading_id, kilograms, measured_at, source FROM body_mass_reading
                WHERE user_id = ? ORDER BY measured_at DESC, reading_id DESC
                """, arguments: [user.rawValue]).map { row in
                guard let source = BodyMassSource(rawValue: row["source"]) else { throw SQLiteBodyMassError.invalidStoredReading }
                return .init(readingID: row["reading_id"], kilograms: row["kilograms"],
                             measuredAt: Date(timeIntervalSince1970: row["measured_at"]), source: source)
            })
        }
    }

    public func preview(_ target: PlayerDataTarget, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload {
        try validate(occurredAt: date)
        return try await database.writer.writeWithoutTransaction { db in
            var payload: PlayerDataDeletionPayload?
            try db.inTransaction(.immediate) {
                payload = try remove(target, at: date, in: db, for: user)
                return .rollback
            }
            guard let payload else { throw PlayerDataRefusal.nothingThere }
            return payload
        }
    }

    public func delete(_ target: PlayerDataTarget, stamp: String, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload {
        try validate(occurredAt: date)
        let deleted = try await database.writer.writeWithoutTransaction { db in
            // SQLite otherwise leaves what was deleted in the page it was on.
            // `account-erase` rebuilds the file instead, and holds the server up
            // while it does.
            let before = try Int.fetchOne(db, sql: "PRAGMA secure_delete") ?? 0
            _ = try Int.fetchOne(db, sql: "PRAGMA secure_delete = 1")
            defer { _ = try? Int.fetchOne(db, sql: "PRAGMA secure_delete = \(before)") }
            var payload: PlayerDataDeletionPayload?
            try db.inTransaction(.immediate) {
                let removed = try remove(target, at: date, in: db, for: user)
                guard removed.stamp == stamp else { throw PlayerDataRefusal.changedSinceAsked }
                payload = removed
                return .commit
            }
            guard let payload else { throw PlayerDataRefusal.nothingThere }
            return payload
        }
        // The log still holds the pages as they were until it is written back.
        // A reader can hold that up, and the next checkpoint then does it.
        _ = try? await database.writer.writeWithoutTransaction { db in _ = try db.checkpoint(.truncate) }
        return deleted
    }

    // MARK: In one transaction

    /// What went, for the player to read and for the stamp.
    private struct Gone {
        var ids: Set<String> = []
        var times: [Double] = []
        var routines: Int?
        /// Workouts that stay because they may be Ironroad's own.
        var unsure = 0
    }

    private func remove(_ target: PlayerDataTarget, at now: Date, in db: Database, for user: UserID) throws -> PlayerDataDeletionPayload {
        let guards = try DeletionGuards(besides: user, in: db)
        let before = try readTotals(in: db, for: user)
        let gone = switch target {
        case .weighIn(let id): try removeWeighIns(only: id, at: now, in: db, for: user)
        case .all(.weight): try removeWeighIns(only: nil, at: now, in: db, for: user)
        case .all(.energy): try removeEnergy(in: db, for: user)
        case .all(let kind): try removeSessions(kind, at: now, in: db, for: user)
        }
        if let disturbance = try guards.disturbance(in: db) { throw SQLitePlayerDataStoreError.undone(disturbance) }

        let after = Dictionary(uniqueKeysWithValues: try readTotals(in: db, for: user).map { ($0.skill, $0) })
        func whole(_ xp: Double) -> Double { xp.rounded() }
        let levels = before.compactMap { old -> PlayerDataDeletionPayload.Level? in
            let level = after[old.skill]?.level ?? 1
            return level == old.level ? nil : .init(skill: old.skill.rawValue, before: old.level, after: level)
        }.sorted { $0.skill < $1.skill }
        let xpBefore = whole(before.reduce(0) { $0 + $1.total }), xpAfter = whole(after.values.reduce(0) { $0 + $1.total })
        // XP fades by the second, and a question may stand for a minute. What
        // was earned is the same however long it stands.
        func earned(_ totals: some Sequence<SkillTotals>) -> Double { whole(totals.reduce(0) { $0 + $1.total + $1.decayed }) }
        var said = [target.path.joined(separator: "/"), "\(gone.routines ?? 0)", "\(gone.unsure)"]
        said += ["\(earned(before))", "\(earned(after.values))"]
        said += levels.map { "\($0.skill) \($0.before) \($0.after)" }
        said += gone.ids.sorted()
        return PlayerDataDeletionPayload(
            kind: target.kind, count: gone.ids.count, routines: gone.routines, unsure: gone.unsure,
            firstAt: gone.times.min().map(Date.init(timeIntervalSince1970:)), lastAt: gone.times.max().map(Date.init(timeIntervalSince1970:)),
            xpBefore: xpBefore, xpAfter: xpAfter, levels: levels, stamp: SHA256.hexDigest(Array(said.joined(separator: "\n").utf8)))
    }

    // MARK: Workouts and sittings

    private struct Sessions {
        /// Entries in the Log that are this app's own.
        var entries: Set<String> = []
        /// Recordings of an activity, whichever app the activity began in.
        var records: Set<String> = []
        /// Everything of it by the other app's id.
        var samples: [String: EndedSession] = [:]
        var outings: [String] = []
        /// How many stay because they may be Ironroad's own.
        var unsure = 0
    }

    /// 28 December 2026. No app could record a run itself before then.
    private static let firstRecordedHere: Double = 1_798_416_000
    /// The app sends a run's track straight after the run. Where that fails it
    /// tries again whenever it is opened, and this is how long it is waited for.
    private static let trackWaitSeconds: Double = 30 * 86_400
    private static let recordable = Set(WorkoutRecordingKind.exercises.joined().map(\.activity.rawValue))

    private func sessions(_ kind: PlayerDataKind, at now: Date, in db: Database, for user: UserID) throws -> Sessions {
        var found = Sessions()
        func addAwards(_ condition: String) throws {
            for row in try Row.fetchAll(db, sql: "SELECT award_id, occurred_at FROM derived_award WHERE user_id = ? AND source \(condition) ?",
                                        arguments: [user.rawValue, mindfulSource]) {
                let id: String = row["award_id"]
                found.entries.insert(id)
                found.samples[String(id.dropFirst(DerivedAwardConstants.awardIDPrefix.count)).lowercased()] =
                    EndedSession(kind: kind == .mindfulness ? DiaryOutingKind.mindful.session : nil, endedAt: row["occurred_at"])
            }
        }
        switch kind {
        case .mindfulness:
            try addAwards("=")
        case .healthWorkouts:
            try addAwards("<>")
            // A run recorded in Ironroad arrives as Health's do, and stays. One
            // whose app did not say which it is, and whose track may still be on
            // its way, stays too, and the player is told.
            let since = now.timeIntervalSince1970 - Self.trackWaitSeconds
            func mayBeOurs(_ session: EndedSession, receivedAt: Double) -> Bool {
                receivedAt >= since && session.endedAt >= Self.firstRecordedHere && session.kind.map(Self.recordable.contains) == true
            }
            var staying: Set<String> = []
            for row in try Row.fetchAll(db, sql: """
                SELECT record_id, source_workout_id, activity_type, window_end, recorded_at, \(recordedHereSQL) AS is_ours
                FROM activity_record record WHERE user_id = ? AND source = 'health'
                """, arguments: [user.rawValue]) {
                let recordID: String = row["record_id"], session = EndedSession(kind: row["activity_type"], endedAt: row["window_end"])
                switch row["is_ours"] as Bool? {
                case true?:
                    staying.insert(recordID)
                case nil where mayBeOurs(session, receivedAt: row["recorded_at"]):
                    staying.insert(recordID)
                    found.unsure += 1
                default:
                    found.records.insert(recordID)
                    found.samples[(row["source_workout_id"] as String).lowercased()] = session
                }
            }
            for row in try Row.fetchAll(db, sql: """
                SELECT outing_id, kind, started_at, ended_at, distance_metres, recorded_at FROM diary_outing WHERE user_id = ?
                """, arguments: [user.rawValue]) {
                let id: String = row["outing_id"], name: String = row["kind"], kind = DiaryOutingKind(rawValue: name)
                let session = EndedSession(kind: kind?.session ?? name, endedAt: row["ended_at"])
                let recordID = try kind.flatMap {
                    try recordingOfOuting(id, kind: $0, start: Date(timeIntervalSince1970: row["started_at"]),
                                          end: Date(timeIntervalSince1970: session.endedAt), distanceMetres: row["distance_metres"], in: db, for: user)
                }
                if let recordID {
                    guard !staying.contains(recordID) else { continue }
                } else if found.samples[id.lowercased()] == nil, mayBeOurs(session, receivedAt: row["recorded_at"]) {
                    // The run itself may still be on the phone or the Watch.
                    found.unsure += 1
                    continue
                }
                found.outings.append(id)
                found.samples[id.lowercased()] = session
            }
        case .hevy:
            func isHevys(_ id: String) -> Bool {
                !ActivityAwards.isActivityAwardID(id) && !DerivedAwards.isDerivedAwardID(id) && !LoggedWorkouts.isLoggedHere(workoutID: id)
            }
            for row in try Row.fetchAll(db, sql: """
                SELECT workout_id, MAX(ended_at) AS ended_at FROM (
                    SELECT workout_id, ended_at FROM workout_log WHERE user_id = :user
                    UNION ALL SELECT workout_id, occurred_at FROM xp_award WHERE user_id = :user AND kind = 'earned')
                GROUP BY workout_id
                """, arguments: ["user": user.rawValue]) where isHevys(row["workout_id"]) {
                // One deleted before has nothing left but its id.
                guard try !isCleared(row["workout_id"], in: db, for: user) else { continue }
                found.entries.insert(row["workout_id"])
                found.samples[row["workout_id"]] = EndedSession(endedAt: row["ended_at"])
            }
            for row in try Row.fetchAll(db, sql: """
                SELECT record_id, source_workout_id, window_end FROM activity_record WHERE user_id = ? AND source = 'hevy'
                """, arguments: [user.rawValue]) where isHevys(row["source_workout_id"]) {
                found.records.insert(row["record_id"])
                let workoutID: String = row["source_workout_id"]
                if found.samples[workoutID] == nil { found.samples[workoutID] = EndedSession(endedAt: row["window_end"]) }
            }
        case .weight, .energy:
            break
        }
        return found
    }

    /// Whether a workout of Hevy's has been deleted by this before.
    private func isCleared(_ id: String, in db: Database, for user: UserID) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM workout_log WHERE user_id = :user AND workout_id = :id AND deleted_at IS NOT NULL AND title = 'Workout')
                AND NOT EXISTS (SELECT 1 FROM workout_exercise WHERE user_id = :user AND workout_id = :id)
                AND NOT EXISTS (SELECT 1 FROM workout_scoring_input WHERE user_id = :user AND workout_id = :id)
            """, arguments: ["user": user.rawValue, "id": id]) ?? false
    }

    private func removeSessions(_ kind: PlayerDataKind, at now: Date, in db: Database, for user: UserID) throws -> Gone {
        let found = try sessions(kind, at: now, in: db, for: user)
        var gone = Gone(ids: Set(found.samples.keys), times: found.samples.values.map(\.endedAt), unsure: found.unsure)
        if kind == .hevy {
            for row in try Row.fetchAll(db, sql: "SELECT workout_id, ended_at FROM lift_history_workout WHERE user_id = ?", arguments: [user.rawValue]) {
                gone.ids.insert(row["workout_id"])
                gone.times.append(row["ended_at"])
            }
            gone.routines = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM train_library_routine WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
        }
        let hasLibrary = try kind == .hevy && Bool.fetchOne(
            db, sql: "SELECT EXISTS (SELECT 1 FROM xp_forecast_library WHERE user_id = ?)", arguments: [user.rawValue]) == true
        guard !gone.ids.isEmpty || (gone.routines ?? 0) > 0 || hasLibrary else {
            throw gone.unsure > 0 ? PlayerDataRefusal.notSureYet : .nothingThere
        }
        if kind == .hevy, try hevySwitch(in: db, for: user).isOn { throw PlayerDataRefusal.hevyIsOn }

        let visible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
        let taken = try takeOutRecords(found.records, at: now, in: db, for: user)
        let entries = found.entries.union(taken.founded)
        var changedFrom = taken.repricedFrom
        for id in entries.sorted() {
            // The oldest workouts have an award and no entry of their own.
            try db.execute(sql: """
                INSERT OR IGNORE INTO workout_log (user_id, workout_id, title, ended_at)
                SELECT user_id, workout_id, 'Workout', occurred_at FROM xp_award WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
                """, arguments: [user.rawValue, id])
            if let endedAt = try Double.fetchOne(db, sql: """
                SELECT ended_at FROM workout_log log WHERE user_id = ? AND workout_id = ?
                  AND (deleted_at IS NULL OR EXISTS (SELECT 1 FROM xp_event event WHERE event.user_id = log.user_id
                                                     AND event.workout_id = log.workout_id AND event.kind = 'earned'))
                """, arguments: [user.rawValue, id]) {
                let endedAt = Date(timeIntervalSince1970: endedAt)
                changedFrom = min(changedFrom ?? endedAt, endedAt)
            }
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE user_id = ? AND workout_id = ? AND deleted_at IS NULL",
                           arguments: [now.timeIntervalSince1970, user.rawValue, id])
        }
        if let knockOn = try settleAroundDeletedActivities(at: now, bodyMassResolver: provider.resolver, in: db, for: user) {
            changedFrom = min(changedFrom ?? knockOn.occurredAt, knockOn.occurredAt)
        }
        try settleRecordsLeftStanding(taken.waiting, at: now, in: db, for: user)
        if let changedFrom { try replay(from: changedFrom, at: now, in: db, for: user) }

        try withTriggersAside(in: db) {
            try DeletedSessions.clear(entries, in: db, for: user)
            for id in taken.kept.sorted() { try DeletedSessions.saveHistoryAgain(of: id, at: now, in: db, for: user) }
            for record in found.records {
                for (table, column) in [("bonus_weekend_source", "workout_id"), ("comeback_source", "source_id")] {
                    try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?",
                                   arguments: [user.rawValue, comebackRecordID(record)])
                }
            }
            for id in found.outings {
                try db.execute(sql: "DELETE FROM diary_outing WHERE user_id = ? AND outing_id = ?", arguments: [user.rawValue, id])
                try db.execute(sql: "DELETE FROM diary_strike WHERE user_id = ? AND evidence_ref = ?", arguments: [user.rawValue, id])
            }
            if kind == .hevy { try removeHevysCopies(in: db, for: user) }
        }
        try capturePublishedActivityEnergyHistory(excluding: visible, at: now, in: db, for: user)

        if kind == .hevy {
            for (id, session) in found.samples {
                try db.execute(sql: """
                    INSERT INTO hevy_workout_left_out (user_id, workout_id, ended_at, left_out_at) VALUES (?, ?, ?, ?)
                    ON CONFLICT(user_id, workout_id) DO NOTHING
                    """, arguments: [user.rawValue, id, session.endedAt, now.timeIntervalSince1970])
            }
        } else {
            try leaveOut(found.samples, kind: kind, at: now, in: db, for: user)
        }
        return gone
    }

    /// What Hevy gave besides workouts to score: the older ones copied for the
    /// records, and the routines. A routine the player changed in Ironroad is
    /// theirs and stays, and so does a folder they made.
    private func removeHevysCopies(in db: Database, for user: UserID) throws {
        try db.execute(sql: """
            DELETE FROM train_library_place WHERE user_id = :user AND (folder_id >= 0 OR (
                routine_id IN (SELECT source_routine_id FROM train_library_routine WHERE user_id = :user)
                AND routine_id NOT IN (SELECT source_routine_id FROM train_routine WHERE user_id = :user AND source_routine_id IS NOT NULL)))
            """, arguments: ["user": user.rawValue])
        try db.execute(sql: "DELETE FROM train_library_folder WHERE user_id = ? AND folder_id >= 0", arguments: [user.rawValue])
        for table in ["lift_history_set", "lift_history_exercise", "lift_history_workout", "train_library_routine", "train_library",
                      "xp_forecast_library", "lifting_reattribution_operation"] {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ?", arguments: [user.rawValue])
        }
    }

    // MARK: Weight

    private func removeWeighIns(only id: String?, at now: Date, in db: Database, for user: UserID) throws -> Gone {
        let rows = try Row.fetchAll(db, sql: """
            SELECT reading_id, measured_at, source FROM body_mass_reading WHERE user_id = ? AND (? IS NULL OR reading_id = ?)
            ORDER BY measured_at
            """, arguments: [user.rawValue, id, id])
        guard let first = rows.first else { throw PlayerDataRefusal.nothingThere }
        let changedFrom = try provider.firstChange(byReadingAt: Date(timeIntervalSince1970: first["measured_at"]), in: db, for: user)
        for row in rows {
            let reading: String = row["reading_id"], source: String = row["source"]
            try db.execute(sql: "DELETE FROM body_mass_reading WHERE user_id = ? AND reading_id = ?", arguments: [user.rawValue, reading])
            if source == BodyMassSource.healthKit.rawValue {
                try leaveOut([reading: EndedSession(endedAt: row["measured_at"])], kind: .weight, at: now, in: db, for: user)
            }
            for event in try String.fetchAll(db, sql: "SELECT event_id FROM correction_event WHERE user_id = ? AND cause_key = ?",
                                             arguments: [user.rawValue, "body-mass:\(source):\(reading)"]) {
                try DeletedSessions.clearCorrection(event, in: db, for: user)
            }
        }
        if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_mass_reading WHERE user_id = ?", arguments: [user.rawValue]) == 0 {
            try markWeightDeleted(at: now, in: db, for: user)
        }
        try priceLoadsAgain(from: changedFrom, in: db, for: user)
        try replay(from: changedFrom, at: now, in: db, for: user)
        return Gone(ids: Set(rows.map { $0["reading_id"] }), times: rows.map { $0["measured_at"] })
    }

    /// Each workout keeps the weight it was first scored at, and what every
    /// pull-up and dip came to with it. Those are worked out again from what
    /// weight is left, or the figure would live on there.
    private func priceLoadsAgain(from start: Date, in db: Database, for user: UserID) throws {
        for row in try Row.fetchAll(db, sql: """
            SELECT input.workout_id, input.input_json, log.ended_at FROM workout_scoring_input input
            JOIN workout_log log ON log.user_id = input.user_id AND log.workout_id = input.workout_id
            WHERE input.user_id = ? AND log.ended_at >= ? ORDER BY log.ended_at, input.workout_id
            """, arguments: [user.rawValue, start.timeIntervalSince1970]) {
            let workoutID: String = row["workout_id"]
            guard let mass = try provider.resolver(db, Date(timeIntervalSince1970: row["ended_at"]), user) else {
                throw SQLiteProjectionStoreError.bodyMassRequired(workoutID: workoutID)
            }
            let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data((row["input_json"] as String).utf8))
            var typed: [WorkoutSetCoordinate: Double] = [:]
            for set in try Row.fetchAll(db, sql: """
                SELECT exercise_index, set_index, weight_kg FROM workout_set WHERE user_id = ? AND workout_id = ? AND weight_kg IS NOT NULL
                """, arguments: [user.rawValue, workoutID]) {
                typed[.init(exerciseIndex: set["exercise_index"], setIndex: set["set_index"])] = set["weight_kg"]
            }
            let json = String(decoding: try JSONEncoder().encode(input.weighing(mass, typed: typed)), as: UTF8.self)
            try db.execute(sql: "UPDATE workout_scoring_input SET input_json = ? WHERE user_id = ? AND workout_id = ?",
                           arguments: [json, user.rawValue, workoutID])
            try db.execute(sql: "UPDATE workout_revision_application SET input_before_json = NULL WHERE user_id = ? AND workout_id = ?",
                           arguments: [user.rawValue, workoutID])
        }
        try withTriggersAside(in: db) {
            try db.execute(sql: """
                UPDATE workout_calculation_receipt SET completeness = 'sourceInputsUnavailable', scoring_input_json = NULL,
                    calculation_context_json = NULL
                WHERE user_id = ? AND workout_id IN (SELECT workout_id FROM workout_log WHERE user_id = ? AND ended_at >= ?)
                """, arguments: [user.rawValue, user.rawValue, start.timeIntervalSince1970])
        }
    }

    // MARK: Energy

    /// The levels the phone sent, with whether sleep was counted. What a workout
    /// was paid at stays with the workout, because its XP rests on it.
    private func removeEnergy(in db: Database, for user: UserID) throws -> Gone {
        let rows = try Row.fetchAll(db, sql: "SELECT snapshot_id, as_of FROM recovery_energy_snapshot WHERE user_id = ?", arguments: [user.rawValue])
        guard !rows.isEmpty else { throw PlayerDataRefusal.nothingThere }
        try withTriggersAside(in: db) {
            try db.execute(sql: "UPDATE workout_calculation_receipt SET original_snapshot_id = NULL, snapshot_json = NULL WHERE user_id = ?",
                           arguments: [user.rawValue])
        }
        try db.execute(sql: "DELETE FROM recovery_energy_snapshot WHERE user_id = ?", arguments: [user.rawValue])
        return Gone(ids: Set(rows.map { $0["snapshot_id"] }), times: rows.map { $0["as_of"] })
    }

    /// Under a reason that sends the player no notice: the question they have
    /// just answered said what this changes.
    private func replay(from start: Date, at now: Date, in db: Database, for user: UserID) throws {
        try performReplay(anchor: start, reason: .activityRevision, now: now, in: db, for: user, bodyMassResolver: provider.resolver)
    }
}

extension WorkoutScoringInput {
    /// The same workout by somebody of this weight. Only the exercises that move
    /// the body change.
    func weighing(_ mass: Double, typed: [WorkoutSetCoordinate: Double]) -> Self {
        .init(bodyMassAtIngestKilograms: mass, exercises: exercises.map { exercise in
            let type = HevyExerciseType(rawValue: exercise.exerciseType)
            guard let kind = type.entryKind, kind != .weighted, kind != .distance else { return exercise }
            return .init(sourceExerciseIndex: exercise.sourceExerciseIndex, exerciseType: exercise.exerciseType, sets: exercise.sets.map { set in
                guard set.effectiveLoadAtIngest != nil else { return set }
                let entered = typed[.init(exerciseIndex: exercise.sourceExerciseIndex, setIndex: set.sourceSetIndex)]
                // More help than the weight leaves no load, and a set that
                // counted goes on counting.
                let load = LiftLoad.kilograms(kind, entered: entered, bodyMass: mass) ?? 1
                return .init(sourceSetIndex: set.sourceSetIndex, effectiveLoadAtIngest: load)
            }, modifiersBySkill: exercise.modifiersBySkill, isCustomTemplate: exercise.isCustomTemplate,
                         requiresLoggedWeight: exercise.requiresLoggedWeight)
        }, schemaVersion: schemaVersion, equipmentBoostsAtIngest: equipmentBoostsAtIngest, outfit: outfit)
    }
}
