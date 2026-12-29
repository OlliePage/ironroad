import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// The capes given at level 99. `SkillCapesTests` holds the rule itself; this
/// is where it meets XP, lamps, decay and a lost fight.
@Suite("Capes given at level 99")
struct SQLiteSkillCapesTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)
    private static let ironBar: ItemID = "cape_of_the_iron_bar"
    private static func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
    private static let top = Double(LevelCurve.xp(forLevel: 99))

    private let database: IronroadDatabase

    init() throws { database = try IronroadDatabase.inMemory() }

    private func grant(_ skill: Skill, xp: Double, as kind: XPKind = .granted, at days: Double = -1, for user: UserID = .owner) async throws {
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "seed-\(user.rawValue)-\(skill.rawValue)", xpBySkill: [skill: xp], kind: kind,
            occurredAt: Self.day(days), for: user)
    }

    /// What every workout, edit and correction ends in.
    private func replay(at days: Double = 0, for user: UserID = .owner) async throws {
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: Self.day(days), for: user)
    }

    private func capes(for user: UserID = .owner) async throws -> [ItemID: Int] {
        try await database.writer.read { db in
            let rows = try bagReadStacks(db, for: user).filter { SkillCapes.itemIDs.contains($0.itemID) }
            return Dictionary(uniqueKeysWithValues: rows.map { ($0.itemID, $0.quantity) })
        }
    }

    /// A lost fight that took the cape, `days` after `now`.
    private func loseCape(at days: Double) async throws {
        try await database.writer.write { db in
            let moment = Self.day(days).timeIntervalSince1970
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at,
                                   submitted_at, choices_json, outcome, fingerprint)
                VALUES ('owner', 'moor_bandit', '000000000000002a', 1, '{}', ?, ?, '[]', 'knocked_out', '0123456789abcdef')
                """, arguments: [moment - 60, moment])
            let fight = db.lastInsertedRowID
            try bagAdjust(db, item: Self.ironBar, by: -1, at: Self.day(days), for: .owner)
            try db.execute(sql: "INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at) VALUES ('owner', ?, ?, 1, ?)",
                           arguments: [fight, Self.ironBar.rawValue, moment])
        }
    }

    @Test("XP that finds a skill at 99 gives its cape once, to that player alone, and the log counts one")
    func givenOnce() async throws {
        let friend = try UserID("friend")
        try await grant(.chest, xp: Self.top)
        try await grant(.prayer, xp: Self.top - 1)
        try await grant(.chest, xp: 1_000, for: friend)
        try await replay()
        try await replay()
        try await replay(for: friend)
        #expect(try await capes() == [Self.ironBar: 1])
        #expect(try await capes(for: friend).isEmpty)
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner).groups.flatMap(\.entries)
        #expect(log.first { $0.id == Self.ironBar.rawValue }?.timesFound == 1)
        #expect(log.first { $0.id == "cape_of_the_still_hour" }?.obtained == false)
    }

    @Test("The lamp that reaches 99 brings the cape in its own answer")
    func fromALamp() async throws {
        try await grant(.prayer, xp: Self.top - 1)
        try await database.writer.write { try bagAdjust($0, item: "lamp_lesser", by: 1, at: Self.now, for: .owner) }
        let answer = try await SQLiteLampStore(database: database).spend(
            LampSpendRequest(requestID: "lamp-11111111-1111-4111-8111-111111111111", itemID: "lamp_lesser", skill: .prayer, quantity: 1),
            at: Self.now, for: .owner)
        guard case .recorded(let response) = answer else {
            Issue.record("Expected .recorded, got \(answer)")
            return
        }
        #expect(response.levelBefore == 98 && response.levelAfter == 99)
        #expect(response.bag.stacks.contains(ItemStack(itemID: "cape_of_the_still_hour", quantity: 1)))
    }

    /// It reached 99 once. It does not stand there today.
    @Test("A skill that has faded below 99 is given nothing")
    func faded() async throws {
        try await grant(.chest, xp: Self.top, as: .earned, at: -90)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '2026-08-01', ?, ?)
                """, arguments: [Self.top - Double(LevelCurve.xp(forLevel: 90)), Self.day(-1).timeIntervalSince1970])
            try bagAdjust(db, item: "lamp_lesser", by: 1, at: Self.now, for: .owner)
        }
        let answer = try await SQLiteLampStore(database: database).spend(
            LampSpendRequest(requestID: "lamp-22222222-2222-4222-8222-222222222222", itemID: "lamp_lesser", skill: .chest, quantity: 1),
            at: Self.now, for: .owner)
        guard case .recorded(let response) = answer else {
            Issue.record("Expected .recorded, got \(answer)")
            return
        }
        #expect(response.levelBefore == 90 && response.levelAfter < 99)
        #expect(try await capes().isEmpty)
    }

    @Test("A cape a lost fight took is not replaced while it lies on the road, and is once the road has it")
    func lost() async throws {
        try await grant(.chest, xp: Self.top)
        try await replay()
        try await loseCape(at: 1)
        #expect(try await capes().isEmpty)
        try await replay(at: 2)
        #expect(try await capes().isEmpty, "it can still be fetched")
        // Alone in the pile, it is the first thing to go.
        try await replay(at: 1 + Double(CombatRules.default.pileRotIntervalDays))
        #expect(try await capes() == [Self.ironBar: 1])
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner).groups.flatMap(\.entries)
        #expect(log.first { $0.id == Self.ironBar.rawValue }?.timesFound == 1)
    }

    @Test("Knocked out again before it was fetched, the first pile is gone for good, and the cape with it")
    func lostForGood() async throws {
        try await grant(.chest, xp: Self.top)
        try await replay()
        try await loseCape(at: 1)
        try await database.writer.write { db in
            let moment = Self.day(1.5).timeIntervalSince1970
            try db.execute(sql: """
                INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at,
                                   submitted_at, choices_json, outcome, fingerprint)
                VALUES ('owner', 'moor_bandit', '000000000000002a', 1, '{}', ?, ?, '[]', 'knocked_out', '0123456789abcdef')
                """, arguments: [moment - 60, moment])
        }
        try await replay(at: 2)
        #expect(try await capes() == [Self.ironBar: 1])
    }

    @Test("When the boss falls, the road it closes keeps the pile, and the cape with it")
    func lostWithItsRoad() async throws {
        try await grant(.chest, xp: Self.top)
        try await replay()
        try await loseCape(at: 1)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_region (user_id, region_index, region_id, fight_id, generator_version, seed, levels_json,
                                            params_json, document_json, document_sha256, opened_at)
                SELECT 'owner', 1, 'region-1', MAX(id), '1.1.0', '0123456789abcdef', '{}', '{}', '{}', ?, ? FROM fight
                """, arguments: [String(repeating: "0", count: 64), Self.day(1.5).timeIntervalSince1970])
        }
        try await replay(at: 2)
        #expect(try await capes() == [Self.ironBar: 1])
    }
}
