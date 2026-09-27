import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

/// `v43-repeat-equipment-drops` widens `equipment_drop`'s primary key from
/// `(user_id, item_id)` to `(user_id, source_workout_id, item_id)` so the
/// same item can drop more than once, and adds a nullable `discarded_at` so a
/// dropped copy keeps its find record instead of being deleted. See
/// `docs/superpowers/specs/2026-09-22-repeat-equipment-drops-design.md`.
@Suite("Repeat equipment drops migration (v43)")
struct RepeatEquipmentMigrationTests {

    @Test("An existing equipped Barbell survives the migration unchanged")
    func keepsExistingRow() throws {
        let queue = try v42DatabaseWithEquippedBarbell()
        try IronroadDatabase.migrator.migrate(queue)
        let state = try queue.read { try readEquipmentState(from: $0, includePending: false, for: .owner) }
        #expect(state.items.map(\.copyID) == ["ironbound_barbell@w-old"])
        #expect(state.items.first?.isEquipped == true)
    }

    @Test("A second Barbell from another workout can now be stored")
    func secondCopyAllowed() throws {
        let queue = try v42DatabaseWithEquippedBarbell()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try insertTerminalWorkout("w-new", in: db)
            try writeEquipmentDrop(WorkoutEquipmentDrop(itemID: .ironboundBarbell, slot: .weapon, baseWorkoutXP: 1_250,
                roll: 0.01, chance: 0.25, acquiredAt: Date(timeIntervalSince1970: 200)), workoutID: "w-new", to: db, for: .owner)
        }
        let state = try queue.read { try readEquipmentState(from: $0, includePending: false, for: .owner) }
        #expect(Set(state.items.map(\.copyID)) == ["ironbound_barbell@w-old", "ironbound_barbell@w-new"])
    }

    @Test("A discarded copy is hidden from the bag but its record stays")
    func discardedHidden() throws {
        let queue = try v42DatabaseWithEquippedBarbell()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try db.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL, discarded_at = 300 WHERE source_workout_id = 'w-old'")
        }
        let (state, rows) = try queue.read { db in
            (try readEquipmentState(from: db, includePending: false, for: .owner),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? 0)
        }
        #expect(state.items.isEmpty)
        #expect(rows == 1)
    }

    @Test("A worn copy cannot also be marked discarded")
    func wornCannotBeDiscarded() throws {
        let queue = try v42DatabaseWithEquippedBarbell()
        try IronroadDatabase.migrator.migrate(queue)
        #expect(throws: (any Error).self) {
            try queue.write { try $0.execute(sql: "UPDATE equipment_drop SET discarded_at = 300 WHERE source_workout_id = 'w-old'") }
        }
    }

    /// A v42 database (the last migration before this one) holding one
    /// terminal workout, `w-old`, with an equipped Barbell won from it —
    /// written against the pre-v43 schema, where the primary key is still
    /// `(user_id, item_id)`.
    private func v42DatabaseWithEquippedBarbell() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v42-health-outcome-source")
        try queue.write { db in
            try insertTerminalWorkout("w-old", in: db)
            try db.execute(sql: """
                INSERT INTO equipment_drop
                    (user_id, item_id, slot, source_workout_id, base_workout_xp,
                     roll, chance, acquired_at, equipped_at)
                VALUES ('owner', 'ironbound_barbell', 'weapon', 'w-old', 1250, 0.01, 0.25, 100, 150)
                """)
        }
        return queue
    }

    /// A terminal Hevy workout: a `workout_log` row, an `xp_award` row, and a
    /// recovery-energy XP outcome finalized to `neutralUnavailable`, following
    /// `OutcomeSourceMigrationTests.v41Database()`'s pattern. Terminal status
    /// is what makes a workout's equipment drop visible in the bag.
    /// `.immediateNeutral` finalizes without waiting on the pending-XP
    /// deadline, so a single call reliably lands in the terminal state.
    private func insertTerminalWorkout(_ workoutID: String, in db: Database) throws {
        try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, 'owner')", arguments: [workoutID])
        try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Old workout', 0, 100, 'owner')", arguments: [workoutID])
        try writeRecoveryEnergyWorkoutDebit(
            .init(workoutID: workoutID, startedAt: Date(timeIntervalSince1970: 0),
                  occurredAt: Date(timeIntervalSince1970: 100), title: "Old workout", cost: 20, formulaVersion: 1),
            pendingXPDeadlineAt: Date(timeIntervalSince1970: 1_000), finalizationPolicy: .immediateNeutral, to: db, for: .owner)
        let finalized = try finalizeNeutralUnavailable(workoutID: workoutID, finalizedAt: Date(timeIntervalSince1970: 200), for: .owner, in: db)
        precondition(finalized, "test setup: expected \(workoutID) to finalize as terminal")
    }
}
