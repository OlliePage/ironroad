import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let start = Date(timeIntervalSince1970: 1_704_067_200)
private func at(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

@Suite("SQLite fading speed store")
struct SQLiteDecaySpeedStoreTests {
    private let user = try! UserID("fading-test")

    private func seed(_ database: IronroadDatabase, xp: Double) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award(user_id,workout_id,kind,occurred_at) VALUES (?,'old','earned',?)",
                           arguments: [user.rawValue, start.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES ('old','chest',?,'earned',?,?)",
                           arguments: [xp, start.timeIntervalSince1970, user.rawValue])
        }
    }

    @Test("Choosing a speed starts it now, and choosing it again changes nothing")
    func choosing() async throws {
        let store = SQLiteDecaySpeedStore(database: try IronroadDatabase.inMemory())
        #expect(try await store.choose(.hard, at: at(1), for: user) == DecaySpeedPayload(speed: .hard, startsAt: at(1)))
        #expect(try await store.choose(.hard, at: at(2), for: user) == DecaySpeedPayload(speed: .hard, startsAt: at(1)))
        #expect(try await store.choose(.easy, at: at(3), for: user) == DecaySpeedPayload(speed: .easy, startsAt: at(3)))
        #expect(try await store.current(at: at(4), for: user).speed == .easy)
        #expect(try await store.current(at: at(4), for: try UserID("somebody-else")).speed == .normal)
    }

    @Test("Everybody already playing is given Normal from the moment of the migration")
    func migration() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v95-logged-workout")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', ?, 100)",
                           arguments: [String(repeating: "a", count: 64)])
        }
        let before = Date()
        try IronroadDatabase.migrator.migrate(queue)
        let speeds = try queue.read { db in try decaySpeeds(in: db, for: .owner) }
        #expect(speeds.map(\.speed) == [.normal])
        #expect(try #require(speeds.first).startsAt >= before.addingTimeInterval(-1))
    }

    @Test("The nightly run, the skills screen and the warning agree under a speed")
    func everyReaderAgrees() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, xp: 200_000)
        _ = try await SQLiteDecaySpeedStore(database: database).choose(.normal, at: at(14), for: user)
        let digest = SQLiteDecayDigestStore(database: database, enabled: true)

        // Two idle weeks before the speed began cost nothing.
        let first = try #require(try await digest.skillsSnapshot(at: at(14), for: user))
        #expect(first.totals.first { $0.skill == .chest }?.decayed == 0)

        let shown = try #require(try await digest.skillsSnapshot(at: at(20), for: user))
        let shownXP = try #require(shown.totals.first { $0.skill == .chest }).total
        #expect(shownXP < 200_000)
        #expect(try #require(shown.dropDates[.chest]?.first) > at(20))
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(at: at(17.4), for: user)
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(at: at(20), for: user)
        let stored = try #require(try await SQLiteSkillDecayStore(database: database).decayedBySkill(for: user)[.chest])
        #expect(abs((200_000 - stored) - shownXP) < 1)
    }

    @Test("While fading is paused no drop is dated")
    func pausedHasNoDrop() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, xp: 200_000)
        _ = try await SQLiteDecaySpeedStore(database: database).choose(.normal, at: at(1), for: user)
        _ = try await SQLiteDecayPauseStore(database: database).start(at: at(10), for: user)
        let shown = try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: at(12), for: user)
        #expect(try #require(shown).dropDates.isEmpty)
    }
}
