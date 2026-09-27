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

    // MARK: - Repeat pauses in one year (regression: `pr-pause-repeat-fix`)
    //
    // Diagnosed 2026-09-22: `started_at` round-trips through storage as a
    // `Double` (`timeIntervalSince1970`); the `Date <-> Double` conversion is
    // not always a perfect inverse at this magnitude, so a just-opened
    // pause's own `started_at`, read straight back, can compare as equal to
    // or a hair after the `now` used to evaluate it in the same call. When
    // that happens its own raw interval is zero (or negative) length once
    // closed at `now`, `SkillDecay.effectiveIntervals` drops it (by design --
    // see `futureIntervalDropped` in `SkillDecayPauseTests`), and
    // `effective.last` becomes whatever pause came before -- which must
    // never be reported as *this* pause's `endsByAllowanceAt`. The tests
    // below seed that exact shape directly (rather than hoping a real
    // `Date()` happens to round the unlucky way) so the reproduction is
    // deterministic.

    @Test("An open pause's endsByAllowanceAt never reports an earlier pause's end, even when its own effective interval is zero length")
    func openPauseNeverLeaksAnEarlierPausesEnd() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)

        let previousEnd = at(5)
        let openStartedAt = at(10)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, 'previous', ?, ?, ?)
                """, arguments: [
                    user.rawValue, at(0).timeIntervalSince1970, previousEnd.timeIntervalSince1970,
                    at(0).timeIntervalSince1970
                ])
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, 'open', ?, NULL, ?)
                """, arguments: [
                    user.rawValue, openStartedAt.timeIntervalSince1970, openStartedAt.timeIntervalSince1970
                ])
        }

        // A microsecond before the open pause's own recorded start -- the
        // real round-trip artifact's magnitude -- and days after the
        // previous pause's end, which is exactly what let the old code leak
        // `previousEnd` as `endsByAllowanceAt`.
        let queryNow = openStartedAt.addingTimeInterval(-0.000_001)
        #expect(queryNow > previousEnd)
        #expect(queryNow < openStartedAt)

        let state = try await store.state(at: queryNow, for: user)
        let active = try #require(state.active)
        #expect(active.startedAt == openStartedAt)
        if let endsByAllowanceAt = active.endsByAllowanceAt {
            #expect(endsByAllowanceAt >= active.startedAt)
        }
        // Nothing has actually truncated this pause: the full year's
        // allowance remains, so the correct reply is nil, not a stale time.
        #expect(active.endsByAllowanceAt == nil)
    }

    @Test("Ten start/end cycles in a year, including same-instant end-then-start, always reply within the phone's invariants")
    func manyCyclesKeepInvariants() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDecayPauseStore(database: database)

        func assertValid(_ state: DecayPauseStatePayload, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(state.remainingSeconds >= 0, sourceLocation: sourceLocation)
            #expect(state.remainingSeconds <= state.allowanceSeconds, sourceLocation: sourceLocation)
            if let active = state.active, let endsByAllowanceAt = active.endsByAllowanceAt {
                #expect(endsByAllowanceAt >= active.startedAt, sourceLocation: sourceLocation)
            }
            for summary in state.pausesThisYear {
                if let endedAt = summary.endedAt {
                    #expect(endedAt >= summary.startedAt, sourceLocation: sourceLocation)
                }
            }
        }

        var cursor = 0.0
        for cycle in 0..<10 {
            let started = try await store.start(at: at(cursor), for: user)
            assertValid(started)
            // What the POST route's own reply does: read state back at the
            // exact instant the pause just opened -- the scenario in which
            // the just-inserted pause's own interval can be zero length.
            let immediate = try await store.state(at: at(cursor), for: user)
            assertValid(immediate)

            cursor += 0.5 // half a day open
            let ended = try await store.end(at: at(cursor), for: user)
            assertValid(ended)

            let getAfterEnd = try await store.state(at: at(cursor), for: user)
            assertValid(getAfterEnd)

            // Every other cycle starts the next pause at the exact instant
            // this one closed -- zero gap, same-instant end-then-start.
            if !cycle.isMultiple(of: 2) {
                cursor += 0.25
            }
        }

        let finalState = try await store.state(at: at(cursor + 1), for: user)
        assertValid(finalState)
    }

    @Test("An allowance-truncated pause reports a real cutoff time, at or after its own start")
    func allowanceTruncationReportsRealCutoff() async throws {
        let database = try IronroadDatabase.inMemory()
        let rules = SkillDecay.PauseRules(allowanceSecondsPerYear: 3 * secondsPerDay)
        let store = SQLiteDecayPauseStore(database: database, rules: rules)

        // Use up 2 of the year's 3 allowed days with an earlier, already-closed pause.
        _ = try await store.start(at: at(0), for: user)
        _ = try await store.end(at: at(2), for: user)

        // Start a new pause with 1 day of allowance left...
        let started = try await store.start(at: at(5), for: user)
        #expect(started.remainingSeconds == secondsPerDay)

        // ...and query well past when that day would run out.
        let state = try await store.state(at: at(8), for: user)
        let active = try #require(state.active)
        #expect(active.startedAt == at(5))
        let endsByAllowanceAt = try #require(active.endsByAllowanceAt)
        #expect(endsByAllowanceAt == at(6)) // 1 day of allowance after start
        #expect(endsByAllowanceAt >= active.startedAt)
        #expect(endsByAllowanceAt < at(8))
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
