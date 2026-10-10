import Foundation
import GRDB
import IronroadCore

/// `v73-energy-rules-v2` (`tf-energy-balance-tuning`, 10 Oct 2026).
///
/// Adds the append-only `recovery_energy_rules_epoch` history the server
/// publishes to phones, the debit's effort audit columns, and widens four
/// CHECK constraints that pinned Energy to 0...100: a v2 debit may cost up to
/// 150, and balances (snapshots, outcomes and checks) may fall to -25.
///
/// SQLite cannot widen a CHECK in place, so each table follows
/// `migrateSealedRewardOutcomes`: create the replacement under its own name
/// from the stored definition with only the named clause changed, copy every
/// row with its rowid, drop the old table, rename the new one (never the old;
/// production's `legacy_alter_table=0` would otherwise rewrite children's
/// foreign keys), and recreate verbatim every index and trigger. Triggers that
/// mention these tables are dropped first because the rename re-parses the
/// schema. Each table's AUTOINCREMENT high-water is carried across, so the
/// phone's debit cursor can never see a reused sequence. Registered with
/// deferred foreign-key checks.
func migrateEnergyRulesV2(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE recovery_energy_rules_epoch (
            effective_from DOUBLE PRIMARY KEY NOT NULL,
            schema_version INTEGER NOT NULL CHECK (schema_version > 0),
            recorded_at DOUBLE NOT NULL
        )
        """)
    try db.execute(sql: "ALTER TABLE recovery_energy_workout_debit ADD COLUMN effort_xp DOUBLE")
    try db.execute(sql: "ALTER TABLE recovery_energy_workout_debit ADD COLUMN effort_reference_xp DOUBLE")

    let floor = RecoveryEnergyRules.supportedBalanceRange.lowerBound
    let ceiling = RecoveryEnergyRules.supportedBalanceRange.upperBound
    let maximumCost = RecoveryEnergyRules.supportedMaximumWorkoutCost
    let widenings: [(table: String, replacements: [(String, String)])] = [
        ("recovery_energy_workout_debit", [
            ("cost BETWEEN 0 AND 100", "cost BETWEEN 0 AND \(maximumCost)")
        ]),
        ("recovery_energy_xp_outcome", [
            ("pre_workout_balance BETWEEN 0 AND 100", "pre_workout_balance BETWEEN \(floor) AND \(ceiling)")
        ]),
        ("recovery_energy_snapshot", [
            ("balance BETWEEN 0 AND 100", "balance BETWEEN \(floor) AND \(ceiling)")
        ]),
        ("recovery_energy_check", [
            ("from_balance BETWEEN 0 AND 100", "from_balance BETWEEN \(floor) AND \(ceiling)"),
            ("to_balance BETWEEN 0 AND 100", "to_balance BETWEEN \(floor) AND \(ceiling)")
        ])
    ]
    let tables = widenings.map(\.table)

    let triggers = try Row.fetchAll(db, sql: """
        SELECT name, sql FROM sqlite_master WHERE type = 'trigger' AND sql IS NOT NULL
        """).filter { row in
        let sql: String = row["sql"]
        return tables.contains { sql.contains($0) }
    }
    for trigger in triggers {
        try db.execute(sql: "DROP TRIGGER \(quoted(trigger["name"]))")
    }

    for widening in widenings {
        try rebuild(table: widening.table, replacing: widening.replacements, in: db)
    }

    for trigger in triggers {
        try db.execute(sql: trigger["sql"] as String)
    }
}

private func rebuild(table: String, replacing replacements: [(String, String)], in db: Database) throws {
    guard var definition = try String.fetchOne(db, sql: """
        SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?
        """, arguments: [table]) else {
        throw DatabaseError(message: "v73: missing table \(table)")
    }
    for (old, new) in replacements {
        guard definition.components(separatedBy: old).count == 2 else {
            throw DatabaseError(message: "v73: expected exactly one '\(old)' in \(table)")
        }
        definition = definition.replacingOccurrences(of: old, with: new)
    }
    guard let body = definition.firstIndex(of: "(") else {
        throw DatabaseError(message: "v73: unreadable definition of \(table)")
    }
    let replacement = "\(table)_v73"
    definition = "CREATE TABLE \(replacement) " + definition[body...]

    let indexes = try String.fetchAll(db, sql: """
        SELECT sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ? AND sql IS NOT NULL
        """, arguments: [table])
    let columns = try db.columns(in: table)
    let primaryKey = try db.primaryKey(table)
    let hasRowIDAlias = primaryKey.rowIDColumn != nil
    let columnList = columns.map { quoted($0.name) }.joined(separator: ", ")
    let copyList = hasRowIDAlias ? columnList : "rowid, " + columnList
    let sequence = try Int64.fetchOne(db, sql: "SELECT seq FROM sqlite_sequence WHERE name = ?",
                                      arguments: [table])

    try db.execute(sql: definition)
    try db.execute(sql: "INSERT INTO \(replacement) (\(copyList)) SELECT \(copyList) FROM \(table)")
    try db.execute(sql: "DROP TABLE \(table)")
    try db.execute(sql: "ALTER TABLE \(replacement) RENAME TO \(table)")
    for index in indexes {
        try db.execute(sql: index)
    }
    if let sequence {
        try db.execute(sql: "DELETE FROM sqlite_sequence WHERE name IN (?, ?)", arguments: [table, replacement])
        try db.execute(sql: """
            INSERT INTO sqlite_sequence (name, seq)
            VALUES (?, MAX(?, (SELECT COALESCE(MAX(rowid), 0) FROM \(table))))
            """, arguments: [table, sequence])
    }
}

private func quoted(_ identifier: String) -> String {
    "\"" + identifier.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}
