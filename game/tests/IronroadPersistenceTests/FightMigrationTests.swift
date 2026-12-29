import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("Fight migration")
struct FightMigrationTests {

    @Test("v11 creates the four fight tables")
    func tablesExist() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            for table in ["fight", "bag_item", "fight_drop", "pile_item"] {
                let exists = try db.tableExists(table)
                #expect(exists, Comment(rawValue: table))
            }
        }
    }

    @Test("A fight row is either open or fully submitted, never half")
    func fightRowShape() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('owner', 'anvil', '000000000000002a', 1, '{}', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    UPDATE fight SET submitted_at = 1788270100, outcome = 'won' WHERE id = 1
                    """)
            }
            try db.execute(sql: """
                UPDATE fight SET submitted_at = 1788270100, choices_json = '[]', outcome = 'won',
                    fingerprint = '0123456789abcdef' WHERE id = 1
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                    VALUES ('owner', 'anvil', 'short', 1, '{}', 1788270000)
                    """)
            }
        }
    }

    @Test("One worn item per slot per user")
    func wornSlotIsUnique() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('owner', 'iron_maul', 1, 'weapon', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES ('owner', 'ash_spear', 1, 'weapon', 1788270000)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('owner', 'ash_spear', 1, NULL, 1788270000)
                """)
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES ('someone_else', 'quarry_blade', 1, 'weapon', 1788270000)
                """)
        }
    }

    @Test("Drops and piles reference a fight and refuse zero quantities")
    func dropsReferenceFights() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES (99, 'owner', 'coins', 1)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('owner', 'anvil', '000000000000002a', 1, '{}', 1788270000)
                """)
            #expect(throws: (any Error).self) {
                try db.execute(sql: """
                    INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                    VALUES ('owner', 1, 'coins', 0, 1788270000)
                    """)
            }
            try db.execute(sql: """
                INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                VALUES ('owner', 1, 'coins', 3, 1788270000)
                """)
        }
    }

    @Test("v81 gives a fight somewhere to keep its result, and leaves every earlier fight as it was, with none")
    func submissionResult() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v79-random-event-progress")
        // One submitted, one abandoned and one still open.
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at,
                    submitted_at, choices_json, outcome, fingerprint, abandoned_at, abandoned_reason)
                VALUES
                    ('owner', 'reeve', '000000000000002a', 5, '{}', 1788270000,
                        1788270100, '[]', 'won', '0123456789abcdef', NULL, NULL),
                    ('owner', 'reeve', '000000000000002b', 5, '{}', 1788270200,
                        NULL, NULL, NULL, NULL, 1788270300, 'rules_retired'),
                    ('owner', 'anvil', '000000000000002c', 5, '{}', 1788270400,
                        NULL, NULL, NULL, NULL, NULL, NULL)
                """)
        }
        let before = try queue.read {
            try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT *, NULL AS result_json FROM fight ORDER BY id")
        }
        #expect(before.count == 3)

        try IronroadDatabase.migrator.migrate(queue, upTo: "v81-fight-submission-result")

        let after = try queue.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM fight ORDER BY id") }
        #expect(after == before)
    }

    @Test("v118 gives an open fight somewhere to keep its plays, and gives no earlier fight a day it is lost")
    func openPlays() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v109-fight-leg")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
                VALUES ('owner', 'anvil', '000000000000002c', 5, '{}', 1788270400)
                """)
        }
        let before = try queue.read {
            try SQLiteTestRowSnapshot.fetchAll(
                $0, sql: "SELECT *, NULL AS open_plays_json, NULL AS lost_if_open_at FROM fight ORDER BY id")
        }
        #expect(before.count == 1)

        try IronroadDatabase.migrator.migrate(queue, upTo: "v118-open-fight-plays")

        let after = try queue.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM fight ORDER BY id") }
        #expect(after == before)
    }
}
