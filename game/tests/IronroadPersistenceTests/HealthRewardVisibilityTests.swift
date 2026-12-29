import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Health session reward visibility")
struct HealthRewardVisibilityTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    @Test("An item won by a Health session is owned, listed and can be equipped")
    func healthEquipmentIsVisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
            try writeEquipmentDrop(WorkoutEquipmentDrop(itemID: .ironboundBarbell, slot: .weapon, baseWorkoutXP: 1_250,
                roll: 0, chance: EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 1_250), acquiredAt: at),
                workoutID: award, to: db, for: .owner)
        }
        let owned = try await database.writer.read { db in
            (try readEquipmentState(from: db, includePending: false, for: .owner).ownedItemIDs,
             try readEquipmentState(from: db, includePending: true, for: .owner).ownedItemIDs)
        }
        #expect(owned.0 == [.ironboundBarbell] && owned.1 == [.ironboundBarbell])
        let result = try await SQLiteEquipmentStore(database: database)
            .update(slot: .weapon, itemID: .ironboundBarbell, copyID: nil, at: occurredAt.addingTimeInterval(60), for: .owner)
        guard case .updated(let state) = result else { Issue.record("Expected .updated, got \(result)"); return }
        #expect(state.equippedItemIDs == [.ironboundBarbell])
    }

    @Test("Replay materialises a rolled Health session's drops from its stored rolls")
    func rolledSessionReplays() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
            try writeSessionDropRolls(Array(repeating: 0, count: 9), workoutID: award, to: db, for: .owner)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .replay(fromDate: nil, reason: .devReplay, now: occurredAt.addingTimeInterval(60), for: .owner)
        let rows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT item_id, quantity FROM session_drop WHERE workout_id = ? ORDER BY item_id",
                                               arguments: [award])
        }
        let expected = SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: Array(repeating: 0, count: 8))
            .sorted { $0.itemID.rawValue < $1.itemID.rawValue }
        #expect(rows.map { $0["item_id"] as String } == expected.map(\.itemID.rawValue))
        #expect(rows.map { $0["quantity"] as Int } == expected.map(\.quantity))
    }

    @Test("Replay never mints rolls or drops for a Health award recorded before stage 1")
    func legacyAwardStaysEmpty() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .replay(fromDate: nil, reason: .devReplay, now: occurredAt.addingTimeInterval(60), for: .owner)
        #expect(try await HealthSessionTestSupport.counts(database, tables: ["session_drop_roll", "session_drop"]) == [0, 0])
    }
}
