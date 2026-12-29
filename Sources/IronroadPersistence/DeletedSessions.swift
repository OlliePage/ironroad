import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `pl-data-deletion`: what is left of a session once a player has deleted it.
///
/// Its entry in the Log is a row nothing can read as a workout: an id, when it
/// ended, and that it was deleted. That row is what stops Hevy, or a phone, from
/// having it counted again. What it won and what it cost in Energy are the
/// game's, and stay under that id.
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
        ("diary_strike", "evidence_ref")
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
        ("workout_log", "UPDATE workout_log SET title = 'Workout', started_at = NULL WHERE user_id = ? AND workout_id = ?"),
        ("recovery_energy_workout_debit", """
            UPDATE recovery_energy_workout_debit SET title = 'Workout', started_at = NULL, effort_xp = NULL, effort_reference_xp = NULL
            WHERE user_id = ? AND workout_id = ?
            """),
        // An XP floor stands on the check that granted it.
        ("recovery_energy_check", "DELETE FROM recovery_energy_check WHERE user_id = ? AND workout_id = ? AND floor_award_id IS NULL"),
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
            WHERE user_id = ? AND workout_id = ?
            """),
        ("workout_revision_application", "UPDATE workout_revision_application SET input_before_json = NULL WHERE user_id = ? AND workout_id = ?"),
        ("ingest", "UPDATE ingest SET error = NULL WHERE user_id = ? AND workout_id = ?")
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
        "session_drop": "Loot that was won.",
        "session_drop_roll": "The draw for it.",
        "skill_pet": "A pet that was won.",
        "whetstone_roll": "The draw for it.",
        "workout_import_queue": "What keeps it from being fetched again.",
        "workout_import_state": "How far the first import got.",
        "xp_award": "That it was counted once.",
        "xp_event": "Empty: the replay takes its XP out."
    ]

    /// Every column that can hold a session's id.
    static let columns: Set<String> = [
        "workout_id", "source_workout_id", "activity_id", "award_id", "source_id", "completed_workout_id", "from_workout_id",
        "energy_workout_id", "evidence_ref", "outing_id", "record_id", "proof_award_id", "logged_workout_id", "completed_ref",
        "bootstrap_workout_id", "candidate_workout_id", "related_activity_id", "scored_record_id"
    ]

    /// Clears these sessions, once a replay has taken their XP out. Runs with the
    /// triggers aside: a workout's receipt refuses to go.
    static func clear(_ ids: some Sequence<String>, in db: Database, for user: UserID) throws {
        func run(_ sql: String, _ arguments: StatementArguments) throws { try db.cachedStatement(sql: sql).execute(arguments: arguments) }
        for id in ids.sorted() {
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
            for (table, column) in deleted { try run("DELETE FROM \(table) WHERE user_id = ? AND \(column) = ?", [user.rawValue, id]) }
            for (_, sql) in blanked { try run(sql, [user.rawValue, id]) }
        }
    }

    static func clearCorrection(_ eventID: String, in db: Database, for user: UserID) throws {
        for table in ofItsCorrection {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND event_id = ?", arguments: [user.rawValue, eventID])
        }
    }

    static func clearHistory(of id: String, in db: Database, for user: UserID) throws {
        for table in ofItsHistory {
            try db.execute(sql: "DELETE FROM \(table) WHERE user_id = ? AND source_kind = 'award' AND source_id = ?",
                           arguments: [user.rawValue, id])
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
