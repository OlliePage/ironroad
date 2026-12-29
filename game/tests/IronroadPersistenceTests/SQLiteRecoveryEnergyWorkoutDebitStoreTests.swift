import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite workout Energy debit feed")
struct SQLiteRecoveryEnergyWorkoutDebitStoreTests {
    @Test("Pages follow insertion sequence even when workout dates go backwards")
    func insertionSequenceAndLimitPlusOne() async throws {
        let database = try IronroadDatabase.inMemory()
        try insertDebit(
            workoutID: "first",
            occurredAt: Date(timeIntervalSince1970: 300),
            cost: 12,
            into: database
        )
        try insertDebit(
            workoutID: "backdated",
            occurredAt: Date(timeIntervalSince1970: 100),
            cost: 20,
            into: database
        )
        try insertDebit(
            workoutID: "third",
            occurredAt: Date(timeIntervalSince1970: 200),
            cost: 26,
            into: database
        )
        let store = SQLiteRecoveryEnergyWorkoutDebitStore(database: database)

        let first = try await store.debits(after: 0, limit: 2, for: .owner)
        #expect(first.debits.map(\.sequence) == [1, 2])
        #expect(first.debits.map(\.workoutID) == ["first", "backdated"])
        #expect(first.debits.map(\.occurredAt) == [
            Date(timeIntervalSince1970: 300),
            Date(timeIntervalSince1970: 100)
        ])
        #expect(first.nextCursor == 2)
        #expect(first.hasMore)
        _ = try first.validated()

        let second = try await store.debits(
            after: first.nextCursor,
            limit: 2,
                for: .owner
        )
        #expect(second.debits.map(\.sequence) == [3])
        #expect(second.debits.map(\.workoutID) == ["third"])
        #expect(second.nextCursor == 3)
        #expect(second.hasMore == false)

        let empty = try await store.debits(after: second.nextCursor, limit: 2, for: .owner)
        #expect(empty.debits.isEmpty)
        #expect(empty.nextCursor == second.nextCursor)
        #expect(empty.hasMore == false)
        _ = try empty.validated()
    }

    @Test("Cursor pagination has no gaps across more than two default pages")
    func cursorPaginationHasNoGaps() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for index in 1...135 {
                let workoutID = "workout-\(index)"
                // Row 41 is deliberately much older than rows before it.
                let occurredAt = index == 41 ? 1.0 : 10_000.0 + Double(index)
                try insertDebit(
                    workoutID: workoutID,
                    occurredAt: occurredAt,
                    cost: 8 + (index % 28),
                    into: db
                )
            }
        }
        let store = SQLiteRecoveryEnergyWorkoutDebitStore(database: database)

        var cursor: Int64 = 0
        var sequences: [Int64] = []
        repeat {
            let page = try await store.debits(after: cursor, limit: 50, for: .owner)
            sequences.append(contentsOf: page.debits.map(\.sequence))
            #expect(page.nextCursor >= cursor)
            cursor = page.nextCursor
            if !page.hasMore { break }
        } while true

        #expect(sequences == Array(1...135).map(Int64.init))
        #expect(cursor == 135)
    }

    @Test("The store rejects invalid cursors and page limits")
    func invalidBounds() async throws {
        let store = SQLiteRecoveryEnergyWorkoutDebitStore(
            database: try IronroadDatabase.inMemory()
        )

        await #expect(
            throws: SQLiteRecoveryEnergyWorkoutDebitError.invalidCursor(-1)
        ) {
            try await store.debits(after: -1, limit: 50, for: .owner)
        }
        for limit in [0, 101] {
            await #expect(
                throws: SQLiteRecoveryEnergyWorkoutDebitError.invalidLimit(limit)
            ) {
                try await store.debits(after: 0, limit: limit, for: .owner)
            }
        }
    }
}

private func insertDebit(
    workoutID: String,
    occurredAt: Date,
    cost: Int,
    into database: IronroadDatabase
) throws {
    try database.writer.write { db in
        try insertDebit(
            workoutID: workoutID,
            occurredAt: occurredAt.timeIntervalSince1970,
            cost: cost,
            into: db
        )
    }
}

private func insertDebit(
    workoutID: String,
    occurredAt: Double,
    cost: Int,
    into db: Database
) throws {
    try db.execute(
        sql: """
            INSERT INTO xp_award (workout_id, kind, occurred_at)
            VALUES (?, 'earned', ?)
            """,
        arguments: [workoutID, occurredAt]
    )
    try db.execute(
        sql: """
            INSERT INTO workout_log (workout_id, title, started_at, ended_at)
            VALUES (?, ?, NULL, ?)
            """,
        arguments: [workoutID, "Workout \(workoutID)", occurredAt]
    )
    try db.execute(
        sql: """
            INSERT INTO recovery_energy_workout_debit
                (workout_id, occurred_at, title, cost, formula_version)
            VALUES (?, ?, ?, ?, 1)
            """,
        arguments: [workoutID, occurredAt, "Workout \(workoutID)", cost]
    )
}
