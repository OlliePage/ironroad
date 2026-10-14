import Foundation
import GRDB

/// `v76-energy-rules-v3` (`tf-energy-assumed-sleep`, 14 Oct 2026).
///
/// Rules v2 is withdrawn, and the two workouts it priced are re-priced at the
/// v1 duration cost. Debits are append-only and phones read them by cursor
/// with strict decoders, so a re-price is a separate append-only row: one
/// revision per workout, keyed by the debit it replaces, served on its own
/// feed. Every server replay reads the revised cost where one exists.
///
/// Snapshots gain the v3 phone's sleep source and time zone (a standard night
/// is credited at local 07:00 while Sleep recovery is off) and the revision
/// cursor the phone had applied, so a reading that still holds an old price is
/// never used as a starting balance. All three are NULL for older phones.
///
/// A workout's calculation receipt records how many standard nights its
/// Energy estimate added (NULL when there was no estimate), so a v3 receipt's
/// frozen inputs still rebuild its balance.
///
/// `recovery_energy_check.source` gains `rulesRevision`, the correction the
/// operator's re-price applies. Like a server re-estimate it must name the
/// snapshot it started from. SQLite cannot change a CHECK in place, so the
/// table is rebuilt exactly as v73 rebuilt it.
func migrateEnergyRulesV3(in db: Database) throws {
    // Literal on purpose: a migration's SQL must never follow later constants.
    try db.execute(sql: """
        CREATE TABLE recovery_energy_debit_revision (
            sequence INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL UNIQUE
                REFERENCES recovery_energy_workout_debit(workout_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            revised_cost INTEGER NOT NULL CHECK (revised_cost BETWEEN 0 AND 150),
            formula_version INTEGER NOT NULL CHECK (formula_version > 0),
            reason TEXT NOT NULL CHECK (length(CAST(reason AS BLOB)) BETWEEN 1 AND 256),
            operation_key TEXT NOT NULL CHECK (length(CAST(operation_key AS BLOB)) BETWEEN 1 AND 160),
            recorded_at DOUBLE NOT NULL
        );
        CREATE INDEX idx_recovery_energy_debit_revision_user
            ON recovery_energy_debit_revision (user_id, sequence);
        ALTER TABLE recovery_energy_snapshot ADD COLUMN sleep_source TEXT
            CHECK (sleep_source IN ('measured', 'assumed'));
        ALTER TABLE recovery_energy_snapshot ADD COLUMN time_zone_identifier TEXT
            CHECK (length(CAST(time_zone_identifier AS BLOB)) BETWEEN 1 AND 64);
        ALTER TABLE recovery_energy_snapshot ADD COLUMN cost_revision_cursor INTEGER
            CHECK (cost_revision_cursor >= 0);
        ALTER TABLE workout_calculation_receipt ADD COLUMN assumed_night_count INTEGER
            CHECK (assumed_night_count >= 0);
        """)

    let table = "recovery_energy_check"
    let triggers = try Row.fetchAll(db, sql: """
        SELECT name, sql FROM sqlite_master WHERE type = 'trigger' AND sql IS NOT NULL
        """).filter { ($0["sql"] as String).contains(table) }
    for trigger in triggers {
        try db.execute(sql: "DROP TRIGGER \(quotedEnergyIdentifier(trigger["name"]))")
    }
    try rebuildEnergyTable(table, replacing: [
        ("CHECK (source IN ('phoneAttestation', 'serverReestimate'))",
         "CHECK (source IN ('phoneAttestation', 'serverReestimate', 'rulesRevision'))"),
        ("CHECK (source <> 'serverReestimate' OR snapshot_row IS NOT NULL)",
         "CHECK (source = 'phoneAttestation' OR snapshot_row IS NOT NULL)")
    ], migration: "v76", in: db)
    for trigger in triggers {
        try db.execute(sql: trigger["sql"] as String)
    }
}
