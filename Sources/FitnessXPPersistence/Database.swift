import Foundation
import GRDB

/// The SQLite database behind the server-side stores.
///
/// Production uses one file on a Fly volume. The concrete database remains in
/// this target so the server-facing protocols do not depend on GRDB.
public struct FitnessXPDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(path: String) throws {
        let pool = try DatabasePool(
            path: path,
            configuration: Self.configuration(enableWAL: true)
        )
        try Self.migrator.migrate(pool)
        self.writer = pool
    }

    private init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public static func inMemory() throws -> FitnessXPDatabase {
        let queue = try DatabaseQueue(
            configuration: configuration(enableWAL: false)
        )
        try migrator.migrate(queue)
        return FitnessXPDatabase(writer: queue)
    }

    private static func configuration(enableWAL: Bool) -> Configuration {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            if enableWAL {
                // A levels read must not block workout ingest. WAL permits one
                // writer alongside readers while retaining SQLite durability.
                try db.execute(sql: "PRAGMA journal_mode = WAL")
            }
        }
        return configuration
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE ingest (
                    workout_id TEXT PRIMARY KEY NOT NULL,
                    state TEXT NOT NULL,
                    since DOUBLE NOT NULL,
                    error TEXT
                )
                """)

            try db.execute(sql: """
                CREATE TABLE rolling_best (
                    exercise_id TEXT PRIMARY KEY NOT NULL,
                    peak DOUBLE NOT NULL,
                    reference_value DOUBLE NOT NULL,
                    last_observation DOUBLE NOT NULL
                )
                """)

            // The workout-kind sentinel is the database-level definition of
            // one award. Event uniqueness by skill alone is insufficient: a
            // retry carrying disjoint skills could otherwise append again.
            try db.execute(sql: """
                CREATE TABLE xp_award (
                    workout_id TEXT NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('earned', 'granted')),
                    occurred_at DOUBLE NOT NULL,
                    PRIMARY KEY (workout_id, kind)
                )
                """)

            // Append-only by contract. No production store exposes UPDATE or
            // DELETE for these rows.
            try db.execute(sql: """
                CREATE TABLE xp_event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    workout_id TEXT NOT NULL,
                    skill TEXT NOT NULL,
                    xp DOUBLE NOT NULL CHECK (xp >= 0),
                    kind TEXT NOT NULL CHECK (kind IN ('earned', 'granted')),
                    occurred_at DOUBLE NOT NULL,
                    FOREIGN KEY (workout_id, kind)
                        REFERENCES xp_award (workout_id, kind)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_xp_event_unique
                ON xp_event (workout_id, skill, kind)
                """)
            try db.execute(sql: """
                CREATE INDEX idx_xp_event_skill ON xp_event (skill)
                """)

            // `is_custom` is kept explicitly. Dropping it during caching would
            // let a custom template reappear as apparently standard and be
            // scored against the settled standard-library-only rule.
            try db.execute(sql: """
                CREATE TABLE exercise_template (
                    id TEXT PRIMARY KEY NOT NULL,
                    title TEXT,
                    type TEXT,
                    primary_muscle_group TEXT,
                    secondary_muscle_groups TEXT,
                    is_custom INTEGER CHECK (is_custom IS NULL OR is_custom IN (0, 1)),
                    fetched_at DOUBLE NOT NULL
                )
                """)
        }

        migrator.registerMigration("v2-workout-history") { db in
            // Only selected display fields and the immutable scoring trace are
            // retained. Raw Hevy payloads and credentials never enter these
            // app-readable tables.
            try db.execute(sql: """
                CREATE TABLE workout_log (
                    workout_id TEXT PRIMARY KEY NOT NULL,
                    kind TEXT NOT NULL DEFAULT 'earned' CHECK (kind = 'earned'),
                    title TEXT NOT NULL,
                    started_at DOUBLE,
                    ended_at DOUBLE NOT NULL,
                    FOREIGN KEY (workout_id, kind)
                        REFERENCES xp_award (workout_id, kind)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)

            // Exercise order is the source occurrence order. Repeated uses of
            // the same template deliberately remain separate rows.
            try db.execute(sql: """
                CREATE TABLE workout_exercise (
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL CHECK (exercise_index >= 0),
                    title TEXT NOT NULL,
                    template_id TEXT,
                    PRIMARY KEY (workout_id, exercise_index),
                    FOREIGN KEY (workout_id) REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)

            try db.execute(sql: """
                CREATE TABLE workout_set (
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    set_index INTEGER NOT NULL CHECK (set_index >= 0),
                    set_type TEXT NOT NULL,
                    weight_kg DOUBLE,
                    repetitions DOUBLE,
                    distance_metres DOUBLE,
                    duration_seconds DOUBLE,
                    rpe DOUBLE,
                    is_scored INTEGER NOT NULL CHECK (is_scored IN (0, 1)),
                    message TEXT,
                    PRIMARY KEY (workout_id, exercise_index, set_index),
                    FOREIGN KEY (workout_id, exercise_index)
                        REFERENCES workout_exercise (workout_id, exercise_index)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)

            // This is the result emitted by LiftingXP.calculate in the same
            // pass as xp_event, not a later reconstruction from raw sets.
            try db.execute(sql: """
                CREATE TABLE workout_set_xp (
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    set_index INTEGER NOT NULL,
                    skill TEXT NOT NULL,
                    xp DOUBLE NOT NULL CHECK (xp >= 0),
                    PRIMARY KEY (workout_id, exercise_index, set_index, skill),
                    FOREIGN KEY (workout_id, exercise_index, set_index)
                        REFERENCES workout_set (workout_id, exercise_index, set_index)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)

            try db.execute(sql: """
                CREATE INDEX idx_xp_award_recent
                ON xp_award (kind, occurred_at DESC, workout_id)
                """)
        }

        return migrator
    }
}
