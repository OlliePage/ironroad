import Foundation
import GRDB
import HevyKit
import IronroadServer
import Testing

@testable import IronroadCore
@testable import IronroadPersistence

/// `pl-data-deletion`: one kind of a player's information, deleted from a
/// database two players share. It is a real history, so every deletion here is
/// asked about first and checked against the other player's rows.
@Suite("Deleting one kind of data")
struct PlayerDataDeletionTests {
    private typealias Fixture = AccountDataFixture

    /// After everything the two have done. This and the next few are lent to `WorkoutDeletionTests`.
    static let now = Fixture.day(31)

    static func uuid(_ n: Int, of user: UserID) -> String {
        let index = user == .owner ? 1 : 2
        return HealthSessionTestSupport.uuid(index * 1_000 + n).uuidString.lowercased()
    }

    static func other(than user: UserID) -> UserID { user == .owner ? Fixture.friend : .owner }

    /// Both players also have a mindful sitting, a weigh-in from Health, a run
    /// and a lift recorded in Ironroad, and Hevy switched off. Made once and copied.
    static let prepared = Task { () async throws -> Data in
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let database = try IronroadDatabase(path: path)
            try await database.writer.write { db in
                // Made-up rows the fixture adds, which no replay can read.
                try db.execute(sql: "DELETE FROM decay_speed")
                try db.execute(sql: "DELETE FROM worn_gear_record")
                // Whatever day this runs on, what follows forges Kinetics.
                try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
                // A real one instead: a sitting and a run are paid by what was worn as they came.
                for user in Fixture.users {
                    // Every scored lift checks the last wager. Keep the account row, but give
                    // the fixture's placeholder a readable, already declined offer.
                    let wager = SmithWager(id: "id of \(user)", routineID: "push", routineTitle: "Push A",
                                           offeredAt: Fixture.day(0), expiresAt: Fixture.day(7), state: .declined,
                                           silver: SmithArmour.silver, gold: SmithArmour.gold, targets: [], required: 3,
                                           endedAt: Fixture.day(0))
                    try db.execute(sql: "UPDATE smith_wager SET payload_json = ? WHERE user_id = ?",
                                   arguments: [String(decoding: try APIJSONCoding.encode(wager), as: UTF8.self), user.rawValue])
                    try db.execute(sql: "INSERT INTO worn_gear_record (user_id, worn_json, recorded_at) VALUES (?, ?, ?)", arguments: [
                        user.rawValue, #"{"generic":[{"itemID":"wayfarer_boots","slot":"feet"}],"legacy":[]}"#,
                        Fixture.day(0).timeIntervalSince1970])
                }
            }
            for user in Fixture.users { try await prepare(user, in: database) }
            try await database.writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
            try database.writer.close()
            return try Data(contentsOf: URL(fileURLWithPath: path))
        }
    }

    private static func prepare(_ user: UserID, in database: IronroadDatabase) async throws {
        let set = stores(database, user), ran = Fixture.day(2)
        try await sit(for: user, in: database)
        _ = try await set.bodyMass.record(
            BodyMassReadingRequest(readingID: "mass-\(uuid(23, of: user))", kilograms: 80.6, measuredAt: Fixture.day(1.5), source: .healthKit),
            receivedAt: Fixture.day(1.5), for: user)
        try await Fixture.recordRun(uuid(20, of: user), startedAt: ran, for: user, in: database)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO activity_track (user_id, record_id, run_id, activity_type, started_at, active_seconds, race_seconds,
                    distance_metres, is_indoor, distance_source, step_seconds, metres_json, body_sha256, received_at)
                VALUES (?, ?, ?, 'running', ?, 1800, 1800, 5000, 0, 'gps', 10, '[]', 'x', ?)
                """, arguments: [user.rawValue, ActivityAwards.healthRecordID(workoutUUID: uuid(20, of: user)), "run-\(user)",
                                 ran.timeIntervalSince1970, ran.timeIntervalSince1970 + 1_800])
        }
        try await lift(LoggedWorkouts.workoutID(for: uuid(21, of: user)), at: Fixture.day(4), for: user, in: database, set)
        try await database.writer.write { db in
            for id in ["latest-\(user)", LoggedWorkouts.workoutID(for: uuid(21, of: user))] {
                try wearGear(["leather_hood"] as [ItemID], by: .workout, id: id, at: Fixture.day(4), in: db, for: user)
            }
        }
        _ = try await set.workoutSources.setHevy(on: false, at: Fixture.day(30), for: user)
        // As of `now`, so that only a deletion changes a figure from here on.
        _ = try await set.projection.replay(fromDate: nil, reason: .devReplay, now: now, for: user)
    }

    func played(_ body: (IronroadDatabase, SQLiteStoreSet) async throws -> Void) async throws {
        try await Fixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            try await Self.prepared.value.write(to: URL(fileURLWithPath: path))
            let database = try IronroadDatabase(path: path)
            try await body(database, Self.stores(database, .owner))
        }
    }

    static func lift(_ id: String, at end: Date, for user: UserID, in database: IronroadDatabase, _ set: SQLiteStoreSet) async throws {
        let format = ISO8601DateFormatter()
        let workout = HevyWorkout(id: id, title: "Logged here", startTime: format.string(from: end.addingTimeInterval(-3_600)),
                                  endTime: format.string(from: end), exercises: [
            HevyExercise(title: "Bench Press", exerciseTemplateID: "bench",
                         sets: Array(repeating: HevySet(type: .normal, weightKg: 100, reps: 10), count: 4)),
        ])
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: set.exerciseTemplates,
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                workoutXPFinalizationPolicy: .immediateNeutral, now: { end }, user: user, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: id)
    }

    static func stores(_ database: IronroadDatabase, _ user: UserID) -> SQLiteStoreSet {
        SQLiteStoreSet(database: database, user: user, energyXPDeadlinePolicy: .default, now: { now },
                       projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true,
                       refreshExerciseTemplates: { Fixture.templates })
    }

    @discardableResult
    static func sit(for user: UserID, in database: IronroadDatabase, id: Int = 22) async throws -> DerivedAwardRecordResult {
        let version = ScoringVersion.current
        let xp = try PrayerCredit.awardXP(sessionMinutes: 10, dayMinutesBefore: 0, constants: version.cardio)
        let request = DerivedAwardRequest(awardID: "derived-\(uuid(id, of: user))", source: HealthSessionTestSupport.mindful.id,
                                          skill: .prayer, xp: xp, occurredAt: Fixture.day(1), formulaVersion: version.id)
        return try await derived(database).record(request, source: HealthSessionTestSupport.mindful, receivedAt: Fixture.day(1), for: user)
    }

    private static func derived(_ database: IronroadDatabase) -> SQLiteDerivedAwardStore {
        SQLiteDerivedAwardStore(database: database, bodyMassResolver: { _, _, _ in 80 }, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
                                pilotDropRoll: { 0.999 })
    }

    func ids(_ table: String, _ column: String, of user: UserID, in database: IronroadDatabase) async throws -> Set<String> {
        try await database.writer.read { db in
            try Set(String.fetchAll(db, sql: "SELECT \(column) FROM \(table) WHERE user_id = ?", arguments: [user.rawValue]))
        }
    }

    private func paid(_ user: UserID, in database: IronroadDatabase) async throws -> Set<String> {
        try await database.writer.read { db in
            try Set(String.fetchAll(db, sql: "SELECT workout_id FROM xp_event WHERE user_id = ? AND kind = 'earned'", arguments: [user.rawValue]))
        }
    }

    // MARK: Every kind, both players

    @Test("It says exactly what goes, deletes that, and touches nothing of the other player's",
          arguments: PlayerDataKind.allCases, Fixture.users)
    func oneKind(kind: PlayerDataKind, user: UserID) async throws {
        try await played { database, set in
            let store = set.playerData, other = Self.other(than: user)
            let (everything, schema) = (try Fixture.contents(database), try Fixture.schema(database))
            let others = try Fixture.rows(of: other, in: database)

            let asked = try await store.preview(.all(kind), at: Self.now, for: user)
            #expect(asked.count > 0 && asked.kind == kind)
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [], "asking changes nothing")

            let deleted = try await store.delete(.all(kind), stamp: asked.stamp, at: Self.now, for: user)
            #expect(deleted == asked)
            #expect(try Fixture.differences(others, Fixture.rows(of: other, in: database)) == [])
            let after = try Fixture.contents(database)
            // SQLite's own count of the rows ever added goes up: the history is worked out again.
            for table in AccountTableManifest.tables where table.holding != .account && table.name != "sqlite_sequence" {
                #expect(after[table.name] == everything[table.name], "\(table.name)")
            }
            #expect(try Fixture.schema(database) == schema, "the triggers are back")
            #expect(try await database.writer.read { try $0.foreignKeyViolations().next() == nil })

            let total = try await set.skillXP.totals(for: user).reduce(0) { $0 + $1.total }
            #expect(abs(total - deleted.xpAfter) < 1)
            // Nothing that is left stops the history being worked out again, and
            // it comes to the same.
            _ = try await set.projection.replay(fromDate: nil, reason: .devReplay, now: Self.now, for: user)
            let again = try await set.skillXP.totals(for: user).reduce(0) { $0 + $1.total }
            #expect(abs(total - again) < 1e-6)

            await #expect(throws: PlayerDataRefusal.nothingThere) { try await store.preview(.all(kind), at: Self.now, for: user) }
        }
    }

    @Test("Nothing goes when something has arrived since the question")
    func changedSinceAsked() async throws {
        try await played { database, set in
            let asked = try await set.playerData.preview(.all(.healthWorkouts), at: Self.now, for: Fixture.friend)
            try await Fixture.recordRun(Self.uuid(30, of: Fixture.friend), startedAt: Fixture.day(6), for: Fixture.friend, in: database)
            let everything = try Fixture.contents(database)
            await #expect(throws: PlayerDataRefusal.changedSinceAsked) {
                try await set.playerData.delete(.all(.healthWorkouts), stamp: asked.stamp, at: Self.now, for: Fixture.friend)
            }
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [])
        }
    }

    // MARK: What stays, and what stays out

    @Test("Apple Health's workouts go and stay out when a phone sends them again; a run recorded in Ironroad stays", arguments: Fixture.users)
    func healthWorkouts(user: UserID) async throws {
        try await played { database, set in
            let store = set.playerData, other = Self.other(than: user)
            let othersRecords = try await ids("activity_record", "record_id", of: other, in: database)
            let run = Self.uuid(3, of: user), ours = Self.uuid(20, of: user)
            let asked = try await store.preview(.all(.healthWorkouts), at: Self.now, for: user)
            #expect(asked.count == 4, "two older awards, a run and a walk")
            _ = try await store.delete(.all(.healthWorkouts), stamp: asked.stamp, at: Self.now, for: user)

            let records = try await ids("activity_record", "record_id", of: user, in: database)
            #expect(records.contains(ActivityAwards.healthRecordID(workoutUUID: ours)))
            #expect(!records.contains(ActivityAwards.healthRecordID(workoutUUID: run)))
            #expect(try await ids("derived_award", "source", of: user, in: database) == [HealthSessionTestSupport.mindful.id])
            #expect(try await ids("diary_outing", "outing_id", of: user, in: database) == [])
            let kept = try await paid(user, in: database)
            #expect(kept.contains(ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: ours))))

            // The same phone, another device under an id of its own, the older
            // way of sending one, and the walk.
            try await Fixture.recordRun(run, startedAt: Fixture.day(-70), for: user, in: database)
            try await Fixture.recordRun(Self.uuid(31, of: user), startedAt: Fixture.day(-70), for: user, in: database)
            let endurance = HealthSessionTestSupport.endurance
            let answer = try await Self.derived(database).record(
                DerivedAwardRequest(awardID: "derived-\(Self.uuid(5, of: user))", source: endurance.id, skill: .endurance, xp: 1_000,
                                    occurredAt: Fixture.day(-79), formulaVersion: 1),
                source: endurance, receivedAt: Self.now, for: user)
            guard case .duplicate(_, let xp) = answer else { Issue.record("The phone must be told it is done with: \(answer)"); return }
            #expect(xp == 0)
            let walk = DiaryOutingPayload(id: Self.uuid(11, of: user), kind: .walking, startedAt: Fixture.day(-1),
                                          endedAt: Fixture.day(-1).addingTimeInterval(1_200), durationSeconds: 1_200, distanceMetres: 1_500,
                                          ascentMetres: nil)
            _ = try await set.diaries.recordOutings(DiaryOutingSubmission(outings: [walk]), at: Self.now, for: user)
            #expect(try await ids("activity_record", "record_id", of: user, in: database) == records)
            #expect(try await ids("diary_outing", "outing_id", of: user, in: database) == [])
            #expect(try await paid(user, in: database) == kept)

            // Nor do they become the other player's on the same phone.
            try await Fixture.recordRun(run, startedAt: Fixture.day(-70), for: other, in: database)
            #expect(try await ids("activity_record", "record_id", of: other, in: database) == othersRecords)
        }
    }

    private struct Conflict: Error {}

    /// One of what Ironroad can record itself, which ends at `end`.
    func send(_ activity: ActivityType, _ id: String, endedAt end: Date, at received: Date? = nil, isRecordedHere: Bool?, for user: UserID,
                      in database: IronroadDatabase) async throws -> HealthActivityReceiptPayload {
        var sent = HealthActivitySubmission(
            submissionID: ActivityAwards.healthRecordID(workoutUUID: id), workoutUUID: id, sourceRevision: 1, activity: activity,
            startedAt: end.addingTimeInterval(-1_800), endedAt: end, activeSeconds: 1_800, distanceMetres: 5_000, averageWatts: nil,
            method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        sent.isRecordedHere = isRecordedHere
        let received = received ?? end.addingTimeInterval(60)
        let result = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 }, dropRoll: { 0.999 },
                                                         pilotDropRoll: { 0.999 })
            .record(sent, record: HealthActivities.validate(sent, now: received), receivedAt: received, for: user)
        switch result {
        case .recorded(let receipt), .duplicate(let receipt): return receipt
        case .conflict: throw Conflict()
        }
    }

    static func outing(_ kind: DiaryOutingKind, _ id: String, endedAt end: Date) -> DiaryOutingPayload {
        DiaryOutingPayload(id: id, kind: kind, startedAt: end.addingTimeInterval(-1_800), endedAt: end, durationSeconds: 1_800,
                           distanceMetres: 5_000, ascentMetres: nil)
    }

    /// The run is here and its track is not: the app closed between the two, or
    /// there was no signal for the second.
    @Test("What Ironroad recorded stays while its track is still on its way", arguments: [ActivityType.running, .cycling, .rowing], Fixture.users)
    func trackStillWaiting(activity: ActivityType, user: UserID) async throws {
        try await played { database, set in
            let end = Self.now.addingTimeInterval(-7_200), kind = try #require(DiaryOutingKind(rawValue: activity.rawValue))
            let ours = Self.uuid(40, of: user), quiet = Self.uuid(41, of: user), healths = Self.uuid(42, of: user)
            // One the app read in Health, one from an app that did not say, and one of ours.
            _ = try await send(activity, healths, endedAt: end.addingTimeInterval(-172_800), isRecordedHere: false, for: user, in: database)
            _ = try await send(activity, quiet, endedAt: end.addingTimeInterval(-86_400), isRecordedHere: nil, for: user, in: database)
            _ = try await send(activity, ours, endedAt: end, isRecordedHere: true, for: user, in: database)
            // Health's copy of a run that is still on the Watch.
            let waiting = Self.uuid(43, of: user), late = end.addingTimeInterval(-259_200)
            _ = try await set.diaries.recordOutings(
                DiaryOutingSubmission(outings: [Self.outing(kind, ours, endedAt: end), Self.outing(kind, waiting, endedAt: late)]),
                at: end.addingTimeInterval(60), for: user)

            let asked = try await set.playerData.preview(.all(.healthWorkouts), at: Self.now, for: user)
            #expect(asked.count == 5 && asked.unsure == 2)
            _ = try await set.playerData.delete(.all(.healthWorkouts), stamp: asked.stamp, at: Self.now, for: user)

            func records() async throws -> Set<String> { try await ids("activity_record", "source_workout_id", of: user, in: database) }
            let left = try await records()
            #expect(left.isSuperset(of: [ours, quiet]) && !left.contains(healths))
            #expect(try await ids("diary_outing", "outing_id", of: user, in: database) == [ours, waiting])
            #expect(try await paid(user, in: database).isSuperset(of: [ours, quiet].map {
                ActivityAwards.activityID(foundingRecordID: ActivityAwards.healthRecordID(workoutUUID: $0))
            }))
            // And the run itself is taken when it comes.
            let receipt = try await send(activity, waiting, endedAt: late, at: Self.now, isRecordedHere: true, for: user, in: database)
            #expect(!receipt.duplicate && !receipt.baseXP.isEmpty)
            await #expect(throws: PlayerDataRefusal.notSureYet) {
                try await set.playerData.preview(.all(.healthWorkouts), at: Self.now, for: user)
            }
        }
    }

    @Test("A month on, one that nothing says is Ironroad's goes, and a run that comes even later is still taken")
    func afterAMonth() async throws {
        try await played { database, set in
            let user = Fixture.friend, end = Self.now.addingTimeInterval(-3_600), later = Self.now.addingTimeInterval(31 * 86_400)
            let quiet = Self.uuid(41, of: user), copy = Self.uuid(43, of: user)
            _ = try await send(.running, quiet, endedAt: end, isRecordedHere: nil, for: user, in: database)
            _ = try await set.diaries.recordOutings(
                DiaryOutingSubmission(outings: [Self.outing(.running, copy, endedAt: end.addingTimeInterval(-86_400))]), at: end, for: user)
            let asked = try await set.playerData.preview(.all(.healthWorkouts), at: later, for: user)
            #expect(asked.count == 6 && asked.unsure == 0)
            _ = try await set.playerData.delete(.all(.healthWorkouts), stamp: asked.stamp, at: later, for: user)
            #expect(try await !ids("activity_record", "source_workout_id", of: user, in: database).contains(quiet))

            // The Watch it was recorded on has been in a drawer, and gives it
            // its own id. Its outing then comes under Health's.
            let ours = Self.uuid(44, of: user), copyEnded = end.addingTimeInterval(-86_400)
            let receipt = try await send(.running, ours, endedAt: copyEnded, at: later, isRecordedHere: true, for: user, in: database)
            #expect(!receipt.duplicate)
            _ = try await set.diaries.recordOutings(DiaryOutingSubmission(outings: [Self.outing(.running, copy, endedAt: copyEnded)]),
                                                    at: later, for: user)
            #expect(try await ids("diary_outing", "outing_id", of: user, in: database) == [copy])
        }
    }

    @Test("Only the same kind of session ending in the same two seconds is a copy of one that was deleted")
    func anotherKindIsNotACopy() async throws {
        try await played { database, set in
            let user = Fixture.friend, end = Self.now.addingTimeInterval(-7_200)
            _ = try await send(.cycling, Self.uuid(45, of: user), endedAt: end, isRecordedHere: false, for: user, in: database)
            let asked = try await set.playerData.preview(.all(.healthWorkouts), at: Self.now, for: user)
            _ = try await set.playerData.delete(.all(.healthWorkouts), stamp: asked.stamp, at: Self.now, for: user)

            let near = end.addingTimeInterval(1)
            let ride = try await send(.cycling, Self.uuid(46, of: user), endedAt: near, at: Self.now, isRecordedHere: false, for: user, in: database)
            let row = try await send(.rowing, Self.uuid(47, of: user), endedAt: near, at: Self.now, isRecordedHere: false, for: user, in: database)
            #expect(ride.duplicate && !row.duplicate)
            let outings = [Self.outing(.indoorCycling, Self.uuid(48, of: user), endedAt: near), Self.outing(.rowing, Self.uuid(49, of: user), endedAt: near)]
            _ = try await set.diaries.recordOutings(DiaryOutingSubmission(outings: outings), at: Self.now, for: user)
            #expect(try await ids("diary_outing", "outing_id", of: user, in: database) == [Self.uuid(49, of: user)])
        }
    }

    @Test("Hevy's workouts and routines go, and lifts logged in Ironroad stay", arguments: Fixture.users)
    func hevy(user: UserID) async throws {
        try await played { database, set in
            let ours = LoggedWorkouts.workoutID(for: Self.uuid(21, of: user))
            let asked = try await set.playerData.preview(.all(.hevy), at: Self.now, for: user)
            #expect(asked.routines == 1)
            _ = try await set.playerData.delete(.all(.hevy), stamp: asked.stamp, at: Self.now, for: user)

            #expect(try await ids("workout_exercise", "workout_id", of: user, in: database) == [ours])
            #expect(try await ids("workout_set", "workout_id", of: user, in: database) == [ours])
            let kept = try await paid(user, in: database)
            #expect(kept.contains(ours) && kept.isDisjoint(with: ["old-\(user)", "latest-\(user)", "quiet-\(user)"]))
            let wear = try await ids("gear_wear", "source_id", of: user, in: database)
            #expect(wear.contains(ours) && !wear.contains("latest-\(user)"), "the wear goes back with the XP")
            for table in ["lift_history_workout", "train_library_routine", "train_library", "xp_forecast_library"] {
                #expect(try await ids(table, "user_id", of: user, in: database) == [], "\(table)")
            }
            #expect(try await ids("hevy_workout_left_out", "workout_id", of: user, in: database).isSuperset(of: ["old-\(user)", "latest-\(user)"]))
            // What they were called is nowhere in what is left of this player's.
            let left = try Fixture.rows(of: user, in: database).filter { table in
                table.value.contains { $0.contains("Workout old-\(user)") || $0.contains("Workout latest-\(user)") }
            }.keys.sorted()
            #expect(left == [])
        }
    }

    @Test("Hevy's are refused while Hevy is on, or it would send them again")
    func hevyIsOn() async throws {
        try await played { database, set in
            _ = try await set.workoutSources.setHevy(on: true, at: Self.now, for: .owner)
            let everything = try Fixture.contents(database)
            await #expect(throws: PlayerDataRefusal.hevyIsOn) { try await set.playerData.preview(.all(.hevy), at: Self.now, for: .owner) }
            await #expect(throws: PlayerDataRefusal.hevyIsOn) {
                try await set.playerData.delete(.all(.hevy), stamp: "any", at: Self.now, for: .owner)
            }
            #expect(try Fixture.differences(everything, Fixture.contents(database)) == [])
        }
    }

    /// They have no switch to turn off first.
    @Test("A friend who took their Hevy key back can delete what came from it, and not while the key is here")
    func hevyKeyTakenBack() async throws {
        try await played { database, set in
            let friend = Fixture.friend
            _ = try await set.workoutSources.setHevy(on: true, at: Self.now, for: friend)
            _ = try await set.hevyConnections.save(sealedKey: Data([1]), fingerprint: "friends", newestWorkoutIDs: [], at: Self.now, for: friend)
            await #expect(throws: PlayerDataRefusal.hevyIsOn) { try await set.playerData.preview(.all(.hevy), at: Self.now, for: friend) }

            try await set.hevyConnections.delete(for: friend)
            #expect(try await set.workoutSources.keepsHevys(for: friend))
            let asked = try await set.playerData.preview(.all(.hevy), at: Self.now, for: friend)
            _ = try await set.playerData.delete(.all(.hevy), stamp: asked.stamp, at: Self.now, for: friend)
            #expect(try await !set.workoutSources.keepsHevys(for: friend))
        }
    }

    @Test("A mindful sitting stays out too")
    func mindfulness() async throws {
        try await played { database, set in
            let user = Fixture.friend
            let asked = try await set.playerData.preview(.all(.mindfulness), at: Self.now, for: user)
            #expect(asked.count == 1 && asked.xpAfter < asked.xpBefore)
            _ = try await set.playerData.delete(.all(.mindfulness), stamp: asked.stamp, at: Self.now, for: user)
            guard case .duplicate(_, let xp) = try await Self.sit(for: user, in: database) else { Issue.record("It must not be paid again"); return }
            #expect(xp == 0)
            // The iPhone and the Watch each give it an id.
            guard case .duplicate = try await Self.sit(for: user, in: database, id: 32) else { Issue.record("Nor its copy"); return }
            #expect(try await !ids("derived_award", "source", of: user, in: database).contains(HealthSessionTestSupport.mindful.id))
        }
    }

    // MARK: Weight

    @Test("A weigh-in that was wrong goes as if it had never been given, and Health's stays out")
    func oneWeighIn() async throws {
        try await played { database, set in
            let user = Fixture.friend
            func totals() async throws -> [Skill: Double] {
                Dictionary(uniqueKeysWithValues: try await set.skillXP.totals(for: user).map { ($0.skill, $0.total) })
            }
            _ = try await set.projection.replay(fromDate: nil, reason: .devReplay, now: Self.now, for: user)
            let before = try await totals()
            let wrong = BodyMassReadingRequest(readingID: "mass-\(Self.uuid(33, of: user))", kilograms: 160, measuredAt: Fixture.day(-65),
                                               source: .healthKit)
            _ = try await set.bodyMass.record(wrong, receivedAt: Self.now, for: user)
            #expect(try await totals() != before)
            let listed = try await set.playerData.weighIns(for: user).weighIns
            #expect(listed.map(\.kilograms) == [80.6, 81.4, 160], "the newest first")

            let target = PlayerDataTarget.weighIn(wrong.readingID)
            let asked = try await set.playerData.preview(target, at: Self.now, for: user)
            #expect(asked.count == 1)
            _ = try await set.playerData.delete(target, stamp: asked.stamp, at: Self.now, for: user)
            let after = try await totals()
            #expect(after.allSatisfy { abs($0.value - (before[$0.key] ?? 0)) < 1e-6 })
            _ = try await set.bodyMass.record(wrong, receivedAt: Self.now, for: user)
            #expect(try await set.playerData.weighIns(for: user).weighIns.map(\.kilograms) == [80.6, 81.4])

            // The other player's, by its id, is not this player's to delete.
            await #expect(throws: PlayerDataRefusal.nothingThere) {
                try await set.playerData.preview(.weighIn("mass-\(Self.uuid(23, of: .owner))"), at: Self.now, for: user)
            }
        }
    }

    @Test("With every weigh-in gone a player's workouts stand on a weight that says nothing of them")
    func everyWeighIn() async throws {
        try await played { database, _ in
            let user = Fixture.friend
            // A friend's server has no figure of its own for them.
            let provider = SQLiteBodyMassProvider(database: database), store = SQLitePlayerDataStore(database: database, provider: provider)
            #expect(try await provider.bodyMass(on: Self.now, for: user)?.kilograms != BodyMass.neutralKilograms)
            let asked = try await store.preview(.all(.weight), at: Self.now, for: user)
            _ = try await store.delete(.all(.weight), stamp: asked.stamp, at: Self.now, for: user)
            #expect(try await provider.bodyMass(on: Self.now, for: user)?.kilograms == BodyMass.neutralKilograms)
            let kept = try await database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT input_json FROM workout_scoring_input WHERE user_id = ?", arguments: [user.rawValue])
            }
            #expect(!kept.isEmpty)
            for json in kept {
                let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8))
                #expect(input.bodyMassAtIngestKilograms == BodyMass.neutralKilograms)
            }
        }
    }

    @Test("Only the lifts that move the body are weighed again", arguments: [
        ("weight_reps", 60.0, 60.0), ("reps_only", 100.0, 80.0), ("bodyweight_weighted", 110.0, 90.0), ("bodyweight_assisted", 90.0, 70.0),
    ])
    func weighing(type: String, then: Double, now: Double) {
        func input(_ mass: Double, _ load: Double) -> WorkoutScoringInput {
            .init(bodyMassAtIngestKilograms: mass, exercises: [
                .init(sourceExerciseIndex: 0, exerciseType: type, sets: [
                    .init(sourceSetIndex: 0, effectiveLoadAtIngest: load), .init(sourceSetIndex: 1, effectiveLoadAtIngest: nil),
                ], modifiersBySkill: [.chest: 1]),
            ])
        }
        #expect(input(100, then).weighing(80, typed: [.init(exerciseIndex: 0, setIndex: 0): 10]) == input(80, now))
    }

    // MARK: Sessions two apps recorded

    /// The same rowing, in a Hevy workout and on the Watch. Whichever goes, what
    /// is left is paid as though it had come alone.
    @Test("One session from two apps keeps the other app's half", arguments: [PlayerDataKind.healthWorkouts, .hevy])
    func jointActivity(kind: PlayerDataKind) async throws {
        let both = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await both.writer.write { db in
            try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES ('owner', ?, 1)",
                           arguments: [String(repeating: "a", count: 64)])
        }
        let stays = kind == .hevy ? healthRow() : hevyRow()
        try arrive(hevyRow(), both)
        try arrive(healthRow(), both)
        try arrive(stays, alone)
        #expect(try state(both).activities == 1, "they are one activity before")

        let later = t0.addingTimeInterval(86_400)
        _ = try await SQLiteWorkoutSourceStore(database: both).setHevy(on: false, at: later, for: .owner)
        let store = SQLitePlayerDataStore(database: both, provider: SQLiteBodyMassProvider(database: both))
        let asked = try await store.preview(.all(kind), at: later, for: .owner)
        #expect(asked.count == 1)
        _ = try await store.delete(.all(kind), stamp: asked.stamp, at: later, for: .owner)

        #expect(try await ids("activity_record", "record_id", of: .owner, in: both) == [stays.record.recordID])
        #expect(try state(both).base == state(alone).base)
        let (left, expected) = (try await skillTotals(both), try await skillTotals(alone))
        #expect(!expected.isEmpty)
        #expect(expected.allSatisfy { abs($0.value - (left[$0.key] ?? 0)) < 1e-6 }, "\(left) is not \(expected)")
    }

    // MARK: The lists

    @Test("Every table that names a session is on a list, so a new one cannot be forgotten")
    func everyTableIsListed() async throws {
        var listed = Set(DeletedSessions.left.keys)
        listed.formUnion(DeletedSessions.deleted.map(\.table))
        listed.formUnion(DeletedSessions.blanked.map(\.table))
        for tables in [DeletedSessions.ofItsResult, DeletedSessions.ofItsCorrection, DeletedSessions.ofItsHistory] { listed.formUnion(tables) }
        let every = listed, database = try IronroadDatabase.inMemory()
        try await database.writer.read { db in
            for table in try AccountTableManifest.tablesWithUser(in: db) where !every.contains(table) {
                let named = try db.columns(in: table).map(\.name).filter(DeletedSessions.columns.contains)
                #expect(named.isEmpty, "\(table) names a session in \(named): put it on one of DeletedSessions' lists")
            }
            for table in every { #expect(try db.tableExists(table), "\(table)") }
        }
    }
}
