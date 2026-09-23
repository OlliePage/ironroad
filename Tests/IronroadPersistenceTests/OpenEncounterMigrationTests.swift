import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// `v45-open-encounters` (decision 10): a fight is an encounter that stays
/// open until resolved, one at a time. Before this rule the phone opened a
/// fight every time a den's card appeared and left it open on Walk On, so a
/// database can hold many unsubmitted rows per user. None of those was a
/// committed attempt, so each is closed as abandoned: no submission, no
/// outcome, no pile, so never a death and never a compendium count.
@Suite("Open encounter migration (v45)")
struct OpenEncounterMigrationTests {

    private struct FightRowSnapshot: Equatable {
        let id: Int64
        let submittedAt: Double?
        let outcome: String?
        let abandonedAt: Double?
        let abandonedReason: String?
    }

    @Test("Every pre-rule open row is abandoned without a submission, an outcome or a pile")
    func preRuleRowsAreAbandonedWithoutPenalty() throws {
        let queue = try v43DatabaseWithLeftoverFights()
        try IronroadDatabase.migrator.migrate(queue)
        let (rows, piles, stillOpen) = try queue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, submitted_at, outcome, abandoned_at, abandoned_reason
                FROM fight ORDER BY id
                """).map { row in
                FightRowSnapshot(
                    id: row["id"], submittedAt: row["submitted_at"], outcome: row["outcome"],
                    abandonedAt: row["abandoned_at"], abandonedReason: row["abandoned_reason"]
                )
            }
            let piles = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM pile_item") ?? -1
            let stillOpen = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM fight WHERE submitted_at IS NULL AND abandoned_at IS NULL
                """) ?? -1
            return (rows, piles, stillOpen)
        }
        #expect(rows.count == 5)
        for row in rows where row.id == 3 {
            #expect(row == FightRowSnapshot(id: 3, submittedAt: 1_788_270_100, outcome: "won",
                                            abandonedAt: nil, abandonedReason: nil),
                    "the submitted fight keeps its result and is not abandoned")
        }
        for row in rows where row.id != 3 {
            #expect(row.submittedAt == nil, "abandoning never submits")
            #expect(row.outcome == nil, "abandoning never writes an outcome, so never a death")
            #expect(row.abandonedAt != nil)
            #expect(row.abandonedReason == "pre_encounter_rule")
        }
        #expect(piles == 0)
        #expect(stillOpen == 0)
    }

    @Test("The database holds at most one open encounter per user")
    func oneOpenEncounterPerUser() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try insertOpenFight(user: "owner", species: "moor_bandit", in: db)
            #expect(throws: (any Error).self) {
                try insertOpenFight(user: "owner", species: "reeve", in: db)
            }
            try insertOpenFight(user: "someone_else", species: "reeve", in: db)
            // Abandoning the open row frees the slot.
            try db.execute(sql: """
                UPDATE fight SET abandoned_at = 1788270500, abandoned_reason = 'rules_retired'
                WHERE user_id = 'owner'
                """)
            try insertOpenFight(user: "owner", species: "reeve", in: db)
        }
    }

    /// A v43 database (the last migration on master before this one) holding
    /// what the pre-rule phone left behind: four open rows for the owner
    /// around one submitted win, and another user's open row.
    private func v43DatabaseWithLeftoverFights() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v43-repeat-equipment-drops")
        try queue.write { db in
            try insertOpenFight(user: "owner", species: "reeve", in: db)
            try insertOpenFight(user: "owner", species: "reeve", in: db)
            try insertOpenFight(user: "owner", species: "moor_bandit", in: db)
            try db.execute(sql: """
                UPDATE fight SET submitted_at = 1788270100, choices_json = '[]', outcome = 'won',
                    fingerprint = '0123456789abcdef' WHERE id = 3
                """)
            try insertOpenFight(user: "owner", species: "reeve", in: db)
            try insertOpenFight(user: "someone_else", species: "reeve", in: db)
        }
        return queue
    }

    private func insertOpenFight(user: String, species: String, in db: Database) throws {
        try db.execute(sql: """
            INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
            VALUES (?, ?, '000000000000002a', 2, '{}', 1788270000)
            """, arguments: [user, species])
    }
}
