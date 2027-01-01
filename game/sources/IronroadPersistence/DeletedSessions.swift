import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `pl-data-deletion`: what is left of a session once a player has deleted it.
///
/// Its entry in the Log is a row nothing can read as a workout: an id, when it
/// ended, and that it was deleted. That row is what stops Hevy, or a phone, from
/// having it counted again. What it won and what it cost in Energy are the
/// game's, and stay under that id. A workout deleted by itself loses what it won
/// as well (`SQLiteWorkoutDeletion`).
enum DeletedSessions {
    /// Every row that names one goes, each table before the ones it points at.
    static let deleted: [(table: String, column: String)] = [
        ("workout_calculation_set", "workout_id"), ("workout_calculation_skill", "workout_id"), ("workout_calculation_receipt", "workout_id"),
        ("workout_set_xp", "workout_id"), ("workout_set", "workout_id"),
        ("workout_exercise_attribution", "workout_id"), ("workout_exercise", "workout_id"),
        ("workout_scoring_input", "workout_id"), ("workout_base_award", "workout_id"), ("muscle_memory_event", "workout_id"),
        ("workout_revision", "workout_id"),
        ("activity_correction_operation", "workout_id"), ("activity_correction_operation", "activity_id"),
        ("activity_award_skill", "activity_id"), ("activity_revision", "activity_id"), ("activity_settlement", "activity_id"),
        ("activity_record", "activity_id"), ("activity", "activity_id"),
        ("derived_award", "award_id"),
        ("bonus_weekend_source", "workout_id"), ("comeback_source", "source_id"),
        // Its wear goes back with its XP (`readGearUses`). A repair's row and a
        // fight's name no session.
        ("gear_wear", "source_id"),
        ("diary_strike", "evidence_ref"),
        // `clearXPHistory` has left one line for each skill, which names nothing.
        ("xp_history", "source_id"), ("xp_history_entry", "source_id")
    ]

    /// Its result, and everything that was made to show it.
    static let ofItsResult = [
        "level_up_push_delivery", "workout_level_up_notice", "push_delivery", "event_receipt", "game_event_presentation",
        "game_event_progression", "game_event_reward", "game_event_skill_award", "game_event"
    ]

    /// A notice that something about it changed.
    static let ofItsCorrection = ["correction_push_delivery", "correction_event"]

    /// Its place in the kept history of Energy.
    static let ofItsHistory = ["energy_history_adjustment", "energy_history_origin_amount", "energy_history_source"]

    /// Rows that stay and lose what they say of the workout.
    static let blanked: [(table: String, sql: String)] = [
        // Keep only the irreversible wallet movement and replay key.
        ("rook_wager", "UPDATE rook_wager SET detail = NULL, snapshot = NULL WHERE user_id = ? AND workout_id = ?"),
        ("workout_log", "UPDATE workout_log SET title = 'Workout', started_at = NULL WHERE user_id = ? AND workout_id = ?"),
        ("recovery_energy_workout_debit", """
            UPDATE recovery_energy_workout_debit SET title = 'Workout', started_at = NULL, effort_xp = NULL, effort_reference_xp = NULL
            WHERE user_id = ? AND workout_id = ?
            """),
        // An XP floor stands on the check that granted it.
        ("recovery_energy_check", "DELETE FROM recovery_energy_check WHERE user_id = ? AND workout_id = ? AND floor_award_id IS NULL"),
        // Cardio logged in a workout that was only hidden came to stand in the Log
        // by itself, still paid at that workout's Energy. The Energy stays for as
        // long as that entry does, or its XP would change.
        ("recovery_energy_xp_outcome", """
            UPDATE recovery_energy_xp_outcome SET status = 'neutralUnavailable', pre_workout_balance = NULL, tier = NULL,
                multiplier_numerator = 1, multiplier_denominator = 1, energy_rules_version = NULL, store_instance_id = NULL,
                ledger_revision = NULL, workout_cursor = NULL, computed_at = NULL, evidence_status = 'recoveryUnavailable',
                finalized_at = COALESCE(finalized_at, deadline_at), evidence_source = NULL, energy_snapshot_row = NULL,
                estimate_debit_high_water = NULL, check_closes_at = NULL, check_confirmed_at = NULL,
                scored_status = CASE WHEN scored_status IS NULL THEN NULL ELSE 'neutralUnavailable' END,
                scored_tier = NULL, scored_balance = NULL,
                scored_multiplier_numerator = CASE WHEN scored_status IS NULL THEN NULL ELSE 1 END,
                scored_multiplier_denominator = CASE WHEN scored_status IS NULL THEN NULL ELSE 1 END
            WHERE user_id = ? AND workout_id = ? AND NOT EXISTS (
                SELECT 1 FROM activity stands WHERE stands.user_id = recovery_energy_xp_outcome.user_id
                  AND stands.energy_workout_id = recovery_energy_xp_outcome.workout_id AND NOT \(activityIsDeletedSQL("stands")))
            """),
        ("workout_revision_application", "UPDATE workout_revision_application SET input_before_json = NULL WHERE user_id = ? AND workout_id = ?"),
        ("ingest", "UPDATE ingest SET error = NULL WHERE user_id = ? AND workout_id = ?"),
        ("xp_check", "UPDATE xp_check SET workout_id = NULL WHERE user_id = ? AND workout_id = ?")
    ]

    /// Where an operator's new division of old lifts over the muscles
    /// (`lifting_reattribution_operation`) names each lift and its exercises, with
    /// what they were before: a column, a list in it, and which of its fields is
    /// the lift's id.
    private static let inReattributions: [(column: String, list: String, key: String)] = [
        ("report_json", "workouts", "workoutID"), ("report_json", "rebasedWorkouts", "workoutID"), ("report_json", "notRebased", "workoutID"),
        ("report_json", "customsToReadAgain", "workoutID"), ("report_json", "templatesMissing", "workoutID"),
        ("before_json", "shares", "workoutID"), ("before_json", "sources", "sourceID"), ("before_json", "origins", "sourceID"),
        ("before_json", "adjustments", "sourceID")
    ]

    /// Tables that name a session and are left as they are, and why.
    /// `PlayerDataDeletionTests` fails until a new one is on one of these lists.
    static let left: [String: String] = [
        "activity_track": "Only a run recorded in Ironroad has one, and that is not another app's.",
        "clue_scroll": "A scroll that was won.",
        "data_left_out": "What keeps it out.",
        "diary_notice": "That a diary task was done, by id.",
        "diary_outing": "Deleted by its own id, with Apple Health's workouts.",
        "equipment_discovery": "Gear that was won.",
        "equipment_drop": "Gear that was won.",
        "equipment_pilot_roll": "The draw for it.",
        "gear_drop_roll": "The draw for it.",
        "hevy_workout_left_out": "What keeps it out.",
        "item_drink_source": "That a drink was used up.",
        "kinetics_forge": "What it forged.",
        "lift_history_exercise": "Deleted whole, with Hevy's data.",
        "lift_history_set": "Deleted whole, with Hevy's data.",
        "lift_history_workout": "Deleted whole, with Hevy's data.",
        "logged_workout": "A workout logged in Ironroad.",
        "logged_workout_repeat": "That Hevy's copy of one is not to be counted.",
        "projection_run": "That XP was worked out again, and when.",
        "random_event": "A visitor, by id.",
        "random_event_reward": "What a visitor gave.",
        "recovery_energy_debit_revision": "What it cost in Energy.",
        "rival_meeting": "An Ironroad invitation by client UUID. A live stake still needs its rival plan to settle or expire.",
        "rook_result": "A concluded match and its one-time bonus decision, without any exercise or set history.",
        "row_rival_outcome": "The game result and unique claim on the row, so deleting a session cannot award its prize twice.",
        "session_drop": "Loot that was won.",
        "session_drop_roll": "The draw for it.",
        "skill_pet": "A pet that was won.",
        "smith_wager": "A visitor's offer and the stake or prize already exchanged.",
        "whetstone_roll": "The draw for it.",
        "workout_import_queue": "What keeps it from being fetched again.",
        "workout_import_state": "How far the first import got.",
        "xp_award": "That it was counted once.",
        "xp_event": "Empty: the replay takes its XP out."
    ]

    /// What one workout won, for when it is deleted by itself. Each of these, the
    /// next list and the last has some of `left`, and together they have all of it.
    static let ofItsWinnings: [(table: String, column: String)] = [
        ("session_drop", "workout_id"), ("session_drop_roll", "workout_id"), ("gear_drop_roll", "workout_id"), ("whetstone_roll", "workout_id"),
        ("equipment_pilot_roll", "workout_id"), ("skill_pet", "source_workout_id"), ("kinetics_forge", "workout_id")
    ]

    /// Those that go with it by an id of their own, or only in part.
    static let takenWithOne: Set<String> = [
        "activity_track", "clue_scroll", "diary_outing", "equipment_discovery", "equipment_drop",
        "lift_history_exercise", "lift_history_set", "lift_history_workout", "logged_workout", "logged_workout_repeat"
    ]

    /// Those that stay even then: its id, that it was counted, and what it cost.
    static let leftByOne: Set<String> = [
        "data_left_out", "diary_notice", "hevy_workout_left_out", "item_drink_source", "projection_run", "random_event", "random_event_reward",
        "recovery_energy_debit_revision", "rival_meeting", "rook_result", "row_rival_outcome", "smith_wager", "workout_import_queue", "workout_import_state", "xp_award", "xp_event"
    ]

    /// Every column that can hold a session's id.
    static let columns: Set<String> = [
        "workout_id", "source_workout_id", "activity_id", "award_id", "source_id", "completed_workout_id", "from_workout_id",
        "energy_workout_id", "evidence_ref", "outing_id", "record_id", "proof_award_id", "logged_workout_id", "completed_ref",
        "bootstrap_workout_id", "candidate_workout_id", "related_activity_id", "scored_record_id"
    ]

    /// Clears these sessions, once a replay has taken their XP out. Runs with the
    /// triggers aside: a workout's receipt refuses to go.
    static func clear(_ ids: some Sequence<String>, at now: Date, in db: Database, for user: UserID) throws {
        func run(_ sql: String, _ arguments: StatementArguments) throws { try db.cachedStatement(sql: sql).execute(arguments: arguments) }
        let ids = ids.sorted()
        for id in ids {
            if try rookAwaitingResult(id, in: db, for: user) { throw SQLitePlayerDataStoreError.stillPaid }
        }
        try clearXPHistory(of: ids, at: now, in: db, for: user)
        var paidAt: Set<String> = []
        for id in ids {
            guard try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned')",
                                    arguments: [user.rawValue, id]) == false else {
                throw SQLitePlayerDataStoreError.stillPaid
            }
            for event in try String.fetchAll(db, sql: """
                SELECT event_id FROM game_event WHERE user_id = ? AND (workout_id = ? OR source_workout_id = ?)
                """, arguments: [user.rawValue, id, id]) {
                for table in ofItsResult { try run("DELETE FROM \(table) WHERE user_id = ? AND event_id = ?", [user.rawValue, event]) }
            }
            for event in try String.fetchAll(db, sql: "SELECT event_id FROM correction_event WHERE user_id = ? AND source_workout_id = ?",
                                             arguments: [user.rawValue, id]) {
                try clearCorrection(event, in: db, for: user)
            }
            try clearHistory(of: id, in: db, for: user)
            paidAt.formUnion(try String.fetchAll(db, sql: """
                SELECT energy_workout_id FROM activity WHERE user_id = ? AND activity_id = ? AND energy_workout_id IS NOT NULL
                """, arguments: [user.rawValue, id]))
            for (table, column) in deleted { try run("DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?", [user.rawValue, id]) }
        }
        // A workout cleared earlier kept its Energy for cardio that may go only now.
        let clearedBefore = try paidAt.subtracting(ids).filter { try isCleared($0, in: db, for: user) }
        for id in ids + clearedBefore.sorted() {
            for (_, sql) in blanked { try run(sql, [user.rawValue, id]) }
            // An Energy check of this one saved other entries as they were before it.
            try run("UPDATE energy_history_source SET energy_workout_id = NULL WHERE user_id = ? AND energy_workout_id = ?",
                    [user.rawValue, id])
        }
        let every = String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)
        // A run that was in one of them and stays in the Log was saved with its name.
        try run("""
            UPDATE energy_history_source SET display_json = json_remove(display_json, '$.activity.parentWorkoutTitle')
            WHERE user_id = ? AND json_extract(display_json, '$.activity.parentWorkoutID') IN (SELECT value FROM json_each(?))
            """, [user.rawValue, every])
        for (column, list, key) in inReattributions {
            try run("""
                UPDATE lifting_reattribution_operation SET \(column) = json_set(\(column), '$.\(list)', json((
                    SELECT json_group_array(json(held.value)) FROM json_each(\(column), '$.\(list)') held
                    WHERE json_extract(held.value, '$.\(key)') NOT IN (SELECT value FROM json_each(:ids)))))
                WHERE user_id = :user AND CASE WHEN json_valid(\(column)) THEN EXISTS (
                    SELECT 1 FROM json_each(\(column), '$.\(list)') held
                    WHERE json_extract(held.value, '$.\(key)') IN (SELECT value FROM json_each(:ids))) ELSE 0 END
                """, ["user": user.rawValue, "ids": every])
        }
    }

    /// Whether a workout has been cleared before, so that it has nothing left but its id.
    static func isCleared(_ id: String, in db: Database, for user: UserID) throws -> Bool {
        try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM workout_log WHERE user_id = :user AND workout_id = :id AND deleted_at IS NOT NULL AND title = 'Workout')
                AND NOT EXISTS (SELECT 1 FROM workout_exercise WHERE user_id = :user AND workout_id = :id)
                AND NOT EXISTS (SELECT 1 FROM workout_scoring_input WHERE user_id = :user AND workout_id = :id)
            """, arguments: ["user": user.rawValue, "id": id]) ?? false
    }

    static func clearCorrection(_ eventID: String, in db: Database, for user: UserID) throws {
        for table in ofItsCorrection {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND event_id = ?", arguments: [user.rawValue, eventID])
        }
    }

    /// `kind` is "grant" for what a Whetstone paid.
    static func clearHistory(of id: String, kind: String = "award", in db: Database, for user: UserID) throws {
        for table in ofItsHistory {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND source_kind = ? AND source_id = ?",
                           arguments: [user.rawValue, kind, id])
        }
    }

    /// The weekend's and the return's bonus on recordings that go.
    static func clearBonuses(ofRecords records: Set<String>, in db: Database, for user: UserID) throws {
        for record in records {
            for (table, column) in [("bonus_weekend_source", "workout_id"), ("comeback_source", "source_id")] {
                try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?",
                               arguments: [user.rawValue, comebackRecordID(record)])
            }
        }
    }

    /// Apple Health's outings, which the diaries know by an id of their own.
    static func clearOutings(_ ids: [String], in db: Database, for user: UserID) throws {
        for id in ids {
            try db.execute(sql: "DELETE FROM diary_outing WHERE user_id = ? AND outing_id = ?", arguments: [user.rawValue, id])
            try db.execute(sql: "DELETE FROM diary_strike WHERE user_id = ? AND evidence_ref = ?", arguments: [user.rawValue, id])
        }
    }

    /// What Ironroad recorded itself: the track of a run, and a lift as it was
    /// logged, with the note that Hevy's copy of it is not to be counted.
    static func clearRecorded(records: Set<String>, loggedHere: [String], in db: Database, for user: UserID) throws {
        for record in records {
            try db.execute(sql: "DELETE FROM activity_track WHERE user_id = ? AND record_id = ?", arguments: [user.rawValue, record])
        }
        for id in loggedHere {
            for (table, column) in [("logged_workout_repeat", "logged_workout_id"), ("logged_workout", "workout_id")] {
                try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?", arguments: [user.rawValue, id])
            }
        }
    }

    /// What it won, once that is out of the bag, and the page that showed it.
    static func clearWinnings(of ids: some Sequence<String>, in db: Database, for user: UserID) throws {
        for id in ids.sorted() {
            for discovery in try String.fetchAll(db, sql: "SELECT id FROM equipment_discovery WHERE user_id = ? AND workout_id = ?",
                                                 arguments: [user.rawValue, id]) {
                for (table, column) in [("equipment_discovery_push_delivery", "event_id"), ("equipment_discovery_notice", "event_id"),
                                        ("equipment_discovery_action", "discovery_id"), ("equipment_discovery", "id")] {
                    try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?", arguments: [user.rawValue, discovery])
                }
            }
            // An older workout of Hevy's may also be copied for the records. The
            // copy's exercises and sets go with it, by their foreign keys.
            for (table, column) in ofItsWinnings + [("lift_history_workout", "workout_id")] {
                try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?", arguments: [user.rawValue, id])
            }
        }
    }

    /// Takes the recording that has gone out of an entry that stays. Its kept
    /// original was priced on both, so it is saved again as it is now.
    static func saveHistoryAgain(of id: String, at now: Date, in db: Database, for user: UserID) throws {
        guard try energyHistoryHasSource(kind: "award", id: id, in: db, for: user) else { return }
        try clearHistory(of: id, in: db, for: user)
        let energyWorkoutID = try String.fetchOne(db, sql: "SELECT energy_workout_id FROM activity WHERE user_id = ? AND activity_id = ?",
                                                  arguments: [user.rawValue, id])
        try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: now, energyWorkoutID: energyWorkoutID,
                                                      requireReceiptAgreement: false), in: db, for: user)
    }
}
