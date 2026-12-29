import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022

private func historicalWorkout(_ id: String, _ dayOffset: Int, sets: Int = 2) throws -> HistoricalWorkout {
    try HistoricalWorkout(
        workoutID: id,
        endedAt: firstDay.addingTimeInterval(Double(dayOffset) * day),
        exercises: [
            HistoricalExercise(
                index: 0, title: "Bench Press (Barbell)", templateID: "BB",
                sets: (0..<sets).map { HistoricalSet(index: $0, setType: "normal", weightKilograms: 100, repetitions: 5) }
            )
        ]
    )
}

/// Writes one scored workout's immutable trace directly, in the shape the
/// score commit leaves it, for one account. Copied from
/// `SQLiteCollectionLogStoreTests.seedWorkout`.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES (?, 'earned', ?, ?)
                """,
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'Workout', ?, ?, ?)
                """,
            arguments: [
                id, endedAt.timeIntervalSince1970 - 3_600,
                endedAt.timeIntervalSince1970, user.rawValue
            ]
        )
    }
}

private func seedImportConnection(_ database: IronroadDatabase, connectedAt: Date, user: UserID = .owner) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "INSERT INTO workout_import_state (user_id, connected_at) VALUES (?, ?)",
            arguments: [user.rawValue, connectedAt.timeIntervalSince1970]
        )
    }
}

@Suite("SQLite lift history import store")
struct SQLiteLiftHistoryImportStoreTests {
    @Test("Accepts only workouts before the cutoff")
    func acceptsOnlyWorkoutsBeforeTheCutoff() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)

        let page = [try historicalWorkout("w-early", 5), try historicalWorkout("w-late", 12)]
        let state = try await store.acceptPage(page, page: 1, pageCount: 27, cutoff: cutoff, at: firstDay, for: .owner)

        #expect(state.nextPage == 2)
        #expect(state.pageCount == 27)
        #expect(state.workoutsCounted == 1)

        try await database.writer.read { db in
            let ids = try String.fetchAll(db, sql: "SELECT workout_id FROM lift_history_workout WHERE user_id = 'owner'")
            #expect(ids == ["w-early"])
        }
    }

    @Test("Skips workouts already scored")
    func skipsWorkoutsAlreadyScored() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedWorkout(database, id: "boot", endedAt: firstDay.addingTimeInterval(9 * day))
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)

        let page = [try historicalWorkout("boot", 9)]
        _ = try await store.acceptPage(page, page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)

        try await database.writer.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_workout WHERE workout_id = 'boot'")
            #expect(count == 0)
        }
    }

    @Test("Accepting the same workout twice is harmless")
    func acceptingTheSameWorkoutTwiceIsHarmless() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)

        _ = try await store.acceptPage([try historicalWorkout("w1", 1, sets: 2)], page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)
        try await store.restartScan(for: .owner)
        _ = try await store.acceptPage([try historicalWorkout("w1", 1, sets: 3)], page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)

        try await database.writer.read { db in
            let workoutCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_workout WHERE workout_id = 'w1'")
            #expect(workoutCount == 1)
            let setCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_set WHERE workout_id = 'w1'")
            #expect(setCount == 3)
        }
    }

    @Test("Refuses a stale page")
    func refusesAStalePage() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)

        await #expect(throws: LiftHistoryImportError.stalePage) {
            _ = try await store.acceptPage([try historicalWorkout("w1", 1)], page: 2, pageCount: 27, cutoff: cutoff, at: firstDay, for: .owner)
        }
        try await database.writer.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_workout")
            #expect(count == 0)
        }
    }

    @Test("Cutoff prefers the import connection")
    func cutoffPrefersTheImportConnection() async throws {
        let withConnection = try IronroadDatabase.inMemory()
        try await seedImportConnection(withConnection, connectedAt: firstDay.addingTimeInterval(20 * day))
        try await seedWorkout(withConnection, id: "boot", endedAt: firstDay.addingTimeInterval(3 * day))
        let storeWithConnection = SQLiteLiftHistoryImportStore(database: withConnection)
        #expect(try await storeWithConnection.cutoff(for: .owner) == firstDay.addingTimeInterval(20 * day))

        let withoutConnection = try IronroadDatabase.inMemory()
        try await seedWorkout(withoutConnection, id: "boot", endedAt: firstDay.addingTimeInterval(3 * day))
        let storeWithoutConnection = SQLiteLiftHistoryImportStore(database: withoutConnection)
        #expect(try await storeWithoutConnection.cutoff(for: .owner) == firstDay.addingTimeInterval(3 * day))

        let empty = try IronroadDatabase.inMemory()
        let storeEmpty = SQLiteLiftHistoryImportStore(database: empty)
        #expect(try await storeEmpty.cutoff(for: .owner) == nil)
    }

    @Test("Complete and recordFailure update the right fields")
    func completeAndRecordFailure() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)

        _ = try await store.acceptPage([try historicalWorkout("w1", 1)], page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)
        try await store.recordFailure("rate_limited", at: firstDay.addingTimeInterval(day), for: .owner)
        var state = try await store.state(for: .owner)
        #expect(state.failureCode == "rate_limited")
        #expect(state.nextPage == 2)

        _ = try await store.acceptPage([try historicalWorkout("w2", 2)], page: 2, pageCount: 2, cutoff: cutoff, at: firstDay, for: .owner)
        state = try await store.state(for: .owner)
        #expect(state.failureCode == nil)

        try await store.complete(at: firstDay.addingTimeInterval(2 * day), for: .owner)
        state = try await store.state(for: .owner)
        #expect(state.completedAt == firstDay.addingTimeInterval(2 * day))
    }

    @Test("Users are separate")
    func usersAreSeparate() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)
        _ = try await store.acceptPage([try historicalWorkout("w1", 1)], page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)

        let otherUser = try UserID("other")
        let other = try await store.state(for: otherUser)
        #expect(other.workoutsCounted == 0)
        #expect(other.nextPage == 1)
    }

    @Test("Completing counts scans and keeps the first completion as the history's completion")
    func completeCountsScans() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)
        _ = try await store.acceptPage([try historicalWorkout("w1", 1)], page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)
        try await store.complete(at: firstDay.addingTimeInterval(day), for: .owner)

        try await store.beginRescan(at: firstDay.addingTimeInterval(8 * day), for: .owner)
        var state = try await store.state(for: .owner)
        #expect(state.nextPage == 1)
        #expect(state.pageCount == nil)
        #expect(state.scanStartedAt == firstDay.addingTimeInterval(8 * day))
        #expect(state.scanCompletedAt == nil)
        #expect(state.completedAt == firstDay.addingTimeInterval(day), "a re-scan never un-completes the history")
        #expect(state.workoutsCounted == 1, "a re-scan keeps every counted workout until Hevy disowns it")

        try await store.complete(at: firstDay.addingTimeInterval(9 * day), for: .owner)
        state = try await store.state(for: .owner)
        #expect(state.completedAt == firstDay.addingTimeInterval(day))
        #expect(state.scanCompletedAt == firstDay.addingTimeInterval(9 * day))
        #expect(state.scansCompleted == 2)
    }

    @Test("Unconfirmed workouts are exactly the counted ones the current scan has not seen")
    func unconfirmedWorkouts() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)
        let page = [try historicalWorkout("w1", 1), try historicalWorkout("w2", 2), try historicalWorkout("w3", 3)]
        _ = try await store.acceptPage(page, page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner)
        #expect(try await store.unconfirmedWorkouts(limit: 10, for: .owner).isEmpty, "the first scan has seen everything it holds")
        try await store.complete(at: firstDay, for: .owner)

        let rescanAt = firstDay.addingTimeInterval(8 * day)
        try await store.beginRescan(at: rescanAt, for: .owner)
        _ = try await store.acceptPage([page[1]], page: 1, pageCount: 1, cutoff: cutoff, at: rescanAt, for: .owner)
        #expect(Set(try await store.unconfirmedWorkouts(limit: 10, for: .owner)) == ["w1", "w3"])
        #expect(try await store.unconfirmedWorkouts(limit: 1, for: .owner).count == 1)

        try await store.keepUnchanged(workoutID: "w1", at: rescanAt, for: .owner)
        #expect(try await store.unconfirmedWorkouts(limit: 10, for: .owner) == ["w3"])
        try await store.acceptConfirmed(page[0], cutoff: cutoff, at: rescanAt, for: .owner)
        try await store.remove(workoutID: "w3", for: .owner)
        #expect(try await store.unconfirmedWorkouts(limit: 10, for: .owner).isEmpty)

        let (ids, removedSets) = try await database.writer.read { db in
            (
                try String.fetchAll(db, sql: "SELECT workout_id FROM lift_history_workout ORDER BY workout_id"),
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM lift_history_set WHERE workout_id = 'w3'")
            )
        }
        #expect(ids == ["w1", "w2"])
        #expect(removedSets == 0)
    }

    @Test("A page drops a counted workout that no longer qualifies as history")
    func pageDropsWorkoutThatNoLongerQualifies() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteLiftHistoryImportStore(database: database)
        let cutoff = firstDay.addingTimeInterval(10 * day)
        _ = try await store.acceptPage(
            [try historicalWorkout("moved", 1), try historicalWorkout("scored", 2)],
            page: 1, pageCount: 1, cutoff: cutoff, at: firstDay, for: .owner
        )
        try await store.beginRescan(at: firstDay.addingTimeInterval(day), for: .owner)
        try await seedWorkout(database, id: "scored", endedAt: firstDay.addingTimeInterval(2 * day))

        let state = try await store.acceptPage(
            [try historicalWorkout("moved", 12), try historicalWorkout("scored", 2)],
            page: 1, pageCount: 1, cutoff: cutoff, at: firstDay.addingTimeInterval(day), for: .owner
        )
        #expect(state.workoutsCounted == 0)
        try await store.acceptConfirmed(try historicalWorkout("moved", 12), cutoff: cutoff, at: firstDay.addingTimeInterval(day), for: .owner)
        #expect(try await store.state(for: .owner).workoutsCounted == 0)
    }
}
