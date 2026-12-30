import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The distance track beside a recorded run")
struct SQLiteActivityTrackStoreTests {
    static let now = Date(timeIntervalSince1970: 1_798_000_000)
    static let friend = try! UserID("friend")

    static func uuid(_ number: Int) -> String { "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3" + String(format: "%02x", number) }

    struct World {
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
        func run(_ number: Int, hoursAgo: Double, later: Double = 0, metres: Double? = 5_000, seconds: Double = 1_800,
                 _ activity: ActivityType = .running, recordedHere: Bool? = nil, for user: UserID = .owner) async throws -> HealthActivityReceiptPayload? {
            let start = now.addingTimeInterval(-hoursAgo * 3_600 + later)
            var sent = HealthActivitySubmission(
                submissionID: "health-\(uuid(number))", workoutUUID: uuid(number), sourceRevision: 1, activity: activity,
                startedAt: start, endedAt: start.addingTimeInterval(seconds), activeSeconds: seconds, distanceMetres: metres,
                averageWatts: nil, method: metres == nil ? .durationEstimate : .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
            sent.isRecordedHere = recordedHere
            switch try await SQLiteHealthActivityStore(database: database)
                .record(sent, record: HealthActivities.validate(sent, now: now), receivedAt: now, for: user) {
            case .recorded(let receipt), .duplicate(let receipt): return receipt
            case .conflict: return nil
            }
        }

        func save(_ number: Int, hoursAgo: Double, later: Double = 0, metres: Double = 5_000, typed: Bool = false,
                  machine: Bool = false, outdoors: Bool = false, activity: ActivityType = .running, target: WorkoutTarget = .none,
                  wonBy: RaceWinner? = nil, for user: UserID = .owner) async throws -> ActivityTrackSaving {
            let start = now.addingTimeInterval(-hoursAgo * 3_600 + later)
            var track = ActivityTrackSubmission(
                recordID: "health-\(uuid(number))", runID: uuid(number), activity: activity, startedAt: start,
                endedAt: start.addingTimeInterval(1_800), activeSeconds: 1_800, distanceMetres: metres, isIndoor: (typed || machine) && !outdoors,
                distanceSource: typed ? .typed : machine ? .machine : .gps, metres: typed ? [] : (1...180).map { Double($0) * metres / 180 })
            #expect(track.validate() == nil)
            track.target = target
            track.wonBy = wonBy
            return try await store.save(track, body: APIJSONCoding.encode(track), receivedAt: now, for: user)
        }

        func answer(_ number: Int, _ answer: ActivityAnswer) async throws {
            _ = try await SQLiteActivityAnswerStore(database: database, bodyMassResolver: { _, _, _ in nil })
                .answer(recordID: "health-\(uuid(number))", ActivityAnswerRequest(answer: answer), answeredAt: now, for: .owner)
        }

        func history(_ kind: ActivityType = .running, limit: Int = 200, before: String? = nil, for user: UserID = .owner) async throws
            -> RunHistoryPayload {
            try #require(try await store.history(kind: kind, limit: limit, before: before, for: user))
        }

        /// An outing the phone sent for the diaries.
        func older(_ number: Int, hoursAgo: Double, later: Double = 0, metres: Double? = 5_000, seconds: Double = 1_800,
                   kind: DiaryOutingKind = .running, for user: UserID = .owner) async throws {
            let start = now.timeIntervalSince1970 - hoursAgo * 3_600 + later
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                        distance_metres, ascent_metres, payload_json, recorded_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, NULL, '{}', ?)
                    """, arguments: [user.rawValue, uuid(number), kind.rawValue, start, start + seconds, 1_800, metres, start])
            }
        }

        /// A workout with one exercise, its sets as metres and seconds.
        func workout(_ id: String, hoursAgo: Double, template: String = "AC1BB830", sets: [(type: String, metres: Double, seconds: Double)],
                     for user: UserID = .owner) async throws {
            let start = now.timeIntervalSince1970 - hoursAgo * 3_600
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                               arguments: [user.rawValue, id, start])
                try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at) VALUES (?, ?, 'Morning', ?, ?)",
                               arguments: [user.rawValue, id, start, start + 3_600])
                try db.execute(sql: """
                    INSERT INTO workout_exercise (user_id, workout_id, exercise_index, title, template_id) VALUES (?, ?, 0, 'Its own name', ?)
                    """, arguments: [user.rawValue, id, template])
                for (index, set) in sets.enumerated() {
                    try db.execute(sql: """
                        INSERT INTO workout_set (user_id, workout_id, exercise_index, set_index, set_type, distance_metres, duration_seconds, is_scored)
                        VALUES (?, ?, 0, ?, ?, ?, ?, 1)
                        """, arguments: [user.rawValue, id, index, set.type, set.metres, set.seconds])
                }
            }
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
        // The run is told that it was recorded here, by a refused track too.
        let touched: Set<String> = ["activity_track", "activity_record"]
        let before = try await world.everything(except: touched)
        #expect(try await world.save(1, hoursAgo: 1, metres: 4_700) == .distanceDisagrees)
        #expect(try await world.database.writer.read { try Bool.fetchOne($0, sql: "SELECT recorded_here FROM activity_record") } == true)
        #expect(try await world.save(2, hoursAgo: 9) == .noSuchRun)
        #expect(try await world.save(1, hoursAgo: 1, activity: .walking) == .noSuchRun)
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner) == nil)

        #expect(try await world.save(1, hoursAgo: 1) == .recorded)
        let kept = try await world.everything()
        #expect(try await world.save(1, hoursAgo: 1) == .duplicate)
        #expect(try await world.save(1, hoursAgo: 1, metres: 5_001) == .conflict)
        #expect(try await world.everything() == kept)
        #expect(try await world.everything(except: touched) == before)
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
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        let id = "activity-health-\(Self.uuid(1))"
        #expect(try await log.workout(id: id, for: .owner)?.activity?.sourcesLine == "Recorded in Apple Health")
        try await world.answer(2, .same)
        #expect(try await log.workout(id: id, for: .owner)?.activity?.sourcesLine == "Recorded in Ironroad and Apple Health, and counted once")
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

        let metres = (1...240).map { interval -> Double in
            let movingIntervals = interval <= 90 ? interval : max(90, interval - 60)
            return Double(movingIntervals) * 5_000 / 180
        }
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
                == WorkoutRecordingKind(activity: .running, isIndoor: false).pictureTemplateID, "a run outdoors is shown with the runner")
        #expect(try await log.removeWorkout(id: runs[1].id, for: .owner))
        #expect(try await world.history().items.map(\.id) == [1, 7, 3, 4, 5].map { "activity-health-\(Self.uuid($0))" })
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(2))", for: .owner) == nil)
        // A page asked for after its last run was deleted still follows on.
        #expect(try await world.history(before: runs[1].id).items.count == 4)
    }

    @Test("Older runs from Apple Health and from workouts are there to race too, each once")
    func olderRuns() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        // The phone sends every run to the diaries as well.
        try await world.older(1, hoursAgo: 1)
        try await world.older(2, hoursAgo: 1, later: 1)
        try await world.older(3, hoursAgo: 30, seconds: 2_100)
        try await world.older(4, hoursAgo: 30, later: 1, seconds: 2_100)
        try await world.older(5, hoursAgo: 40, kind: .walking)
        try await world.older(6, hoursAgo: 41, metres: nil)
        try await world.older(7, hoursAgo: 42, for: Self.friend)
        // A warm-up, two runs with a rest between them, and a sprint.
        try await world.workout("plain", hoursAgo: 20, sets: [("warmup", 1_000, 400), ("normal", 3_000, 900), ("normal", 2_000, 620), ("normal", 200, 30)])
        // Apple Health recorded this one as well, by its own times.
        try await world.workout("both", hoursAgo: 50, sets: [("normal", 5_050, 1_790)])
        try await world.older(8, hoursAgo: 50, later: 600)
        try await world.workout("lift", hoursAgo: 60, template: "3BC06AD3", sets: [("normal", 5_000, 1_800)])

        let runs = try await world.history().items
        #expect(runs.map(\.id) == ["activity-health-\(Self.uuid(1))", "set-plain-0-2", "set-plain-0-1", "outing-\(Self.uuid(3))", "set-both-0-0"])
        #expect(runs.map(\.distanceMetres) == [5_000, 2_000, 3_000, 5_000, 5_050])
        #expect(runs.map(\.raceSeconds) == [1_800, 620, 900, 2_100, 1_790] && runs[3].activeSeconds == 1_800)
        #expect(runs.dropFirst().allSatisfy { $0.recordID == nil && !$0.hasTrack })
        #expect(runs[1].title == "Its own name" && runs[3].source == "health")

        var pages: [String] = [], next: String?
        repeat {
            let page = try await world.history(limit: 2, before: next)
            pages += page.items.map(\.id)
            next = page.next
        } while next != nil
        #expect(pages == runs.map(\.id))
        #expect(try await world.history(for: Self.friend).items.map(\.id) == ["outing-\(Self.uuid(7))"])
        #expect(try await world.store.history(kind: .running, limit: 10, before: "outing-\(Self.uuid(7))", for: .owner) == nil)
    }

    @Test("A run that was paid and comes again as an older outing, by its own ID or another, is paid nothing more")
    func paidOnce() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        #expect(try await skillTotals(world.database).values.contains { $0 > 0 })
        // Two tasks, so that the run ticks one and finishes no tier.
        let catalogue = try DiaryCatalogue(document: ContentDocument(
            diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell")],
            movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench press")],
            tasks: [DiaryTaskRow(id: "test.easy.bench", diaryID: "test", tier: "easy", position: 1,
                                 text: "Log a working set of the bench.", checkKind: "log_lift", movement: "bench"),
                    DiaryTaskRow(id: "test.easy.run", diaryID: "test", tier: "easy", position: 2,
                                 text: "Cover 1 km in one run.", checkKind: "activity_distance", activities: "running", metres: 1_000)],
            rewards: []))
        let diaries = SQLiteDiaryStore(database: world.database, bodyMass: SQLiteBodyMassProvider(database: world.database),
                                       source: DiaryCatalogueSource(version: 1, catalogue: catalogue), enabled: true)
        _ = try await diaries.diaries(at: Self.now, for: .owner)
        let before = try await world.everything(except: ["diary_outing", "diary_notice"])

        let start = Self.now.addingTimeInterval(-3_600)
        for number in [1, 2] {
            let outing = DiaryOutingPayload(id: Self.uuid(number), kind: .running, startedAt: start, endedAt: start.addingTimeInterval(1_800),
                                            durationSeconds: 1_800, distanceMetres: 5_000, ascentMetres: nil)
            let receipt = try await diaries.recordOutings(DiaryOutingSubmission(outings: [outing]), at: Self.now, for: .owner)
            #expect(receipt.recorded == 1)
        }
        #expect(try await world.everything(except: ["diary_outing", "diary_notice"]) == before)
    }

    @Test("The Log and receipt name Ironroad even before the rowing machine track arrives")
    func rowBeforeTrack() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1, .rowing, recordedHere: true)
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        let row = try #require(try await log.recentWorkouts(limit: 1, for: .owner).first)
        let page = try #require(try await log.workout(id: row.id, for: .owner))
        #expect(row.logBadge == .ironroad && page.logBadge == .ironroad)
        #expect(page.activity?.sourcesLine == "Recorded in Ironroad")
        #expect(page.activity?.sources.first?.source == .health)
    }

    @Test("A row on a machine, one from Hevy and one from Apple Health are the past rows, and none of them is a run")
    func rows() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1, .rowing)
        #expect(try await world.save(1, hoursAgo: 1, machine: true, activity: .rowing) == .recorded)
        try await world.older(2, hoursAgo: 30, kind: .rowing)
        try await world.run(3, hoursAgo: 40)
        // Written straight in, with none of its source, so nothing can be scored after it.
        try await world.workout("gym", hoursAgo: 20, template: "0222DB42", sets: [("normal", 5_000, 1_400)])

        let rows = try await world.history(.rowing).items
        #expect(rows.map(\.id) == ["activity-health-\(Self.uuid(1))", "set-gym-0-0", "outing-\(Self.uuid(2))"])
        #expect(rows.map(\.hasTrack) == [true, false, false] && rows.map(\.source) == ["ironroad", "hevy", "health"])
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        #expect(try await log.workout(id: rows[0].id, for: .owner)?.activity?.sourcesLine == "Recorded in Ironroad")
        #expect(rows.allSatisfy { $0.distanceMetres == 5_000 })
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner)?.metres.last == 5_000)
        #expect(try await world.history().items.map(\.id) == ["activity-health-\(Self.uuid(3))"])
    }

    @Test("A ride recorded here keeps its machine's distance to race, though it was paid without one")
    func indoorRide() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1, metres: nil, .cycling)
        #expect(try await world.history(.cycling).items.isEmpty, "no distance anywhere, so nothing to race")
        #expect(try await world.save(1, hoursAgo: 1, metres: 13_900, machine: true, activity: .cycling) == .recorded)
        try await world.run(2, hoursAgo: 5, metres: 20_000, .cycling)
        let rides = try await world.history(.cycling).items
        #expect(rides.map(\.distanceMetres) == [13_900, 20_000] && rides.map(\.isIndoor) == [true, false])
        #expect(rides.map(\.hasTrack) == [true, false] && rides.map(\.source) == ["ironroad", "health"])
        #expect(try await world.store.track(recordID: "health-\(Self.uuid(1))", for: .owner)?.metres.last == 13_900)
        // One whose distance was typed has no track, and is raced at an even pace.
        try await world.run(3, hoursAgo: 8, metres: nil, .cycling)
        #expect(try await world.save(3, hoursAgo: 8, metres: 8_000, typed: true, activity: .cycling) == .recorded)
        let typed = try #require(try await world.history(.cycling).items.last)
        #expect(typed.title == "Gym bike" && typed.distanceMetres == 8_000 && typed.isIndoor == true && !typed.hasTrack)
    }

    /// Until 22 December 2026 the app called every ride "cycling" in the diaries,
    /// and dropped an indoor one's distance only where it was paid.
    @Test("An old ride whose distance was not paid for is indoor, with the distance its outing has")
    func anOldIndoorRideIsIndoor() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 30, metres: nil, .cycling)
        try await world.run(2, hoursAgo: 40, metres: 20_000, .cycling)
        try await world.older(1, hoursAgo: 30, metres: 20_000, kind: .cycling)
        try await world.older(2, hoursAgo: 40, metres: 20_000, kind: .cycling)
        let rides = try await world.history(.cycling).items
        #expect(rides.map(\.id) == [1, 2].map { "activity-health-\(Self.uuid($0))" })
        #expect(rides.map(\.isIndoor) == [true, false] && rides.allSatisfy { $0.distanceMetres == 20_000 })
    }

    @Test("A ride marked indoor needs no record, and Hevy's gym bike is indoor with the distance as logged")
    func aMarkedIndoorRideIsIndoor() async throws {
        let world = try World()
        try await world.older(1, hoursAgo: 20, metres: 20_000, kind: .indoorCycling)
        try await world.older(2, hoursAgo: 25, metres: nil, kind: .indoorCycling)
        try await world.older(3, hoursAgo: 28, metres: 30_000, kind: .cycling)
        try await world.workout("gym", hoursAgo: 30, template: "7FD2EC3E", sets: [("normal", 10_000, 1_400)])
        let rides = try await world.history(.cycling).items
        #expect(rides.map(\.id) == ["outing-\(Self.uuid(1))", "outing-\(Self.uuid(3))", "set-gym-0-0"])
        #expect(rides.map(\.isIndoor) == [true, false, true] && rides.map(\.distanceMetres) == [20_000, 30_000, 10_000])
        #expect(rides.map(\.distance) == [20_000, 30_000, 10_000])
    }

    @Test("The Log and the runs there are to race say which kind of run it was, and nothing saved is written again")
    func whichKindItWas() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        try await world.run(2, hoursAgo: 2)
        try await world.run(3, hoursAgo: 3)
        let before = try await world.everything(except: ["activity_track"])
        #expect(try await world.save(1, hoursAgo: 1, typed: true) == .recorded)
        #expect(try await world.save(2, hoursAgo: 2) == .recorded)

        let runs = try await world.history().items
        #expect(runs.map(\.title) == ["Treadmill run", "Outdoor run", "Running"] && runs.map(\.isIndoor) == [true, false, false])
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        #expect(try await log.recentWorkouts(limit: 10, for: .owner).map(\.title) == ["Treadmill run", "Outdoor run", "Running"])
        let page = try #require(try await log.workout(id: runs[0].id, for: .owner))
        #expect(page.title == "Treadmill run" && page.activity?.title == "Treadmill run")
        #expect(try await world.everything(except: ["activity_track"]) == before)
    }

    @Test("A run that ended before its target is known for good, and one that reached it or had none is not named")
    func stoppedShort() async throws {
        let world = try World()
        var entries: [String] = []
        // The first went 3.2 km, and is recorded as that far: a track that says another distance than its run is not kept.
        for (number, metres) in [(1, 3_200.0), (2, 5_000.0), (3, 5_000.0), (4, 5_000.0)] {
            entries.append(try #require(try await world.run(number, hoursAgo: Double(number), metres: metres)).activityID)
        }
        #expect(try await world.save(1, hoursAgo: 1, metres: 3_200, target: .metres(5_000)) == .recorded)
        #expect(try await world.save(2, hoursAgo: 2, target: .metres(5_000)) == .recorded)
        #expect(try await world.save(3, hoursAgo: 3, target: .seconds(2_700)) == .recorded)
        #expect(try await world.save(4, hoursAgo: 4) == .recorded)
        let found = try await world.store.stoppedShort(among: entries + ["ironroad-lift"], for: .owner)
        #expect(found == [
            entries[0]: try #require(StoppedShort(.running, target: .metres(5_000), metres: 3_200, activeSeconds: 1_800)),
            entries[2]: try #require(StoppedShort(.running, target: .seconds(2_700), metres: 5_000, activeSeconds: 1_800)),
        ])
        #expect(try await world.store.stoppedShort(among: entries, for: Self.friend).isEmpty)
    }

    @Test("A swim whose distance nobody knows is in the Log by its name, and is nothing to race")
    func noDistanceAtAll() async throws {
        let world = try World()
        let id = try #require(try await world.run(1, hoursAgo: 1, metres: nil, .swimming)).activityID
        #expect(try await world.save(1, hoursAgo: 1, metres: 0, typed: true, outdoors: true, activity: .swimming) == .recorded)
        #expect(try await world.history(.swimming).items.isEmpty)
        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        #expect(try await log.workout(id: id, for: .owner)?.title == "Open water swim")
    }

    @Test("A run deleted from the Log does not come back as Apple Health's copy of it")
    func deletedRunsStayAway() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        try await world.older(1, hoursAgo: 1)
        try await world.older(2, hoursAgo: 1, later: 2)
        try await world.workout("gone", hoursAgo: 20, sets: [("normal", 5_000, 1_700)])
        try await world.older(3, hoursAgo: 20, later: 300)
        #expect(try await world.history().items.count == 2)
        try await world.database.writer.write { db in try db.execute(sql: "UPDATE workout_log SET deleted_at = 1") }
        #expect(try await world.history().items.isEmpty)
        // Its track may still be on its way. It is taken, so that no device sends it for ever, and shown nowhere.
        #expect(try await world.save(1, hoursAgo: 1) == .recorded)
        #expect(try await world.history().items.isEmpty)
        #expect(try await world.store.track(recordID: "health-" + Self.uuid(1), for: .owner) == nil)
    }

    @Test("Medals are given for each set by itself, to the workout it is in, and a ride indoors is another kind")
    func efforts() async throws {
        let world = try World()
        try await world.workout("plain", hoursAgo: 20, sets: [("normal", 3_000, 900), ("normal", 3_000, 880)])
        try await world.workout("indoor", hoursAgo: 30, template: "7FD2EC3E", sets: [("normal", 20_000, 2_400)])
        try await world.older(1, hoursAgo: 40, metres: 20_000, kind: .cycling)
        try await world.older(2, hoursAgo: 50, metres: 20_000, kind: .indoorCycling)
        func efforts(_ kind: MedalKind) async throws -> [MedalEffort] {
            let activity: ActivityType = kind == .running ? .running : .cycling
            return try await world.database.writer.read { medalEfforts(try readPastEfforts(activity, in: $0, for: .owner), kind) }
        }
        let runs = try await efforts(.running)
        #expect(runs.map(\.metres) == [3_000, 3_000] && Set(runs.map(\.id)).count == 2 && Set(runs.map(\.workoutID)) == ["plain"])
        #expect(try await efforts(.outdoorCycling).map(\.id) == ["outing-\(Self.uuid(1))"])
        #expect(try await efforts(.indoorCycling).map(\.id) == ["set-indoor-0-0", "outing-\(Self.uuid(2))"])
    }

    @Test("Who won is kept once with its run and for its player alone, and goes with the run when that is deleted")
    func whoWon() async throws {
        let world = try World()
        for (number, hours) in [(1, 1.0), (2, 5), (3, 9)] { try await world.run(number, hoursAgo: hours) }
        #expect(try await world.save(1, hoursAgo: 1, wonBy: .ghost) == .recorded)
        #expect(try await world.save(1, hoursAgo: 1, wonBy: .you) == .duplicate)
        #expect(try await world.save(2, hoursAgo: 5) == .recorded)
        #expect(try await world.history().items.map(\.wonBy) == [.ghost, nil, nil])

        // What a device had kept. The third has no track, so it was not run in Ironroad.
        let kept = [1, 2, 3, 4].map { RaceWinnersSubmission.Race(recordID: "health-\(Self.uuid($0))", wonBy: .you) }
        try await world.store.keep(kept, for: Self.friend)
        #expect(try await world.history().items.map(\.wonBy) == [.ghost, nil, nil])
        for _ in 0..<2 { try await world.store.keep(kept, for: .owner) }
        #expect(try await world.history().items.map(\.wonBy) == [.ghost, .you, nil])

        let log = SQLiteWorkoutHistoryStore(database: world.database, bodyMassResolver: { _, _, _ in 80 }, now: { Self.now })
        #expect(try await log.removeWorkout(id: "activity-health-\(Self.uuid(1))", for: .owner))
        #expect(try await world.history().items.map(\.wonBy) == [.you, nil])
    }

    /// Health's copy paid for it, and the list names the run by that. The track is under the ID the app gave it.
    @Test("A run that Health's copy pays is told of by the copy's ID")
    func whoWonBesideACopy() async throws {
        let world = try World()
        try await world.run(1, hoursAgo: 1)
        try await world.run(2, hoursAgo: 1, later: 20)
        #expect(try await world.save(2, hoursAgo: 1, later: 20) == .recorded)
        try await world.answer(2, .same)
        try await world.store.keep([.init(recordID: "health-\(Self.uuid(1))", wonBy: .ghost)], for: .owner)
        #expect(try await world.history().items.map(\.wonBy) == [.ghost])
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
