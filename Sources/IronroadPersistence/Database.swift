import Foundation
import IronroadCore
import IronroadServer
import GRDB

/// The SQLite database behind the server-side stores.
///
/// Production uses one file on a Fly volume. The concrete database remains in
/// this target so the server-facing protocols do not depend on GRDB.
public struct IronroadDatabase: Sendable {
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

    public static func inMemory() throws -> IronroadDatabase {
        let queue = try DatabaseQueue(
            configuration: configuration(enableWAL: false)
        )
        try migrator.migrate(queue)
        return IronroadDatabase(writer: queue)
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

        migrator.registerMigration("v3-skill-ledger-index") { db in
            // The detail screen reads one skill in reverse chronology. Keep
            // this additive: the XP rows remain the original append-only truth.
            try db.execute(sql: """
                CREATE INDEX idx_xp_event_skill_recent
                ON xp_event (skill, occurred_at DESC, id DESC)
                """)
        }

        migrator.registerMigration("v4-recovery-energy-workout-debits") { db in
            // Sequence is deliberately independent of workout time. A delayed
            // webhook can describe an older workout and must still appear
            // after the client's last insertion cursor.
            try db.execute(sql: """
                CREATE TABLE recovery_energy_workout_debit (
                    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
                    workout_id TEXT NOT NULL UNIQUE
                        REFERENCES workout_log(workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    occurred_at DOUBLE NOT NULL,
                    title TEXT NOT NULL,
                    cost INTEGER NOT NULL CHECK (cost BETWEEN 0 AND 100),
                    formula_version INTEGER NOT NULL CHECK (formula_version > 0)
                )
                """)
        }

        migrator.registerMigration("v5-recovery-energy-xp") { db in
            // The debit remains effective at workout end for Energy replay,
            // but XP needs the distinct balance immediately before start.
            try db.execute(sql: """
                ALTER TABLE recovery_energy_workout_debit
                ADD COLUMN started_at DOUBLE
                """)
            try db.execute(sql: """
                UPDATE recovery_energy_workout_debit
                SET started_at = (
                    SELECT workout_log.started_at
                    FROM workout_log
                    WHERE workout_log.workout_id =
                        recovery_energy_workout_debit.workout_id
                )
                """)

            // Base XP remains immutable in xp_event/workout_set_xp. This row
            // records the one finalized projection multiplier instead of
            // manufacturing negative correction events for tired workouts.
            try db.execute(sql: """
                CREATE TABLE recovery_energy_xp_outcome (
                    workout_id TEXT PRIMARY KEY NOT NULL
                        REFERENCES recovery_energy_workout_debit(workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    challenge TEXT NOT NULL UNIQUE,
                    status TEXT NOT NULL
                        CHECK (status IN (
                            'pending', 'applied', 'neutralUnavailable'
                        )),
                    pre_workout_balance INTEGER
                        CHECK (pre_workout_balance BETWEEN 0 AND 100),
                    tier TEXT CHECK (tier IN (
                        'freshLegs', 'normal', 'lowEnergy', 'exhausted'
                    )),
                    multiplier_numerator INTEGER NOT NULL
                        CHECK (multiplier_numerator >= 0),
                    multiplier_denominator INTEGER NOT NULL
                        CHECK (multiplier_denominator > 0),
                    formula_version INTEGER NOT NULL
                        CHECK (formula_version > 0),
                    energy_rules_version INTEGER,
                    store_instance_id TEXT,
                    ledger_revision INTEGER CHECK (ledger_revision >= 0),
                    workout_cursor INTEGER CHECK (workout_cursor >= 0),
                    computed_at DOUBLE,
                    evidence_status TEXT CHECK (evidence_status IN (
                        'complete', 'recoveryUnavailable'
                    )),
                    finalized_at DOUBLE,
                    CHECK (
                        (status = 'pending'
                            AND pre_workout_balance IS NULL
                            AND tier IS NULL
                            AND energy_rules_version IS NULL
                            AND store_instance_id IS NULL
                            AND ledger_revision IS NULL
                            AND workout_cursor IS NULL
                            AND computed_at IS NULL
                            AND evidence_status IS NULL
                            AND finalized_at IS NULL
                            AND multiplier_numerator = 1
                            AND multiplier_denominator = 1)
                        OR
                        (status = 'applied'
                            AND pre_workout_balance IS NOT NULL
                            AND tier IS NOT NULL
                            AND energy_rules_version IS NOT NULL
                            AND store_instance_id IS NOT NULL
                            AND ledger_revision IS NOT NULL
                            AND workout_cursor IS NOT NULL
                            AND computed_at IS NOT NULL
                            AND evidence_status = 'complete'
                            AND finalized_at IS NOT NULL)
                        OR
                        (status = 'neutralUnavailable'
                            AND pre_workout_balance IS NULL
                            AND tier IS NULL
                            AND energy_rules_version IS NOT NULL
                            AND store_instance_id IS NOT NULL
                            AND ledger_revision IS NOT NULL
                            AND workout_cursor IS NOT NULL
                            AND computed_at IS NOT NULL
                            AND evidence_status = 'recoveryUnavailable'
                            AND finalized_at IS NOT NULL
                            AND multiplier_numerator = 1
                            AND multiplier_denominator = 1)
                    )
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_recovery_energy_xp_pending
                ON recovery_energy_xp_outcome (status, workout_id)
                """)
        }

        migrator.registerMigration("v6-recovery-energy-xp-deadline") { db in
            let migratedAt = Date().timeIntervalSince1970
            let legacyPendingDeadline = migratedAt
                + WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds

            // Rebuild rather than merely adding a nullable column. Every new
            // pending row must have a durable server-time deadline, while the
            // neutral shape must also represent a server timeout with no
            // fabricated phone identity, cursor, or Energy balance.
            try db.execute(sql: """
                CREATE TABLE recovery_energy_xp_outcome_v6 (
                    workout_id TEXT PRIMARY KEY NOT NULL
                        REFERENCES recovery_energy_workout_debit(workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    challenge TEXT NOT NULL UNIQUE,
                    status TEXT NOT NULL
                        CHECK (status IN (
                            'pending', 'applied', 'neutralUnavailable'
                        )),
                    deadline_at DOUBLE NOT NULL,
                    pre_workout_balance INTEGER
                        CHECK (pre_workout_balance BETWEEN 0 AND 100),
                    tier TEXT CHECK (tier IN (
                        'freshLegs', 'normal', 'lowEnergy', 'exhausted'
                    )),
                    multiplier_numerator INTEGER NOT NULL
                        CHECK (multiplier_numerator >= 0),
                    multiplier_denominator INTEGER NOT NULL
                        CHECK (multiplier_denominator > 0),
                    formula_version INTEGER NOT NULL
                        CHECK (formula_version > 0),
                    energy_rules_version INTEGER,
                    store_instance_id TEXT,
                    ledger_revision INTEGER CHECK (ledger_revision >= 0),
                    workout_cursor INTEGER CHECK (workout_cursor >= 0),
                    computed_at DOUBLE,
                    evidence_status TEXT CHECK (evidence_status IN (
                        'complete', 'recoveryUnavailable'
                    )),
                    finalized_at DOUBLE,
                    CHECK (
                        (status = 'pending'
                            AND pre_workout_balance IS NULL
                            AND tier IS NULL
                            AND energy_rules_version IS NULL
                            AND store_instance_id IS NULL
                            AND ledger_revision IS NULL
                            AND workout_cursor IS NULL
                            AND computed_at IS NULL
                            AND evidence_status IS NULL
                            AND finalized_at IS NULL
                            AND multiplier_numerator = 1
                            AND multiplier_denominator = 1)
                        OR
                        (status = 'applied'
                            AND pre_workout_balance IS NOT NULL
                            AND tier IS NOT NULL
                            AND energy_rules_version IS NOT NULL
                            AND store_instance_id IS NOT NULL
                            AND ledger_revision IS NOT NULL
                            AND workout_cursor IS NOT NULL
                            AND computed_at IS NOT NULL
                            AND evidence_status = 'complete'
                            AND finalized_at IS NOT NULL)
                        OR
                        (status = 'neutralUnavailable'
                            AND pre_workout_balance IS NULL
                            AND tier IS NULL
                            AND evidence_status = 'recoveryUnavailable'
                            AND finalized_at IS NOT NULL
                            AND multiplier_numerator = 1
                            AND multiplier_denominator = 1
                            AND (
                                (energy_rules_version IS NULL
                                    AND store_instance_id IS NULL
                                    AND ledger_revision IS NULL
                                    AND workout_cursor IS NULL
                                    AND computed_at IS NULL)
                                OR
                                (energy_rules_version IS NOT NULL
                                    AND store_instance_id IS NOT NULL
                                    AND ledger_revision IS NOT NULL
                                    AND workout_cursor IS NOT NULL
                                    AND computed_at IS NOT NULL)
                            ))
                    )
                )
                """)
            try db.execute(
                sql: """
                    INSERT INTO recovery_energy_xp_outcome_v6 (
                        workout_id, challenge, status, deadline_at,
                        pre_workout_balance, tier,
                        multiplier_numerator, multiplier_denominator,
                        formula_version, energy_rules_version,
                        store_instance_id, ledger_revision, workout_cursor,
                        computed_at, evidence_status, finalized_at
                    )
                    SELECT workout_id, challenge, status,
                           CASE WHEN status = 'pending' THEN ?
                                ELSE COALESCE(finalized_at, ?) END,
                           pre_workout_balance, tier,
                           multiplier_numerator, multiplier_denominator,
                           formula_version, energy_rules_version,
                           store_instance_id, ledger_revision, workout_cursor,
                           computed_at, evidence_status, finalized_at
                    FROM recovery_energy_xp_outcome
                    WHERE NOT (
                        status = 'pending'
                        AND length(challenge) = 48
                        AND challenge = lower(challenge)
                        AND challenge NOT GLOB '*[^0-9a-f]*'
                    )
                    """,
                arguments: [legacyPendingDeadline, migratedAt]
            )
            try db.execute(sql: "DROP TABLE recovery_energy_xp_outcome")
            try db.execute(sql: """
                ALTER TABLE recovery_energy_xp_outcome_v6
                RENAME TO recovery_energy_xp_outcome
                """)
            try db.execute(sql: """
                CREATE INDEX idx_recovery_energy_xp_pending_deadline
                ON recovery_energy_xp_outcome (
                    status, deadline_at, workout_id
                )
                """)
        }

        migrator.registerMigration("v7-recovery-energy-xp-evidence-version") { db in
            // No CHECK constraints on these two columns, deliberately.
            //
            // ALTER TABLE ADD COLUMN with a CHECK that references the column
            // being added is accepted by the SQLite that ships with macOS
            // (3.51) and rejected with a bare "SQL logic error" by the older
            // SQLite in the Ubuntu jammy container the server deploys onto.
            // Every test passes locally and the server then crash-loops on
            // boot, which is how this reached a first deploy undetected: the
            // Energy work had never been deployed until 2026-09-03.
            //
            // Both values are already validated in Swift before they reach
            // SQLite, so the constraint is enforced, just not twice.
            try db.execute(sql: """
                ALTER TABLE recovery_energy_xp_outcome
                ADD COLUMN evidence_version INTEGER
                """)
            try db.execute(sql: """
                ALTER TABLE recovery_energy_xp_outcome
                ADD COLUMN issued_energy_rules_version INTEGER
                """)
            // Every row was issued under the only formulas that existed before
            // explicit negotiation. This records the expected protocol even
            // when no phone evidence ultimately participates in a timeout.
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome
                SET evidence_version = 1,
                    issued_energy_rules_version = 1
                """)
        }

        migrator.registerMigration("v8-equipment-drops") { db in
            // One row is both the audited workout roll and ownership record.
            // Visibility is gated by the parent workout's terminal Energy
            // outcome in the store query, so pending progression cannot yield
            // an item early.
            try db.execute(sql: """
                CREATE TABLE equipment_drop (
                    item_id TEXT PRIMARY KEY NOT NULL,
                    slot TEXT NOT NULL,
                    source_workout_id TEXT NOT NULL UNIQUE,
                    base_workout_xp DOUBLE NOT NULL CHECK (base_workout_xp > 0),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    acquired_at DOUBLE NOT NULL,
                    equipped_at DOUBLE,
                    FOREIGN KEY (source_workout_id)
                        REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_equipment_one_item_per_equipped_slot
                ON equipment_drop (slot)
                WHERE equipped_at IS NOT NULL
                """)
        }

        // Ironroad serves one person, but every row should know whose it is so
        // that adding accounts later is a change to who supplies the identity
        // rather than a rewrite of every query.
        //
        // `exercise_template` is deliberately excluded: it caches Hevy's global
        // template library, which is shared and should stay that way.
        //
        // Deferred foreign-key checks because two tables are rebuilt rather
        // than altered; GRDB runs `foreign_key_check` at the end of the
        // migration, so a rebuild that orphaned a reference still fails.
        migrator.registerMigration(
            "v9-user-scoping",
            foreignKeyChecks: .deferred
        ) { db in
            let owner = UserID.owner.rawValue

            // Tables keyed on a Hevy workout identifier. Those identifiers are
            // globally unique, so the primary key stays correct for more than
            // one user and the column only has to exist for query scoping.
            //
            // SQLite requires a DEFAULT on a NOT NULL column added by ALTER,
            // and that default is also what backfills existing rows. The store
            // layer always passes `user_id` explicitly; the default is a
            // migration device, not a fallback anything should rely on.
            for table in [
                "ingest", "xp_award", "workout_log", "workout_exercise",
                "workout_set", "workout_set_xp",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome"
            ] {
                try db.execute(sql: """
                    ALTER TABLE \(table)
                    ADD COLUMN user_id TEXT NOT NULL DEFAULT '\(owner)'
                    """)
            }

            // Award uniqueness must become per-user, or two people cannot both
            // hold an award for the same workout and skill.
            try db.execute(sql: """
                ALTER TABLE xp_event
                ADD COLUMN user_id TEXT NOT NULL DEFAULT '\(owner)'
                """)
            // IF EXISTS because the index is recreated unconditionally on the next
            // line, so a legacy database missing it should be repaired rather
            // than refused.
            try db.execute(sql: "DROP INDEX IF EXISTS idx_xp_event_unique")
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_xp_event_unique
                ON xp_event (user_id, workout_id, skill, kind)
                """)

            // The two tables keyed on a *catalogue* identifier rather than a
            // workout identifier. Their primary keys are wrong for more than
            // one user — two people both have a best bench, and both may earn
            // the same item — and SQLite cannot widen a primary key, so both
            // are rebuilt following the pattern v6 uses above.
            try db.execute(sql: """
                CREATE TABLE rolling_best_v9 (
                    user_id TEXT NOT NULL,
                    exercise_id TEXT NOT NULL,
                    peak DOUBLE NOT NULL,
                    reference_value DOUBLE NOT NULL,
                    last_observation DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, exercise_id)
                )
                """)
            try db.execute(sql: """
                INSERT INTO rolling_best_v9
                    (user_id, exercise_id, peak, reference_value, last_observation)
                SELECT '\(owner)', exercise_id, peak, reference_value, last_observation
                FROM rolling_best
                """)
            try db.execute(sql: "DROP TABLE rolling_best")
            try db.execute(sql: "ALTER TABLE rolling_best_v9 RENAME TO rolling_best")

            try db.execute(sql: """
                CREATE TABLE equipment_drop_v9 (
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    slot TEXT NOT NULL,
                    source_workout_id TEXT NOT NULL UNIQUE,
                    base_workout_xp DOUBLE NOT NULL CHECK (base_workout_xp > 0),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    acquired_at DOUBLE NOT NULL,
                    equipped_at DOUBLE,
                    PRIMARY KEY (user_id, item_id),
                    FOREIGN KEY (source_workout_id)
                        REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                INSERT INTO equipment_drop_v9
                    (user_id, item_id, slot, source_workout_id, base_workout_xp,
                     roll, chance, acquired_at, equipped_at)
                SELECT '\(owner)', item_id, slot, source_workout_id, base_workout_xp,
                       roll, chance, acquired_at, equipped_at
                FROM equipment_drop
                """)
            try db.execute(sql: "DROP TABLE equipment_drop")
            try db.execute(sql: "ALTER TABLE equipment_drop_v9 RENAME TO equipment_drop")

            // One equipped item per slot, per user. Without the user column
            // one person equipping a weapon would block everyone else.
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_equipment_one_item_per_equipped_slot
                ON equipment_drop (user_id, slot)
                WHERE equipped_at IS NOT NULL
                """)
        }

        return migrator
    }
}
