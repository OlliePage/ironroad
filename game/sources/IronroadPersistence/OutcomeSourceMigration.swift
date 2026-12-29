import GRDB
import IronroadCore

/// Stage 1 of `nt-source-neutral-outcomes`: a result may now come from Apple
/// Health as well as Hevy, so `game_event.source` widens to the two
/// `WorkoutOutcomeSource` values (a literal: this migration is frozen). SQLite
/// cannot widen a CHECK, so the table is rebuilt the v34 way: new table, copy
/// with rowids, drop, rename the new table (never rename the old parent).
/// Every trigger that names `game_event` is dropped first and recreated
/// verbatim, because the rename re-parses the schema and would refuse a
/// trigger naming a momentarily absent table; the table's explicit indexes
/// (including `idx_game_event_user_identity`, the notice FK's parent key) are
/// recreated verbatim. Registered with deferred foreign-key checks.
func migrateOutcomeSources(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    func noControls(_ column: String) -> String {
        (0...31).map { "instr(\(column), char(\($0))) = 0" }.joined(separator: " AND ")
    }
    let triggers = try Row.fetchAll(db, sql: """
        SELECT name, sql FROM sqlite_master
        WHERE type = 'trigger' AND sql LIKE '%game_event%' ORDER BY name
        """).map { (name: $0["name"] as String, sql: $0["sql"] as String) }
    let indexes = try String.fetchAll(db, sql: """
        SELECT sql FROM sqlite_master
        WHERE type = 'index' AND tbl_name = 'game_event' AND sql IS NOT NULL ORDER BY name
        """)
    for trigger in triggers {
        try db.execute(sql: "DROP TRIGGER \(trigger.name)")
    }
    try db.execute(sql: """
        CREATE TABLE game_event_v42 (
            user_id TEXT NOT NULL DEFAULT 'owner',
            event_id TEXT PRIMARY KEY NOT NULL
                CHECK (
                    length(CAST(event_id AS BLOB)) = 36
                    AND substr(event_id, 1, 4) = 'evt_'
                    AND substr(event_id, 5) = lower(substr(event_id, 5))
                    AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
                ),
            schema_version INTEGER NOT NULL CHECK (schema_version IN (1, 2)),
            source TEXT NOT NULL CHECK (source IN ('hevy', 'healthKit')),
            source_workout_id TEXT NOT NULL
                CHECK (length(CAST(source_workout_id AS BLOB)) BETWEEN 1 AND 256),
            workout_id TEXT NOT NULL
                REFERENCES workout_log(workout_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            workout_title TEXT NOT NULL
                CHECK (
                    length(CAST(workout_title AS BLOB)) BETWEEN 1 AND 128
                    AND \(noControls("workout_title"))
                ),
            occurred_at DOUBLE NOT NULL
                CHECK (occurred_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            created_at DOUBLE NOT NULL
                CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            state TEXT NOT NULL CHECK (state IN ('pending', 'terminal')),
            finalized_at DOUBLE
                CHECK (finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            energy_status TEXT
                CHECK (energy_status IN ('applied', 'neutralUnavailable')),
            energy_tier TEXT
                CHECK (energy_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
            multiplier_numerator INTEGER,
            multiplier_denominator INTEGER,
            total_xp DOUBLE,
            total_level_before INTEGER,
            total_level_after INTEGER,
            UNIQUE (source, source_workout_id, schema_version),
            UNIQUE (user_id, event_id, schema_version),
            CHECK (
                (state = 'pending'
                    AND finalized_at IS NULL
                    AND energy_status IS NULL
                    AND energy_tier IS NULL
                    AND multiplier_numerator IS NULL
                    AND multiplier_denominator IS NULL
                    AND total_xp IS NULL
                    AND total_level_before IS NULL
                    AND total_level_after IS NULL)
                OR
                (state = 'terminal'
                    AND finalized_at IS NOT NULL
                    AND finalized_at >= occurred_at
                    AND energy_status IS NOT NULL
                    AND multiplier_numerator > 0
                    AND multiplier_denominator > 0
                    AND total_xp >= 0
                    AND total_xp <= 9.223372036854775e18
                    AND total_level_before BETWEEN 15 AND 1485
                    AND total_level_after BETWEEN 15 AND 1485
                    AND (schema_version = 2 OR total_level_after >= total_level_before)
                    AND (
                        (energy_status = 'neutralUnavailable'
                            AND energy_tier IS NULL
                            AND multiplier_numerator = 1
                            AND multiplier_denominator = 1)
                        OR
                        (energy_status = 'applied' AND (
                            (energy_tier = 'freshLegs'
                                AND multiplier_numerator = 11
                                AND multiplier_denominator = 10)
                            OR (energy_tier = 'normal'
                                AND multiplier_numerator = 1
                                AND multiplier_denominator = 1)
                            OR (energy_tier = 'lowEnergy'
                                AND multiplier_numerator = 3
                                AND multiplier_denominator = 4)
                            OR (energy_tier = 'exhausted'
                                AND multiplier_numerator = 1
                                AND multiplier_denominator = 4)
                        ))
                    ))
            )
        )
        """)
    try db.execute(sql: """
        INSERT INTO game_event_v42 (
            rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after
        ) SELECT rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after FROM game_event
        """)
    try db.execute(sql: "DROP TABLE game_event")
    try db.execute(sql: "ALTER TABLE game_event_v42 RENAME TO game_event")
    for sql in indexes { try db.execute(sql: sql) }
    for trigger in triggers { try db.execute(sql: trigger.sql) }
    try db.checkForeignKeys()
}
