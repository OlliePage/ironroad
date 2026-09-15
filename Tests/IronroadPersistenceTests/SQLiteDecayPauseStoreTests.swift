import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

// A UTC year start, so every allowance figure this suite reasons about is
// against a clean, unambiguous calendar year.
private let epoch = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01T00:00:00Z
private let secondsPerDay: Double = 86_400
private let yearAllowance: Double = 28 * secondsPerDay

@Suite("SQLite decay pause store")
struct SQLiteDecayPauseStoreTests {
    private let user = try! UserID("decay-pause-test")

    private func at(_ day: Double) -> Date { epoch.addingTimeInterval(day * secondsPerDay) }

    private func rows(_ database: IronroadDatabase, for user: UserID) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db, sql: "SELECT * FROM decay_pause WHERE user_id = ? ORDER BY started_at",
                arguments: [user.rawValue]
            )
        }
    }

    @Test("Starting with no pause open inserts one open pause and reports it active")
    func startsFresh() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)
        let state = try await store.start(at: at(0), for: user)

        let active = try #require(state.active)
        #expect(active.startedAt == at(0))
        #expect(active.endsByAllowanceAt == nil)
        #expect(state.year == 2024)
        #expect(state.asOf == at(0))
        #expect(state.allowanceSeconds == yearAllowance)
        #expect(state.remainingSeconds == yearAllowance)
        // Zero seconds have actually elapsed yet (`asOf` is the pause's own
        // start), so it has not yet produced an effective interval to show.
        #expect(state.pausesThisYear.isEmpty)

        let stored = try await rows(database, for: user)
        #expect(stored.count == 1)
        #expect(stored[0]["pause_id"] == active.pauseID)
        #expect(stored[0]["started_at"] == at(0).timeIntervalSince1970)
        #expect(stored[0].optional("ended_at") as Double? == nil)
    }

    @Test("Starting again while a pause is already open is idempotent: no second row, same pause")
    func startIsIdempotent() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)
        let first = try await store.start(at: at(0), for: user)
        let second = try await store.start(at: at(1), for: user)

        #expect(second.active?.pauseID == first.active?.pauseID)
        #expect(second.active?.startedAt == first.active?.startedAt)
        #expect(second.asOf == at(1))
        #expect(second.remainingSeconds == yearAllowance - 1 * secondsPerDay)

        let stored = try await rows(database, for: user)
        #expect(stored.count == 1)
    }

    @Test("Ending an open pause closes it; ending again with nothing open is a no-op")
    func endClosesAndIsIdempotentWhenNothingOpen() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)
        _ = try await store.start(at: at(0), for: user)
        let ended = try await store.end(at: at(5), for: user)

        #expect(ended.active == nil)
        #expect(ended.remainingSeconds == yearAllowance - 5 * secondsPerDay)

        let noOp = try await store.end(at: at(10), for: user)
        #expect(noOp.active == nil)
        // Nothing closed a second time -- only the first pause ever counted.
        #expect(noOp.remainingSeconds == ended.remainingSeconds)

        let stored = try await rows(database, for: user)
        #expect(stored.count == 1)
        #expect(stored[0].optional("ended_at") as Double? == at(5).timeIntervalSince1970)
    }

    @Test("Starting with no allowance left is refused, and nothing is written")
    func refusedAtExhaustion() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, 'seed', ?, ?, ?)
                """, arguments: [
                    user.rawValue, at(0).timeIntervalSince1970, at(28).timeIntervalSince1970,
                    at(0).timeIntervalSince1970
                ])
        }
        let store = SQLiteDecayPauseStore(database: database)
        await #expect(throws: DecayPauseError.allowanceExhausted) {
            try await store.start(at: at(30), for: user)
        }

        let stored = try await rows(database, for: user)
        #expect(stored.count == 1) // only the seeded row
        #expect(stored[0]["pause_id"] == "seed")
    }

    @Test("State payload fields reflect the effective intervals: year, asOf, allowance, remaining, pausesThisYear")
    func statePayloadFields() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)
        _ = try await store.start(at: at(0), for: user)
        _ = try await store.end(at: at(3), for: user)
        _ = try await store.start(at: at(10), for: user)

        let state = try await store.state(at: at(15), for: user)
        #expect(state.asOf == at(15))
        #expect(state.year == 2024)
        #expect(state.allowanceSeconds == yearAllowance)
        #expect(state.remainingSeconds == yearAllowance - 3 * secondsPerDay - 5 * secondsPerDay)
        #expect(state.pausesThisYear == [
            DecayPauseStatePayload.PauseSummary(startedAt: at(0), endedAt: at(3)),
            DecayPauseStatePayload.PauseSummary(startedAt: at(10), endedAt: at(15)) // still open, closed at `now`
        ])
        let active = try #require(state.active)
        #expect(active.startedAt == at(10))
        #expect(active.endsByAllowanceAt == nil)
    }

    @Test("A second user's pauses and allowance are invisible to the first")
    func multiUserIsolation() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)
        let other = try UserID("other-decay-pause-user")

        _ = try await store.start(at: at(0), for: user)
        let otherState = try await store.state(at: at(0), for: other)
        #expect(otherState.active == nil)
        #expect(otherState.remainingSeconds == yearAllowance)
        #expect(otherState.pausesThisYear.isEmpty)

        _ = try await store.start(at: at(0), for: other)
        let mineAfter = try await store.state(at: at(1), for: user)
        #expect(mineAfter.active != nil)
        #expect(mineAfter.remainingSeconds == yearAllowance - 1 * secondsPerDay)

        let otherRows = try await rows(database, for: other)
        let mineRows = try await rows(database, for: user)
        #expect(otherRows.count == 1)
        #expect(mineRows.count == 1)
    }
}
