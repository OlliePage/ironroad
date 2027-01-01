import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite struct SQLitePersonalBestTests {
    func fixture() async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO exercise_template (id,title,type,primary_muscle_group,secondary_muscle_groups,is_custom,fetched_at) VALUES ('BB','Bench Press (Barbell)','weight_reps','chest','[]',0,0)")
            for (id, instant, weight, user) in [("old", 1.0, 80.0, "owner"), ("new", 2.0, 90.0, "owner"), ("other-old", 1.0, 100.0, "other"), ("other-new", 2.0, 90.0, "other")] {
                try db.execute(sql: "INSERT INTO xp_award (workout_id,kind,occurred_at,user_id) VALUES (?,'earned',?,?)", arguments: [id,instant,user])
                try db.execute(sql: "INSERT INTO workout_log (workout_id,kind,title,ended_at,user_id) VALUES (?,'earned','Workout',?,?)", arguments: [id,instant,user])
                try db.execute(sql: "INSERT INTO workout_exercise (workout_id,exercise_index,title,template_id,user_id) VALUES (?,0,'Bench','BB',?)", arguments: [id,user])
                try db.execute(sql: "INSERT INTO workout_set (workout_id,exercise_index,set_index,set_type,weight_kg,repetitions,is_scored,user_id) VALUES (?,0,0,'normal',?,1,1,?)", arguments: [id,weight,user])
            }
        }
        return database
    }
    @Test func completeHistoryOnlyAccountScopedAndReadOnly() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        let importer = SQLiteLiftHistoryImportStore(database: database)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: UserID("other"))
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        let result = try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)
        #expect(result["new"]?.first?.previousEstimatedOneRepMaxKilograms == 80)
        #expect(result["new"]?.first?.exerciseTitle == "Bench", "Use the logged title, even if the template has a different name")
        #expect(result["new"]?.first?.estimatedOneRepMaxKilograms == 90)
        #expect(try await store.newBests(workoutIDs: ["other-new", "new"], historyEnabled: true, for: UserID("other")).isEmpty)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: false, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "new", historyEnabled: true, for: .owner)?.lines.first?.newBest == result["new"]?.first)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        try await importer.beginRescan(at: Date(timeIntervalSince1970: 20), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        try await importer.complete(at: Date(timeIntervalSince1970: 30), for: .owner)
        #expect(!(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)).isEmpty)
    }
    @Test func recordsAndMarksAreEachPlayersOwnAndGivenBackWithADeletedWorkout() async throws {
        let database = try await fixture(), store = SQLiteLiftRecordsStore(database: database)
        for user in [UserID.owner, try UserID("other")] {
            try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: user)
        }
        func marks(_ user: UserID = .owner) async throws -> LiftRecordMarks? {
            try await store.recordMarks(templateIDs: ["BB"], historyEnabled: true, for: user)["BB"]
        }
        // Not against itself: the workout is stored by now.
        let records = try await store.workoutRecords(workoutIDs: ["old", "new"], historyEnabled: true, for: .owner)
        #expect(Set(records.keys) == ["new"] && records["new"]?.map(\.kind) == ["oneRepMax", "heaviestWeight", "biggestSet"])
        #expect(try await store.workoutRecords(workoutIDs: ["new"], historyEnabled: true, for: UserID("other")).isEmpty)
        #expect(try await marks()?.heaviestKilograms == 90)
        #expect(try await marks(UserID("other"))?.heaviestKilograms == 100)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at=20 WHERE user_id='owner' AND workout_id='new'")
        }
        #expect(try await marks()?.heaviestKilograms == 80)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        #expect(try await store.recordMarks(templateIDs: ["BB"], historyEnabled: false, for: .owner).isEmpty)
    }
    /// A weigh-in since must not take a record out of the Log, or put one in.
    @Test func aDipWithHelpIsMeasuredByThePlayersWeightOnItsOwnDay() async throws {
        let database = try await fixture()
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE exercise_template SET title='Chest Dip (Assisted)', type='bodyweight_assisted_reps' WHERE id='BB'")
            try db.execute(sql: "UPDATE workout_set SET repetitions=8, weight_kg=CASE workout_id WHEN 'old' THEN 20 ELSE 17.5 END WHERE user_id='owner'")
        }
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        let store = SQLiteLiftRecordsStore(database: database, bodyMass: { _, day, _ in day.timeIntervalSince1970 < 100 ? 82 : 90 },
                                           now: { Date(timeIntervalSince1970: 1_000) })
        #expect(try await store.workoutRecords(workoutIDs: ["new"], historyEnabled: true, for: .owner)["new"]?.map(\.figure) == [-0.3, -17.5])
        #expect(try await store.recordMarks(templateIDs: ["BB"], historyEnabled: true, for: .owner)["BB"]?.bodyKilograms == 90)
        #expect(try await SQLiteLiftRecordsStore(database: database).workoutRecords(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
    }
    @Test func rollingEffortStateNeverChangesTheReadTimeRecord() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        let importer = SQLiteLiftHistoryImportStore(database: database)
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        let expected = try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO rolling_best (user_id,exercise_id,peak,reference_value,last_observation) VALUES ('owner','BB',1000000,0.01,0)")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner) == expected)
        try await importer.recordFailure("provider", at: Date(timeIntervalSince1970: 11), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "new", historyEnabled: true, for: .owner)?.lines.first?.newBest == nil)
        try await importer.complete(at: Date(timeIntervalSince1970: 12), for: .owner)
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner) == expected)
    }
    @Test func editsDeletesAndImportedDuplicatesUseCurrentObservationTruth() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id,workout_id,ended_at,imported_at) VALUES ('owner','old',1,10)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id,workout_id,exercise_index,title,template_id) VALUES ('owner','old',0,'Bench','BB')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id,workout_id,exercise_index,set_index,set_type,weight_kg,repetitions) VALUES ('owner','old',0,0,'normal',1000,1)")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)["new"]?.first?.previousEstimatedOneRepMaxKilograms == 80)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET weight_kg=100 WHERE user_id='owner' AND workout_id='old'")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at=20 WHERE user_id='owner' AND workout_id='old'")
        }
        #expect(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner).isEmpty)
        #expect(try await store.workoutCounts(workoutID: "old", historyEnabled: true, for: .owner) == nil)
    }

    /// The lift's own page, the Log row and the workout page read one record.
    @Test func theLiftPageMarksTheSameEntryAndOnlyWhileTheHistoryIsComplete() async throws {
        let database = try await fixture()
        let store = SQLiteLiftRecordsStore(database: database)
        let importer = SQLiteLiftHistoryImportStore(database: database)
        func marks(_ enabled: Bool = true, _ user: UserID = .owner) async throws -> [String: WorkoutNewBestPayload?] {
            let page = try #require(try await store.liftSessions(.chest, key: "bench press", historyEnabled: enabled, for: user))
            return Dictionary(uniqueKeysWithValues: page.sessions.map { ($0.workoutID, $0.newBest) })
        }
        #expect(try await marks() == ["old": nil, "new": nil], "older history not counted yet")
        try await importer.complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        let best = try #require(try await store.newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)["new"]?.first)
        #expect(try await marks() == ["old": nil, "new": best])
        #expect(try await marks(false) == ["old": nil, "new": nil])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET weight_kg = 110 WHERE workout_id = 'other-new'")
        }
        let others = try await marks(true, UserID("other")).compactMapValues { $0 }
        #expect(others.keys.sorted() == ["other-new"], "nobody but the owner waits for the owner's history")
        try await importer.beginRescan(at: Date(timeIntervalSince1970: 20), for: .owner)
        #expect(try await marks() == ["old": nil, "new": nil], "a rescan may still find an earlier, heavier set")
        try await importer.complete(at: Date(timeIntervalSince1970: 30), for: .owner)
        #expect(try await marks() == ["old": nil, "new": best])
        try await importer.recordFailure("provider", at: Date(timeIntervalSince1970: 40), for: .owner)
        #expect(try await marks() == ["old": nil, "new": nil])
        // The server's own divisor, not the default: 90 kg for 5 is 105 kg over 30 and 135 kg over 10.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET repetitions = 5 WHERE workout_id = 'new'")
        }
        try await importer.complete(at: Date(timeIntervalSince1970: 50), for: .owner)
        var constants = LiftingXP.Constants.default
        constants.epleyRepetitionDivisor = 10
        let tuned = SQLiteLiftRecordsStore(database: database, liftingConstants: constants)
        let tunedPage = try await tuned.liftSessions(.chest, key: "bench press", historyEnabled: true, for: .owner)
        #expect(tunedPage?.sessions.first?.newBest?.estimatedOneRepMaxKilograms == 135)
    }

    /// Older lifts only ever come from a player's own Hevy, so only one who has
    /// connected theirs has any to wait for.
    @Test func anotherPlayersRecordsWaitForNothingButTheirOwnHevy() async throws {
        let database = try await fixture(), other = try UserID("other")
        let importer = SQLiteLiftHistoryImportStore(database: database), hevy = SQLiteHevyConnectionStore(database: database)
        func at(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }
        func connect() async throws {
            _ = try await hevy.save(sealedKey: Data([1]), fingerprint: "f", newestWorkoutIDs: [], at: at(5), for: other)
        }
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('other', ?, 1)",
                           arguments: [String(repeating: "a", count: 64)])
            try db.execute(sql: "UPDATE workout_set SET weight_kg = 110 WHERE workout_id = 'other-new'")
        }
        /// Whether each place that tells of a record tells of theirs.
        func told(ownerHasHevy: Bool = true) async throws -> Set<Bool> {
            let store = SQLiteLiftRecordsStore(database: database, hasHevy: ownerHasHevy)
            let bests = try await store.newBests(workoutIDs: ["other-new"], historyEnabled: true, for: other)
            let records = try await store.workoutRecords(workoutIDs: ["other-new"], historyEnabled: true, for: other)
            let marks = try await store.recordMarks(templateIDs: ["BB"], historyEnabled: true, for: other)
            let past = try await store.pastSets(templateIDs: ["BB"], historyEnabled: true, for: other)
            let page = try #require(try await store.liftSessions(.chest, key: "bench press", historyEnabled: true, for: other))
            return [!bests.isEmpty, !records.isEmpty, !marks.isEmpty, !past.isEmpty, page.sessions.contains { $0.newBest != nil }]
        }
        #expect(try await told() == [true], "no Hevy of their own")
        #expect(try await told(ownerHasHevy: false) == [true])

        try await connect()
        #expect(try await told() == [false], "their older lifts are still to come")
        #expect(try await told(ownerHasHevy: false) == [false])
        let older = try HistoricalWorkout(workoutID: "older", endedAt: at(0.5), exercises: [
            HistoricalExercise(index: 0, title: "Bench", templateID: "BB",
                               sets: [.init(index: 0, setType: "normal", weightKilograms: 70, repetitions: 1)])])
        _ = try await importer.acceptPage([older], page: 1, pageCount: 2, cutoff: at(3), at: at(6), for: other)
        try await hevy.note(.refused, fingerprint: "f", at: at(7), for: other)
        #expect(try await told() == [false], "the second page may hold a heavier one")
        try await hevy.delete(for: other)
        #expect(try await told() == [true], "nothing more will come")

        try await connect()
        try await importer.complete(at: at(8), for: other)
        #expect(try await told() == [true])
        try await importer.beginRescan(at: at(9), for: other)
        #expect(try await told() == [false])
        // The count stops with the key, and has not said why.
        try await hevy.note(.refused, fingerprint: "f", at: at(10), for: other)
        #expect(try await told() == [true])
    }
}

private struct PersonalBestRouteNoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}

/// A rosette on the Log is a promise that the page behind it says which lift.
@Suite struct SQLiteRowAndPageAgreeOnNewBestsTests {
    /// The row's flag and what the phone would draw on the page it opens, both read over the real routes.
    private func rowAndPage(_ id: String, _ database: IronroadDatabase) async throws -> (row: Bool, page: [PresentableNewBest]) {
        let readKey = "personal-best-agreement-read-key-for-testing"
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "test-webhook"),
            ledger: InMemoryIngestLedger(), processor: PersonalBestRouteNoProcessor(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let app = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(), readAPIKey: readKey,
            workoutHistory: SQLiteWorkoutHistoryStore(database: database),
            liftRecords: SQLiteLiftRecordsStore(database: database), liftHistoryEnabled: true))
        return try await app.test(.router) { client in
            let list = try await client.execute(uri: "/workouts", method: .get, headers: [.authorization: readKey])
            let rows = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(buffer: list.body)).workouts
            let page = try await client.execute(uri: "/workouts/" + id, method: .get, headers: [.authorization: readKey])
            #expect(list.status == .ok && page.status == .ok)
            let row = try #require(rows.first { $0.id == id })
            let detail = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Data(buffer: page.body))
            // A new best is the first of the four records, so the two never disagree.
            #expect(detail.presentableRecords.filter { $0.knownKind == .oneRepMax }.map(\.figure)
                == detail.presentableNewBests.map(\.best.estimatedOneRepMaxKilograms))
            let confirmed = row.recoveryEnergyXP?.status == .pending ? nil : detail.presentableNewBests.first?.best
            #expect(row.bestSet == confirmed)
            return (row.hasNewBest, detail.presentableNewBests)
        }
    }

    private func seedTemplate(_ id: String, isCustom: Bool, in database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template (id,title,type,primary_muscle_group,secondary_muscle_groups,is_custom,fetched_at)
                VALUES (?,'Bench Press (Barbell)','weight_reps','chest','[]',?,0)
                """, arguments: [id, isCustom])
        }
    }

    @Test func aCustomExerciseBestIsOnTheRowAndOnThePage() async throws {
        let database = try await SQLitePersonalBestTests().fixture()
        try await database.writer.write { db in
            // What the scorer leaves for a custom exercise: every set stored, none of them scored.
            try db.execute(sql: "UPDATE exercise_template SET is_custom = 1 WHERE id = 'BB'")
            try db.execute(sql: "UPDATE workout_set SET is_scored = 0, message = ?", arguments: [IngestCopy.customExerciseNotScored.message])
        }
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        let new = try await rowAndPage("new", database)
        #expect(new.row)
        #expect(new.page.map(\.set.weightKilograms) == [90])
        #expect(new.page.map(\.gainKilograms) == [10])
        let old = try await rowAndPage("old", database)
        #expect(!old.row && old.page.isEmpty)
    }

    /// A custom exercise earns no XP, so a workout of nothing else is stored with
    /// an empty award. It is still the workout as logged, until someone edits it.
    @Test(arguments: [
        (nil, true),
        ("UPDATE workout_log SET ended_at = ended_at + 1 WHERE workout_id = 'second'", false)
    ] as [(String?, Bool)])
    func aWorkoutOfOnlyCustomExercisesShowsItsBestInBothPlaces(edit: String?, shows: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template (id,title,type,primary_muscle_group,secondary_muscle_groups,is_custom,fetched_at)
                VALUES ('garage','Garage Press','weight_reps','chest','[]',1,0)
                """)
        }
        let monday = Date(timeIntervalSince1970: 1_000_000), wednesday = monday.addingTimeInterval(172_800)
        for (id, kilograms, end) in [("first", 80.0, monday), ("second", 90.0, wednesday)] {
            let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: end.addingTimeInterval(-3_600), occurredAt: end,
                title: "Garage", cost: 10, formulaVersion: 1)
            let workout = WorkoutDetailPayload(id: id, title: debit.title, startedAt: debit.startedAt, endedAt: end,
                attributions: [], exercises: [.init(index: 0, title: "Garage Press", templateID: "garage", sets: [
                    .init(index: 0, type: "normal", weightKilograms: kilograms, repetitions: 1, distanceMetres: nil,
                        durationSeconds: nil, rpe: nil, attributions: [], isScored: false,
                        message: IngestCopy.customExerciseNotScored.message)
                ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
            // The server scores a workout after it ends, never in the same instant.
            let store = SQLiteWorkoutScoreStore(database: database, workoutXPFinalizationPolicy: .energyEvidence,
                now: { end.addingTimeInterval(60) }, user: .owner, pilotDropRoll: { 0.999 })
            _ = try await store.commit(workoutID: id, xpBySkill: [:], kind: .earned, occurredAt: end,
                rollingBests: [:], workout: workout, recoveryEnergyDebit: debit)
        }
        if let edit { try await database.writer.write { db in try db.execute(sql: edit) } }
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: wednesday, for: .owner)
        #expect(try await SQLiteLiftRecordsStore(database: database)
            .newBests(workoutIDs: ["second"], historyEnabled: true, for: .owner)["second"]?.count == 1)
        let second = try await rowAndPage("second", database)
        #expect(second.row == shows)
        #expect(second.page.map(\.gainKilograms) == (shows ? [10] : []))
        let history = SQLiteWorkoutHistoryStore(database: database)
        #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.endedAt) == [wednesday, monday])
        #expect(try await history.workout(id: "second", for: .owner)?.endedAt == wednesday)
    }

    /// An award from before exercises were kept opens a page with none on it,
    /// though the imported history still counts what was lifted.
    @Test func aWorkoutWithNoStoredExercisesShowsNoBestInEitherPlace() async throws {
        let database = try await SQLitePersonalBestTests().fixture()
        try await database.writer.write { db in
            for table in ["workout_set", "workout_exercise", "workout_log"] {
                try db.execute(sql: "DELETE FROM \(table) WHERE workout_id = 'new'")
            }
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id,workout_id,ended_at,imported_at) VALUES ('owner','new',2,10)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id,workout_id,exercise_index,title,template_id) VALUES ('owner','new',0,'Bench','BB')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id,workout_id,exercise_index,set_index,set_type,weight_kg,repetitions) VALUES ('owner','new',0,0,'normal',90,1)")
        }
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        #expect(try await SQLiteLiftRecordsStore(database: database)
            .newBests(workoutIDs: ["new"], historyEnabled: true, for: .owner)["new"]?.count == 1)
        let new = try await rowAndPage("new", database)
        #expect(!new.row)
        #expect(new.page.isEmpty)
    }

    /// Every edit below makes the page show the workout as it was scored, with
    /// no best. The first leaves it alone, so an answer of "never" fails too.
    @Test(arguments: [
        (nil, true),
        ("UPDATE workout_set SET rpe = 9 WHERE workout_id = 'checked'", false),
        ("UPDATE workout_set SET weight_kg = 101 WHERE workout_id = 'checked'", false),
        ("UPDATE workout_set SET is_scored = 0 WHERE workout_id = 'checked'", false),
        ("UPDATE workout_log SET title = 'Renamed' WHERE workout_id = 'checked'", false),
        ("UPDATE workout_log SET ended_at = ended_at + 1 WHERE workout_id = 'checked'", false),
    ] as [(String?, Bool)])
    func anEditedWorkoutShowsNoBestInEitherPlace(edit: String?, shows: Bool) async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        try await seedTemplate("bench", isCustom: false, in: database)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO lift_history_workout (user_id,workout_id,ended_at,imported_at) VALUES ('owner','before',1,10)")
            try db.execute(sql: "INSERT INTO lift_history_exercise (user_id,workout_id,exercise_index,title,template_id) VALUES ('owner','before',0,'Bench','bench')")
            try db.execute(sql: "INSERT INTO lift_history_set (user_id,workout_id,exercise_index,set_index,set_type,weight_kg,repetitions) VALUES ('owner','before',0,0,'normal',80,1)")
            if let edit { try db.execute(sql: edit) }
        }
        try await SQLiteLiftHistoryImportStore(database: database).complete(at: Date(timeIntervalSince1970: 10), for: .owner)
        #expect(try await SQLiteLiftRecordsStore(database: database)
            .newBests(workoutIDs: ["checked"], historyEnabled: true, for: .owner)["checked"]?.count == 1,
            "the record itself still counts the live sets")
        let checked = try await rowAndPage("checked", database)
        #expect(checked.row == shows)
        #expect(checked.page.map(\.set.weightKilograms) == (shows ? [100] : []))
    }
}
