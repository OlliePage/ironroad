import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

struct SQLiteLoggedWorkoutStoreTests {
    /// 18:00 on an evening. Every time below is minutes after it.
    private static let six = Date(timeIntervalSince1970: 1_798_000_000)
    private static func at(_ minutes: Double) -> Date { six.addingTimeInterval(minutes * 60) }
    private static func between(_ start: Double, _ end: Double) -> DateInterval { DateInterval(start: at(start), end: at(end)) }
    private static let friend = try! UserID("friend")

    private struct World {
        let database: IronroadDatabase
        let store: SQLiteLoggedWorkoutStore

        init(_ database: IronroadDatabase) throws {
            self.database = database
            store = SQLiteLoggedWorkoutStore(database: database)
            try database.writer.write { db in
                for (user, letter) in [(UserID.owner, "a"), (friend, "b")] {
                    try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
            }
        }

        /// Keeps a workout as the route does: the bytes, and the accepted times.
        @discardableResult
        func log(_ letter: Character, _ start: Double, _ end: Double, routineID: String? = nil, title: String = "Upper",
                 endedAt: Date? = nil, keepBoth: Bool = false, for user: UserID = .owner) async throws -> LoggedWorkoutRecording {
            let sent = submission(letter, start, end, routineID: routineID, title: title)
            let accepted = LoggedWorkoutSubmission(
                schemaVersion: 1, id: sent.id, routineID: sent.routineID, title: sent.title, startedAt: sent.startedAt,
                endedAt: endedAt ?? sent.endedAt, keepBoth: keepBoth, exercises: sent.exercises)
            return try await store.record(accepted, body: APIJSONCoding.encode(sent), receivedAt: at(end), for: user)
        }

        /// Puts a scored workout in the Log, as scoring leaves it.
        func score(_ id: String, _ start: Double?, _ end: Double, title: String = "Evening",
                   exercises: [(template: String, sets: [LoggedSet])] = [("BENCH", [.init(kind: "normal", weightKilograms: 80, repetitions: 8)])],
                   deleted: Bool = false, for user: UserID = .owner) async throws {
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                               arguments: [user.rawValue, id, at(end).timeIntervalSince1970])
                try db.execute(sql: """
                    INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at, deleted_at) VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, id, title, start.map { at($0).timeIntervalSince1970 },
                                     at(end).timeIntervalSince1970, deleted ? 1 : nil])
                for (index, exercise) in exercises.enumerated() {
                    try db.execute(sql: """
                        INSERT INTO workout_exercise (user_id, workout_id, exercise_index, title, template_id) VALUES (?, ?, ?, ?, ?)
                        """, arguments: [user.rawValue, id, index, exercise.template, exercise.template])
                    for (setIndex, set) in exercise.sets.enumerated() {
                        try db.execute(sql: """
                            INSERT INTO workout_set (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, repetitions,
                                distance_metres, duration_seconds, is_scored) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
                            """, arguments: [user.rawValue, id, index, setIndex, set.kind, set.weightKilograms, set.repetitions,
                                             set.distanceMetres, set.durationSeconds])
                    }
                }
            }
        }

        func delete(_ id: String) async throws {
            try await database.writer.write {
                try $0.execute(sql: "UPDATE workout_log SET deleted_at = 1 WHERE workout_id = ?", arguments: [id])
            }
        }
    }

    private static func id(_ letter: Character) -> String { "3f2504e0-4f89-41d3-9a0c-0305e82c33a\(letter)" }

    private static func submission(_ letter: Character, _ start: Double, _ end: Double, routineID: String? = nil,
                                   title: String = "Upper") -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: 1, id: id(letter), routineID: routineID, title: title, startedAt: at(start), endedAt: at(end),
            keepBoth: false, exercises: [.init(templateID: "BENCH", title: "Bench", supersetID: nil, sets: [
                .init(kind: "normal", weightKilograms: 80, repetitions: 8),
            ])])
    }

    private func world() throws -> World { try World(.inMemory()) }

    @Test("The same bytes again are the same workout, and any others are a conflict")
    func recordsOnce() async throws {
        let world = try world()
        let body = try APIJSONCoding.encode(Self.submission("1", 0, 60))
        #expect(try await world.store.recording(of: Self.id("1"), body: body, for: .owner) == nil)
        #expect(try await world.log("1", 0, 60) == .recorded)
        #expect(try await world.log("1", 0, 60) == .duplicate)
        #expect(try await world.store.recording(of: Self.id("1"), body: body, for: .owner) == .duplicate)
        #expect(try await world.log("1", 0, 61) == .conflict)
        #expect(try await world.store.recording(of: Self.id("1"), body: body + Data(" ".utf8), for: .owner) == .conflict)
        #expect(try await world.store.stored(workoutID: "ironroad-" + Self.id("1"), for: .owner)?.endedAt == Self.at(60))
    }

    @Test("Another player's ID is a conflict, and their workout is not shown")
    func anotherPlayers() async throws {
        let world = try world()
        try await world.log("1", 0, 60)
        #expect(try await world.log("1", 0, 60, for: Self.friend) == .conflict)
        #expect(try await world.store.stored(workoutID: "ironroad-" + Self.id("1"), for: Self.friend) == nil)
        #expect(try await world.store.unclaimed(for: Self.friend) == [])
        #expect(try await world.store.liftInLog(sharing: Self.between(0, 60), except: "x", for: Self.friend) == nil)
    }

    @Test("A workout is still there, as sent, when the database is opened again")
    func survivesReopening() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            let first = try World(IronroadDatabase(path: path))
            try await first.log("1", 0, 60.5, routineID: "R1", endedAt: Self.at(60.25))
            try first.database.writer.close()
            let again = try World(IronroadDatabase(path: path))
            let stored = try #require(try await again.store.stored(workoutID: "ironroad-" + Self.id("1"), for: .owner))
            #expect(stored.submission == Self.submission("1", 0, 60.5, routineID: "R1"))
            #expect(stored.startedAt == Self.at(0))
            #expect(stored.endedAt == Self.at(60.25))
        }
    }

    @Test("A lift already there is found, whoever recorded it")
    func findsALiftInTheLog() async throws {
        let world = try world()
        func found(_ start: Double, _ end: Double, except: String = "x") async throws -> String? {
            try await world.store.liftInLog(sharing: Self.between(start, end), except: except, for: .owner)?.workoutID
        }
        #expect(try await found(0, 60) == nil)
        try await world.score("hevy", 0, 60, title: "Push")
        #expect(try await world.store.liftInLog(sharing: Self.between(15, 60), except: "x", for: .owner)
            == LiftInLog(workoutID: "hevy", title: "Push", startedAt: Self.at(0), endedAt: Self.at(60)))
        #expect(try await found(0, 60, except: "hevy") == nil)
        #expect(try await found(40, 100) == nil)
        // One with no start was an hour long, for want of anything better.
        try await world.score("no-start", nil, 260)
        #expect(try await found(205, 265) == "no-start")
        // Sent from another device, and still to be scored.
        try await world.log("2", 400, 460)
        #expect(try await found(400, 460) == "ironroad-" + Self.id("2"))
        // Once scored it is in the Log like any other, and found once.
        try await world.score("ironroad-" + Self.id("2"), 400, 460)
        #expect(try await found(400, 460) == "ironroad-" + Self.id("2"))
        try await world.delete("ironroad-" + Self.id("2"))
        #expect(try await found(400, 460) == nil)
    }

    @Test("Of two devices that send one lift at the same moment, only the first gets in")
    func twoDevicesAtOnce() async throws {
        let world = try world()
        async let phone = world.log("1", 0, 60)
        async let watch = world.log("2", 1, 61)
        let answers = try await [phone, watch]
        #expect(answers.filter { $0 == .recorded }.count == 1)
        #expect(answers.contains { if case .alreadyInLog = $0 { true } else { false } })
        #expect(try await world.store.unclaimed(for: .owner).count == 1)
        // The player may still want both, and another player's lift is nothing to do with it.
        #expect(try await world.log("3", 2, 62, keepBoth: true) == .recorded)
        #expect(try await world.log("4", 0, 60, for: Self.friend) == .recorded)
    }

    @Test("What is deleted, or is not a lift, is not a lift in the Log", arguments: [
        ("deleted", true, true), ("activity-1", false, true), ("derived-1", false, true), ("bare", false, false),
    ])
    func ignores(_ id: String, deleted: Bool, hasExercises: Bool) async throws {
        let world = try world()
        try await world.score(id, 0, 60, exercises: hasExercises ? [("BENCH", [.init(kind: "normal", repetitions: 8)])] : [],
                              deleted: deleted)
        #expect(try await world.store.liftInLog(sharing: Self.between(0, 60), except: "x", for: .owner) == nil)
    }

    @Test("Hevy's copy of a lift logged here is known, even after that lift was deleted")
    func marksARepeat() async throws {
        let world = try world()
        func repeats() async throws -> [String: String] {
            try await world.database.writer.read { db in
                try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: "SELECT * FROM logged_workout_repeat").map {
                    ($0["workout_id"] as String, $0["logged_workout_id"] as String)
                })
            }
        }
        func mark(_ id: String, _ start: Double, _ end: Double, sets: Int = 1, for user: UserID = .owner) async throws -> Bool {
            try await world.store.markRepeat(workoutID: id, sharing: Self.between(start, end), sets: sets, at: Self.at(end), for: user)
        }
        // A lift Hevy recorded is not one logged here.
        try await world.score("hevy", 0, 60)
        #expect(try await mark("copy", 0, 60) == false)
        try await world.log("1", 0, 60, keepBoth: true)
        #expect(try await mark("copy", 40, 100) == false)
        #expect(try await mark("copy", 0, 60, for: Self.friend) == false)
        #expect(try await repeats() == [:])
        #expect(try await mark("copy", 5, 62) == true)
        #expect(try await mark("copy", 5, 62) == true)
        let ours = "ironroad-" + Self.id("1")
        try await world.score(ours, 0, 60)
        try await world.delete(ours)
        #expect(try await mark("later", 0, 60) == true)
        #expect(try await repeats() == ["copy": ours, "later": ours])
    }

    @Test("Half of Hevy's sets must have been logged here, in one workout or in two")
    func aCopyHoldsHalfTheSets() async throws {
        let world = try world()
        func isRepeat(_ id: String, sets: Int) async throws -> Bool {
            try await world.store.markRepeat(workoutID: id, sharing: Self.between(0, 60), sets: sets, at: Self.at(60), for: .owner)
        }
        // Each of these has one set.
        try await world.log("1", 0, 25)
        #expect(try await isRepeat("three", sets: 3) == false)
        #expect(try await isRepeat("two", sets: 2) == true)
        try await world.log("2", 30, 60)
        #expect(try await isRepeat("four", sets: 4) == true)
        #expect(try await isRepeat("five", sets: 5) == false)
    }

    @Test("A workout nobody has started scoring is listed until somebody does")
    func unclaimed() async throws {
        let world = try world()
        try await world.log("2", 100, 160)
        try await world.log("1", 0, 60)
        let (first, second) = ("ironroad-" + Self.id("1"), "ironroad-" + Self.id("2"))
        #expect(try await world.store.unclaimed(for: .owner) == [first, second])
        #expect(try await world.store.unclaimed(for: .owner, limit: 1) == [first])
        #expect(try await SQLiteIngestLedger(database: world.database, user: .owner).claim(workoutID: first, staleAfter: 60))
        #expect(try await world.store.unclaimed(for: .owner) == [second])
    }

    @Test("Last time's sets are the newest workout's, as typed")
    func lastSets() async throws {
        let world = try world()
        let old: [LoggedSet] = [.init(kind: "normal", weightKilograms: 5, repetitions: 5)]
        let pullUps: [LoggedSet] = [.init(kind: "warmup", repetitions: 5), .init(kind: "normal", weightKilograms: 10, repetitions: 6)]
        let hold = [LoggedSet(kind: "failure", durationSeconds: 45)]
        let run = [LoggedSet(kind: "normal", durationSeconds: 95, distanceMetres: 400)]
        try await world.score("old", 0, 60, exercises: [("PULLUP", old), ("ROW", old)])
        try await world.score("new", 100, 160, exercises: [("PULLUP", pullUps), ("PLANK", hold), ("PULLUP", old), ("SPRINT", run)])
        try await world.score("gone", 200, 260, exercises: [("PULLUP", hold)], deleted: true)
        try await world.score("theirs", 200, 260, exercises: [("PULLUP", hold)], for: Self.friend)
        let last = try await world.store.lastSets(templateIDs: ["PULLUP", "ROW", "PLANK", "SPRINT", "NEVER"], for: .owner)
        #expect(last == [
            "PULLUP": TrainLastSets(doneAt: Self.at(160), sets: pullUps + old), "ROW": TrainLastSets(doneAt: Self.at(60), sets: old),
            "PLANK": TrainLastSets(doneAt: Self.at(160), sets: hold), "SPRINT": TrainLastSets(doneAt: Self.at(160), sets: run),
        ])
        #expect(try await world.store.lastSets(templateIDs: [], for: .owner) == [:])
    }

    @Test("A routine's last workouts are found by its ID here and by its title from Hevy")
    func runs() async throws {
        let world = try world()
        func score(_ letter: Character, _ start: Double, routineID: String?, title: String) async throws {
            try await world.log(letter, start, start + 60, routineID: routineID, title: title)
            try await world.score("ironroad-" + Self.id(letter), start, start + 60, title: title)
        }
        try await world.score("hevy-old", 0, 60, title: "Push")
        try await world.score("hevy-new", nil, 160, title: "Push")
        try await world.score("other", 200, 260, title: "Push day")
        try await world.score("gone", 200, 260, title: "Push", deleted: true)
        try await score("1", 300, routineID: "R1", title: "Renamed since")
        // The same title, but done from another routine.
        try await score("2", 400, routineID: "R2", title: "Push")
        try await world.log("3", 500, 560, routineID: "R1")
        #expect(try await world.store.runs(routineID: "R1", title: "Push", limit: 3, for: .owner) == [
            RoutineRun(workoutID: "ironroad-" + Self.id("1"), startedAt: Self.at(300), endedAt: Self.at(360)),
            RoutineRun(workoutID: "hevy-new", startedAt: nil, endedAt: Self.at(160)),
            RoutineRun(workoutID: "hevy-old", startedAt: Self.at(0), endedAt: Self.at(60)),
        ])
        #expect(try await world.store.runs(routineID: "R1", title: "Push", limit: 1, for: .owner).count == 1)
    }

    @Test("Each exercise of a workout stands beside the newest one before it that had it")
    func againstLastTime() async throws {
        let world = try world()
        func sets(_ counts: Int...) -> [LoggedSet] { counts.map { .init(kind: "normal", weightKilograms: 80, repetitions: $0) } }
        try await world.score("first", 0, 60, exercises: [("BENCH", sets(5)), ("ROW", sets(6))])
        try await world.score("second", 100, 160, exercises: [("BENCH", sets(8, 8)), ("DIP", sets(3)), ("BENCH", sets(7))])
        try await world.score("gone", 170, 180, exercises: [("BENCH", sets(20))], deleted: true)
        try await world.score("theirs", 170, 180, exercises: [("BENCH", sets(20))], for: Self.friend)
        try await world.score("third", 200, 260, exercises: [("ROW", sets(4)), ("BENCH", sets(8, 6))])
        let found = try await world.store.againstLastTime(workoutIDs: ["third", "first", "theirs", "gone"], for: .owner)
        #expect(found["third"] == [
            .init(exerciseIndex: 0, templateID: "ROW", title: "ROW", sets: sets(4), last: sets(6)),
            .init(exerciseIndex: 1, templateID: "BENCH", title: "BENCH", sets: sets(8, 6), last: sets(8, 8, 7)),
        ])
        #expect(found["first"]?.map(\.last) == [[], []] && found["theirs"] == nil)
        #expect(try await world.store.againstLastTime(workoutIDs: [], for: .owner).isEmpty)
    }

    @Test("Every lift in the Log says which routine it was done from, newest first")
    func liftsDone() async throws {
        let world = try world()
        try await world.log("1", 300, 360, routineID: "R1", title: "Push")
        try await world.score("ironroad-" + Self.id("1"), 300, 360, title: "Push")
        try await world.score("hevy", 0, 60, title: "Pull")
        try await world.score("activity-run", 400, 460, title: "Running", exercises: [])
        try await world.score("gone", 500, 560, deleted: true)
        try await world.score("theirs", 500, 560, for: Self.friend)
        #expect(try await world.store.liftsDone(for: .owner) == [
            .init(workoutID: "ironroad-" + Self.id("1"), title: "Push", routineID: "R1", isLoggedHere: true, endedAt: Self.at(360)),
            .init(workoutID: "hevy", title: "Pull", routineID: nil, isLoggedHere: false, endedAt: Self.at(60)),
        ])
    }

    @Test("The migration adds two empty tables to a database that is in use")
    func migration() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v94-random-event-seen")
        try queue.write { db throws -> Void in
            #expect(try !db.tableExists("logged_workout"))
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', ?, 1)",
                           arguments: [String(repeating: "a", count: 64)])
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM logged_workout") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM logged_workout_repeat") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM account") == 1)
        }
    }
}
