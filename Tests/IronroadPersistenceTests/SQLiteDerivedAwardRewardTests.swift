import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Decision A (22 September 2026): a Health session rolls every reward a
/// scored Hevy workout rolls — the equipment drop, one pet roll per skill
/// with base XP, the session drop table, and the clue-scroll issue roll —
/// on the same odds, in the same order (`SessionRewardDraws`, Task 2). A
/// rule that needs evidence the source lacks (an active clue scroll judged
/// against sets or reps) simply matches nothing; a "sittings" scroll
/// (`sessions_since_issue`) can still be completed by a Health session
/// (controller ruling, plan's resolved OPEN 4), because it only counts
/// `xp_award` rows, not scored sets. Every fetch happens inside a database
/// closure; every assertion happens outside it.
@Suite("The store rolls Hevy's own session rewards for a Health award (decision A)")
struct SQLiteDerivedAwardRewardTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_800)
    private let awardID = "derived-2a6a7e10-9b3c-4a02-8dfe-6c9b8b6b6b6b"
    private let source = HealthSessionTestSupport.endurance

    private func request(awardID: String? = nil, xp: Double = 1_250, occurredAt: Date? = nil) -> DerivedAwardRequest {
        DerivedAwardRequest(
            awardID: awardID ?? self.awardID, source: source.id, skill: .endurance,
            xp: xp, occurredAt: occurredAt ?? self.occurredAt, formulaVersion: 1
        )
    }

    @Test("A winning roll wins every reward a Hevy workout would win, at the same odds")
    func winningRollsWinEverything() async throws {
        let database = try IronroadDatabase.inMemory()
        let req = request()
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0 }).record(
            req, source: source, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }

        // Row is not Sendable (an error from Swift 6.4), so each read returns
        // the columns it needs rather than the rows.
        let equipmentRows = try await database.writer.read { db -> [(sourceWorkoutID: String?, chance: Double?)] in
            try Row.fetchAll(db, sql: "SELECT source_workout_id, chance FROM equipment_drop")
                .map { row in (row["source_workout_id"], row["chance"]) }
        }
        let petSkills = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT skill FROM skill_pet ORDER BY skill")
        }
        let actualDrops = try await database.writer.read { db -> [String] in
            try Row.fetchAll(
                db, sql: "SELECT item_id, quantity FROM session_drop WHERE workout_id = ? ORDER BY item_id",
                arguments: [req.awardID]
            ).map { row -> String in
                let itemID: String = row["item_id"]
                let quantity: Int = row["quantity"]
                return "\(itemID):\(quantity)"
            }
        }
        let rollValues = try await database.writer.read { db -> [Double] in
            try Double.fetchAll(
                db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index",
                arguments: [req.awardID]
            )
        }
        let scrollRows = try await database.writer.read { db -> [(source: String?, sourceRef: String?, chance: Double?)] in
            try Row.fetchAll(db, sql: "SELECT source, source_ref, chance FROM clue_scroll")
                .map { row in (row["source"], row["source_ref"], row["chance"]) }
        }
        let equipmentState = try await SQLiteEquipmentStore(database: database).state(for: .owner)

        #expect(equipmentRows.count == 1)
        let equipmentSourceWorkoutID: String? = equipmentRows.first?.sourceWorkoutID
        let equipmentChance: Double? = equipmentRows.first?.chance
        #expect(equipmentSourceWorkoutID == req.awardID)
        #expect(equipmentChance == EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: 1_250))
        #expect(equipmentState.ownedItemIDs.contains(.ironboundBarbell))

        #expect(petSkills == ["endurance"])

        let expectedDrops = SessionDropTable.default
            .roll(baseWorkoutXP: 1_250, unitRolls: Array(repeating: 0.0, count: 8))
            .map { "\($0.itemID.rawValue):\($0.quantity)" }
            .sorted()
        #expect(actualDrops == expectedDrops)

        #expect(rollValues == Array(repeating: 0.0, count: 9))

        #expect(scrollRows.count == 1)
        let scrollSource: String? = scrollRows.first?.source
        let scrollSourceRef: String? = scrollRows.first?.sourceRef
        let scrollChance: Double? = scrollRows.first?.chance
        #expect(scrollSource == "session")
        #expect(scrollSourceRef == req.awardID)
        #expect(scrollChance == ClueScrollRules.default.chance(baseWorkoutXP: 1_250))
    }

    @Test("A losing roll wins nothing, but the nine session-drop rolls are still stored")
    func losingRollsWinNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let req = request()
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }).record(
            req, source: source, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }

        let counts = try await HealthSessionTestSupport.counts(
            database, tables: ["equipment_drop", "skill_pet", "session_drop", "clue_scroll"]
        )
        let rollValues = try await database.writer.read { db in
            try Double.fetchAll(
                db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index",
                arguments: [req.awardID]
            )
        }

        #expect(counts == [0, 0, 0, 0])
        #expect(rollValues == Array(repeating: 0.999, count: 9))
    }

    @Test("The draw order matches a Hevy workout's own: equipment, one pet roll per trained skill, then the session table")
    func drawOrderMatchesWorkouts() async throws {
        let database = try IronroadDatabase.inMemory()
        let script: [Double] = [0.9, 0.0, 0.11, 0.12, 0.13, 0.14, 0.15, 0.16, 0.17, 0.18, 0.9]
        let rolls = HealthSessionTestSupport.Rolls(script)
        let req = request()
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: rolls.next).record(
            req, source: source, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }

        let equipmentCount = try await HealthSessionTestSupport.counts(database, tables: ["equipment_drop"])[0]
        let petRoll = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT roll FROM skill_pet WHERE source_workout_id = ?", arguments: [req.awardID])
        }
        let rollValues = try await database.writer.read { db in
            try Double.fetchAll(
                db, sql: "SELECT roll FROM session_drop_roll WHERE workout_id = ? ORDER BY entry_index",
                arguments: [req.awardID]
            )
        }

        #expect(equipmentCount == 0)
        #expect(petRoll == 0.0)
        #expect(rollValues == Array(script[2...]))
        #expect(rolls.drawn == 11)
    }

    @Test("A sittings scroll can be completed by a Health session; a set/rep scroll finds no evidence")
    func scrollsAskForEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        let issuedAt = occurredAt.addingTimeInterval(-86_400)
        try await HealthSessionTestSupport.insertScroll(
            database, id: 1, template: .sessionsSinceIssue, target: 1, skill: nil, issuedAt: issuedAt
        )
        try await HealthSessionTestSupport.insertScroll(
            database, id: 2, template: .setsOnSkill, target: 1, skill: .chest, issuedAt: issuedAt
        )
        let req = request()
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }).record(
            req, source: source, receivedAt: occurredAt, for: .owner
        )
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }

        let completedWorkoutIDs = try await database.writer.read { db -> [String?] in
            try Row.fetchAll(db, sql: "SELECT completed_workout_id FROM clue_scroll ORDER BY id").map { row -> String? in
                row["completed_workout_id"]
            }
        }
        let ironFrameQuantity = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT quantity FROM session_drop WHERE workout_id = ? AND item_id = ?",
                arguments: [req.awardID, FragmentSets.ironFrame.itemID.rawValue]
            )
        }

        #expect(completedWorkoutIDs == [req.awardID, nil])
        #expect(ironFrameQuantity == 2)
    }

    @Test("A second winning roll for an already-owned item stores a second copy")
    func secondWinningRollStoresASecondCopy() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: database, dropRoll: { 0 })
        let first = request(awardID: "derived-11111111-1111-4111-8111-111111111111")
        let firstResult = try await store.record(first, source: source, receivedAt: occurredAt, for: .owner)
        guard case .recorded = firstResult else { Issue.record("Expected .recorded, got \(firstResult)"); return }

        let secondOccurredAt = occurredAt.addingTimeInterval(3_600)
        let second = request(awardID: "derived-22222222-2222-4222-8222-222222222222", occurredAt: secondOccurredAt)
        // The roll itself has no notion of ownership (`EquipmentDropTable.roll`),
        // so the same item can legitimately win again. `it-repeat-drops` Task 2's
        // `v43-repeat-equipment-drops` migration widened `equipment_drop`'s
        // primary key to `(user_id, source_workout_id, item_id)`, so this
        // second win is now persisted as its own copy rather than silently
        // dropped.
        let secondResult = try await store.record(second, source: source, receivedAt: secondOccurredAt, for: .owner)
        guard case .recorded = secondResult else { Issue.record("Expected .recorded, got \(secondResult)"); return }

        let equipmentState = try await SQLiteEquipmentStore(database: database).state(for: .owner)
        let copyIDs = equipmentState.items.map(\.copyID)
        #expect(Set(copyIDs) == [
            "ironbound_barbell@\(first.awardID)",
            "ironbound_barbell@\(second.awardID)"
        ])
        #expect(copyIDs.count == 2)
    }
}
