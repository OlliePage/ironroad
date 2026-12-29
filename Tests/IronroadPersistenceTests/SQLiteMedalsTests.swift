import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Gold, silver and bronze from what has been recorded")
struct SQLiteMedalsTests {
    private typealias Runs = SQLiteActivityTrackStoreTests

    private static func activity(_ number: Int) -> String { "activity-health-\(Runs.uuid(number))" }

    private static func words(_ holders: [MedalHolder]?) -> [String] { (holders ?? []).map(MedalWords.title) }

    /// Each entry in the Log with what it holds, as its row and its page ask.
    private static func held(_ world: Runs.World, _ ids: [String], for user: UserID = .owner) async throws -> [String: [String]] {
        let all = try await world.store.medals(among: ids, for: user)
        for id in ids {
            let page = try await world.store.medals(among: [id], for: user)
            #expect(page[id] == all[id])
        }
        return all.mapValues { words($0) }
    }

    @Test("A run of each source, a row and a swim have theirs, in the Log and in History, and a lift has none")
    func everySource() async throws {
        let world = try Runs.World()
        try await world.run(1, hoursAgo: 90, seconds: 1_700)
        try await world.older(2, hoursAgo: 900, seconds: 1_800)
        try await world.run(3, hoursAgo: 30, seconds: 1_900)
        for (number, seconds) in [(4, 480.0), (5, 500)] { try await world.run(number, hoursAgo: Double(number), metres: 2_000, seconds: seconds, .rowing) }
        for (number, seconds) in [(6, 900.0), (7, 880)] { try await world.run(number, hoursAgo: Double(number), metres: 750, seconds: seconds, .swimming) }
        try await world.workout("hevy", hoursAgo: 60, sets: [("normal", 5_000, 1_650)])
        try await world.workout("lift", hoursAgo: 60, template: "3BC06AD3", sets: [("normal", 5_000, 1_000)])

        let ids = (1...7).map(Self.activity) + ["hevy", "lift"]
        #expect(try await Self.held(world, ids) == [
            "hevy": ["Gold, 5 km"], Self.activity(1): ["Silver, 5 km"], Self.activity(4): ["Gold, 2,000 m"], Self.activity(7): ["Gold, 750 m"],
        ])
        // The third is from before Ironroad. It is in no Log and still holds its place.
        let runs = try await world.history().items
        #expect(runs.map(\.id) == [Self.activity(3), "set-hevy-0-0", Self.activity(1), "outing-\(Runs.uuid(2))"])
        #expect(runs.map(\.medal) == [nil, .gold, .silver, .bronze])
        #expect(runs.map(\.workoutID) == [Self.activity(3), "hevy", Self.activity(1), "outing-\(Runs.uuid(2))"])
        #expect(runs.allSatisfy { $0.distance == 5_000 })
        // Worked out from every run, whichever page they are on.
        #expect(try await world.history(limit: 1, before: "set-hevy-0-0").items.map(\.medal) == [.silver])
        #expect(try await world.history(for: Runs.friend).items.isEmpty)
        #expect(try await Self.held(world, ids, for: Runs.friend) == [:])
    }

    @Test("Five times 1 km in one workout is one medal at 1 km, and nothing at 5 km")
    func intervals() async throws {
        let world = try Runs.World()
        try await world.run(1, hoursAgo: 20, metres: 1_000, seconds: 300)
        try await world.run(2, hoursAgo: 30, seconds: 1_700)
        try await world.workout("intervals", hoursAgo: 10, sets: (0..<5).map { ("normal", 1_000, 280 + Double($0)) })
        #expect(try await Self.held(world, ["intervals", Self.activity(1), Self.activity(2)]) == ["intervals": ["Gold, 1 km"]])
        #expect(try await world.history().items.filter { $0.medal != nil }.map(\.id) == ["set-intervals-0-0"])
    }

    @Test("When the gold is deleted from the Log the others move up")
    func deleted() async throws {
        let world = try Runs.World()
        for (number, seconds) in [(1, 1_600.0), (2, 1_700), (3, 1_800)] { try await world.run(number, hoursAgo: Double(number) * 24, seconds: seconds) }
        let ids = (1...3).map(Self.activity)
        #expect(try await Self.held(world, ids) == [ids[0]: ["Gold, 5 km"], ids[1]: ["Silver, 5 km"]])
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Runs.now })
        #expect(try await log.removeWorkout(id: ids[0], for: .owner))
        #expect(try await Self.held(world, ids) == [ids[1]: ["Gold, 5 km"]])
        #expect(try await world.history().items.map(\.medal) == [.gold, nil])
        #expect(try await world.store.win(ofActivity: ids[0], .running, for: .owner) == nil)
    }

    @Test("One run from two devices is one effort, whoever sent it and however far each says it was")
    func twoDevices() async throws {
        let world = try Runs.World()
        try await world.older(1, hoursAgo: 40, metres: 4_800)
        try await world.older(2, hoursAgo: 40, later: 1, metres: 4_900)
        #expect(try await world.history().items.map(\.id) == ["outing-\(Runs.uuid(1))"])
        // Nine per cent apart and still both 5 km: a correction, and the last one stands.
        try await world.older(3, hoursAgo: 40, later: 2, metres: 5_240)
        #expect(try await world.history().items.map(\.id) == ["outing-\(Runs.uuid(3))"])
        #expect(try await world.history().items.map(\.medal) == [nil])
        // The server has this one under another ID.
        try await world.run(4, hoursAgo: 20, seconds: 1_600)
        try await world.older(5, hoursAgo: 20, later: 1, metres: 5_240, seconds: 1_600)
        #expect(try await world.history().items.map(\.id) == [Self.activity(4), "outing-\(Runs.uuid(3))"])
        #expect(try await world.history().items.map(\.medal) == [.gold, nil])
    }

    @Test("What a run has won is told with its receipt's ID, the same each time, and a doubtful copy of it has no place")
    func wins() async throws {
        let world = try Runs.World()
        try await world.run(1, hoursAgo: 72, seconds: 1_900)
        #expect(try await world.store.win(ofActivity: Self.activity(1), .running, for: .owner) == nil)
        try await world.run(2, hoursAgo: 48, seconds: 1_800)
        let first = try #require(try await world.store.win(ofActivity: Self.activity(2), .running, for: .owner))
        #expect(first.medal == .gold && first.story == .first && first.workouts == 2)
        try await world.run(3, hoursAgo: 24, seconds: 1_700)
        let second = try #require(try await world.store.win(ofActivity: Self.activity(3), .running, for: .owner))
        #expect(second.story == .fastest(place: 1, of: 3))
        #expect(second.before.map(\.effort.id) == [Self.activity(2)] && second.after.map(\.effort.id) == [Self.activity(3), Self.activity(2)])
        #expect(try await world.store.win(ofActivity: Self.activity(3), .running, for: .owner) == second)
        #expect(try await world.store.win(ofActivity: Self.activity(3), .running, for: Runs.friend) == nil)

        #expect(try await world.run(4, hoursAgo: 24, later: 20, seconds: 1_690)?.linkState == .pending)
        #expect(try await world.store.win(ofActivity: Self.activity(3), .running, for: .owner) == second)
        #expect(try await Self.held(world, [Self.activity(3), Self.activity(4)]) == [Self.activity(3): ["Gold, 5 km"]])
    }

    /// Six hundred runs over two years, each sent to the diaries too.
    @Test("The Log and History are quick with 600 runs")
    func speed() async throws {
        let world = try Runs.World()
        try await world.database.writer.write { db in
            for number in 0..<600 {
                let id = String(format: "8f2b41c0-7e9d-4a65-83ba-%012x", number), start = Runs.now.timeIntervalSince1970 - Double(number) * 90_000
                let metres = [3_000.0, 5_000, 6_000, 8_200, 10_000][number % 5], seconds = metres * (0.32 + Double(number % 37) / 500)
                let track = "[" + (1...Int(seconds / 10)).map { "\(Double($0) * 30)" }.joined(separator: ",") + "]"
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', ?, 'earned', ?)",
                               arguments: ["activity-health-" + id, start])
                try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at) VALUES ('owner', ?, 'Outdoor run', ?, ?)",
                               arguments: ["activity-health-" + id, start, start + seconds])
                try Self.insert(db, "activity", ["activity_id": "activity-health-" + id, "activity_type": "running", "scored_record_id": "health-" + id], at: start)
                try Self.insert(db, "activity_record", [
                    "record_id": "health-" + id, "activity_id": "activity-health-" + id, "source": "health", "source_workout_id": id,
                    "activity_type": "running", "window_start": start, "window_end": start + seconds, "active_seconds": seconds,
                    "distance_metres": metres, "link_state": "founding"], at: start)
                try Self.insert(db, "activity_track", ["record_id": "health-" + id, "metres_json": track, "activity_type": "running"], at: start)
                try Self.insert(db, "diary_outing", ["outing_id": id, "kind": "running", "started_at": start, "ended_at": start + seconds,
                                                     "duration_seconds": seconds, "distance_metres": metres, "payload_json": "{}"], at: start)
            }
        }
        let ids = (0..<200).map { String(format: "activity-health-8f2b41c0-7e9d-4a65-83ba-%012x", $0) }
        let clock = ContinuousClock()
        var log = Duration.seconds(9), history = Duration.seconds(9)
        // A busy Mac gets more goes. Work that grows with every run is slow in all of them.
        for go in 0..<40 where go < 5 || max(log, history) >= .seconds(2) {
            log = min(log, try await clock.measure { _ = try await world.store.medals(among: ids, for: .owner) })
            var count = 0
            history = min(history, try await clock.measure { count = try await world.history().items.count })
            #expect(count == 200)
        }
        print("medals with 600 runs: the Log \(log), History \(history)")
        // Not optimised here, and the server is. A release tests and archives at once, which made this half a
        // second on 28 December 2026: the limit is for work that grows with every run, not for a busy Mac.
        #expect(log < .seconds(2) && history < .seconds(2))
    }

    /// One row, with whatever its table wants and this test does not care about.
    private static func insert(_ db: Database, _ table: String, _ values: [String: (any DatabaseValueConvertible)?], at instant: Double) throws {
        var values = values
        values["user_id"] = "owner"
        for column in try db.columns(in: table) where column.isNotNull && column.defaultValueSQL == nil && values[column.name] == nil {
            values[column.name] = switch column.type.uppercased() {
            case "TEXT": "x"
            case "INTEGER": 1
            default: instant
            }
        }
        let names = values.keys.sorted()
        try db.execute(sql: "INSERT INTO \(table) (\(names.joined(separator: ", "))) VALUES (\(names.map { _ in "?" }.joined(separator: ", ")))",
                       arguments: StatementArguments(names.map { values[$0] ?? nil }))
    }
}
