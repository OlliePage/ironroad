import GRDB
import IronroadCore

/// `v55-outcome-sealed-reward` (`nt-reward-reveal`), in two parts.
///
/// First, `game_event_reward`: an insert-only child of a terminal
/// `game_event`, one row per outcome whose workout left an unopened drop.
/// `drop_id` is the workout id `POST /drops/{workoutID}/open` takes, and
/// `clue_casket` whether a clue scroll that workout completed paid into it. A
/// new table rather than new `game_event` columns, so every existing row stays
/// byte-for-byte what it was and the constraints can live in `CREATE TABLE`,
/// which is portable where `ADD COLUMN … CHECK` is not.
///
/// Second, `game_event_presentation` is rebuilt so a stored headline may be
/// the sealed reward (`rewardReady`, `IRONROAD_REWARD_READY_V1`,
/// `OPEN_LOOT`). SQLite cannot widen a CHECK in place, so this follows
/// `migrateOutcomeSources`: create the new table, copy every row with its
/// rowid, drop the old table, rename the new one (never the old), and recreate
/// verbatim every trigger and index that names the table, dropping the
/// triggers first because the rename re-parses the schema. Every other
/// constraint is v10's, word for word. Registered with deferred foreign-key
/// checks.
func migrateSealedRewardOutcomes(in db: Database) throws {
    try rebuildPresentationForSealedRewards(in: db)
    try db.execute(sql: """
        CREATE TABLE game_event_reward (
            user_id TEXT NOT NULL,
            event_id TEXT PRIMARY KEY NOT NULL,
            drop_id TEXT NOT NULL CHECK (length(CAST(drop_id AS BLOB)) BETWEEN 1 AND 256),
            clue_casket INTEGER NOT NULL CHECK (clue_casket IN (0, 1)),
            FOREIGN KEY (user_id, event_id) REFERENCES game_event (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT
        )
        """)
    try db.execute(sql: """
        CREATE TRIGGER prevent_pending_game_event_reward_insert
        BEFORE INSERT ON game_event_reward
        WHEN NOT EXISTS (SELECT 1 FROM game_event
            WHERE user_id = NEW.user_id AND event_id = NEW.event_id AND state = 'terminal')
        BEGIN SELECT RAISE(ABORT, 'sealed reward requires terminal outcome'); END
        """)
}

private func rebuildPresentationForSealedRewards(in db: Database) throws {
    let iconTokens = (["adventureLog"] + Skill.allCases.map { "skill.\($0.rawValue)" })
        .map { "'\($0)'" }
        .joined(separator: ", ")
    func noControls(_ column: String) -> String {
        (0...31).map { "instr(\(column), char(\($0))) = 0" }.joined(separator: " AND ")
    }
    let triggers = try Row.fetchAll(db, sql: """
        SELECT name, sql FROM sqlite_master
        WHERE type = 'trigger' AND sql LIKE '%game_event_presentation%'
        """).map { (name: $0["name"] as String, sql: $0["sql"] as String) }
    let indexes = try String.fetchAll(db, sql: """
        SELECT sql FROM sqlite_master
        WHERE type = 'index' AND tbl_name = 'game_event_presentation' AND sql IS NOT NULL
        """)
    for trigger in triggers {
        try db.execute(sql: "DROP TRIGGER \(trigger.name)")
    }
    try db.execute(sql: """
        CREATE TABLE game_event_presentation_v55 (
            user_id TEXT NOT NULL DEFAULT 'owner',
            event_id TEXT PRIMARY KEY NOT NULL
                REFERENCES game_event(event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            content_version INTEGER NOT NULL CHECK (content_version > 0),
            category TEXT NOT NULL CHECK (category IN ('workoutSummary', 'levelUp', 'rewardReady')),
            category_identifier TEXT NOT NULL CHECK (
                (category = 'workoutSummary'
                    AND category_identifier = 'IRONROAD_WORKOUT_SUMMARY_V1')
                OR (category = 'levelUp'
                    AND category_identifier = 'IRONROAD_LEVEL_UP_V1')
                OR (category = 'rewardReady'
                    AND category_identifier = 'IRONROAD_REWARD_READY_V1')
            ),
            title TEXT NOT NULL CHECK (
                length(CAST(title AS BLOB)) BETWEEN 1 AND 128
                AND \(noControls("title"))
            ),
            body TEXT NOT NULL CHECK (
                length(CAST(body AS BLOB)) BETWEEN 1 AND 512
                AND \(noControls("body"))
            ),
            icon_token TEXT NOT NULL CHECK (icon_token IN (\(iconTokens))),
            action_identifier TEXT NOT NULL CHECK (
                (category = 'workoutSummary' AND action_identifier = 'VIEW_WORKOUT')
                OR (category = 'levelUp' AND action_identifier = 'VIEW_LEVELS')
                OR (category = 'rewardReady' AND action_identifier = 'OPEN_LOOT')
            ),
            action_title TEXT NOT NULL CHECK (
                length(CAST(action_title AS BLOB)) BETWEEN 1 AND 64
                AND \(noControls("action_title"))
            ),
            route TEXT NOT NULL CHECK (route = 'workout_outcome')
        )
        """)
    try db.execute(sql: """
        INSERT INTO game_event_presentation_v55 (
            rowid, user_id, event_id, content_version, category, category_identifier,
            title, body, icon_token, action_identifier, action_title, route
        ) SELECT rowid, user_id, event_id, content_version, category, category_identifier,
            title, body, icon_token, action_identifier, action_title, route
        FROM game_event_presentation
        """)
    try db.execute(sql: "DROP TABLE game_event_presentation")
    try db.execute(sql: "ALTER TABLE game_event_presentation_v55 RENAME TO game_event_presentation")
    for sql in indexes { try db.execute(sql: sql) }
    for trigger in triggers { try db.execute(sql: trigger.sql) }
    try db.checkForeignKeys()
}
