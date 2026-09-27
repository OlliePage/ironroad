import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// Pins the migration ledger the deploy gates read.
///
/// `scripts/rehearse-sqlite-migrations.sh` and
/// `docs/operations/production-runbook.md` both name the migration ledger.
/// Both drifted: the script's hard-coded expectation stopped at
/// `v8-equipment-drops` while the database went on to register eleven
/// migrations, so every rehearsal failed and the runbook sent an operator to
/// a migration name (`v9-workout-outcomes-and-push`) that no longer existed.
///
/// This is the one test that pins the ledger's exact identifiers and order
/// against `IronroadDatabase.registeredMigrationIdentifiers` — the single
/// place both the script and this test now read from — so the next migration
/// that is added but not accounted for fails here first, in a few seconds,
/// rather than as a failing rehearsal or a stale runbook nobody notices.
@Suite("Migration ledger")
struct MigrationLedgerTests {

    /// The exact, ordered ledger this branch expects. Deliberately literal
    /// here — pinning the list is the whole point of this test — but nowhere
    /// else: the script and the runbook both read
    /// `IronroadDatabase.registeredMigrationIdentifiers` instead of repeating
    /// this list.
    static let expectedIdentifiers = [
        "v1",
        "v2-workout-history",
        "v3-skill-ledger-index",
        "v4-recovery-energy-workout-debits",
        "v5-recovery-energy-xp",
        "v6-recovery-energy-xp-deadline",
        "v7-recovery-energy-xp-evidence-version",
        "v8-equipment-drops",
        "v9-user-scoping",
        "v10-workout-outcomes-and-push",
        "v11-fights",
        "v12-skill-decay",
        "v13-journey-spend-log",
        "v14-muscle-memory",
        "v15-derived-awards",
        "v16-skill-pets",
        "v17-session-drop",
        "v18-shop-transaction",
        "v19-workout-reconciliation",
        "v20-journey-node-event",
        "v21-clue-scroll",
        "v22-journey-gather",
        "v23-scoring-version",
        "v33-workout-xp-policy",
        "v29-scroll-rules",
        "v34-scoring-replay-inputs",
        "v24-correction-event",
        "v25-body-mass",
        "v35-workout-import-recovery",
        "v36-per-skill-level-up-notifications",
        "v37-kinetics-forge",
        "v38-fitness-level-notices",
        "v39-random-events",
        "v40-decay-pause",
        "v41-decay-digest",
        "v42-health-outcome-source",
        "v43-repeat-equipment-drops",
        "v45-open-encounters",
        "v48-lamp-spend",
        "v49-visitor-arrival-push",
        "v50-equipment-pilot-discovery",
        "v51-device-time-zone",
        "v52-muscle-memory-bonus-award",
        "v54-coins-retired",
        "v55-outcome-sealed-reward",
        "v56-quiet-hours-silent-push",
        "v57-lift-history",
        "v58-lift-history-rescan",
        "v59-activity-awards",
        "v60-activity-revision-and-settlement",
        "v61-activity-energy"
    ]

    @Test("The registered ledger is exactly the expected identifiers, in order")
    func registeredLedgerMatchesExpected() throws {
        #expect(
            IronroadDatabase.registeredMigrationIdentifiers == Self.expectedIdentifiers
        )
    }

    @Test("A database migrated to head reports the same ledger from grdb_migrations")
    func appliedLedgerMatchesExpected() throws {
        let database = try IronroadDatabase.inMemory()
        let applied = try database.writer.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid"
            )
        }
        #expect(applied == Self.expectedIdentifiers)
    }

    @Test("A deployed v33 schema upgrades through the previously reserved S1 migrations")
    func deployedPolicySchemaUpgradesThroughReservedVersions() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v22-journey-gather")
        // This is the actual W1 schema change, applied before v23 existed in
        // the deployed binary. Its migration record follows real DDL.
        var deployed = DatabaseMigrator()
        deployed.registerMigration("v33-workout-xp-policy") { db in
            try db.execute(sql: "ALTER TABLE recovery_energy_xp_outcome ADD COLUMN finalization_policy TEXT NOT NULL DEFAULT 'energyEvidence'")
        }
        try deployed.migrate(queue)
        let before = try queue.read { db in try db.columns(in: "workout_log").map(\.name) }
        #expect(!before.contains("scoring_version"))
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            let applied = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
            #expect(Set(applied) == Set(Self.expectedIdentifiers))
            #expect(try db.columns(in: "workout_log").contains { $0.name == "scoring_version" })
            #expect(try db.columns(in: "recovery_energy_xp_outcome").filter { $0.name == "finalization_policy" }.count == 1)
            #expect(try db.tableExists("workout_scoring_input"))
            #expect(try db.tableExists("body_mass_reading"))
            #expect(try String.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }
}
