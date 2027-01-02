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
    let regionsBeingMade = RegionsBeingMade()

    /// `gearWears` is `IRONROAD_GEAR_WEAR`, for as long as this server runs.
    /// Everything that wears or repairs gear works inside a transaction, so
    /// its connection holds the answer (`gearWears(in:)`) and no store has to
    /// be told.
    public init(path: String, gearWears: Bool = true) throws {
        let pool = try DatabasePool(
            path: path,
            configuration: Self.configuration(enableWAL: true, gearWears: gearWears)
        )
        try Self.migrator.migrate(pool)
        self.writer = pool
    }

    private init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public enum OpenError: Error, Sendable, Equatable {
        case notFound(String)
    }

    /// Opens a server's database for an operator command that only reads it, or
    /// erases one account. Unlike `init(path:)` it never creates the file, so a
    /// mistyped path cannot pass for an empty server, and never migrates it,
    /// which is for the server to do when it starts. It waits for a lock that a
    /// running server holds instead of failing at once.
    public static func existing(path: String, readOnly: Bool, waitingUpTo seconds: TimeInterval = 10) throws -> IronroadDatabase {
        guard FileManager.default.fileExists(atPath: path) else { throw OpenError.notFound(path) }
        var configuration = configuration(enableWAL: false)
        configuration.readonly = readOnly
        configuration.busyMode = .timeout(seconds)
        do {
            return IronroadDatabase(writer: try DatabaseQueue(path: path, configuration: configuration))
        } catch let error as DatabaseError where readOnly && error.resultCode == .SQLITE_CANTOPEN {
            // A stopped server leaves no `-wal` file. SQLite makes one for a read-only
            // connection, but Apple's build refuses the database until there is one,
            // which stops a rehearsal on a Mac. An empty file is all it needs.
            try? Data().write(to: URL(fileURLWithPath: path + "-wal"), options: .withoutOverwriting)
            return IronroadDatabase(writer: try DatabaseQueue(path: path, configuration: configuration))
        }
    }

    public static func inMemory() throws -> IronroadDatabase {
        let queue = try DatabaseQueue(
            configuration: configuration(enableWAL: false)
        )
        try migratedInMemory.get().backup(to: queue)
        return IronroadDatabase(writer: queue)
    }

    /// Replaying every migration takes about a fifth of a second, and most
    /// database tests open an in-memory database of their own. So the
    /// migrations run once, and each of those databases is a copy of the result.
    private static let migratedInMemory = Result {
        let queue = try DatabaseQueue(
            configuration: configuration(enableWAL: false)
        )
        try migrator.migrate(queue)
        return queue
    }

    private static func configuration(enableWAL: Bool, gearWears: Bool = true) -> Configuration {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            db.add(function: gearWearsFunction(gearWears))
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            // Zeros go over whatever is deleted, so that a deleted name is not
            // left in the file. Ubuntu's SQLite does this unasked, and Apple's
            // does not. `SQLiteAccountErasure.eraseWhileServing` relies on it.
            try db.execute(sql: "PRAGMA secure_delete = ON")
            if enableWAL {
                // A levels read must not block workout ingest. WAL permits one
                // writer alongside readers while retaining SQLite durability.
                try db.execute(sql: "PRAGMA journal_mode = WAL")
            }
        }
        return configuration
    }

    /// The identifiers of every migration registered on `migrator`, in
    /// registration order. This is the one place a deploy gate or an operator
    /// document should read the ledger from — never a second, hand-maintained
    /// list, which is exactly what let `tools/scripts/rehearse-sqlite-migrations.sh`
    /// and `docs/operations/production-runbook.md` drift out of date as
    /// migrations were added.
    public static var registeredMigrationIdentifiers: [String] {
        migrator.migrations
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

        // NOTE: the migration below was authored as "v9" on a branch cut
        // before v9-user-scoping existed, so two branches each added "the
        // next" migration. It is renumbered to v10 here. GRDB identifies
        // applied migrations by name, and production has already applied
        // v9-user-scoping, so leaving both as v9 would have made the ordering
        // depend on registration order rather than on intent.
        migrator.registerMigration("v10-workout-outcomes-and-push") { db in
            let dateLowerBound = -62_135_596_800.0
            let dateUpperBound = 253_402_300_799.999
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            let iconTokens = (["adventureLog"] + Skill.allCases.map { "skill.\($0.rawValue)" })
                .map { "'\($0)'" }
                .joined(separator: ", ")

            func noControls(_ column: String) -> String {
                (0...31).map { "instr(\(column), char(\($0))) = 0" }
                    .joined(separator: " AND ")
            }

            // No CHECK on this column, for the reason recorded on v7 above:
            // ALTER TABLE ADD COLUMN with a CHECK referencing the column being
            // added is accepted by macOS SQLite and rejected with a bare
            // "SQL logic error" by the older SQLite in the jammy container.
            //
            // v7 hit this and was fixed. v10 reintroduced it three migrations
            // later and crash-looped the first deploy that ran it, on
            // 2026-09-03. A comment on one migration does not protect the next
            // one, so `DatabaseTests` now rejects the construct outright.
            //
            // Nothing is lost. The column has exactly one writer,
            // `SQLiteStores` line 401, and it assigns the literal 1. No code
            // path can put another value there.
            try db.execute(sql: """
                ALTER TABLE recovery_energy_xp_outcome
                ADD COLUMN event_schema_version INTEGER
                """)

            try db.execute(sql: """
                CREATE TABLE game_event (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    event_id TEXT PRIMARY KEY NOT NULL
                        CHECK (
                            length(CAST(event_id AS BLOB)) = 36
                            AND substr(event_id, 1, 4) = 'evt_'
                            AND substr(event_id, 5) = lower(substr(event_id, 5))
                            AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
                        ),
                    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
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
                            AND total_level_after BETWEEN total_level_before AND 1485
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
                CREATE INDEX idx_game_event_terminal_order
                ON game_event (state, finalized_at, event_id)
                """)

            try db.execute(sql: """
                CREATE TABLE game_event_skill_award (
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
                        CHECK (total_xp_after >= total_xp_before AND total_xp_after <= 9.223372036854775e18),
                    level_before INTEGER NOT NULL CHECK (level_before BETWEEN 1 AND 99),
                    level_after INTEGER NOT NULL
                        CHECK (level_after BETWEEN level_before AND 99),
                    PRIMARY KEY (event_id, skill),
                    UNIQUE (event_id, ordinal)
                )
                """)

            try db.execute(sql: """
                CREATE TABLE game_event_presentation (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    event_id TEXT PRIMARY KEY NOT NULL
                        REFERENCES game_event(event_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    content_version INTEGER NOT NULL CHECK (content_version > 0),
                    category TEXT NOT NULL CHECK (category IN ('workoutSummary', 'levelUp')),
                    category_identifier TEXT NOT NULL CHECK (
                        (category = 'workoutSummary'
                            AND category_identifier = 'IRONROAD_WORKOUT_SUMMARY_V1')
                        OR (category = 'levelUp'
                            AND category_identifier = 'IRONROAD_LEVEL_UP_V1')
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
                    ),
                    action_title TEXT NOT NULL CHECK (
                        length(CAST(action_title AS BLOB)) BETWEEN 1 AND 64
                        AND \(noControls("action_title"))
                    ),
                    route TEXT NOT NULL CHECK (route = 'workout_outcome')
                )
                """)

            try db.execute(sql: """
                CREATE TABLE event_receipt (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    event_id TEXT PRIMARY KEY NOT NULL
                        REFERENCES game_event(event_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    created_at DOUBLE NOT NULL
                        CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    seen_at DOUBLE
                        CHECK (seen_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)
                            AND seen_at >= created_at)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_event_receipt_unseen
                ON event_receipt (seen_at, event_id)
                """)

            try db.execute(sql: """
                CREATE TABLE notification_preference (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    singleton_id INTEGER NOT NULL CHECK (singleton_id = 1),
                    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
                    workout_summaries INTEGER NOT NULL CHECK (workout_summaries IN (0, 1)),
                    level_ups INTEGER NOT NULL CHECK (level_ups IN (0, 1)),
                    loot_ready INTEGER NOT NULL CHECK (loot_ready IN (0, 1)),
                    zero_xp_diagnostics INTEGER NOT NULL CHECK (zero_xp_diagnostics IN (0, 1)),
                    decay_warnings INTEGER NOT NULL CHECK (decay_warnings IN (0, 1)),
                    bonus_events INTEGER NOT NULL CHECK (bonus_events IN (0, 1)),
                    revision INTEGER NOT NULL CHECK (revision >= 1),
                    updated_at DOUBLE NOT NULL
                        CHECK (updated_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    PRIMARY KEY (user_id, singleton_id)
                )
                """)
            try db.execute(sql: """
                INSERT INTO notification_preference (
                    singleton_id, schema_version, workout_summaries, level_ups,
                    loot_ready, zero_xp_diagnostics, decay_warnings,
                    bonus_events, revision, updated_at
                ) VALUES (1, 1, 1, 1, 1, 1, 1, 1, 1, 0)
                """)

            try db.execute(sql: """
                CREATE TABLE device_push_registration (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    installation_id TEXT NOT NULL CHECK (
                        length(installation_id) = 36
                        AND installation_id = lower(installation_id)
                    ),
                    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
                    environment TEXT NOT NULL CHECK (environment IN ('sandbox', 'production')),
                    topic TEXT NOT NULL CHECK (
                        (platform = 'ios' AND topic = 'uk.co.ollie.ironroad')
                        OR (platform = 'watchos' AND topic = 'uk.co.ollie.ironroad.watch')
                    ),
                    token BLOB NOT NULL CHECK (typeof(token) = 'blob' AND length(token) BETWEEN 1 AND 256),
                    revision INTEGER NOT NULL CHECK (revision >= 1),
                    app_version TEXT NOT NULL CHECK (
                        length(CAST(app_version AS BLOB)) BETWEEN 1 AND 64
                        AND app_version NOT GLOB '*[^ -~]*'
                    ),
                    enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
                    updated_at DOUBLE NOT NULL
                        CHECK (updated_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    PRIMARY KEY (installation_id, platform)
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_device_push_active_token
                ON device_push_registration (user_id, environment, topic, token)
                WHERE enabled = 1
                """)
            try db.execute(sql: """
                CREATE INDEX idx_device_push_active
                ON device_push_registration (enabled, environment, platform)
                """)

            try db.execute(sql: """
                CREATE TABLE push_delivery (
                    user_id TEXT NOT NULL DEFAULT 'owner',
                    delivery_id TEXT PRIMARY KEY NOT NULL
                        CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
                    event_id TEXT NOT NULL
                        REFERENCES game_event(event_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    installation_id TEXT NOT NULL,
                    platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
                    registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
                    apns_id TEXT NOT NULL UNIQUE CHECK (
                        length(apns_id) = 36 AND apns_id = lower(apns_id)
                    ),
                    collapse_id TEXT NOT NULL
                        CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
                    state TEXT NOT NULL CHECK (state IN (
                        'pending', 'leased', 'retry_wait', 'accepted',
                        'dead_letter', 'cancelled'
                    )),
                    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
                    created_at DOUBLE NOT NULL
                        CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    due_at DOUBLE NOT NULL
                        CHECK (due_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    expires_at DOUBLE NOT NULL
                        CHECK (expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)
                            AND expires_at >= created_at),
                    lease_id TEXT,
                    lease_expires_at DOUBLE
                        CHECK (lease_expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    completed_at DOUBLE
                        CHECK (completed_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
                    provider_status INTEGER,
                    failure_kind TEXT CHECK (failure_kind IN (
                        'transient', 'rate_limited', 'invalid_token',
                        'permanent', 'expired'
                    )),
                    failure_reason TEXT CHECK (
                        failure_reason IS NULL
                        OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256
                    ),
                    FOREIGN KEY (installation_id, platform)
                        REFERENCES device_push_registration (installation_id, platform)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    UNIQUE (
                        event_id, installation_id, platform,
                        registration_revision
                    ),
                    CHECK (
                        (state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                        OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL)
                    )
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_push_delivery_due
                ON push_delivery (state, due_at, expires_at)
                """)

            for table in [
                "game_event_skill_award",
                "game_event_presentation",
                "event_receipt",
                "push_delivery"
            ] {
                try db.execute(sql: """
                    CREATE TRIGGER prevent_pending_\(table)_insert
                    BEFORE INSERT ON \(table)
                    WHEN (SELECT state FROM game_event WHERE event_id = NEW.event_id) <> 'terminal'
                    BEGIN
                        SELECT RAISE(ABORT, 'terminal game event required');
                    END
                    """)
            }
        }

        // Fights, the bag, the drop audit and the death pile. Every
        // constraint lives in a CREATE TABLE: no ALTER TABLE ADD COLUMN
        // with a CHECK, the construct MigrationPortabilityTests rejects.
        migrator.registerMigration("v11-fights") { db in
            try db.execute(sql: """
                CREATE TABLE fight (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    species_id TEXT NOT NULL,
                    seed TEXT NOT NULL CHECK (length(seed) = 16),
                    rules_version INTEGER NOT NULL CHECK (rules_version >= 1),
                    input_json TEXT NOT NULL,
                    opened_at DOUBLE NOT NULL,
                    submitted_at DOUBLE,
                    choices_json TEXT,
                    outcome TEXT CHECK (outcome IN ('won', 'knocked_out', 'fled')),
                    fingerprint TEXT CHECK (fingerprint IS NULL OR length(fingerprint) = 16),
                    CHECK (
                        (submitted_at IS NULL AND choices_json IS NULL
                            AND outcome IS NULL AND fingerprint IS NULL)
                        OR
                        (submitted_at IS NOT NULL AND choices_json IS NOT NULL
                            AND outcome IS NOT NULL AND fingerprint IS NOT NULL)
                    )
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_fight_user_species
                ON fight (user_id, species_id, submitted_at)
                """)

            try db.execute(sql: """
                CREATE TABLE bag_item (
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity >= 0),
                    worn_slot TEXT,
                    updated_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, item_id)
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_bag_item_worn
                ON bag_item (user_id, worn_slot) WHERE worn_slot IS NOT NULL
                """)

            try db.execute(sql: """
                CREATE TABLE fight_drop (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    fight_id INTEGER NOT NULL
                        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0)
                )
                """)

            try db.execute(sql: """
                CREATE TABLE pile_item (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    fight_id INTEGER NOT NULL
                        REFERENCES fight(id) ON UPDATE RESTRICT ON DELETE RESTRICT,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    dropped_at DOUBLE NOT NULL,
                    recovered_at DOUBLE
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_pile_item_user_open
                ON pile_item (user_id, recovered_at)
                """)
        }

        // Atrophy's append-only decay log, beside `xp_event` rather than
        // inside it: `xp_event.xp >= 0` and the ledger is append-only by
        // contract (HANDOVER.md, *Settled*), so a level falling can never be
        // a negative `xp_event` row. One row per (user, skill, day) past
        // grace; `UNIQUE` makes a re-evaluation of the same day a no-op
        // rather than a double debit. Deleting every row here restores every
        // level to exactly what the earned history says, because nothing in
        // this table is ever read by anything but the projection that sums
        // it — `xp_event`, `xp_award`, `workout_set_xp` and `rolling_best`
        // are untouched.
        migrator.registerMigration("v12-skill-decay") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE skill_decay_event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    evaluated_day TEXT NOT NULL,
                    xp_removed DOUBLE NOT NULL CHECK (xp_removed >= 0),
                    occurred_at DOUBLE NOT NULL,
                    UNIQUE (user_id, skill, evaluated_day)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_skill_decay_event_user_skill
                ON skill_decay_event (user_id, skill)
                """)
        }

        // The map's one genuinely new persisted state: what was spent, when,
        // and on which leg. Move Points and position are both projections
        // over this log plus the existing, immutable XP tables — neither is
        // stored here — so deleting every row here loses no skill level and
        // no earned XP. `UNIQUE (user_id, ordinal)` is what makes a retried
        // spend request idempotent rather than a double spend.
        migrator.registerMigration("v13-journey-spend-log") { db in
            try db.execute(sql: """
                CREATE TABLE journey_spend (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    ordinal INTEGER NOT NULL,
                    region_id TEXT NOT NULL,
                    from_leg INTEGER NOT NULL CHECK (from_leg >= 0),
                    to_leg INTEGER NOT NULL,
                    cost INTEGER NOT NULL CHECK (cost > 0),
                    spent_at DOUBLE NOT NULL,
                    UNIQUE (user_id, ordinal),
                    CHECK (to_leg > from_leg)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_journey_spend_user_ordinal
                ON journey_spend (user_id, ordinal DESC)
                """)
        }

        // Muscle memory's append-only bonus log, beside `xp_event` for the
        // same reason Atrophy's is: `xp_event.kind` is checked to two kinds
        // and `earned` must stay the honest figure the neglect bonus and the
        // pet curve read (spec, *The earned / granted ledger*), so the XP a
        // session pays over its base while a skill climbs back to a level it
        // has held is its own row here. Written inside the score commit's
        // transaction, after the `xp_award` marker is claimed, so a retried
        // webhook cannot append it twice; `UNIQUE (user_id, workout_id,
        // skill)` makes that a constraint rather than a hope. Summed with
        // the same Energy projection as `xp_event`, joined on `workout_id`.
        // Deleting every row here restores every level to what earned,
        // granted and decay alone say — nothing but the totals projection
        // reads it.
        migrator.registerMigration("v14-muscle-memory") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE muscle_memory_event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    xp_bonus DOUBLE NOT NULL CHECK (xp_bonus >= 0),
                    occurred_at DOUBLE NOT NULL,
                    UNIQUE (user_id, workout_id, skill)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_muscle_memory_event_user_skill
                ON muscle_memory_event (user_id, skill)
                """)
        }

        // Derived awards' own append-only record, beside `xp_award`,
        // `xp_event` and `workout_log` rather than instead of them: the
        // route commits all three the same way a scored Hevy workout does
        // (`SQLiteDerivedAwardStore.record`), so every existing projection
        // — `/skills` totals, the Adventure Log, Atrophy's grace, muscle
        // memory — is already correct for it with no new query of its own.
        // This table exists solely so a retried `POST /awards/derived` can
        // be told apart from a changed one: `UNIQUE (user_id, award_id)`
        // makes that a constraint, and the five compared columns (`source`,
        // `skill`, `xp`, `occurred_at`, `formula_version`) are exactly what
        // the plan's idempotency rule compares. Nothing else reads this
        // table.
        migrator.registerMigration("v15-derived-awards") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE derived_award (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    award_id TEXT NOT NULL,
                    source TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    xp DOUBLE NOT NULL CHECK (xp >= 0),
                    occurred_at DOUBLE NOT NULL,
                    formula_version INTEGER NOT NULL CHECK (formula_version > 0),
                    received_at DOUBLE NOT NULL,
                    UNIQUE (user_id, award_id)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_derived_award_user_occurred
                ON derived_award (user_id, occurred_at DESC)
                """)
        }

        // One row per (user, skill) forever: `UNIQUE` is what makes "never
        // rolled again" a constraint rather than a hope, matching
        // `v8-equipment-drops`'s uniqueness for the Ironbound Barbell. The FK
        // needs `workout_log`'s row to already exist, so a pet is written
        // after the workout history it belongs to, in the same transaction.
        // No route, store method or migration ever deletes or updates a row
        // here — pets are never removed or lost to decay.
        migrator.registerMigration("v16-skill-pets") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE skill_pet (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    source_workout_id TEXT NOT NULL,
                    peak_earned_xp_before DOUBLE NOT NULL CHECK (peak_earned_xp_before >= 0),
                    peak_earned_xp_after DOUBLE NOT NULL CHECK (peak_earned_xp_after > peak_earned_xp_before),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    acquired_at DOUBLE NOT NULL,
                    UNIQUE (user_id, skill),
                    FOREIGN KEY (source_workout_id) REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_skill_pet_user
                ON skill_pet (user_id)
                """)
        }

        // The session loot table's roll (`it-drop-table`), append-only like
        // `skill_pet` and `equipment_drop`. A retried ingest never re-rolls
        // because `claimAward` throws `DuplicateXPAppend` earlier in the same
        // transaction, before this table is ever written to, not because the
        // roll is somehow skipped: the processor draws fresh rolls and calls
        // commit on every retry regardless. `UNIQUE (user_id, workout_id,
        // item_id)` is the backstop for that guard, not the mechanism itself,
        // and nothing ever deletes or updates a row except `opened_at`,
        // stamped once by `POST /drops/{workoutID}/open`. The FK needs
        // `workout_log`'s row to already exist, so this is written after the
        // workout history row in the same commit transaction, exactly as
        // `skill_pet` is.
        migrator.registerMigration("v17-session-drop") { db in
            try db.execute(sql: """
                CREATE TABLE session_drop (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    occurred_at DOUBLE NOT NULL,
                    opened_at DOUBLE,
                    UNIQUE (user_id, workout_id, item_id),
                    FOREIGN KEY (workout_id) REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            // `list(for:)`'s query is `WHERE user_id = ? ORDER BY occurred_at
            // DESC`; index that, not `opened_at`, which nothing queries by.
            try db.execute(sql: """
                CREATE INDEX idx_session_drop_user_occurred
                ON session_drop (user_id, occurred_at)
                """)
        }

        // The merchant's one persisted state: an append-only audit of every
        // sale and purchase, written in the same SQLite transaction as the
        // `bag_item` mutation it authorises (Decision 5 of
        // `docs/superpowers/plans/2026-09-06-coins-and-shop.md`).
        // `UNIQUE (user_id, transaction_id)` is what makes a retried
        // `POST /shop/sell` or `POST /shop/buy` idempotent rather than a
        // double transaction; `day` records which rotation the purchase was
        // validated against, for audit only — nothing recomputes stock from
        // it. Deleting every row here loses only the sale/purchase history,
        // never a skill level or earned XP: the coins it moved already live
        // in `bag_item`, exactly as a fight drop's coins do.
        migrator.registerMigration("v18-shop-transaction") { db in
            try db.execute(sql: """
                CREATE TABLE shop_transaction (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    transaction_id TEXT NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('sell', 'buy')),
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    coins INTEGER NOT NULL CHECK (coins > 0),
                    day INTEGER NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    UNIQUE (user_id, transaction_id)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_shop_transaction_user
                ON shop_transaction (user_id, occurred_at DESC)
                """)
        }

        // Detection, not correction: no row here ever feeds `xp_award`,
        // `xp_event` or `workout_log`, and nothing in those tables is ever
        // read differently because of it. `hevy_updated_at`/`scored_at` are
        // nullable — `.unscored` has neither a prior Hevy edit timestamp
        // that always parsed nor a scoring moment at all, and a `.deleted`
        // revision has no `hevy_updated_at` at all when Hevy sent no
        // `deleted_at` — so a table-level `UNIQUE (..., hevy_updated_at)`
        // would be wrong: SQLite treats NULLs as pairwise distinct in a
        // UNIQUE constraint, so every repeat of a nil-timestamp `.deleted`
        // would insert a fresh row rather than being absorbed. The identity
        // is expressed as its own index instead, folding the null case onto
        // one sentinel value so repeats collide as intended.
        migrator.registerMigration("v19-workout-reconciliation") { db in
            try db.execute(sql: """
                CREATE TABLE workout_revision (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('edited', 'deleted', 'unscored')),
                    hevy_updated_at DOUBLE,
                    scored_at DOUBLE,
                    observed_at DOUBLE NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_workout_revision_identity
                ON workout_revision (user_id, workout_id, kind, COALESCE(hevy_updated_at, -1))
                """)
            try db.execute(sql: """
                CREATE INDEX idx_workout_revision_recent
                ON workout_revision (user_id, observed_at DESC, id DESC)
                """)

            try db.execute(sql: """
                CREATE TABLE reconciliation_cursor (
                    user_id TEXT PRIMARY KEY NOT NULL,
                    since DOUBLE NOT NULL,
                    last_pass_at DOUBLE NOT NULL
                )
                """)
        }

        // The node behaviours' append-only audit (`wd-nodes`, Decision 4 of
        // `docs/superpowers/plans/2026-09-06-node-behaviours.md`), written
        // inside `SQLiteJourneyStore.spend`'s existing write transaction, one
        // row per node walked through that does something: a campfire
        // `rest`, a treasure or event's pick, or a merchant `visit`. `rest`
        // and `visit` repeat on every pass and carry no uniqueness; the
        // partial unique index makes `treasure` and `event` once-only by
        // constraint, not only by the store's own check-before-write, so a
        // future bug in that check fails loudly here rather than
        // double-crediting. `clue_scroll_ref` is this table's one column
        // reserved for `wd-nodes`' clue-scroll seam (Decision 5) — the
        // scroll itself is `v21-clue-scroll`'s row, granted by a closure this
        // migration and store never reference by type.
        migrator.registerMigration("v20-journey-node-event") { db in
            try db.execute(sql: """
                CREATE TABLE journey_node_event (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    region_id TEXT NOT NULL,
                    leg INTEGER NOT NULL CHECK (leg >= 0),
                    kind TEXT NOT NULL CHECK (kind IN ('rest', 'treasure', 'event', 'visit')),
                    spend_ordinal INTEGER NOT NULL,
                    item_id TEXT,
                    quantity INTEGER CHECK (quantity IS NULL OR quantity > 0),
                    clue_scroll_ref TEXT,
                    occurred_at DOUBLE NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_journey_node_event_once_only
                ON journey_node_event (user_id, region_id, leg, kind)
                WHERE kind IN ('treasure', 'event')
                """)
            try db.execute(sql: """
                CREATE INDEX idx_journey_node_event_user_leg
                ON journey_node_event (user_id, region_id, leg)
                """)
            // `SQLiteJourneyStore.state`'s respawn read: the latest `rest`
            // row for the user, in insertion order.
            try db.execute(sql: """
                CREATE INDEX idx_journey_node_event_rest
                ON journey_node_event (user_id, kind, id DESC)
                """)
        }

        // Fixer pass M4: `roll` and `chance` (both nullable — the event
        // seam's `grant` issues from `SeededStream.passes`, never a unit
        // roll against a chance, so it always leaves them NULL) persist the
        // session roll that won an issuance and the chance it beat, mirroring
        // `session_drop`'s own `roll`/`chance` pair. `v21` is unreleased, so
        // this is an in-place edit to the migration rather than a new one.
        //
        // A clue scroll (`it-quests`): a generated micro-challenge, issued
        // either by a winning session roll (`source = 'session'`,
        // `source_ref` the workout id) or by a world event node
        // (`source = 'event'`, `source_ref = '<region>:<leg>'`, granted
        // through `SQLiteClueScrollStore.grant` inside `wd-nodes`'s own
        // transaction — this migration names no type from that plan).
        // `UNIQUE (user_id, source, source_ref)` is what makes a retried
        // ingest, or the same event leg walked twice, a no-op rather than a
        // second scroll. Rows are never deleted; expiry is a projection
        // (`perished` = not completed and `expires_at <= now`), never a
        // write. `params_json` is `ClueScrollParameters`, `reward_json` is
        // `[SessionDropItemPayload]`, both encoded once at issue time so a
        // later change to history or rules can never move an already-issued
        // scroll's target or reward underneath it. A completed scroll's
        // reward is credited into `session_drop` for the completing workout
        // (sharing that table rather than inventing a second one) with
        // `roll = 0, chance = 1` — the pair that satisfies `session_drop`'s
        // own `roll < 1` CHECK while still encoding "always wins", since the
        // plan's literal "1.0 and 1.0" cannot: `roll` there is constrained
        // strictly less than one.
        migrator.registerMigration("v21-clue-scroll") { db in
            try db.execute(sql: """
                CREATE TABLE clue_scroll (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('session', 'event')),
                    source_ref TEXT NOT NULL,
                    template TEXT NOT NULL,
                    params_json TEXT NOT NULL,
                    condition_text TEXT NOT NULL,
                    skill TEXT,
                    target INTEGER NOT NULL CHECK (target > 0),
                    issued_at DOUBLE NOT NULL,
                    expires_at DOUBLE NOT NULL CHECK (expires_at > issued_at),
                    completed_at DOUBLE,
                    completed_workout_id TEXT,
                    reward_json TEXT NOT NULL,
                    roll DOUBLE CHECK (roll IS NULL OR (roll >= 0 AND roll < 1)),
                    chance DOUBLE CHECK (chance IS NULL OR (chance > 0 AND chance <= 1)),
                    UNIQUE (user_id, source, source_ref)
                )
                """)
            // `quests(at:for:)`'s three lists all filter by `user_id` and
            // partition on `expires_at` relative to now; `issue`/`grant`'s
            // cap check reads the same shape.
            try db.execute(sql: """
                CREATE INDEX idx_clue_scroll_user_expires
                ON clue_scroll (user_id, expires_at)
                """)
        }

        // One gather per arrival, by constraint (`fi-gathering`, Decision 4
        // of `docs/superpowers/plans/2026-09-06-gathering-nodes.md`): a
        // gather node's roll, written inside `SQLiteJourneyStore.spend`'s
        // existing write transaction beside `journey_node_event`. A second
        // arrival at the same leg is a later spend with a later
        // `spend_ordinal`, so `UNIQUE (user_id, region_id, leg,
        // spend_ordinal)` lets it gather again — "leaving and coming back" —
        // while the same spend can never be replayed into a second roll.
        // `items_json` is `[JourneyArrivalItemPayload]`, empty for a bare
        // patch: a roll that yields nothing is still a recorded gather,
        // never a missing row. `table_id`'s own `CHECK` (fixer item 2) rules
        // out the bare-string placeholder a misconfigured constants value
        // used to write; the store itself now throws before ever reaching
        // this insert. No index beyond the unique one: it is the leftmost
        // prefix of `UNIQUE (user_id, region_id, leg, spend_ordinal)`
        // already, and nothing reads this table by `(user_id, region_id,
        // leg)` alone (fixer item 7).
        migrator.registerMigration("v22-journey-gather") { db in
            try db.execute(sql: """
                CREATE TABLE journey_gather (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    region_id TEXT NOT NULL,
                    leg INTEGER NOT NULL CHECK (leg >= 0),
                    table_id TEXT NOT NULL CHECK (table_id <> ''),
                    spend_ordinal INTEGER NOT NULL,
                    items_json TEXT NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    UNIQUE (user_id, region_id, leg, spend_ordinal)
                )
                """)
        }

        // S1's raw stream: what ingest already wrote, plus a version and the
        // per-exercise attribution and unit rolls a replay needs to
        // reproduce it exactly (Decision 2 of
        // `.superpowers/sdd/2026-09-07-scoring-version-and-projection`).
        //
        // No `ALTER TABLE … ADD COLUMN … CHECK`, the construct
        // `MigrationPortabilityTests` rejects (v7 and v10's shipped defect):
        // each of the three new columns is a plain `ADD COLUMN`, its own SQL
        // literal, with no CHECK in the same string; `projection_run.reason`
        // is the only new CHECK, and it lives in that table's own
        // `CREATE TABLE`.
        //
        // `workout_exercise_attribution` is deliberately **not** backfilled.
        // A first attempt derived it from `workout_set_xp`'s own ratios, but
        // review found every candidate formula misrecovers real shapes
        // `MuscleGroupAttribution` produces: an unmapped primary with mapped
        // secondaries (every share 0.33, so `xp / MAX(xp)` backfills every
        // one at 1.0 — three times what ingest paid), and a primary and
        // secondary collapsing onto one skill (share 1.33, so `xp /
        // MAX(xp)` backfills it at 1.0 and shorts a co-secondary by about a
        // quarter). `xp / SUM(xp)` is no better — it was the version this
        // shipped with first, and it fails those same shapes differently.
        // There is no formula that recovers absolute, un-normalised shares
        // from their own already-summed XP, so the backfill can only ever
        // approximate, and approximating here means a replay of an old
        // workout would pay different XP than the workout actually earned —
        // "nothing is ever taken from training that actually happened" cuts
        // both ways.
        //
        // So a workout that predates this migration simply has no
        // `workout_exercise_attribution` rows, and that absence is itself
        // meaningful: it marks the workout **frozen**. The projection
        // (Tasks 3 and 4) reads a frozen workout's per-skill XP straight
        // from its `workout_set_xp` rows as recorded, rather than
        // recomputing it from attribution and today's constants, while
        // still folding its sets into the rolling-best state (e1RM needs no
        // attribution). That is exact rather than approximate, and it is
        // what "the stamped version wins" already means for a `v1` workout
        // replayed under a `v1`-vs-`v2` boundary: it replays as it was
        // scored. A Hevy edit re-ingests the workout (Task 6) and writes
        // real attribution rows then, making it recomputable from that
        // point on. `session_drop_roll` and `projection_run` also start
        // empty, for the ordinary reason: no roll was ever persisted before
        // this migration, and no replay has ever run.
        migrator.registerMigration("v23-scoring-version") { db in
            try db.execute(sql: """
                ALTER TABLE workout_log
                ADD COLUMN scoring_version INTEGER NOT NULL DEFAULT 1
                """)
            try db.execute(sql: """
                ALTER TABLE workout_log
                ADD COLUMN deleted_at DOUBLE
                """)
            try db.execute(sql: """
                ALTER TABLE derived_award
                ADD COLUMN scoring_version INTEGER NOT NULL DEFAULT 1
                """)

            try db.execute(sql: """
                CREATE TABLE workout_exercise_attribution (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    skill TEXT NOT NULL,
                    share DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, workout_id, exercise_index, skill),
                    FOREIGN KEY (workout_id, exercise_index)
                        REFERENCES workout_exercise (workout_id, exercise_index)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)

            // No FOREIGN KEY to `workout_log` here, deliberately: the plan's
            // Decision 2 DDL for this table names none (unlike
            // `workout_exercise_attribution`, above), so this migration
            // follows it literally rather than adding one on a hunch.
            try db.execute(sql: """
                CREATE TABLE session_drop_roll (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    entry_index INTEGER NOT NULL,
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    PRIMARY KEY (user_id, workout_id, entry_index)
                )
                """)

            try db.execute(sql: """
                CREATE TABLE projection_run (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    reason TEXT NOT NULL CHECK (reason IN (
                        'hevy_edit', 'hevy_delete', 'weigh_in', 'rescore', 'dev_replay'
                    )),
                    from_workout_id TEXT,
                    started_at DOUBLE NOT NULL,
                    finished_at DOUBLE NOT NULL,
                    workouts_replayed INTEGER NOT NULL,
                    levels_changed_json TEXT NOT NULL
                )
                """)
        }

        // v23–v32 are reserved by the grill workstreams. W1 owns v33;
        // S1 repair owns v34, workout import v35, per-skill notices v36,
        // and unstarted accounts v37+.
        // Plain ADD COLUMN remains portable to production's Jammy SQLite.
        migrator.registerMigration("v33-workout-xp-policy") { db in
            try db.execute(sql: """
                ALTER TABLE recovery_energy_xp_outcome
                ADD COLUMN finalization_policy TEXT NOT NULL DEFAULT 'energyEvidence'
                """)
        }

        // Decision 20 deleted the scroll clock. `expires_at` is NOT NULL with
        // a CHECK, so it cannot be relaxed in place: the table is rebuilt and
        // every row copied. No row is dropped — a scroll that had "perished"
        // under the old rule simply becomes live again, because nothing is
        // ever taken away from training that actually happened. This card
        // (`it-scroll-rules`) owns `v29`. Register it after the already-merged
        // v33 so existing W1 databases can upgrade too; reserved identifiers
        // do not require migrations to land in numerical order.
        migrator.registerMigration("v29-scroll-rules") { db in
            try db.execute(sql: "ALTER TABLE clue_scroll RENAME TO clue_scroll_v21")
            try db.execute(sql: """
                CREATE TABLE clue_scroll (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('session', 'event')),
                    source_ref TEXT NOT NULL,
                    template TEXT NOT NULL,
                    params_json TEXT NOT NULL,
                    condition_text TEXT NOT NULL,
                    skill TEXT,
                    target INTEGER NOT NULL CHECK (target > 0),
                    issued_at DOUBLE NOT NULL,
                    completed_at DOUBLE,
                    completed_workout_id TEXT,
                    reward_json TEXT NOT NULL,
                    roll DOUBLE CHECK (roll IS NULL OR (roll >= 0 AND roll < 1)),
                    chance DOUBLE CHECK (chance IS NULL OR (chance > 0 AND chance <= 1)),
                    UNIQUE (user_id, source, source_ref)
                )
                """)
            try db.execute(sql: """
                INSERT INTO clue_scroll (
                    id, user_id, source, source_ref, template, params_json,
                    condition_text, skill, target, issued_at, completed_at,
                    completed_workout_id, reward_json, roll, chance
                )
                SELECT
                    id, user_id, source, source_ref,
                    CASE template WHEN 'sessions_in_window' THEN 'sessions_since_issue'
                                  ELSE template END,
                    params_json,
                    CASE WHEN template = 'sessions_in_window'
                              AND condition_text = 'Log ' || target || ' sittings before this scroll perishes'
                         THEN 'Log ' || target || ' sittings'
                         ELSE condition_text END,
                    skill, target, issued_at,
                    completed_at, completed_workout_id, reward_json, roll, chance
                FROM clue_scroll_v21
                """)
            try db.execute(sql: "DROP TABLE clue_scroll_v21")
            try db.execute(sql: """
                CREATE INDEX idx_clue_scroll_user_issued
                ON clue_scroll (user_id, issued_at)
                """)
        }

        // S1-R provenance cannot be backfilled from display weight or XP
        // ratios. Missing inputs remain explicitly frozen/unknown.
        migrator.registerMigration("v34-scoring-replay-inputs", foreignKeyChecks: .deferred) { db in
            try migrateWorkoutOutcomeSnapshots(in: db)
            try db.execute(sql: """
                CREATE TABLE workout_scoring_input (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    input_json TEXT NOT NULL,
                    source_revision INTEGER NOT NULL DEFAULT 1 CHECK (source_revision >= 1),
                    PRIMARY KEY (user_id, workout_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE workout_base_award (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    base_xp_before_p DOUBLE,
                    unmodified_base_xp DOUBLE,
                    PRIMARY KEY (user_id, workout_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE workout_revision_application (
                    user_id TEXT NOT NULL,
                    cause_key TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    applied_at DOUBLE NOT NULL,
                    projection_run_id INTEGER,
                    input_before_json TEXT,
                    PRIMARY KEY (user_id, cause_key)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE scoring_rescore_operation (
                    user_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    target_scoring_version INTEGER NOT NULL,
                    projection_run_id INTEGER NOT NULL,
                    PRIMARY KEY (user_id, operation_id)
                )
                """)
            // Preserve the original v23 ledger. Delayed Energy and late
            // imports are explicit causes, never mislabelled as rescores.
            try db.execute(sql: """
                CREATE TABLE projection_run_repaired (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    reason TEXT NOT NULL CHECK (reason IN (
                        'hevy_edit', 'hevy_delete', 'weigh_in', 'rescore', 'dev_replay',
                        'hevy_import', 'energy_finalized', 'derived_award', 'decay_evaluation'
                    )),
                    from_workout_id TEXT,
                    started_at DOUBLE NOT NULL,
                    finished_at DOUBLE NOT NULL,
                    workouts_replayed INTEGER NOT NULL,
                    levels_changed_json TEXT NOT NULL
                )
                """)
            try db.execute(sql: """
                INSERT INTO projection_run_repaired
                    SELECT * FROM projection_run;
                DROP TABLE projection_run;
                ALTER TABLE projection_run_repaired RENAME TO projection_run;
                """)
        }

        migrator.registerMigration("v24-correction-event") { db in
            try migrateCorrectionOutcomes(in: db)
        }

        // Register after v34: that migration rebuilds projection_run, and
        // this new table retains a foreign key to the original audit ID.
        // Migration identifiers express ownership, not numerical ordering.
        migrator.registerMigration("v25-body-mass") { db in
            try db.execute(sql: """
                CREATE TABLE body_mass_reading (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    reading_id TEXT NOT NULL,
                    kilograms DOUBLE NOT NULL CHECK (kilograms > 0),
                    measured_at DOUBLE NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('healthkit', 'manual')),
                    received_at DOUBLE NOT NULL,
                    projection_run_id INTEGER REFERENCES projection_run (id),
                    UNIQUE (user_id, reading_id)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_body_mass_user_measured
                ON body_mass_reading (user_id, measured_at DESC, reading_id DESC)
                """)
        }

        migrator.registerMigration("v35-workout-import-recovery") { db in
            try db.execute(sql: """
                CREATE TABLE workout_import_state (
                    user_id TEXT PRIMARY KEY NOT NULL,
                    connected_at DOUBLE NOT NULL,
                    bootstrap_completed_at DOUBLE,
                    bootstrap_workout_id TEXT,
                    candidate_workout_id TEXT,
                    candidate_ended_at DOUBLE,
                    next_page INTEGER NOT NULL DEFAULT 1 CHECK (next_page >= 1),
                    scan_fingerprint TEXT,
                    previous_bootstrap_fingerprint TEXT,
                    bootstrap_ready INTEGER NOT NULL DEFAULT 0 CHECK (bootstrap_ready IN (0, 1)),
                    last_source_contact_at DOUBLE,
                    last_completed_source_check_at DOUBLE,
                    failure_code TEXT
                )
                """)
            try db.execute(sql: """
                CREATE TABLE workout_import_queue (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    ended_at DOUBLE NOT NULL,
                    discovered_at DOUBLE NOT NULL,
                    submitted_at DOUBLE,
                    PRIMARY KEY (user_id, workout_id),
                    FOREIGN KEY (user_id) REFERENCES workout_import_state (user_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_workout_import_queue_order
                ON workout_import_queue (user_id, ended_at, workout_id)
                """)
            try db.execute(sql: """
                CREATE INDEX idx_ingest_user_state
                ON ingest (user_id, state, since, workout_id)
                """)
        }


        migrator.registerMigration("v36-per-skill-level-up-notifications") { db in
            try migratePerSkillLevelUpNotifications(in: db)
        }

        // Kinetics owns v37; the unstarted F1 account range moves to v38+.
        migrator.registerMigration("v37-kinetics-forge") { db in
            try db.execute(sql: """
                CREATE TABLE kinetics_policy (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    enabled_at REAL NOT NULL
                );
                CREATE TABLE kinetics_forge (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    current_units INTEGER NOT NULL CHECK (current_units >= 0),
                    eligible_units INTEGER NOT NULL CHECK (eligible_units >= 0),
                    forged INTEGER NOT NULL CHECK (forged >= 0),
                    remainder_before INTEGER NOT NULL CHECK (remainder_before >= 0 AND remainder_before < 4000000),
                    remainder_after INTEGER NOT NULL CHECK (remainder_after >= 0 AND remainder_after < 4000000),
                    balance_after INTEGER NOT NULL CHECK (balance_after >= forged),
                    PRIMARY KEY (user_id, workout_id)
                );
                """)
            try db.execute(sql: "INSERT INTO kinetics_policy (id, enabled_at) VALUES (1, ?)",
                           arguments: [Date().timeIntervalSince1970])
        }

        // Fitness congratulations share the per-skill notice pipeline, so the
        // notice table's subject column must accept 'fitness' (a rebuild, as
        // SQLite cannot widen a CHECK). The F1 account range moves to v39+.
        migrator.registerMigration("v38-fitness-level-notices", foreignKeyChecks: .deferred) { db in
            try migrateFitnessLevelNotices(in: db)
        }
        migrator.registerMigration("v39-random-events") { db in
            try migrateRandomEvents(in: db)
        }
        // Atrophy's manual pause (`docs/superpowers/specs/2026-09-15-decay-pause-design.md`):
        // one row per pause, open while `ended_at` is NULL. The *effective*,
        // allowance-truncated interval list is derived in Core at each read;
        // nothing here ever stores a truncated value.
        migrator.registerMigration("v40-decay-pause") { db in
            try db.execute(sql: """
                CREATE TABLE decay_pause (
                    user_id    TEXT NOT NULL,
                    pause_id   TEXT NOT NULL,
                    started_at REAL NOT NULL,
                    ended_at   REAL,
                    created_at REAL NOT NULL,
                    PRIMARY KEY (user_id, pause_id)
                );
                CREATE INDEX decay_pause_user_started ON decay_pause(user_id, started_at);
                """)
        }
        migrator.registerMigration("v41-decay-digest") { db in
            try migrateDecayDigests(in: db)
        }
        // Stage 1 of source-neutral outcomes: a result may come from Apple
        // Health as well as Hevy. A rebuild, as SQLite cannot widen a CHECK.
        migrator.registerMigration("v42-health-outcome-source", foreignKeyChecks: .deferred) { db in
            try migrateOutcomeSources(in: db)
        }
        // Ollie, 2026-09-22: the same item can drop any number of times, and a
        // dropped copy keeps its find record. The old key (user_id, item_id)
        // was the database form of "one ever"; each copy is now keyed by the
        // workout that found it. See the 2026-09-22 repeat-drops spec.
        migrator.registerMigration("v43-repeat-equipment-drops") { db in
            try db.execute(sql: """
                CREATE TABLE equipment_drop_v43 (
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    slot TEXT NOT NULL,
                    source_workout_id TEXT NOT NULL,
                    base_workout_xp DOUBLE NOT NULL CHECK (base_workout_xp > 0),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    acquired_at DOUBLE NOT NULL,
                    equipped_at DOUBLE,
                    discarded_at DOUBLE,
                    PRIMARY KEY (user_id, source_workout_id, item_id),
                    CHECK (discarded_at IS NULL OR equipped_at IS NULL),
                    FOREIGN KEY (source_workout_id)
                        REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                INSERT INTO equipment_drop_v43
                    (user_id, item_id, slot, source_workout_id, base_workout_xp,
                     roll, chance, acquired_at, equipped_at, discarded_at)
                SELECT user_id, item_id, slot, source_workout_id, base_workout_xp,
                       roll, chance, acquired_at, equipped_at, NULL
                FROM equipment_drop
                """)
            try db.execute(sql: "DROP TABLE equipment_drop")
            try db.execute(sql: "ALTER TABLE equipment_drop_v43 RENAME TO equipment_drop")
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_equipment_one_item_per_equipped_slot
                ON equipment_drop (user_id, slot)
                WHERE equipped_at IS NOT NULL
                """)
        }
        // Decision 10: a fight is an encounter, open until a win, a death or
        // a Flee, and only one at a time. Before this the phone opened a fight
        // whenever a den's card appeared and left it open on Walk On, so the
        // rows still open here were never committed attempts. They close as
        // abandoned: no submission and no outcome, so never a death and never
        // a compendium count. `abandoned_reason` has no CHECK because an
        // added column cannot carry one portably (MigrationPortabilityTests);
        // `FightAbandonment` in `SQLiteFightStore` is its vocabulary. v44 is
        // reserved for the diaries branch.
        migrator.registerMigration("v45-open-encounters") { db in
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN abandoned_at DOUBLE")
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN abandoned_reason TEXT")
            try db.execute(sql: """
                UPDATE fight SET abandoned_at = ?, abandoned_reason = 'pre_encounter_rule'
                WHERE submitted_at IS NULL
                """, arguments: [Date().timeIntervalSince1970])
            // The database form of "one at a time".
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_fight_one_open_encounter
                ON fight (user_id)
                WHERE submitted_at IS NULL AND abandoned_at IS NULL
                """)
        }
        // Rubbing lamps (`it-lamps`): an append-only audit of each spend,
        // written in the same transaction as the `bag_item` debit and the
        // granted `xp_award`/`xp_event` rows it pays (one award per lamp, its
        // id built from this row's `id`, `LampSpend.awardID`). `UNIQUE
        // (user_id, request_id)` is what makes a retried
        // `POST /bag/lamps/spend` a replay rather than a second spend. The
        // XP itself lives only in the ledger; `xp` here is for audit.
        migrator.registerMigration("v48-lamp-spend") { db in
            try db.execute(sql: """
                CREATE TABLE lamp_spend (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    request_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    skill TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    xp INTEGER NOT NULL CHECK (xp >= 0),
                    level_before INTEGER NOT NULL,
                    level_after INTEGER NOT NULL CHECK (level_after >= level_before),
                    occurred_at DOUBLE NOT NULL,
                    UNIQUE (user_id, request_id)
                )
                """)
        }
        // `it-random-events-server`: a lifting visitor's arrival push. Additive
        // only; v49 is the number this node was assigned.
        migrator.registerMigration("v49-visitor-arrival-push") { db in
            try migrateVisitorArrivalPush(in: db)
        }
        migrator.registerMigration("v50-equipment-pilot-discovery") { db in
            try db.execute(sql: """
                CREATE TABLE equipment_pilot_roll (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    rules_version INTEGER NOT NULL,
                    base_workout_xp DOUBLE NOT NULL,
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance >= 0 AND chance <= 1),
                    won INTEGER NOT NULL CHECK (won IN (0, 1)),
                    acquired_at DOUBLE NOT NULL,
                    finalized_at DOUBLE,
                    PRIMARY KEY (user_id, workout_id, item_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE equipment_discovery (
                    id TEXT PRIMARY KEY NOT NULL,
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    slot TEXT,
                    item_json TEXT NOT NULL,
                    rarity TEXT NOT NULL,
                    acquired_at DOUBLE NOT NULL,
                    finalized_at DOUBLE NOT NULL,
                    seen_at DOUBLE,
                    UNIQUE (user_id, workout_id, item_id)
                )
                """)
            try db.execute(sql: "CREATE INDEX idx_equipment_discovery_user ON equipment_discovery (user_id, finalized_at DESC, id)")
            try db.execute(sql: """
                CREATE TABLE equipment_discovery_action (
                    user_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    discovery_id TEXT NOT NULL,
                    choice TEXT NOT NULL,
                    expected_slot_item_id TEXT,
                    expected_equipment_state_token TEXT NOT NULL,
                    applied_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, operation_id)
                )
                """)
            try migrateEquipmentDiscoveryPush(in: db)
        }
        // `nt-quiet-hours` (D4): holding a push until 06:00 local needs the
        // device's own IANA time zone. Additive column, no CHECK — an added
        // column cannot carry one portably (MigrationPortabilityTests); the
        // identifier is validated in Swift instead
        // (`validateTimeZoneIdentifier`). 'Europe/London' is the fallback for
        // a device that has never reported one, not a computed value: the
        // dedicated `PUT /devices/:id/timezone` route (not the token
        // registration route) is how a phone reports a real one, because the
        // registration route bumps `revision` on every call, which would
        // cancel every in-flight notification for that device
        // (`registration_superseded`) each time the phone merely reported
        // its zone.
        migrator.registerMigration("v51-device-time-zone") { db in
            try db.execute(sql: """
                ALTER TABLE device_push_registration
                ADD COLUMN time_zone TEXT NOT NULL DEFAULT 'Europe/London'
                """)
        }
        // `sh-muscle-memory-tag`: each skill's already-priced MuscleMemory
        // bonus, frozen onto its award row at finalize time instead of being
        // worked out again from `muscle_memory_event` on every read. That log
        // is not append-only — `SQLiteProjectionStore` deletes and rewrites a
        // non-frozen workout's rows on every replay (a Hevy edit, a backdated
        // weigh-in) — so re-deriving it later could change, or invalidate, a
        // receipt that must stay frozen. No CHECK on the ADD COLUMN itself
        // (MigrationPortabilityTests); `<= xp_awarded` is enforced in Swift by
        // `validateWorkoutOutcome`. A row written before this migration reads
        // as 0, i.e. no tag — even though `xp_awarded` has included the bonus
        // since `2340a54b` (8 Sep), because that price was never stored
        // separately. A workout finalized between then and this migration
        // shows no tag despite having genuinely earned one; this is an
        // accepted gap (no backfill), not a correct result.
        migrator.registerMigration("v52-muscle-memory-bonus-award") { db in
            try db.execute(sql: """
                ALTER TABLE game_event_skill_award
                ADD COLUMN muscle_memory_bonus_xp DOUBLE NOT NULL DEFAULT 0
                """)
        }
        // `it-coins-removed` (Ollie, 24 Sep 2026): Coins are retired. Forward
        // only, without conversion — no rate from coins to Kinetics is
        // documented anywhere (decision 22 prices loot, not a legacy coin
        // stockpile), and inventing one here would be an uncosted design
        // decision of its own. Historical `shop_transaction` and `fight_drop`
        // rows are untouched, so old fights and sales still read and replay
        // correctly; only the live, spendable balance goes. `pile_item` is
        // limited to `recovered_at IS NULL` — a still-open death pile, not a
        // recovered one — for the same reason `bag_item` goes unconditionally
        // and `pile_item`'s recovered rows do not: a coin stack still sitting
        // in an unrecovered pile would otherwise come back the next time
        // `SQLiteFightStore.recoverPile` folds it into the bag, but a
        // recovered row is closed history (already folded in, or already
        // shown to the player as lost) and this migration does not rewrite
        // history. Emptying an open pile's coins ahead of `PileRot` does
        // change what that pile sheds next: `PileRot.remaining` sheds the
        // least valuable stack first, and coins (sellPrice 1) used to absorb
        // that before any real item did, so a pile already open across this
        // migration will now shed a real item sooner than a player watching
        // it decay would have expected. Accepted for a one-player game.
        // Numbered v54, not v51: v51/v52/v53 are already claimed by other
        // in-flight branches (open PR #165's v51-device-time-zone, #167's
        // v52-muscle-memory-bonus-award, #158's v53-outcome-sealed-reward),
        // and master itself already registered v50-equipment-pilot-discovery
        // by the time this merged.
        migrator.registerMigration("v54-coins-retired") { db in
            try db.execute(sql: "DELETE FROM bag_item WHERE item_id = 'coins'")
            try db.execute(sql: "DELETE FROM pile_item WHERE item_id = 'coins' AND recovered_at IS NULL")
        }
        // `nt-reward-reveal`: a finished workout's result may carry a frozen
        // reference to its unopened drop bundle, in a new insert-only child
        // of `game_event` written by the terminal writer. Outcomes finalised
        // earlier have no row and read as "no reward" for ever, whatever their
        // workout holds. The presentation table is rebuilt because its v10
        // CHECKs admit only the summary and level-up headlines.
        // Renumbered from v53 to v55 on merge with master (2026-09-27):
        // master had already registered v50, v52 and v54 (its v51 and v53
        // are reserved for the still-open #165 and were skipped here), so a
        // production database has already applied migrations through
        // v54-coins-retired. Registering this one earlier in the list than
        // v54 would put it out of order against an already-migrated
        // database; it must come after every migration already live.
        migrator.registerMigration("v55-outcome-sealed-reward", foreignKeyChecks: .deferred) { db in
            try migrateSealedRewardOutcomes(in: db)
        }
        // `nt-quiet-hours` follow-up (Ollie, 25 Sep): "things inside the app
        // ignore quiet hours." Only the visible alert waits for 06:00; a
        // silent, content-available push fires immediately so an open or
        // backgrounded app can still fetch and react. `silent_sent` makes
        // that one-shot per delivery row across the poll loop's repeated
        // passes over the same held row, without touching `state`/`due_at` —
        // the row stays exactly as pending, so its own visible alert still
        // releases at 06:00 unchanged. Additive column, no CHECK — see
        // `MigrationPortabilityTests`; only ever written 0 or 1 in Swift.
        // Renumbered v55 -> v56 on the second merge with master (2026-09-27):
        // #158 landed on master as `v55-outcome-sealed-reward` (renumbered
        // from its own reserved v53) while this PR was still open, so this
        // branch's migration moves to the next free number after master's
        // actual highest at merge time, to stay after every migration a
        // production database has already applied.
        migrator.registerMigration("v56-quiet-hours-silent-push") { db in
            for table in [
                "push_delivery", "correction_push_delivery", "level_up_push_delivery",
                "decay_digest_push_delivery", "random_event_push_delivery",
                "equipment_discovery_push_delivery"
            ] {
                try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN silent_sent INTEGER NOT NULL DEFAULT 0")
            }
        }
        // `sh-skill-records` (plan 2026-09-27, D6): Hevy workouts from before
        // Ironroad, copied for counting only. Deliberately no foreign key to
        // `workout_log` or `xp_award` and no `kind` column: nothing here is an
        // award, and scoring, drops, decay and the projection never read these
        // tables (`LiftHistoryIsolationTests` enforces that). Unlike the
        // scoring trace this is a disposable snapshot, so rows cascade.
        migrator.registerMigration("v57-lift-history") { db in
            try db.execute(sql: """
                CREATE TABLE lift_history_import (
                    user_id TEXT PRIMARY KEY NOT NULL,
                    next_page INTEGER NOT NULL DEFAULT 1 CHECK (next_page >= 1),
                    page_count INTEGER CHECK (page_count IS NULL OR page_count >= 0),
                    started_at DOUBLE,
                    completed_at DOUBLE,
                    last_attempt_at DOUBLE,
                    failure_code TEXT
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_workout (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    ended_at DOUBLE NOT NULL,
                    imported_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, workout_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_exercise (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL CHECK (exercise_index >= 0),
                    title TEXT NOT NULL,
                    template_id TEXT,
                    PRIMARY KEY (user_id, workout_id, exercise_index),
                    FOREIGN KEY (user_id, workout_id)
                        REFERENCES lift_history_workout (user_id, workout_id) ON DELETE CASCADE
                )
                """)
            try db.execute(sql: """
                CREATE TABLE lift_history_set (
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    set_index INTEGER NOT NULL CHECK (set_index >= 0),
                    set_type TEXT NOT NULL,
                    weight_kg DOUBLE,
                    repetitions DOUBLE,
                    PRIMARY KEY (user_id, workout_id, exercise_index, set_index),
                    FOREIGN KEY (user_id, workout_id, exercise_index)
                        REFERENCES lift_history_exercise (user_id, workout_id, exercise_index) ON DELETE CASCADE
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_lift_history_exercise_template
                ON lift_history_exercise (user_id, template_id)
                """)
        }

        // `sh-skill-records-resync`: the history is re-scanned (a confirming
        // scan after the first, then weekly), so the importer needs to know
        // when the current scan began, whether it has finished, and how many
        // have. An import that finished before this migration counts as one
        // completed scan, so its confirming scan runs soon after deploy. A
        // row first written by a failure has no `started_at`; its oldest
        // copy bounds when that scan began, so none of it reads as unseen.
        // Additive columns with no CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v58-lift-history-rescan") { db in
            try db.execute(sql: "ALTER TABLE lift_history_import ADD COLUMN scan_started_at DOUBLE")
            try db.execute(sql: "ALTER TABLE lift_history_import ADD COLUMN scan_completed_at DOUBLE")
            try db.execute(sql: "ALTER TABLE lift_history_import ADD COLUMN scans_completed INTEGER NOT NULL DEFAULT 0")
            try db.execute(sql: """
                UPDATE lift_history_import
                SET scan_started_at = COALESCE(started_at, (
                        SELECT MIN(w.imported_at) FROM lift_history_workout w
                        WHERE w.user_id = lift_history_import.user_id
                    )),
                    scan_completed_at = completed_at,
                    scans_completed = CASE WHEN completed_at IS NULL THEN 0 ELSE 1 END
                """)
        }

        // Activity scoring stages 2–5: one canonical activity per real
        // effort, whichever sources recorded it (D4), with its base XP by
        // skill as the scorer priced it and every change audited (D5).
        // Replay grades `activity_award_skill`; it never re-scores
        // `activity_record`. `rules_version` is whose ActivityScoring.Rules
        // priced the base and is never moved by `rescore`; `scoring_version`
        // grades P and may be. `founding_base_xp` is what one-off rewards
        // were rolled against and never changes.
        // Renumbered v57 -> v58 -> v59 across two merges with master
        // (2026-09-27): master registered its own unrelated `v57-lift-history`
        // and then `v58-lift-history-rescan` while this branch was open, so
        // this migration moves to the next free number after master's actual
        // highest at merge time.
        migrator.registerMigration("v59-activity-awards") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE activity (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    activity_type TEXT NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    scoring_version INTEGER NOT NULL,
                    rules_version INTEGER NOT NULL,
                    revision INTEGER NOT NULL CHECK (revision >= 1),
                    scored_record_id TEXT NOT NULL,
                    method TEXT NOT NULL,
                    explanation TEXT NOT NULL,
                    speed_factor DOUBLE,
                    founding_base_xp DOUBLE NOT NULL CHECK (founding_base_xp >= 0),
                    PRIMARY KEY (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE activity_award_skill (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    base_xp DOUBLE NOT NULL CHECK (base_xp > 0),
                    PRIMARY KEY (user_id, activity_id, skill),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE activity_record (
                    user_id TEXT NOT NULL,
                    record_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('hevy', 'health')),
                    source_workout_id TEXT NOT NULL,
                    activity_type TEXT NOT NULL,
                    window_start DOUBLE NOT NULL,
                    window_end DOUBLE NOT NULL,
                    window_is_exact INTEGER NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    active_seconds DOUBLE,
                    elapsed_seconds DOUBLE,
                    distance_metres DOUBLE,
                    average_watts DOUBLE,
                    heart_rate_base_xp DOUBLE,
                    rules_version INTEGER NOT NULL,
                    link_state TEXT NOT NULL CHECK (link_state IN ('founding', 'linked', 'pending', 'separated')),
                    recorded_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, record_id),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_activity_record_match
                ON activity_record (user_id, activity_type, source, window_start)
                """)
            try db.execute(sql: """
                CREATE TABLE activity_revision (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    revision INTEGER NOT NULL,
                    cause TEXT NOT NULL CHECK (cause IN ('initial', 'linked', 'confirmedSame', 'separated', 'correction')),
                    cause_key TEXT NOT NULL,
                    scored_record_id TEXT NOT NULL,
                    method TEXT NOT NULL,
                    base_xp_json TEXT NOT NULL,
                    recorded_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, activity_id, revision),
                    UNIQUE (user_id, cause_key),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
        }

        // Stage 4 (`in-activity-identity`): linking, "Same activity?" and
        // settlement each replay the projection, so `projection_run.reason`
        // gains two entries; the table is rebuilt exactly as v34 rebuilt it
        // (`projection_run_repaired`), row ids preserved for the existing FK
        // from `scoring_rescore_operation`. `activity` gains its settlement
        // deadline (owner question 10, defaulted to six hours — see
        // `ActivitySettlement.windowSeconds`), and `activity_settlement`
        // records the one loot roll each activity is ever given, seeded by
        // its settled record set so two arrival orders that reach the same
        // set produce identical loot (owner decision 2).
        migrator.registerMigration("v60-activity-revision-and-settlement", foreignKeyChecks: .deferred) { db in
            // v34's order, not "rename the live table first": on SQLite
            // 3.26+ with `legacy_alter_table=0` (production's Linux
            // libsqlite3; Apple's system SQLite defaults the other way,
            // which is why this only ever failed off-Mac), a rename while
            // `PRAGMA foreign_keys = OFF` (this migration's own `.deferred`)
            // rewrites every child table's `REFERENCES projection_run`
            // clause to the renamed name. Renaming the live table first,
            // then dropping it once the new one is copied, leaves
            // `body_mass_reading` and `correction_event` pointing at a table
            // that no longer exists — `PRAGMA foreign_key_check` then fails
            // every row with a non-null `projection_run_id`, and the
            // migration (and the boot) fails on production's SQLite even
            // though it passes on macOS. Create the new table under its own
            // name, copy, drop the *old* table, then rename the new one into
            // place — the child tables' FK clauses name `projection_run`
            // throughout and are never rewritten.
            try db.execute(sql: """
                CREATE TABLE projection_run_rebuilt (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    reason TEXT NOT NULL CHECK (reason IN (
                        'hevy_edit', 'hevy_delete', 'weigh_in', 'rescore', 'dev_replay',
                        'hevy_import', 'energy_finalized', 'derived_award', 'decay_evaluation',
                        'activity_revision', 'activity_settlement'
                    )),
                    from_workout_id TEXT,
                    started_at DOUBLE NOT NULL,
                    finished_at DOUBLE NOT NULL,
                    workouts_replayed INTEGER NOT NULL,
                    levels_changed_json TEXT NOT NULL
                )
                """)
            try db.execute(sql: "INSERT INTO projection_run_rebuilt SELECT * FROM projection_run")
            try db.execute(sql: "DROP TABLE projection_run")
            try db.execute(sql: "ALTER TABLE projection_run_rebuilt RENAME TO projection_run")
            // v24's FK from `correction_event` needs this unique index; it
            // is dropped along with the table it was defined on above.
            try db.execute(sql: "CREATE UNIQUE INDEX idx_projection_run_user_id ON projection_run (user_id, id)")

            try db.execute(sql: "ALTER TABLE activity ADD COLUMN settle_after DOUBLE")
            try db.execute(sql: "UPDATE activity SET settle_after = occurred_at + 21600")
            try db.execute(sql: """
                CREATE TABLE activity_settlement (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    cause TEXT NOT NULL CHECK (cause IN ('complete', 'deadline', 'waived')),
                    seed_key TEXT NOT NULL,
                    loot_base_xp DOUBLE NOT NULL CHECK (loot_base_xp >= 0),
                    settled_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, activity_id),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
        }

        // Addendum Task A3, owner decision 1 (27 September 2026): a
        // Hevy-founded activity takes its workout's Energy tier and keeps it
        // through every later link (D5); a Health-founded activity never
        // gets one, and reads as the neutral multiplier 1
        // (`readActivityEntries`). Additive column, no CHECK — see
        // `MigrationPortabilityTests`. Numbered v61, not v58 as the addendum
        // itself says: this branch's own v58/v59 migrations were renumbered
        // to v59/v60 across two merges with master, so this one moves to the
        // next free number after them.
        migrator.registerMigration("v61-activity-energy") { db in
            try db.execute(sql: "ALTER TABLE activity ADD COLUMN energy_workout_id TEXT")
        }

        // `it-diaries`: seven achievement diaries, ticked live from the Hevy
        // and Health trace, with strikes, notices and published content
        // versions. Renumbered from v43 to v57, then to v59, then to v62
        // across three merges with master (2026-09-28): PR #187 landed on
        // master registering v59-activity-awards, v60-activity-revision-
        // and-settlement and v61-activity-energy while this branch was
        // still open, so this migration moves to the next free number
        // after master's actual highest at merge time, to stay after every
        // migration a production database has already applied.
        migrator.registerMigration("v62-diaries") { db in
            try migrateDiaries(in: db)
        }

        // `nt-diary-notices`: the durable announced-at receipt for a diary
        // tier or whole-diary lock-screen push, plus its device delivery
        // queue — the same shape every other push kind's notice/delivery
        // pair already has (`equipment_discovery_notice`/
        // `equipment_discovery_push_delivery`, `random_event_arrival_notice`/
        // `random_event_push_delivery`). Additive only: two new tables, no
        // change to any existing one.
        migrator.registerMigration("v63-diary-tier-push") { db in
            try migrateDiaryTierPush(in: db)
        }

        // Review finding 10 (PR #187, 28 Sep 2026), fixed in stage 5: a
        // repeated Separate answer must return the same two-id
        // `activityIDs` shape (`ActivityAnswerReceiptPayload`'s own doc
        // comment) as the first answer. The original pending activity's id
        // is overwritten out of `activity_record.activity_id` by the first
        // Separate answer, so it has to be captured somewhere immutable —
        // the revision row itself. Additive column, no CHECK, nil for every
        // cause but `separated` (`MigrationPortabilityTests` pattern, as v61
        // above). Renumbered from v63 to v64 (28 Sep 2026): PR #240 landed
        // on master registering v63-diary-tier-push while this branch was
        // still open, so this migration moves to the next free number after
        // master's actual highest at merge time — no rehearsal had applied
        // the old name, so the rename is safe.
        migrator.registerMigration("v64-activity-revision-related-id") { db in
            try db.execute(sql: "ALTER TABLE activity_revision ADD COLUMN related_activity_id TEXT")
        }

        // Review fix (finding 7, PR #228, 28 Sep 2026): apply's idempotency
        // short-circuit keyed only on `cause_key` returned whatever
        // `--workout`/`--exercise` the repeat call happened to pass, freshly
        // recomputed at today's levels, silently claiming success without
        // writing — an operator reusing an operation name for a second row
        // was told it worked, with that row's own figures, and nothing
        // applied. One row per operation, holding exactly what that
        // operation actually applied, so a repeat can be verified against
        // its real target and returns its real, historical result instead
        // of a fresh, same-day approximation (finding 4). A plain new
        // table, not a column on `activity_revision`: an operation names
        // one correction, not one activity revision, and this must survive
        // a settlement's own later revisions of the same activity.
        // Renumbered from v64 to v65 for the same reason as the migration
        // just above.
        migrator.registerMigration("v65-activity-correction-operation") { db in
            try db.execute(sql: """
                CREATE TABLE activity_correction_operation (
                    user_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    exercise_index INTEGER NOT NULL,
                    digest TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    credited_xp_json TEXT NOT NULL,
                    knock_on_xp_json TEXT NOT NULL,
                    applied_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, operation_id)
                )
                """)
        }
        // XP Forecast (`pr-xp-forecast-api`): planning intent and the last
        // complete routine library, per user. Neither is part of the raw
        // stream: a plan is never a workout, and replay never reads these.
        migrator.registerMigration("v66-xp-forecast") { db in
            try db.execute(sql: """
                CREATE TABLE xp_forecast_plan (
                    user_id TEXT NOT NULL,
                    plan_id TEXT NOT NULL,
                    routine_id TEXT NOT NULL,
                    planned_at DOUBLE NOT NULL,
                    body_json TEXT NOT NULL,
                    PRIMARY KEY (user_id, plan_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE xp_forecast_library (
                    user_id TEXT PRIMARY KEY NOT NULL,
                    connection TEXT NOT NULL,
                    fetched_at DOUBLE NOT NULL,
                    body_json TEXT NOT NULL
                )
                """)
        }
        // `pr-xp-forecast-nudges`: planner nudges and their deliveries.
        migrator.registerMigration("v67-xp-forecast-nudges") { db in
            try migrateXPForecastNudges(in: db)
        }
        // `pl-grant-item`: an audit row for every operator grant made with
        // `ironroad-server grant-item`. Deliberately no uniqueness on the
        // operation name: repeating a grant adds again (owner direction,
        // 4 Oct 2026), and this table records each one.
        migrator.registerMigration("v68-operator-item-grant") { db in
            try db.execute(sql: """
                CREATE TABLE operator_item_grant (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    quantity INTEGER NOT NULL CHECK (quantity > 0),
                    operation_id TEXT NOT NULL,
                    granted_at DOUBLE NOT NULL
                )
                """)
        }
        migrator.registerMigration("v69-energy-snapshots") { db in
            try db.execute(sql: """
                CREATE TABLE recovery_energy_snapshot (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    snapshot_id TEXT NOT NULL CHECK (length(snapshot_id) = 36 AND snapshot_id = lower(snapshot_id)),
                    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
                    store_instance_id TEXT NOT NULL CHECK (length(CAST(store_instance_id AS BLOB)) BETWEEN 1 AND 256),
                    ledger_revision INTEGER NOT NULL CHECK (ledger_revision >= 0),
                    energy_rules_version INTEGER NOT NULL CHECK (energy_rules_version > 0),
                    balance INTEGER NOT NULL CHECK (balance BETWEEN 0 AND 100),
                    as_of DOUBLE NOT NULL,
                    workout_cursor INTEGER NOT NULL CHECK (workout_cursor >= 0),
                    passive_anchor DOUBLE NOT NULL,
                    received_at DOUBLE NOT NULL,
                    body_sha256 TEXT NOT NULL CHECK (length(body_sha256) = 64),
                    UNIQUE (user_id, snapshot_id),
                    CHECK (passive_anchor <= as_of)
                );
                CREATE INDEX idx_recovery_energy_snapshot_user_as_of
                    ON recovery_energy_snapshot (user_id, as_of DESC, id DESC);
                """)
        }
        migrator.registerMigration("v70-energy-cached-scoring") { db in
            for (name, type) in [
                ("evidence_source", "TEXT"), ("energy_snapshot_row", "INTEGER"),
                ("estimate_debit_high_water", "INTEGER"), ("check_closes_at", "DOUBLE"),
                ("check_confirmed_at", "DOUBLE"), ("scored_status", "TEXT"),
                ("scored_tier", "TEXT"), ("scored_balance", "INTEGER"),
                ("scored_multiplier_numerator", "INTEGER"), ("scored_multiplier_denominator", "INTEGER")
            ] {
                try db.execute(sql: "ALTER TABLE recovery_energy_xp_outcome ADD COLUMN \(name) \(type)")
            }
            try db.execute(sql: """
                CREATE TABLE energy_history_source (
                    user_id TEXT NOT NULL, source_kind TEXT NOT NULL, source_id TEXT NOT NULL,
                    schema_version INTEGER NOT NULL, captured_at DOUBLE NOT NULL, occurred_at DOUBLE NOT NULL,
                    capture_reason TEXT NOT NULL CHECK (capture_reason IN ('initialScore', 'beforeEnergyCheck')),
                    energy_workout_id TEXT, display_json TEXT NOT NULL,
                    PRIMARY KEY (user_id, source_kind, source_id)
                );
                CREATE TABLE energy_history_origin_amount (
                    user_id TEXT NOT NULL, source_kind TEXT NOT NULL, source_id TEXT NOT NULL,
                    skill TEXT NOT NULL, component TEXT NOT NULL,
                    amount DOUBLE NOT NULL CHECK (amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
                    PRIMARY KEY (user_id, source_kind, source_id, skill, component),
                    FOREIGN KEY (user_id, source_kind, source_id)
                        REFERENCES energy_history_source(user_id, source_kind, source_id)
                );
                CREATE TABLE energy_history_adjustment (
                    user_id TEXT NOT NULL, operation_key TEXT NOT NULL,
                    operation_kind TEXT NOT NULL CHECK (operation_kind IN ('energyCheck', 'projection', 'award', 'decay')),
                    occurred_at DOUBLE NOT NULL, projection_run_id INTEGER,
                    source_kind TEXT NOT NULL, source_id TEXT NOT NULL, skill TEXT NOT NULL, component TEXT NOT NULL,
                    amount DOUBLE NOT NULL CHECK (amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
                    after_amount DOUBLE NOT NULL CHECK (after_amount BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308),
                    revision INTEGER NOT NULL CHECK (revision > 0),
                    PRIMARY KEY (user_id, operation_key, source_kind, source_id, skill, component),
                    FOREIGN KEY (user_id, source_kind, source_id)
                        REFERENCES energy_history_source(user_id, source_kind, source_id),
                    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run(user_id, id),
                    CHECK (operation_kind NOT IN ('energyCheck', 'projection') OR projection_run_id IS NOT NULL),
                    CHECK (operation_kind <> 'projection' OR operation_key = 'projection:' || projection_run_id)
                );
                CREATE UNIQUE INDEX idx_energy_history_adjustment_revision
                    ON energy_history_adjustment(user_id, source_kind, source_id, skill, component, revision);
                CREATE INDEX idx_energy_history_adjustment_skill
                    ON energy_history_adjustment(user_id, skill, occurred_at, operation_key);
                """)
        }
        migrator.registerMigration("v71-energy-checks") { db in
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_energy_outcome_user_workout ON recovery_energy_xp_outcome(user_id, workout_id);
                CREATE TABLE recovery_energy_check (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    operation_key TEXT NOT NULL,
                    evidence_sha256 TEXT NOT NULL CHECK (length(evidence_sha256) = 64),
                    final_totals_json TEXT NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('phoneAttestation', 'serverReestimate')),
                    changed INTEGER NOT NULL CHECK (changed IN (0, 1)),
                    from_status TEXT NOT NULL CHECK (from_status IN ('applied', 'neutralUnavailable')),
                    from_tier TEXT CHECK (from_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
                    from_balance INTEGER CHECK (from_balance BETWEEN 0 AND 100),
                    from_multiplier_numerator INTEGER NOT NULL CHECK (from_multiplier_numerator >= 0),
                    from_multiplier_denominator INTEGER NOT NULL CHECK (from_multiplier_denominator > 0),
                    to_tier TEXT NOT NULL CHECK (to_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
                    to_balance INTEGER NOT NULL CHECK (to_balance BETWEEN 0 AND 100),
                    to_multiplier_numerator INTEGER NOT NULL CHECK (to_multiplier_numerator >= 0),
                    to_multiplier_denominator INTEGER NOT NULL CHECK (to_multiplier_denominator > 0),
                    snapshot_row INTEGER,
                    debit_high_water INTEGER NOT NULL CHECK (debit_high_water >= 0),
                    challenge TEXT,
                    store_instance_id TEXT,
                    ledger_revision INTEGER,
                    workout_cursor INTEGER,
                    computed_at DOUBLE,
                    projection_run_id INTEGER,
                    floor_award_id TEXT,
                    checked_at DOUBLE NOT NULL,
                    UNIQUE (user_id, operation_key),
                    UNIQUE (user_id, floor_award_id),
                    UNIQUE (user_id, projection_run_id),
                    FOREIGN KEY (user_id, workout_id)
                        REFERENCES recovery_energy_xp_outcome (user_id, workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT,
                    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run (user_id, id),
                    CHECK (source <> 'phoneAttestation' OR (challenge IS NOT NULL AND store_instance_id IS NOT NULL
                        AND ledger_revision IS NOT NULL AND workout_cursor IS NOT NULL AND computed_at IS NOT NULL)),
                    CHECK (source <> 'serverReestimate' OR snapshot_row IS NOT NULL),
                    CHECK ((changed = 1 AND projection_run_id IS NOT NULL) OR
                           (changed = 0 AND projection_run_id IS NULL AND floor_award_id IS NULL))
                );
                CREATE INDEX idx_recovery_energy_check_workout ON recovery_energy_check (user_id, workout_id, id);
                CREATE TRIGGER energy_check_adjustment_owner BEFORE INSERT ON energy_history_adjustment
                WHEN NEW.operation_kind = 'energyCheck' AND NOT EXISTS (
                    SELECT 1 FROM recovery_energy_check c WHERE c.user_id = NEW.user_id
                      AND c.operation_key = NEW.operation_key AND c.projection_run_id = NEW.projection_run_id AND c.changed = 1
                ) BEGIN SELECT RAISE(ABORT, 'Energy check adjustment has no scoped owner'); END;
                """)
        }
        migrator.registerMigration("v72-workout-calculation-receipts") { db in
            try migrateWorkoutCalculationReceipts(in: db)
        }
        migrator.registerMigration("v73-energy-rules-v2", foreignKeyChecks: .deferred) { db in
            try migrateEnergyRulesV2(in: db)
        }
        // Owner ruling 12 Oct 2026: lifting XP moves to a new per-exercise
        // muscle table and every past workout is rescored under it. One row
        // per applied operation makes the CLI idempotent; `before_json`
        // holds the replaced shares and display copies so the change can be
        // reversed by hand if it ever must be.
        migrator.registerMigration("v74-lifting-reattribution") { db in
            try db.execute(sql: """
                CREATE TABLE lifting_reattribution_operation (
                    user_id TEXT NOT NULL,
                    operation_id TEXT NOT NULL CHECK (length(CAST(operation_id AS BLOB)) BETWEEN 1 AND 128),
                    projection_run_id INTEGER NOT NULL,
                    applied_at DOUBLE NOT NULL,
                    report_json TEXT NOT NULL,
                    before_json TEXT NOT NULL,
                    PRIMARY KEY (user_id, operation_id),
                    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run(user_id, id)
                )
                """)
        }
        // Each gear item's roll for one workout, won or not, keyed by item and
        // carrying the odds in force when it was drawn. Unlike
        // `session_drop_roll` it has no position, so editing the `gear_drop`
        // content table never shifts or re-judges a past workout's weapon.
        migrator.registerMigration("v75-gear-drop-roll") { db in
            try db.execute(sql: """
                CREATE TABLE gear_drop_roll (
                    user_id    TEXT NOT NULL,
                    workout_id TEXT NOT NULL,
                    item_id    TEXT NOT NULL,
                    roll       DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    one_in     DOUBLE NOT NULL CHECK (one_in >= 1),
                    PRIMARY KEY (user_id, workout_id, item_id)
                )
                """)
        }
        migrator.registerMigration("v76-energy-rules-v3", foreignKeyChecks: .deferred) { db in
            try migrateEnergyRulesV3(in: db)
        }
        migrator.registerMigration("v77-item-mixing") { db in
            try db.execute(sql: """
                CREATE TABLE item_mix_operation (
                    user_id TEXT NOT NULL,
                    request_id TEXT NOT NULL,
                    first_item_id TEXT NOT NULL,
                    second_item_id TEXT NOT NULL,
                    response_json TEXT NOT NULL,
                    mixed_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, request_id)
                )
                """)
        }
        migrator.registerMigration("v78-bonus-weekends") { db in
            try migrateBonusWeekends(in: db)
        }
        migrator.registerMigration("v79-random-event-progress") { db in
            try migrateRandomEventProgress(in: db)
        }
        // `nt-push-registration-recovery`: why a registration was switched
        // off, so the device can read it back and register again. Added in
        // place, because every push delivery table references this one. No
        // CHECK, which an added column cannot carry portably
        // (MigrationPortabilityTests): `PushDisabledReason` is the only thing
        // ever written here. Rows switched off before this keep NULL, which
        // means "not recorded".
        migrator.registerMigration("v80-push-disabled-reason") { db in
            try db.execute(sql: """
                ALTER TABLE device_push_registration
                ADD COLUMN disabled_reason TEXT
                """)
        }
        // `qa-session-recovery`: what the server answered when it accepted a
        // fight, so that a phone whose answer was lost can be told again. The
        // plays and fingerprint that recognise the same submission are already
        // on the row (`choices_json` and `fingerprint`, v11). NULL for a fight
        // never submitted, or submitted before this migration. Additive
        // column, no CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v81-fight-submission-result") { db in
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN result_json TEXT")
        }
        migrator.registerMigration("v82-comeback-source") { db in
            try migrateComebackSource(in: db)
        }
        migrator.registerMigration("v83-worn-gear-record") { db in
            try migrateWornGearRecord(in: db)
        }
        // `it-potions`: which session drop table a workout was rolled on, so
        // that new odds never re-judge a stored workout. Everything stored
        // before this was rolled on table 1. Additive column, no CHECK; see
        // `MigrationPortabilityTests`. With it, the drinks players have taken
        // and the workouts that used them (`SQLiteItemDrinkStore`).
        migrator.registerMigration("v84-drop-table-version-and-drinking") { db in
            try db.execute(sql: "ALTER TABLE session_drop_roll ADD COLUMN table_version INTEGER NOT NULL DEFAULT 1")
            try migrateItemDrinking(in: db)
        }
        // `pl-auth`: the players, and the people waiting to be let in
        // (`SQLiteAccountStore`).
        migrator.registerMigration("v86-accounts") { db in
            try migrateAccounts(in: db)
        }
        migrator.registerMigration("v87-activity-chests") { db in
            try migrateActivityChests(in: db)
        }
        // The level each skill held when an activity was graded, and what it was
        // paid by, for the activity's receipt to name. Its XP cannot say: a
        // muscle that is catching up earns what a higher level would. Everything
        // graded before this keeps NULL. Additive column, no CHECK; see
        // `MigrationPortabilityTests`.
        migrator.registerMigration("v88-activity-graded-levels") { db in
            try db.execute(sql: "ALTER TABLE workout_base_award ADD COLUMN graded_levels_json TEXT")
        }
        // `pl-auth`: the sign-ins, and the fingerprints of their keys
        // (`SQLiteSignInStore`).
        migrator.registerMigration("v90-sign-in-keys") { db in
            try migrateSignInKeys(in: db)
        }
        // `pl-account-usage`: what each account makes the server do
        // (`SQLiteUsageStore`).
        migrator.registerMigration("v91-account-usage") { db in
            try migrateAccountUsage(in: db)
        }
        // `sh-watch-first`: the fingerprint of the key each player's Watch makes
        // changes with (`SQLiteWatchKeyStore`).
        migrator.registerMigration("v92-watch-key") { db in
            try migrateWatchKey(in: db)
        }
        // When a mindful sitting began, the minutes of it that earned and the
        // player's own day it counts towards, so that two devices share one
        // daily limit and neither is paid for the other's sitting. Awards from
        // before this, and from an app that does not send them, keep NULL.
        // Additive columns, no CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v93-mindful-sitting") { db in
            try db.execute(sql: "ALTER TABLE derived_award ADD COLUMN started_at DOUBLE")
            try db.execute(sql: "ALTER TABLE derived_award ADD COLUMN credited_minutes DOUBLE")
            try db.execute(sql: "ALTER TABLE derived_award ADD COLUMN local_day TEXT")
        }
        // A visit's reward or farewell is shown once for the player, not once
        // for each device. Additive column, no CHECK; see
        // `MigrationPortabilityTests`.
        migrator.registerMigration("v94-random-event-seen") { db in
            try db.execute(sql: "ALTER TABLE random_event ADD COLUMN seen_at DOUBLE")
        }
        // `in-train-log`: lifting workouts made in Ironroad, as sent, and which
        // of Hevy's are copies of them (`SQLiteLoggedWorkoutStore`).
        migrator.registerMigration("v95-logged-workout") { db in
            try migrateLoggedWorkouts(in: db)
        }
        // `pr-fading-speed`: how fast each player's skills fade, and since when
        // (`SQLiteDecaySpeedStore`).
        migrator.registerMigration("v96-decay-speed") { db in
            try migrateDecaySpeeds(in: db)
        }
        // `in-train-track`: a recorded run's distance every ten seconds
        // (`SQLiteActivityTrackStore`).
        migrator.registerMigration("v97-activity-track") { db in
            try migrateActivityTracks(in: db)
        }
        // `in-train-sources`: when Hevy was switched on and off, and what
        // finished while it was off (`SQLiteWorkoutSourceStore`).
        migrator.registerMigration("v98-workout-sources") { db in
            try migrateWorkoutSources(in: db)
        }
        // `in-train-routines`: routines made or changed in Ironroad
        // (`SQLiteOwnRoutineStore`).
        migrator.registerMigration("v99-train-routine") { db in
            try migrateOwnRoutines(in: db)
        }
        // `in-train-own-exercise`: exercises a player made
        // (`SQLiteOwnExerciseStore`).
        migrator.registerMigration("v100-own-exercise") { db in
            try migrateOwnExercises(in: db)
        }
        // `in-routine-library`: Hevy's routines and folders as Ironroad keeps
        // them (`SQLiteRoutineLibrary.swift`). Nothing is copied here: the first
        // reading of the library does that.
        migrator.registerMigration("v101-routine-library") { db in
            try migrateRoutineLibrary(in: db)
        }
        // `pl-sign-in-every-device`: an iPhone and an iPad signed in side by side
        // (`SQLiteSignInStore`).
        migrator.registerMigration("v102-sign-in-devices") { db in
            try migrateSignInDevices(in: db)
        }
        // `sh-friends`: what each player goes by (`SQLiteFriendStore`).
        migrator.registerMigration("v103-player-name") { db in
            try migratePlayerNames(in: db)
        }
        // `pl-data-deletion`: what a player deleted that their phone could send
        // again (`SQLiteDataLeftOut`).
        migrator.registerMigration("v104-data-left-out") { db in
            try migrateDataLeftOut(in: db)
        }
        // `pl-hevy-per-user`: each player's own Hevy (`SQLiteHevyConnectionStore`).
        migrator.registerMigration("v106-hevy-per-player") { db in
            try migrateHevyConnections(in: db)
        }
        // `wd-move-point-economy`: what has been sold and bought, in Kinetics
        // (`KineticsLedger.swift`).
        migrator.registerMigration("v107-kinetics-ledger") { db in
            try migrateKineticsLedger(in: db)
        }
        // `wd-region-tiers`: the regions beaten bosses have opened, and the
        // region each fight is in (`SQLiteJourneyRegions.swift`).
        migrator.registerMigration("v108-journey-region") { db in
            try migrateJourneyRegions(in: db)
        }
        // `fi-wild-encounters`: the leg a fight is on. A walk stops for a wild
        // encounter short of where it was paid to, so the walk log alone cannot
        // say where a lost fight left the pile. NULL on every fight from before
        // this: `fightPlace` works those out from the log. Additive column, no
        // CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v109-fight-leg") { db in
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN leg INTEGER")
        }
        // `it-charged-items`: Whetstones in use, and each session's roll for
        // one (`SQLiteWhetstoneStore`).
        migrator.registerMigration("v110-whetstone") { db in
            try migrateWhetstones(in: db)
        }
        // `it-random-events-health`: which of the Floating Llama, the Stoker and
        // the Willow each player's phone can judge, and since when
        // (`SQLiteRandomEventStore`). The Roadwarden's own row stays where it is.
        migrator.registerMigration("v111-health-visitors") { db in
            try migrateHealthVisitorCapability(in: db)
        }
        // `qa-session-recovery`: the plan a recorded outing was started from, so
        // that one finished after midnight ticks off none of the next day's.
        // Outings from before this, and from an app that does not say, keep
        // NULL. Additive column, no CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v112-planned-outing") { db in
            try db.execute(sql: "ALTER TABLE activity_record ADD COLUMN plan_id TEXT")
        }
        // `it-achievements`: the ranks reached with achievement points
        // (`SQLiteDiaryStore`). They fill from the ticks at the next reading.
        migrator.registerMigration("v113-achievement-rank") { db in
            try migrateAchievementRanks(in: db)
        }
        // `wd-shortcuts`: what a walk went round (`SQLiteJourneyRegions.swift`).
        migrator.registerMigration("v115-journey-shortcut") { db in
            try migrateJourneyShortcuts(in: db)
        }
        // `it-degradation`: what is left of each piece of gear (`GearWear`).
        migrator.registerMigration("v116-gear-wear") { db in
            try migrateGearWear(in: db)
        }
        // `sh-finish-truth`: the distance or the time set before a recorded
        // outing, so that the Log can say it stopped short. Tracks from before
        // this, from an app that does not say, and with no target keep NULL.
        // Additive columns, no CHECK; see `MigrationPortabilityTests`.
        migrator.registerMigration("v117-outing-target") { db in
            try db.execute(sql: "ALTER TABLE activity_track ADD COLUMN planned_metres DOUBLE")
            try db.execute(sql: "ALTER TABLE activity_track ADD COLUMN planned_seconds DOUBLE")
        }
        // An open fight's plays so far, as a JSON list, and when it is lost if
        // it is still open. A fight opened before this has no such time and is
        // never lost by leaving it.
        migrator.registerMigration("v118-open-fight-plays") { db in
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN open_plays_json TEXT")
            try db.execute(sql: "ALTER TABLE fight ADD COLUMN lost_if_open_at DOUBLE")
        }
        // `nt-ghost-score-shared`: who won the race that a run was, so that every
        // device tells the same score. NULL on a run from before this, and from
        // an app that does not say. Additive column, no CHECK; see
        // `MigrationPortabilityTests`.
        migrator.registerMigration("v119-race-winner") { db in
            try db.execute(sql: "ALTER TABLE activity_track ADD COLUMN won_by TEXT")
        }
        // `wd-route-forks`: which way a walk took (`SQLiteJourneyRegions.swift`).
        migrator.registerMigration("v120-journey-fork") { db in
            try migrateJourneyForks(in: db)
        }
        // `pl-xp-history`: why each skill has the XP it has (`SQLiteXPLogs.swift`).
        migrator.registerMigration("v121-xp-history") { db in
            try migrateXPHistory(in: db)
        }
        // `pr-late-finish-conditioning`: the time set before a recorded outing, which
        // it is paid by (`ActivityScoring.Rules.lateFinishSeconds`). The one on its
        // track comes too late for that. Outings from before this, from an app that
        // does not say, and with no time set keep NULL. Additive column, no CHECK;
        // see `MigrationPortabilityTests`.
        migrator.registerMigration("v122-paid-target") { db in
            try db.execute(sql: "ALTER TABLE activity_record ADD COLUMN planned_seconds DOUBLE")
        }
        migrator.registerMigration("v123-smith-wager") { db in
            try migrateSmithGear(in: db)
            try migrateSmithWagers(in: db)
        }
        migrator.registerMigration("v125-rival-profile") { db in
            try migrateRivalProfile(in: db)
        }
        migrator.registerMigration("v126-row-rival-outcome") { db in
            try SQLiteRowRivalLedger.migrate(in: db)
        }
        migrator.registerMigration("v127-row-rival-return") { db in
            try db.execute(sql: """
                ALTER TABLE row_rival_outcome ADD COLUMN meeting_id TEXT;
                ALTER TABLE row_rival_outcome ADD COLUMN ghost_speed DOUBLE;
                ALTER TABLE row_rival_outcome ADD COLUMN drop_candidate TEXT;
                ALTER TABLE row_rival_outcome ADD COLUMN drop_item TEXT;
                """)
        }
        // The profile and river schema can ship before the separate workout
        // wager draft. Append the draft's stable ID so either database upgrades.
        migrator.registerMigration("v124-rook-wagers") { db in
            try migrateRookWagers(in: db)
        }
        migrator.registerMigration("v128-rook-positive-ev") { db in
            try migratePositiveRookWagers(in: db)
        }
        migrator.registerMigration("v129-rook-keepsakes") { db in
            try migrateRookScorebook(in: db)
        }
        // The periodic retry reads only one player's lifts, oldest first.
        migrator.registerMigration("v130-logged-workout-retry") { db in
            try db.execute(sql: "CREATE INDEX idx_logged_workout_user_end ON logged_workout (user_id, ended_at, workout_id)")
        }
        migrator.registerMigration("v131-rook-larger-stakes") { db in
            try migrateLargerRookWagers(in: db)
        }
        return migrator
    }
}
