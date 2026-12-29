import GRDB
import IronroadCore

/// Rebuilds the level-up notice table so its subject column also accepts
/// `fitness` (Ollie's 14 September feedback: the derived Fitness level earns
/// its own congratulations through the same per-subject pipeline). Existing
/// notices, deliveries and their history are copied unchanged; the delivery
/// table's foreign key names the table, so it follows the rename. SQLite
/// cannot widen a CHECK in place, hence the v9-style copy, drop and rename.
func migrateFitnessLevelNotices(in db: Database) throws {
    let subjects = LevelUpSubject.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try db.execute(sql: """
        CREATE TABLE workout_level_up_notice_v38 (
            user_id TEXT NOT NULL,
            notification_id TEXT PRIMARY KEY NOT NULL
                CHECK (length(CAST(notification_id AS BLOB)) BETWEEN 1 AND 64),
            event_id TEXT NOT NULL,
            skill TEXT NOT NULL CHECK (skill IN (\(subjects))),
            final_level INTEGER NOT NULL CHECK (typeof(final_level) = 'integer' AND final_level BETWEEN 1 AND 99),
            content_version INTEGER NOT NULL CHECK (content_version >= 1),
            presentation_json TEXT NOT NULL,
            UNIQUE (user_id, event_id, skill),
            UNIQUE (user_id, event_id, notification_id),
            FOREIGN KEY (user_id, event_id) REFERENCES game_event (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            CHECK (notification_id = event_id || '.level.' || skill)
        )
        """)
    try db.execute(sql: """
        INSERT INTO workout_level_up_notice_v38
            (user_id, notification_id, event_id, skill, final_level, content_version, presentation_json)
        SELECT user_id, notification_id, event_id, skill, final_level, content_version, presentation_json
        FROM workout_level_up_notice
        """)
    // The old table's insert trigger is dropped with it and recreated below.
    try db.execute(sql: "DROP TABLE workout_level_up_notice")
    try db.execute(sql: "ALTER TABLE workout_level_up_notice_v38 RENAME TO workout_level_up_notice")
    try db.execute(sql: """
        CREATE TRIGGER prevent_pending_workout_level_up_notice_insert
        BEFORE INSERT ON workout_level_up_notice
        WHEN NOT EXISTS (SELECT 1 FROM game_event
            WHERE user_id = NEW.user_id AND event_id = NEW.event_id AND state = 'terminal')
        BEGIN SELECT RAISE(ABORT, 'level-up notice requires terminal outcome'); END
        """)
}
