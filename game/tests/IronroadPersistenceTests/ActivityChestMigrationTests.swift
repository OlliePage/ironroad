import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// `v87-activity-chests` pays what already recorded activities won. Their rolls
/// were stored when each settled, but no chest was ever written for them.
@Suite("Chests for activities already recorded (v87)")
struct ActivityChestMigrationTests {
    private struct Chest: Equatable, CustomStringConvertible {
        let item: String, quantity: Int, roll: Double, chance: Double, opened: Bool
        var description: String { "\(item) ×\(quantity) \(roll)<\(chance)\(opened ? " opened" : "")" }
    }

    private static let nothing = [0.99, 0.99, 0.99, 0.99, 0.99, 0.99, 0.99, 0.99, 0.99]
    /// Wins the fragment at 1 in 2, and the lesser lamp at 1 in 5.
    private static let fragmentAndLamp = [0.49, 0.99, 0.99, 0.19, 0.99, 0.99, 0.99, 0, 0.99]

    /// One entry of the Log as v82 holds it: an activity settled at `base`, or
    /// an ordinary workout when `base` is nil.
    private func seed(_ id: String, base: Double?, rolls: [Double], gear: [(item: String, roll: Double, oneIn: Double)] = [],
                      deleted: Bool = false, user: String = "owner", in db: Database) throws {
        try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', 500)", arguments: [user, id])
        try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at, deleted_at) VALUES (?, ?, 'Run', 500, ?)",
                       arguments: [user, id, deleted ? 900.0 : nil])
        for (index, roll) in rolls.enumerated() {
            try db.execute(sql: "INSERT INTO session_drop_roll (user_id, workout_id, entry_index, roll) VALUES (?, ?, ?, ?)",
                           arguments: [user, id, index, roll])
        }
        for (item, roll, oneIn) in gear {
            try db.execute(sql: "INSERT INTO gear_drop_roll (user_id, workout_id, item_id, roll, one_in) VALUES (?, ?, ?, ?, ?)",
                           arguments: [user, id, item, roll, oneIn])
        }
        guard let base else { return }
        try db.execute(sql: """
            INSERT INTO activity (user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version, revision,
                scored_record_id, method, explanation, founding_base_xp)
            VALUES (?, ?, 'running', 500, 6, 6, 1, 'record', 'performanceDistance', 'scoredFromDistance', ?)
            """, arguments: [user, id, base])
        try db.execute(sql: """
            INSERT INTO activity_settlement (user_id, activity_id, cause, seed_key, loot_base_xp, settled_at)
            VALUES (?, ?, 'deadline', 'record', ?, 600)
            """, arguments: [user, id, base])
    }

    private func reward(_ item: String, quantity: Int, opened: Bool, of id: String, in db: Database) throws {
        try db.execute(sql: """
            INSERT INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
            VALUES ('owner', ?, ?, ?, 0, 1, 500, ?)
            """, arguments: [id, item, quantity, opened ? 700.0 : nil])
    }

    private func chests(_ queue: DatabaseQueue) throws -> [String: [Chest]] {
        try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM session_drop ORDER BY user_id, workout_id, item_id").reduce(into: [:]) { result, row in
                #expect(row["occurred_at"] as Double == 500)
                result["\(row["user_id"] as String)/\(row["workout_id"] as String)", default: []].append(
                    Chest(item: row["item_id"], quantity: row["quantity"], roll: row["roll"], chance: row["chance"],
                          opened: (row["opened_at"] as Double?) != nil))
            }
        }
    }

    @Test("Each one gets what its stored rolls won, at the odds of the day")
    func paysWhatWasRolled() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v82-comeback-source")
        try queue.write { db in
            // Full size: every entry at its best odds, each roll just inside or on the line.
            try seed("activity-full", base: 7_200, rolls: [0.49, 0.10, 0.0999, 0.20, 0.0799, 0.03, 0.0049, 0.34, 0.99], in: db)
            // A fifth of full size: 0.1 for a fragment, 0.04 for the lesser lamp.
            try seed("activity-small", base: 250, rolls: [0.099, 0.99, 0.99, 0.04, 0.99, 0.99, 0.99, 0.99, 0.99], in: db)
            // Half size: a weapon at 1 in 150 becomes 1 in 300.
            try seed("activity-weapon", base: 625, rolls: Self.nothing,
                     gear: [("stack_pin_dirk", 0.0033, 150), ("plate_flail", 0.0034, 150)], in: db)
            try seed("activity-nothing", base: 7_200, rolls: Self.nothing, in: db)
            try seed("activity-theirs", base: 7_200, rolls: Self.fragmentAndLamp, user: "user-b", in: db)
        }
        #expect(try chests(queue).isEmpty)
        try IronroadDatabase.migrator.migrate(queue)
        let paid = try chests(queue)
        #expect(paid == [
            "owner/activity-full": [
                Chest(item: "bonus_xp_potion", quantity: 1, roll: 0.0999, chance: 0.10, opened: false),
                Chest(item: "fragment_ash_icons", quantity: 1, roll: 0.49, chance: 0.50, opened: false),
                Chest(item: "lamp_radiant", quantity: 1, roll: 0.0049, chance: 0.005, opened: false),
                Chest(item: "lamp_standard", quantity: 1, roll: 0.0799, chance: 0.08, opened: false)
            ],
            "owner/activity-small": [Chest(item: "fragment_moor_palette", quantity: 1, roll: 0.099, chance: 0.1, opened: false)],
            "owner/activity-weapon": [Chest(item: "stack_pin_dirk", quantity: 1, roll: 0.0033, chance: 0.5 / 150, opened: false)],
            "user-b/activity-theirs": [
                Chest(item: "fragment_iron_frame", quantity: 1, roll: 0.49, chance: 0.50, opened: false),
                Chest(item: "lamp_lesser", quantity: 1, roll: 0.19, chance: 0.20, opened: false)
            ]
        ])
        #expect(try queue.read { try Row.fetchAll($0, sql: "PRAGMA foreign_key_check") }.isEmpty)
    }

    @Test("A clue reward already in the chest stays, and one already opened closes the matter")
    func clueRewardsStand() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v82-comeback-source")
        try queue.write { db in
            try seed("activity-clue", base: 7_200, rolls: Self.fragmentAndLamp, in: db)
            try reward("fragment_iron_frame", quantity: 2, opened: false, of: "activity-clue", in: db)
            try reward("lamp_greater", quantity: 1, opened: false, of: "activity-clue", in: db)
            try seed("activity-opened", base: 7_200, rolls: Self.fragmentAndLamp, in: db)
            try reward("lamp_greater", quantity: 1, opened: true, of: "activity-opened", in: db)
        }
        try IronroadDatabase.migrator.migrate(queue)
        #expect(try chests(queue) == [
            "owner/activity-clue": [
                Chest(item: "fragment_iron_frame", quantity: 3, roll: 0.49, chance: 0.50, opened: false),
                Chest(item: "lamp_greater", quantity: 1, roll: 0, chance: 1, opened: false),
                Chest(item: "lamp_lesser", quantity: 1, roll: 0.19, chance: 0.20, opened: false)
            ],
            "owner/activity-opened": [Chest(item: "lamp_greater", quantity: 1, roll: 0, chance: 1, opened: true)]
        ])
    }

    @Test("A deleted activity, backpay and ordinary workouts are left alone")
    func paysNobodyElse() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v82-comeback-source")
        try queue.write { db in
            try seed("activity-deleted", base: 7_200, rolls: Self.fragmentAndLamp, deleted: true, in: db)
            try seed("activity-backpay", base: 7_200, rolls: [], in: db)
            try seed("workout", base: nil, rolls: Self.fragmentAndLamp, in: db)
            // Paid as the control: the same rolls do win something.
            try seed("activity-kept", base: 7_200, rolls: Self.fragmentAndLamp, in: db)
        }
        try IronroadDatabase.migrator.migrate(queue)
        #expect(try chests(queue).keys.sorted() == ["owner/activity-kept"])
    }
}
