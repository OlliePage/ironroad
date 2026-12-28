import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The distance track beside a recorded run")
struct SQLiteActivityTrackStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let friend = try! UserID("friend")

    private static func uuid(_ number: Int) -> String { "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3" + String(format: "%02x", number) }

    private struct World {
        let database: IronroadDatabase
        let store: SQLiteActivityTrackStore

        init() throws {
            database = try IronroadDatabase.inMemory()
            store = SQLiteActivityTrackStore(database: database)
            try database.writer.write { db in
                for (user, letter) in [(UserID.owner, "a"), (friend, "b")] {
                    try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
            }
        }

        /// A half-hour run, as Apple Health's copy of it arrives.
        @discardableResult
        func run(_ number: Int, hoursAgo: Double, later: Double = 0, metres: Double? = 5_000,
                 for user: UserID = .owner) async throws -> HealthActivityReceiptPayload? {
            let start = now.addingTimeInterval(-hoursAgo * 3_600 + later)
            let sent = HealthActivitySubmission(
                submissionID: "health-\(uuid(number))", workoutUUID: uuid(number), sourceRevision: 1, activity: .running,
                startedAt: start, endedAt: start.addingTimeInterval(1_800), activeSeconds: 1_800, distanceMetres: metres,
                averageWatts: nil, method: metres == nil ? .durationEstimate : .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            switch try await SQLiteHealthActivityStore(database: database)
                .record(sent, record: HealthActivities.validate(sent, now: now), receivedAt: now, for: user) {
            case .recorded(let receipt), .duplicate(let receipt): return receipt
            case .conflict: return nil
            }
        }

        func save(_ number: Int, hoursAgo: Double, later: Double = 0, metres: Double = 5_000, typed: Bool = false,
                  activity: ActivityType = .running, for user: UserID = .owner) async throws -> ActivityTrackSaving {
            let start = now.addingTimeInterval(-hoursAgo * 3_600 + later)
            let track = ActivityTrackSubmission(
                recordID: "health-\(uuid(number))", runID: uuid(number), activity: activity, startedAt: start,
                endedAt: start.addingTimeInterval(1_800), activeSeconds: 1_800, distanceMetres: metres, isIndoor: typed,
                distanceSource: typed ? .typed : .gps, metres: typed ? [] : (1...180).map { Double($0) * metres / 180 })
            #expect(track.validate() == nil)
            return try await store.save(track, body: APIJSONCoding.encode(track), receivedAt: now, for: user)
        }

        func answer(_ number: Int, _ answer: ActivityAnswer) async throws {
            _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
                .answer(recordID: "health-\(uuid(number))", ActivityAnswerRequest(answer: answer), answeredAt: now, for: .owner)
        }

        func history(limit: Int = 200, before: String? = nil, for user: UserID = .owner) async throws -> RunHistoryPayload {
            try #require(try await store.history(kind: .running, limit: limit, before: before, for: user))
        }

        /// Every row of every table.
        func everything(except left: Set<String> = []) async throws -> [String: [SQLiteTestRowSnapshot]] {
            try await database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'").filter { !left.contains($0) }
                    .reduce(into: [:]) { $0[$1] = try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \"\($1)\" ORDER BY rowid") }
            }
        }
    }

    @Test("A track is kept once, beside a run that is here and is about as long, and pays nothing")
    func answers() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        let before = try await world.everything(except: ["activity_track"])
        #expect(try await world.save(1, hoursAgo: 1, metres: 4_700) == .distanceDisagrees)
        #expect(try await world.save(2, hoursAgo: 9) == .noSuchRun)
        #expect(try await world.save(1, hoursAgo: 1, activity: .walking) == .noSuchRun)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner) == nil)

        #expect(try await world.save(1, hoursAgo: 1) == .recorded)
        let kept = try await world.everything()
        #expect(try await world.save(1, hoursAgo: 1) == .duplicate)
        #expect(try await world.save(1, hoursAgo: 1, metres: 5_001) == .conflict)
        #expect(try await world.everything() == kept)
        #expect(try await world.everything(except: ["activity_track"]) == before)
        let track = try #require(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner))
        #expect(track.metres.count == 180 && track.metres.last == 5_000 && track.activeSeconds == 1_800 && track.stepSeconds == 10)
    }

    @Test("Two players with the same record ID never see each other's")
    func twoPlayers() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        #expect(try await world.save(1, hoursAgo: 1, for: Self.friend) == .noSuchRun)
        #expect(try await world.save(1, hoursAgo: 1) == .recorded)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: Self.friend) == nil)
        #expect(try await world.history(for: Self.friend) == RunHistoryPayload(items: [], next: nil))
        let mine = try #require(try await world.history().items.first)
        #expect(try await world.store.history(kind: .running, limit: 10, before: mine.id, for: Self.friend) == nil)

        // The routes keep an ID to one player. The database would let both hold
        // it, and each still reads and writes only their own.
        let theirs = try #require(try await world.run(2, hoursAgo: 2, metres: 4_000, for: Self.friend))
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET record_id = ? WHERE user_id = 'friend'", arguments: ["health-\(Self.uuid(1))"])
            try db.execute(sql: "UPDATE activity SET scored_record_id = ? WHERE user_id = 'friend'", arguments: ["health-\(Self.uuid(1))"])
        }
        #expect(try await world.save(1, hoursAgo: 2, metres: 4_000, for: Self.friend) == .recorded)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: Self.friend)?.distanceMetres == 4_000)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner)?.distanceMetres == 5_000)
        #expect(try await world.history(for: Self.friend).items.map(\.id) == [theirs.activityID])
        #expect(try await world.history().items == [mine])
    }

    /// Health's copy can reach the server before Ironroad has sent the run
    /// itself, which is then answered as a repeat and never stored.
    @Test("A track whose run is here under another ID is kept under that one")
    func underTheOtherID() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        #expect(try await world.run(2, hoursAgo: 1, later: 1)?.duplicate == true)
        #expect(try await world.save(2, hoursAgo: 1, later: 1) == .recorded)
        #expect(try await world.save(2, hoursAgo: 1, later: 1) == .duplicate)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner) != nil)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(2))", for: .owner) == nil)
        #expect(try await world.save(2, hoursAgo: 1, later: 3) == .noSuchRun)
    }

    @Test("One waiting on Same activity? is no run of its own, and its track is offered once the answer is Same")
    func waiting() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        #expect(try await world.run(2, hoursAgo: 1, later: 20)?.linkState == .pending)
        #expect(try await world.save(2, hoursAgo: 1, later: 20) == .recorded)
        #expect(try await world.history().items.map(\.hasTrack) == [false])
        #expect(try await world.history().items.map(\.source) == ["health"])
        try await world.answer(2, .same)
        let runs = try await world.history().items
        #expect(runs.map(\.id) == ["activity-health-\(Self.uuid(1))"] && runs.map(\.source) == ["ironroad"])
        #expect(runs.map(\.recordID) == ["health-\(Self.uuid(2))"] && runs.map(\.hasTrack) == [true])
    }

    /// Ollie, 28 December 2026: a race's clock does not stop for a pause.
    @Test("A run with ten minutes of rest in it is raced by the whole time it took")
    func restsCount() async throws {
        let world = try World(), start = Self.now.addingTimeInterval(-7_200), id = Self.uuid(1)
        let run = HealthActivitySubmission(
            submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running, startedAt: start,
            endedAt: start.addingTimeInterval(2_400), activeSeconds: 1_800, distanceMetres: 5_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await SQLiteHealthActivityStore(database: world.database)
            .record(run, record: HealthActivities.validate(run, now: Self.now), receivedAt: Self.now, for: .owner)
        let item = try #require(try await world.history().items.first)
        #expect(item.activeSeconds == 1_800 && item.raceSeconds == 2_400)

        let metres = (1...240).map { Double($0 <= 90 ? $0 : max(90, $0 - 60)) * 5_000 / 180 }
        let track = ActivityTrackSubmission(
            recordID: "health-\(id)", runID: id, activity: .running, startedAt: start, endedAt: start.addingTimeInterval(2_400),
            activeSeconds: 1_800, distanceMetres: 5_000, isIndoor: false, distanceSource: .gps, metres: metres)
        #expect(try await world.store.save(track, body: APIJSONCoding.encode(track), receivedAt: Self.now, for: .owner) == .recorded)
        let kept = try #require(try await world.store.track(recordID: "health-\(id)", for: .owner))
        #expect(kept.raceSeconds == 2_400 && kept.metres[89] == 2_500 && kept.metres[149] == 2_500 && kept.metres[239] == 5_000)
    }

    @Test("The runs there are to race come newest first, a page at a time, each once")
    func history() async throws {
        let world = try World()
        for number in 1...5 { try await world.run(number, hoursAgo: Double(number)) }
        // The same half hour again, which the player says was another run.
        try await world.run(6, hoursAgo: 3)
        try await world.run(7, hoursAgo: 3, metres: 4_000)
        try await world.answer(7, .separate)
        try await world.run(8, hoursAgo: 8, metres: nil)
        #expect(try await world.save(2, hoursAgo: 2) == .recorded)
        #expect(try await world.save(4, hoursAgo: 4, typed: true) == .recorded)

        var pages: [[RunHistoryItem]] = [], next: String?
        repeat {
            let page = try await world.history(limit: 2, before: next)
            pages.append(page.items)
            next = page.next
        } while next != nil
        let runs = pages.flatMap { $0 }
        #expect(pages.map(\.count) == [2, 2, 2])
        #expect(runs.map(\.id) == [1, 2, 7, 3, 4, 5].map { "activity-health-\(Self.uuid($0))" })
        #expect(runs.map(\.hasTrack) == [false, true, false, false, false, false])
        #expect(runs.map(\.source) == ["health", "ironroad", "health", "health", "ironroad", "health"])
        #expect(runs[0].startedAt == Self.now.addingTimeInterval(-3_600) && runs[0].distanceMetres == 5_000)

        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        #expect(try await log.workout(id: runs[1].id, for: .owner)?.badge == "ironroad")
        #expect(try await log.recentWorkouts(limit: 10, for: .owner).first { $0.id == runs[1].id }?.badge == "ironroad")
        #expect(try await log.recentWorkouts(limit: 10, for: .owner).first { $0.id == runs[1].id }?.pictureTemplateID
                == ActivityType.running.pictureTemplateID, "a run is shown with the picture of running")
        #expect(try await log.removeWorkout(id: runs[1].id, for: .owner))
        #expect(try await world.history().items.map(\.id) == [1, 7, 3, 4, 5].map { "activity-health-\(Self.uuid($0))" })
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(2))", for: .owner) == nil)
        // A page asked for after its last run was deleted still follows on.
        #expect(try await world.history(before: runs[1].id).items.count == 4)
    }

    @Test("The migration adds one empty table to a database in use, and changes no other row")
    func migration() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        try await world.run(2, hoursAgo: 1, later: 20)
        // Later migrations are already in the list of those that have run, so its order changes.
        let others = ["activity_track", "grdb_migrations"]
        let before = try await world.everything(except: Set(others)), totals = try await skillTotals(world.database)
        #expect(totals.values.contains { $0 > 0 })
        try await world.database.writer.write { db in
            try db.execute(sql: "DROP TABLE activity_track; DELETE FROM grdb_migrations WHERE identifier = 'v97-activity-track'")
        }
        try IronroadDatabase.migrator.migrate(world.database.writer)
        let after = try await world.everything()
        #expect(after["activity_track"] == [])
        #expect(after.filter { !others.contains($0.key) } == before)
        #expect(try await skillTotals(world.database) == totals)
    }
}
