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
        "v33-workout-xp-policy",
        "v35-workout-import-recovery"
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
}
