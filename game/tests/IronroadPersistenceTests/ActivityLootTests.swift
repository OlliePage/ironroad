import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// An activity's loot is rolled once, when it settles, and waits in a chest
/// until the player opens it from the Log.
@Suite("An activity's chest")
struct ActivityLootTests {
    private func logHevyWorkout(_ database: IronroadDatabase) throws {
        try database.writer.write { db in
            let end = t0.addingTimeInterval(5400)
            try claimAward(workoutID: "w", kind: .earned, occurredAt: end, in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(id: "w", title: "Full body", startedAt: t0, endedAt: end, attributions: [],
                                     exercises: [], detailsAvailable: true, detailMessage: nil),
                scoringVersion: 6, to: db, for: .owner)
        }
    }

    private func replayEverything(_ database: IronroadDatabase) throws {
        try database.writer.write { db in
            _ = try performReplay(anchor: nil, reason: .devReplay, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
        }
    }

    /// One of these runs wins a clue scroll and, among the Apple Health ones, the
    /// next completes it, which puts the clue's reward in that run's chest as well.
    @Test("It holds what the activity's stored rolls won, beside the reward of a clue scroll it completed",
          arguments: [(ActivitySource.health, 1), (.hevy, 0)])
    func chestHoldsWhatTheRollsWon(source: ActivitySource, cluesCompleted: Int) throws {
        let database = try IronroadDatabase.inMemory()
        let runs = (0..<12).map { fullSizeRun($0, source: source, later: Double($0) * 1_800) }
        for run in runs { try arrive(run, database) }
        for moment in ["as recorded", "after a replay"] {
            var filled = 0, clues = 0
            for run in runs {
                let won = try lootWon(by: run.activityID, database), held = try chest(of: run.activityID, database)
                let completed = try database.writer.read { db in
                    try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM clue_scroll WHERE completed_workout_id = ?", arguments: [run.activityID]) ?? 0
                }
                #expect(held.filter(won.contains) == won, "\(run.activityID) \(moment)")
                #expect(held.count == won.count + completed, "\(run.activityID) \(moment)")
                if !won.isEmpty { filled += 1 }
                clues += completed
            }
            #expect(filled > 0, "none of these runs won anything, so nothing was compared")
            #expect(clues == cluesCompleted)
            try replayEverything(database)
        }
    }

    /// Backpay is XP only (owner decision 2), so it stores no rolls, and a
    /// replay must not draw any for it.
    @Test("Backpay brings no chest, even for a recording that would have won one")
    func backpayBringsNoChest() throws {
        let run = try recordingThatWins { fullSizeRun($0, source: .health) }
        let database = try IronroadDatabase.inMemory()
        let cause = try database.writer.write { db in
            let resolution = try resolveActivity(run, causeKey: "test:backpay", recordedAt: run.record.occurredAt,
                                                 settleImmediately: false, bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
            try performReplay(anchor: resolution.replayAnchor, reason: .activityRevision, now: t0.addingTimeInterval(86_400), in: db, for: .owner)
            return try settleActivity(run.activityID, now: t0.addingTimeInterval(86_400), waive: true,
                                      bodyMassResolver: { _, _, _ in nil }, in: db, for: .owner)
        }
        #expect(cause == .waived)
        try replayEverything(database)
        #expect(try chest(of: run.activityID, database).isEmpty)
    }

    /// Every chest has to be offered on an entry the Log lists, or it can
    /// never be opened.
    private func expectEveryChestOnAnEntry(_ database: IronroadDatabase, parent: String?,
                                           sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let entries = Set(try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 20, for: .owner).map(\.id))
        let chests = try await SQLiteSessionDropStore(database: database).list(for: .owner).bundles
        #expect(!chests.isEmpty, sourceLocation: sourceLocation)
        for chest in chests {
            #expect(chest.parentWorkoutID == parent, "\(chest.workoutID)", sourceLocation: sourceLocation)
            #expect(entries.contains(chest.parentWorkoutID ?? chest.workoutID), "\(chest.workoutID)", sourceLocation: sourceLocation)
        }
    }

    /// Keeps an entry as it stands, which is when its place in the Log is fixed.
    private func save(_ activityID: String, _ database: IronroadDatabase) async throws {
        let saved = try await database.writer.write { db in
            try captureInitialEnergyHistory(source: .init(kind: "award", id: activityID, capturedAt: t0.addingTimeInterval(9000)),
                                            in: db, for: .owner)
        }
        #expect(saved)
    }

    @Test("An activity inside a Hevy workout has its chest on that workout's entry", arguments: [false, true])
    func heldActivitysChestIsOnTheWorkout(savedAsItStood: Bool) async throws {
        let row = try recordingThatWins { fullSizeRun($0, source: .hevy) }
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(database)
        try arrive(row, database)
        if savedAsItStood { try await save(row.activityID, database) }
        try await expectEveryChestOnAnEntry(database, parent: "w")

        // Without its workout the activity has an entry of its own again.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'w'", arguments: [t0.addingTimeInterval(9000).timeIntervalSince1970])
        }
        try await expectEveryChestOnAnEntry(database, parent: nil)
    }

    @Test("An Apple Health activity keeps its chest until a Hevy row takes it inside a workout")
    func healthActivitysChestFollowsItsEntry() async throws {
        let run = try recordingThatWins { fullSizeRun($0, source: .health) }
        for savedAsItStood in [false, true] {
            let database = try IronroadDatabase.inMemory()
            try logHevyWorkout(database)
            try arrive(run, database)
            try await expectEveryChestOnAnEntry(database, parent: nil)
            if savedAsItStood { try await save(run.activityID, database) }
            let joined = try arrive(fullSizeRun(0, source: .hevy), database)
            #expect(joined.kind == .linked(activityID: run.activityID, revision: 2))
            try await expectEveryChestOnAnEntry(database, parent: savedAsItStood ? nil : "w")
        }
    }

    /// Runs an hour apart, from the hour after the Hevy workout ends.
    private func laterRuns(_ count: Int) -> [ActivityAwardRequest] {
        (0..<count).map {
            healthRow("health-later-\($0)", activity: .running, start: 7200 + Double($0) * 3600, active: 1800, metres: 5000, duration: 1800)
        }
    }

    /// A chest never expires, and the Log is where it is opened.
    @Test("However old it is, an entry stays in the Log while its chest is shut")
    func aShutChestKeepsItsEntryInTheLog() async throws {
        let database = try IronroadDatabase.inMemory()
        let runs = laterRuns(12)
        for run in runs { try arrive(run, database) }
        let won = try runs.map(\.activityID).filter { try !chest(of: $0, database).isEmpty }
        let newest = runs.suffix(3).map(\.activityID)
        let listed = runs.map(\.activityID).filter { newest.contains($0) || won.contains($0) }
        try #require(listed.count > 3 && listed.count < 12, "one to keep and one to leave out, or this proves nothing")

        let log = SQLiteWorkoutHistoryStore(database: database, constants: WorkoutHistoryConstants(recentWorkoutLimit: 3))
        #expect(try await log.recentWorkouts(limit: 3, for: .owner).map(\.id) == listed.reversed())
        #expect(try await log.recentWorkouts(limit: 3, for: UserID("somebody-else")).isEmpty)

        let oldest = try #require(won.first { !newest.contains($0) })
        _ = try await SQLiteSessionDropStore(database: database).open(workoutID: oldest, at: t0.addingTimeInterval(86_400), for: .owner)
        #expect(try await log.recentWorkouts(limit: 3, for: .owner).map(\.id) == listed.filter { $0 != oldest }.reversed())
    }

    @Test("A workout stays in the Log for the chest of the run inside it")
    func aHeldRunsChestKeepsItsWorkoutInTheLog() async throws {
        let row = try recordingThatWins { fullSizeRun($0, source: .hevy) }
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(database)
        try arrive(row, database)
        let later = laterRuns(2)
        for run in later { try arrive(run, database) }
        let drops = SQLiteSessionDropStore(database: database)
        for run in later { _ = try await drops.open(workoutID: run.activityID, at: t0.addingTimeInterval(86_400), for: .owner) }

        let log = SQLiteWorkoutHistoryStore(database: database, constants: WorkoutHistoryConstants(recentWorkoutLimit: 1))
        #expect(try await log.recentWorkouts(limit: 1, for: .owner).map(\.id) == [later[1].activityID, "w"])
        _ = try await drops.open(workoutID: row.activityID, at: t0.addingTimeInterval(86_400), for: .owner)
        #expect(try await log.recentWorkouts(limit: 1, for: .owner).map(\.id) == [later[1].activityID])
    }

    @Test("Opening it puts what it held in the bag, once")
    func openingItFillsTheBag() async throws {
        let row = try recordingThatWins { fullSizeRun($0, source: .hevy) }
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(database)
        try arrive(row, database)
        let won = try lootWon(by: row.activityID, database).map { SessionDropItemPayload(itemID: $0.itemID.rawValue, quantity: $0.quantity) }
        let store = SQLiteSessionDropStore(database: database)
        for duplicate in [false, true] {
            guard case let .opened(answer) = try await store.open(workoutID: row.activityID, at: t0.addingTimeInterval(9000), for: .owner)
            else { Issue.record("the chest did not open"); return }
            #expect(answer.items == won)
            #expect(answer.duplicate == duplicate)
        }
        let bag = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT item_id, quantity FROM bag_item ORDER BY item_id")
                .map { SessionDropItemPayload(itemID: $0["item_id"], quantity: $0["quantity"]) }
        }
        #expect(bag == won)
        #expect(try await store.list(for: .owner).bundles.map(\.state) == [.opened])
    }
}
