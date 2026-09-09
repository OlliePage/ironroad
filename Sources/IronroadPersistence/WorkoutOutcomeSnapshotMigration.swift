import GRDB
import IronroadCore

/// Called only by unreleased v34 with GRDB's deferred foreign-key checks.
/// Never rename the old parent: SQLite would rewrite untouched child targets.
func migrateWorkoutOutcomeSnapshots(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    func noControls(_ column: String) -> String {
        (0...31).map { "instr(\(column), char(\($0))) = 0" }.joined(separator: " AND ")
    }
    let children = ["game_event_skill_award", "game_event_presentation", "event_receipt", "push_delivery"]
    for child in children {
        try db.execute(sql: "DROP TRIGGER prevent_pending_\(child)_insert")
    }
    try db.execute(sql: """
        CREATE TABLE game_event_new (
            user_id TEXT NOT NULL DEFAULT 'owner',
            event_id TEXT PRIMARY KEY NOT NULL
                CHECK (
                    length(CAST(event_id AS BLOB)) = 36
                    AND substr(event_id, 1, 4) = 'evt_'
                    AND substr(event_id, 5) = lower(substr(event_id, 5))
                    AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
                ),
            schema_version INTEGER NOT NULL CHECK (schema_version IN (1, 2)),
            source TEXT NOT NULL CHECK (source = 'hevy'),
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
        CREATE TABLE game_event_skill_award_new (
            schema_version INTEGER NOT NULL DEFAULT 1 CHECK (schema_version IN (1, 2)),
            user_id TEXT NOT NULL DEFAULT 'owner',
            event_id TEXT NOT NULL
                REFERENCES game_event(event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 14),
            skill TEXT NOT NULL CHECK (skill IN (\(skills))),
            xp_awarded DOUBLE NOT NULL
                CHECK (xp_awarded > 0 AND xp_awarded <= 9.223372036854775e18),
            total_xp_before DOUBLE NOT NULL
                CHECK (total_xp_before >= 0 AND total_xp_before <= 9.223372036854775e18),
            total_xp_after DOUBLE NOT NULL
                CHECK (total_xp_after >= 0 AND total_xp_after <= 9.223372036854775e18
                    AND (schema_version = 2 OR total_xp_after >= total_xp_before)),
            level_before INTEGER NOT NULL CHECK (level_before BETWEEN 1 AND 99),
            level_after INTEGER NOT NULL
                CHECK (level_after BETWEEN 1 AND 99
                    AND (schema_version = 2 OR level_after >= level_before)),
            PRIMARY KEY (event_id, skill),
            UNIQUE (event_id, ordinal),
            FOREIGN KEY (user_id, event_id, schema_version)
                REFERENCES game_event(user_id, event_id, schema_version)
                ON UPDATE RESTRICT ON DELETE RESTRICT
        )
        """)

    try db.execute(sql: """
        INSERT INTO game_event_new (
            rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after
        ) SELECT rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after FROM game_event;
        INSERT INTO game_event_skill_award_new (
            rowid, user_id, event_id, ordinal, skill, xp_awarded, total_xp_before,
            total_xp_after, level_before, level_after
        ) SELECT rowid, user_id, event_id, ordinal, skill, xp_awarded, total_xp_before,
            total_xp_after, level_before, level_after FROM game_event_skill_award;
        DROP TABLE game_event_skill_award;
        DROP TABLE game_event;
        ALTER TABLE game_event_new RENAME TO game_event;
        ALTER TABLE game_event_skill_award_new RENAME TO game_event_skill_award;
        CREATE INDEX idx_game_event_terminal_order ON game_event (state, finalized_at, event_id);
        """)
    try db.execute(sql: """
        CREATE TABLE game_event_progression (
            user_id TEXT NOT NULL,
            event_id TEXT NOT NULL,
            schema_version INTEGER NOT NULL DEFAULT 2 CHECK (schema_version = 2),
            ordinal INTEGER NOT NULL CHECK (ordinal BETWEEN 0 AND 14),
            skill TEXT NOT NULL CHECK (skill IN (\(skills))),
            as_of DOUBLE NOT NULL CHECK (as_of BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            total_xp_before DOUBLE NOT NULL CHECK (total_xp_before >= 0 AND total_xp_before < 9.223372036854775e18),
            total_xp_after DOUBLE NOT NULL CHECK (total_xp_after >= 0 AND total_xp_after < 9.223372036854775e18),
            level_before INTEGER NOT NULL CHECK (level_before BETWEEN 1 AND 99),
            level_after INTEGER NOT NULL CHECK (level_after BETWEEN 1 AND 99),
            PRIMARY KEY (event_id, skill),
            UNIQUE (event_id, ordinal),
            FOREIGN KEY (user_id, event_id, schema_version)
                REFERENCES game_event(user_id, event_id, schema_version)
                ON UPDATE RESTRICT ON DELETE RESTRICT
        )
        """)
    for child in children + ["game_event_progression"] {
        try db.execute(sql: """
            CREATE TRIGGER prevent_pending_\(child)_insert
            BEFORE INSERT ON \(child)
            WHEN (SELECT state FROM game_event WHERE event_id = NEW.event_id) <> 'terminal'
            BEGIN
                SELECT RAISE(ABORT, 'terminal game event required');
            END
            """)
    }
    try db.checkForeignKeys()
}
