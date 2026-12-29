import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite game event store")
struct SQLiteGameEventStoreTests {
    /// The Log no longer has it, so its result has nothing left to open.
    @Test("A deleted workout takes its unread result out of the inbox, and no other")
    func deletedWorkout() async throws {
        let database = try IronroadDatabase.inMemory()
        let results = ["first": "evt_10101010101010101010101010101010", "second": "evt_20202020202020202020202020202020"]
        for (workoutID, eventID) in results.sorted(by: { $0.key < $1.key }) {
            try await NotificationPersistenceTestSupport.score(database: database, workoutID: workoutID, eventID: eventID)
            _ = try await NotificationPersistenceTestSupport.finalize(
                database: database, workoutID: workoutID, finalizedAt: Date(timeIntervalSince1970: 40_000))
        }
        let store = SQLiteGameEventStore(database: database)
        #expect(try await store.unseen(limit: 20, for: .owner).outcomes.map(\.workoutID) == ["first", "second"])

        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = 50000 WHERE workout_id = 'first'")
        }
        let page = try await store.unseen(limit: 20, for: .owner)
        #expect(page.outcomes.map(\.workoutID) == ["second"])
        #expect(page.unseenCount == 1)
        // A notification already on the lock screen still opens it.
        #expect(try await store.outcome(eventID: "evt_10101010101010101010101010101010", for: .owner) != nil)
    }

    /// A server that was down finishes several at once when it is back.
    @Test("Of two results finished at one moment, the page takes the workout done first, and lists them as the apps ask")
    func finishedTogether() async throws {
        let database = try IronroadDatabase.inMemory()
        let morning = "evt_20202020202020202020202020202020", evening = "evt_10101010101010101010101010101010"
        for (workoutID, eventID, ended) in [("morning", morning, 10_600.0), ("evening", evening, 15_000)] {
            try await NotificationPersistenceTestSupport.score(
                database: database, workoutID: workoutID, eventID: eventID, occurredAt: Date(timeIntervalSince1970: ended))
        }
        for workoutID in ["evening", "morning"] {
            _ = try await NotificationPersistenceTestSupport.finalize(
                database: database, workoutID: workoutID, finalizedAt: Date(timeIntervalSince1970: 40_000))
        }
        let store = SQLiteGameEventStore(database: database)
        #expect(try await store.unseen(limit: 1, for: .owner).outcomes.map(\.id) == [morning])
        // An app that is out refuses a page in any other order than this, and sorts it itself.
        let both = try await store.unseen(limit: 2, for: .owner)
        #expect(both.outcomes.map(\.id) == [evening, morning])
        #expect(both.items.sorted { $0.finishedBefore($1) }.map(\.id) == [morning, evening])
    }

    @Test("Unseen events are terminal-only, oldest-finalisation-first, and bounded")
    func terminalUnseenPaginationAndLookup() async throws {
        let database = try IronroadDatabase.inMemory()
        let firstID = "evt_10101010101010101010101010101010"
        let secondID = "evt_20202020202020202020202020202020"
        let pendingID = "evt_30303030303030303030303030303030"
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: "first",
            eventID: firstID,
            xpBySkill: [.chest: 100, .triceps: 50]
        )
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: "second",
            eventID: secondID
        )
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: "pending",
            eventID: pendingID
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: "first",
            finalizedAt: Date(timeIntervalSince1970: 40_000)
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: "second",
            finalizedAt: Date(timeIntervalSince1970: 30_000)
        )
        let store = SQLiteGameEventStore(database: database)

        let page = try await store.unseen(limit: 1, for: .owner)
        #expect(page.outcomes.map(\.id) == [secondID])
        #expect(page.unseenCount == 2)
        #expect(page.hasMore)
        let first = try #require(try await store.outcome(eventID: firstID, for: .owner))
        #expect(first.skillAwards.map(\.skill) == [.chest, .triceps])
        #expect(first.schemaVersion == 2)
        #expect(first.presentation.contentVersion == 3)
        #expect(first.progression?.asOf == first.finalizedAt)
        #expect(try await store.outcome(eventID: pendingID, for: .owner) == nil)
        #expect(try await store.outcome(
            eventID: "evt_00000000000000000000000000000000",
            for: .owner
        ) == nil)
        await #expect(throws: WorkoutOutcomeStoreError.validation) {
            try await store.unseen(limit: 0, for: .owner)
        }
        await #expect(throws: WorkoutOutcomeStoreError.validation) {
            try await store.unseen(limit: 51, for: .owner)
        }
    }

    @Test("A workout names its own result once that is settled, read or not, and to nobody else")
    func resultOfAWorkout() async throws {
        let database = try IronroadDatabase.inMemory()
        let results = ["first": "evt_10101010101010101010101010101010", "second": "evt_20202020202020202020202020202020",
                       "pending": "evt_30303030303030303030303030303030"]
        for (workoutID, eventID) in results {
            try await NotificationPersistenceTestSupport.score(database: database, workoutID: workoutID, eventID: eventID)
            guard workoutID != "pending" else { continue }
            _ = try await NotificationPersistenceTestSupport.finalize(
                database: database, workoutID: workoutID, finalizedAt: Date(timeIntervalSince1970: 40_000))
        }
        let store = SQLiteGameEventStore(database: database)
        #expect(try await store.resultID(ofWorkout: "first", for: .owner) == results["first"])
        _ = try await store.markSeen(eventID: try #require(results["second"]), at: Date(timeIntervalSince1970: 40_010), for: .owner)
        #expect(try await store.resultID(ofWorkout: "second", for: .owner) == results["second"])
        #expect(try await store.resultID(ofWorkout: "pending", for: .owner) == nil)
        #expect(try await store.resultID(ofWorkout: "never", for: .owner) == nil)
        #expect(try await store.resultID(ofWorkout: "first", for: UserID("another")) == nil)
    }

    @Test("Seen acknowledgement stores the first timestamp and survives reopen")
    func seenIsMonotonicAndPersistent() async throws {
        let path = NSTemporaryDirectory() + "event-seen-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        let eventID = "evt_40404040404040404040404040404040"
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: "seen-workout",
            eventID: eventID
        )
        let original = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: "seen-workout",
            finalizedAt: Date(timeIntervalSince1970: 30_000)
        )
        let store = SQLiteGameEventStore(database: database)
        let firstSeenAt = Date(timeIntervalSince1970: 30_010)
        let first = try #require(
            try await store.markSeen(eventID: eventID, at: firstSeenAt, for: .owner)
        )
        let retry = try #require(
            try await store.markSeen(
                eventID: eventID,
                at: Date(timeIntervalSince1970: 30_020),
                for: .owner
            )
        )
        #expect(first.seenAt == firstSeenAt)
        #expect(retry.seenAt == firstSeenAt)
        #expect(retry.presentation == original.presentation)
        #expect(try await store.unseen(limit: 20, for: .owner).outcomes.isEmpty)

        let reopened = SQLiteGameEventStore(
            database: try IronroadDatabase(path: path)
        )
        #expect(try await reopened.outcome(eventID: eventID, for: .owner)?.seenAt == firstSeenAt)
        #expect(try await reopened.markSeen(
            eventID: "evt_00000000000000000000000000000000",
            at: firstSeenAt,
            for: .owner
        ) == nil)
        await #expect(throws: WorkoutOutcomeStoreError.validation) {
            try await reopened.markSeen(
                eventID: eventID,
                at: Date(timeIntervalSince1970: 29_999),
                for: .owner
            )
        }
    }

    @Test("A terminal event missing relational content is reported as corruption")
    func corruptionIsNotHiddenAsNotFound() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_50505050505050505050505050505050"
        try await NotificationPersistenceTestSupport.score(
            database: database,
            workoutID: "corrupt-event",
            eventID: eventID
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: "corrupt-event",
            finalizedAt: Date(timeIntervalSince1970: 30_000)
        )
        try await database.writer.write { db in
            try db.execute(
                sql: "DELETE FROM game_event_presentation WHERE event_id = ?",
                arguments: [eventID]
            )
        }

        let store = SQLiteGameEventStore(database: database)
        await #expect(throws: WorkoutOutcomeStoreError.corruption) {
            try await store.outcome(eventID: eventID, for: .owner)
        }
        await #expect(throws: WorkoutOutcomeStoreError.corruption) {
            try await store.unseen(limit: 20, for: .owner)
        }
    }
}
