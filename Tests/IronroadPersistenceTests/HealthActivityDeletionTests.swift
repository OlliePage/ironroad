import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// The owner's rule of 15 October 2026 (HANDOVER.md): a real duplicate is
/// deleted from the Adventure Log. A recorded activity's XP must go with it,
/// as a Hevy workout's always has. Tested by comparing with a server that
/// never recorded the deleted activity at all.
@Suite("Deleting a recorded activity")
struct HealthActivityDeletionTests {
    private static let morning = Date(timeIntervalSince1970: 86_400 * 20_350 + 9 * 3600)
    private static let evening = morning.addingTimeInterval(9 * 3600)
    private static let first = "11111111-7e9d-4a65-83ba-1e7c9d05f3a2"
    private static let second = "22222222-7e9d-4a65-83ba-1e7c9d05f3a2"

    @discardableResult
    private func record(_ uuid: String, _ activity: ActivityType, endingAt end: Date, metres: Double? = 5000,
                        minutes: Double = 30, in database: IronroadDatabase) async throws -> HealthActivityRecordResult {
        let submission = HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: activity,
            startedAt: end.addingTimeInterval(-minutes * 60 - 60), endedAt: end, activeSeconds: minutes * 60,
            distanceMetres: metres, averageWatts: nil,
            method: metres == nil ? .flexibilityMinutes : .performanceDistance,
            heartRateBaseXP: nil, formulaVersion: 6)
        return try await SQLiteHealthActivityStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                   pilotDropRoll: { 0.999 })
            .record(submission, record: HealthActivities.validate(submission, now: end), receivedAt: end, for: .owner)
    }

    private func delete(_ id: String, from database: IronroadDatabase) async throws {
        let history = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                now: { Self.evening.addingTimeInterval(3600) })
        #expect(try await history.removeWorkout(id: id, for: .owner))
    }

    /// As a server from before December 2026 did it: the row is hidden and the
    /// XP stays, until this server's five-minute sweep finds it.
    private func deleteOnAnOlderServer(_ id: String, from database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                           arguments: [Self.evening.timeIntervalSince1970, id])
        }
        _ = try await sweep(database)
    }

    /// The player's answer about the Hevy row.
    private func answer(_ reply: ActivityAnswer, for recordID: String = "hevy-w-4", hour: Double,
                        _ database: IronroadDatabase) async throws -> IronroadPersistence.ActivityAnswerOutcome {
        try await database.writer.write { db in
            try answerActivityQuestion(recordID: recordID, answer: reply, answeredAt: Self.evening.addingTimeInterval(hour * 3600),
                                       bodyMassResolver: { _, _, _ in 80 }, in: db, for: .owner)
        }
    }

    private func sweep(_ database: IronroadDatabase, after hours: Double = 2) async throws -> Int {
        try await SQLiteActivitySettlementStore(database: database, deliveryCreationEnabled: true,
                                                bodyMassResolver: { _, _, _ in 80 })
            .settleDue(now: Self.evening.addingTimeInterval(hours * 3600), for: .owner)
    }

    private func totals(_ database: IronroadDatabase) async throws -> [Skill: Double] {
        Dictionary(uniqueKeysWithValues: try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            .map { ($0.skill, $0.total) })
    }

    private func expectSameTotals(_ database: IronroadDatabase, as other: IronroadDatabase,
                                  sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let left = try await totals(database), expected = try await totals(other)
        #expect(expected.values.contains { $0 > 0 }, "nothing to compare", sourceLocation: sourceLocation)
        for skill in Skill.allCases {
            #expect(abs((left[skill] ?? 0) - (expected[skill] ?? 0)) < 1e-6, "\(skill)", sourceLocation: sourceLocation)
        }
    }

    /// The Adventure Log: what is listed, and the XP each entry shows.
    private func log(_ database: IronroadDatabase) async throws -> [String: Int] {
        let entries = try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 10, for: .owner)
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.id, Int($0.totalXPIncludingMuscleMemory.rounded())) })
    }

    private func count(_ table: String, _ database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")! }
    }

    /// Answers a workout's Energy check. From the first one on, XP history is
    /// kept as an immutable first amount plus dated adjustments.
    private func answerEnergyCheck(_ workoutID: String, at date: Date, in database: IronroadDatabase) async throws {
        let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { date })
        let challenge = try #require(try await store.pendingChallenges(limit: 1, for: .owner).challenges.first)
        _ = try await store.apply(.init(formulaVersion: 1, evidenceVersion: 1, workoutID: workoutID,
            challenge: challenge.challenge, preWorkoutBalance: 90, energyRulesVersion: 1, storeInstanceID: "phone",
            ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor, computedAt: date,
            evidenceStatus: .complete), for: .owner)
    }

    /// The Hevy workout that `hevyRow()` is a row of, as the Log lists it.
    private func logHevyWorkout(in database: IronroadDatabase) throws {
        try database.writer.write { db in
            let end = t0.addingTimeInterval(5400)
            try claimAward(workoutID: "w", kind: .earned, occurredAt: end, in: db, for: .owner)
            try writeWorkoutHistory(
                WorkoutDetailPayload(id: "w", title: "Full body", startedAt: t0, endedAt: end, attributions: [],
                                     exercises: [], detailsAvailable: true, detailMessage: nil),
                scoringVersion: 6, to: db, for: .owner)
        }
    }

    /// A run that won a reward. The draw comes from the recording's own id, and
    /// about three in ten win nothing, so this tries one id after another.
    private func runWithAReward() async throws -> (id: String, database: IronroadDatabase) {
        for number in 1...20 {
            let id = String(format: "%08d-7e9d-4a65-83ba-1e7c9d05f3a2", number)
            let database = try IronroadDatabase.inMemory()
            try await record(id, .running, endingAt: Self.morning, in: database)
            if try await count("session_drop WHERE opened_at IS NULL", database) > 0 { return (id, database) }
        }
        throw NothingWon()
    }
    private struct NothingWon: Error {}

    @Test("Its XP goes, and sending it again does not bring it back")
    func deletingTakesTheXPBack() async throws {
        let (id, database) = try await runWithAReward()
        #expect(try await totals(database).values.reduce(0, +) > 0)

        try await delete("activity-health-\(id)", from: database)

        #expect(try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 5, for: .owner).isEmpty)
        #expect(try await totals(database).values.allSatisfy { $0 == 0 })
        #expect(try await count("session_drop WHERE opened_at IS NULL", database) == 0, "its unopened reward goes with it")
        guard case .duplicate = try await record(id, .running, endingAt: Self.morning, in: database)
        else { Issue.record("a second copy of a deleted activity must not be recorded afresh"); return }
        #expect(try await totals(database).values.allSatisfy { $0 == 0 })
    }

    private func units(_ id: String, _ database: IronroadDatabase) async throws -> Int64 {
        try await database.writer.read {
            try Int64.fetchOne($0, sql: "SELECT current_units FROM kinetics_forge WHERE workout_id = ?", arguments: [id]) ?? 0
        }
    }

    @Test("An older app only hides it, and its Kinetics go even so; one that an older server hid keeps them")
    func hidingTakesTheKinetics() async throws {
        let database = try IronroadDatabase.inMemory(), (old, new) = ("activity-health-\(Self.first)", "activity-health-\(Self.second)")
        // These runs are older than this database.
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0") }
        try await record(Self.first, .running, endingAt: Self.morning, in: database)
        try await record(Self.second, .running, endingAt: Self.evening, in: database)
        let kept = try await units(old, database), given = try await units(new, database)
        #expect(kept > 0 && given > 0)
        try await deleteOnAnOlderServer(old, from: database)
        #expect(try await units(old, database) == kept, "nobody has said that these go")

        try await delete(new, from: database)
        #expect(try await units(new, database) == 0)
        #expect(try await units(old, database) == kept)
    }

    /// The Log lists the row under Hevy's workout, and by itself once that is hidden.
    @Test("One that Hevy has too is deleted whole, and none of it is left to count", arguments: [false, true])
    func aRowThatHevyHasToo(hidesHevysFirst: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), row = "activity-health-a"
        // A server makes the owner's account before it answers anybody.
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "a-read-key", at: Self.morning)
        try logHevyWorkout(in: database)
        try arrive(healthRow(), database)
        try arrive(hevyRow(), database)
        try #require(try await count("activity_record WHERE activity_id = '\(row)'", database) == 2)
        let data = SQLitePlayerDataStore(database: database, provider: SQLiteBodyMassProvider(database: database))
        let now = Self.evening.addingTimeInterval(3_600)
        await #expect(throws: PlayerDataRefusal.nothingThere, "it goes with the workout it is in") {
            try await data.previewWorkout(row, at: now, for: .owner)
        }
        if hidesHevysFirst { try await delete("w", from: database) }

        let id = hidesHevysFirst ? row : "w"
        let asked = try await data.previewWorkout(id, at: now, for: .owner)
        #expect(asked.copies == [.hevy, .health])
        _ = try await data.deleteWorkout(id, stamp: asked.stamp, at: now, for: .owner)
        #expect(try await count("activity", database) == 0)
        #expect(try await count("activity_record", database) == 0)
        #expect(try await totals(database).values.allSatisfy { $0 == 0 })
        for gone in [row, "w"] {
            await #expect(throws: PlayerDataRefusal.nothingThere) { try await data.previewWorkout(gone, at: now, for: .owner) }
        }
        #expect(try await log(database).isEmpty)
    }

    @Test("Its unread result leaves the inbox, and the other's stays")
    func theUnreadResultGoesToo() async throws {
        let database = try IronroadDatabase.inMemory()
        try await record(Self.first, .running, endingAt: Self.morning, in: database)
        try await record(Self.second, .running, endingAt: Self.evening, in: database)
        func unread() async throws -> [String] {
            try await SQLiteGameEventStore(database: database).unseen(limit: 10, for: .owner).outcomes.map(\.sourceWorkoutID)
        }
        #expect(try await unread() == ["activity-health-\(Self.first)", "activity-health-\(Self.second)"])
        try await delete("activity-health-\(Self.first)", from: database)
        #expect(try await unread() == ["activity-health-\(Self.second)"])
    }

    @Test("What is left is exactly what recording the others alone would have paid")
    func theRestIsPricedAsIfItNeverHappened() async throws {
        let both = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await record(Self.first, .running, endingAt: Self.morning, in: both)
        try await record(Self.second, .running, endingAt: Self.evening, in: both)
        try await record(Self.second, .running, endingAt: Self.evening, in: alone)

        try await delete("activity-health-\(Self.first)", from: both)

        try await expectSameTotals(both, as: alone)
    }

    /// One session that both apps recorded, whether they had joined or still
    /// asked "Same activity?". Deleting its Apple Health entry leaves the Hevy
    /// workout in the Log, so its cardio row has to count on its own.
    @Test("Deleting one app's copy leaves the other's to count on its own", arguments: [990.0, 800.0], [false, true])
    func theHevyCopyCountsOnItsOwn(healthMetres: Double, onAnOlderServer: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        for server in [database, alone] { try logHevyWorkout(in: server) }
        try arrive(healthRow(metres: healthMetres), database)
        try arrive(hevyRow(), database)
        try arrive(hevyRow(), alone)

        if onAnOlderServer {
            try await deleteOnAnOlderServer("activity-health-a", from: database)
        } else {
            try await delete("activity-health-a", from: database)
        }

        try await expectSameTotals(database, as: alone)
        #expect(try await log(database) == log(alone))
        // The session has had its one reward roll, on the entry that went.
        #expect(try await count("activity_settlement WHERE activity_id = 'activity-hevy-w-4' AND cause = 'waived'", database) == 1)
        #expect(try await count("session_drop WHERE workout_id = 'activity-hevy-w-4'", database) == 0)
    }

    /// Once an Energy result has been scored, the two are listed apart: the
    /// Health entry keeps the original it was shown with before Hevy's came. It
    /// may be deleted before or after the Hevy workout's own Energy is known.
    @Test("Under kept Energy history, the Hevy copy counts on its own too", arguments: [false, true])
    func theHevyCopyCountsOnItsOwnUnderKeptHistory(energyIsKnown: Bool) async throws {
        let both = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        let checks = SQLiteEnergyCheckReplayTests()
        for server in [both, alone] {
            try await checks.process(server, id: "lift", at: Self.morning, sets: 3, cached: true)
            try await answerEnergyCheck("lift", at: Self.morning, in: server)
        }
        try await record(Self.first, .rowing, endingAt: Self.evening.addingTimeInterval(-600), metres: 1000, minutes: 5, in: both)
        for server in [both, alone] {
            try await checks.process(server, id: "row", at: Self.evening, sets: 3, cardio: true, cached: true)
            if energyIsKnown { try await answerEnergyCheck("row", at: Self.evening, in: server) }
        }
        let id = "activity-health-\(Self.first)"
        #expect(try await count("activity_record WHERE activity_id = '\(id)' AND link_state = 'linked'", both) == 1)
        #expect(try await log(both).keys.contains(id), "or there is no entry to delete")

        try await delete(id, from: both)

        if !energyIsKnown {
            for server in [both, alone] { try await answerEnergyCheck("row", at: Self.evening, in: server) }
        }
        #expect(try await count("activity_settlement WHERE activity_id = 'activity-hevy-row-1' AND cause = 'waived'", both) == 1)
        try await expectSameTotals(both, as: alone)
        #expect(try await log(both) == log(alone))
        try await SQLiteEnergyCheckHistoryTests().assertCompleteHistory(both)
    }

    /// A Watch and a rowing app can both save one session to Apple Health, and
    /// the player can have called them separate. The Hevy row can join only one
    /// of them, or ask about it. With that one deleted, it belongs with the
    /// other, or the session is still paid twice.
    @Test("With a second recording still in the Log, the Hevy copy goes to that one", arguments: [990.0, 800.0], [false, true])
    func theHevyCopyGoesToTheRecordingThatStays(healthMetres: Double, onAnOlderServer: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), withoutIt = try IronroadDatabase.inMemory(), hevyOnly = try IronroadDatabase.inMemory()
        for server in [database, withoutIt, hevyOnly] { try logHevyWorkout(in: server) }
        let stays = healthRow("health-b", start: 3010, metres: healthMetres)
        try arrive(healthRow(metres: healthMetres), database)
        try arrive(hevyRow(), database)
        try arrive(stays, database)
        _ = try await answer(.separate, for: "health-b", hour: 0, database)
        #expect(try await count("activity", database) == 2, "or there is no second recording to go to")
        try arrive(stays, withoutIt)
        try arrive(hevyRow(), withoutIt)
        try arrive(hevyRow(), hevyOnly)

        func remove(_ id: String) async throws {
            if onAnOlderServer { try await deleteOnAnOlderServer(id, from: database) } else { try await delete(id, from: database) }
        }
        try await remove("activity-health-a")

        try await expectSameTotals(database, as: withoutIt)
        #expect(try await log(database) == log(withoutIt))
        let state = healthMetres == 990 ? "linked" : "pending"
        for server in [database, withoutIt] {
            #expect(try await count("activity_record WHERE activity_id = 'activity-health-b' AND source = 'hevy' AND link_state = '\(state)'",
                                    server) == 1)
        }

        // Then that one goes too, and the Hevy row has nothing left to join.
        try await remove("activity-health-b")
        try await expectSameTotals(database, as: hevyOnly)
        #expect(try await log(database) == log(hevyOnly))
    }

    /// The answer already given was about the recording that has gone. The one
    /// now asked for is about another, and the player has not given it.
    @Test("A question asked again after a deletion takes a new answer", arguments: [ActivityAnswer.same, .separate])
    func aQuestionAskedAgainIsAnsweredAgain(_ reply: ActivityAnswer) async throws {
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(in: database)
        try arrive(healthRow(metres: 800), database)
        try arrive(hevyRow(), database)
        try arrive(healthRow("health-b", start: 3010, metres: 800), database)
        func receipt(_ reply: ActivityAnswer, _ activityIDs: [String], repeated: Bool = false) -> ActivityAnswerReceiptPayload {
            .init(recordID: "hevy-w-4", answer: reply, activityIDs: activityIDs, duplicate: repeated)
        }
        #expect(try await answer(.same, hour: 0, database) == .answered(receipt(.same, ["activity-health-a"])))
        try await delete("activity-health-a", from: database)
        try #require(try await count("activity_record WHERE activity_id = 'activity-health-b' AND link_state = 'pending'", database) == 1)

        let answered: [String] = ["activity-health-b"] + (reply == .separate ? ["activity-hevy-w-4"] : [])
        #expect(try await answer(reply, hour: 2, database) == .answered(receipt(reply, answered)))
        #expect(try await count("activity_record WHERE link_state = 'pending'", database) == 0)

        // Sent twice it is one answer, and it cannot be changed afterwards.
        let settled = try await totals(database)
        #expect(try await answer(reply, hour: 3, database) == .duplicate(receipt(reply, answered, repeated: true)))
        #expect(try await answer(reply == .same ? .separate : .same, hour: 3, database) == .conflict)
        #expect(try await totals(database) == settled)
    }

    /// The deleted recording had the session's one reward roll. It may have
    /// been the row's own by a sure match (990 m) or by the player's answer,
    /// or the row was still waiting to be told (800 m).
    @Test("Different, said to a question asked again after a deletion, wins no second reward roll",
          arguments: [(990.0, false), (800.0, true), (800.0, false)])
    func aQuestionAskedAgainWinsNoSecondRoll(firstMetres: Double, joinedByAnswer: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(in: database)
        try arrive(healthRow(metres: firstMetres), database)
        try arrive(hevyRow(), database)
        try arrive(healthRow("health-b", start: 3010, metres: 800), database)
        if joinedByAnswer { _ = try await answer(.same, hour: 0, database) }
        let before = firstMetres == 990 || joinedByAnswer ? "linked" : "pending"
        try #require(try await count("activity_record WHERE activity_id = 'activity-health-a' AND source = 'hevy' AND link_state = '\(before)'",
                                     database) == 1)
        try await delete("activity-health-a", from: database)
        try #require(try await count("activity_record WHERE activity_id = 'activity-health-b' AND link_state = 'pending'", database) == 1)

        _ = try await answer(.separate, hour: 2, database)
        _ = try await sweep(database, after: 5)

        #expect(try await count("activity_settlement WHERE activity_id = 'activity-hevy-w-4'", database) == 1)
        #expect(try await count("activity_settlement WHERE activity_id = 'activity-hevy-w-4' AND cause = 'waived'", database) == 1)
        #expect(try await count("session_drop_roll WHERE workout_id = 'activity-hevy-w-4'", database) == 0)
        // The recording that stays keeps the roll it had.
        #expect(try await count("activity_settlement WHERE activity_id = 'activity-health-b' AND cause != 'waived'", database) == 1)
    }

    /// Here the Apple Health recording is the one that waited, first on one row
    /// of a Hevy workout and then on another. It was never paid, so its roll is
    /// still to come.
    @Test("Different, said for a recording that was only ever asked about, still wins its own roll")
    func aRecordingAskedAboutAgainKeepsItsRoll() async throws {
        let database = try IronroadDatabase.inMemory()
        try logHevyWorkout(in: database)
        for index in [3, 4] { try arrive(hevyRow(index), database) }
        try arrive(healthRow(metres: 800), database)
        func waits(on activityID: String) async throws -> Bool {
            try await count("activity_record WHERE record_id = 'health-a' AND activity_id = '\(activityID)' AND link_state = 'pending'",
                            database) == 1
        }
        try #require(try await waits(on: "activity-hevy-w-3"))
        for id in ["w", "activity-hevy-w-3"] { try await delete(id, from: database) }
        try #require(try await waits(on: "activity-hevy-w-4"))

        _ = try await answer(.separate, for: "health-a", hour: 2, database)
        _ = try await sweep(database, after: 5)

        #expect(try await count("activity_settlement WHERE activity_id = 'activity-health-a' AND cause != 'waived'", database) == 1)
    }

    /// The Hevy workout came first, so the Apple Health recording is the one
    /// that waits on "Same activity?". With the workout and its row deleted,
    /// nothing is left to ask about, and the recording was never paid.
    @Test("A recording still waiting on a deleted workout's row counts on its own", arguments: [false, true])
    func aWaitingRecordingOutlivesTheRow(onAnOlderServer: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try logHevyWorkout(in: database)
        try arrive(hevyRow(), database)
        for server in [database, alone] { try arrive(healthRow(metres: 800), server) }
        #expect(try await count("activity_record WHERE record_id = 'health-a' AND link_state = 'pending'", database) == 1)

        for id in ["w", "activity-hevy-w-4"] {
            if onAnOlderServer { try await deleteOnAnOlderServer(id, from: database) } else { try await delete(id, from: database) }
        }

        try await expectSameTotals(database, as: alone)
        #expect(try await log(database) == log(alone))
        // Never having had its reward roll, it gets one from the sweep.
        _ = try await sweep(database, after: 2.1)
        for server in [database, alone] {
            #expect(try await count("activity_settlement WHERE activity_id = 'activity-health-a' AND cause != 'waived'", server) == 1)
        }
    }

    /// Someone deletes the Health copy so that the workout app's copy counts.
    /// The copy that arrives next must not join the one they deleted.
    @Test("A later copy of the session counts on its own")
    func aDeletedActivityTakesNoLaterMatch() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try arrive(healthRow(), database)
        try await delete("activity-health-a", from: database)

        let resolution = try arrive(hevyRow(), database)
        try arrive(hevyRow(), alone)

        guard case .founded = resolution.kind else { Issue.record("joined a deleted activity: \(resolution.kind)"); return }
        #expect(try await totals(database) == totals(alone))
    }

    @Test("A later stretch that day is priced as the first one")
    func aDeletedStretchUsesUpNoneOfTheDay() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, minutes: 60, in: database)
        try await delete("activity-health-\(Self.first)", from: database)
        for server in [database, alone] {
            try await record(Self.second, .yoga, endingAt: Self.evening, metres: nil, minutes: 60, in: server)
        }
        try await expectSameTotals(database, as: alone)
    }

    @Test("Stretches recorded here are paid as yoga is, share its day, and are paid once however often they are sent")
    func stretchingSharesTheDay() async throws {
        let stretched = try IronroadDatabase.inMemory(), yoga = try IronroadDatabase.inMemory()
        try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, minutes: 60, in: stretched)
        try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, minutes: 60, in: yoga)
        guard case .recorded = try await record(Self.second, .stretching, endingAt: Self.evening, metres: nil, minutes: 6, in: stretched) else {
            Issue.record("A stretch was not recorded")
            return
        }
        try await record(Self.second, .yoga, endingAt: Self.evening, metres: nil, minutes: 6, in: yoga)
        try await expectSameTotals(stretched, as: yoga)
        guard case .duplicate = try await record(Self.second, .stretching, endingAt: Self.evening, metres: nil, minutes: 6, in: stretched) else {
            Issue.record("The same stretch was paid again")
            return
        }
        try await expectSameTotals(stretched, as: yoga)
    }

    @Test("Two devices that stretched through the same minutes are asked about, and only one is paid until then")
    func twoDevicesStretched() async throws {
        let both = try IronroadDatabase.inMemory(), one = try IronroadDatabase.inMemory()
        for database in [both, one] { try await record(Self.first, .stretching, endingAt: Self.evening, metres: nil, minutes: 6, in: database) }
        guard case .recorded(let receipt) = try await record(
            Self.second, .stretching, endingAt: Self.evening.addingTimeInterval(10), metres: nil, minutes: 6, in: both) else {
            Issue.record("The second was not kept to ask about")
            return
        }
        #expect(receipt.linkState == .pending && receipt.baseXP.isEmpty)
        try await expectSameTotals(both, as: one)
    }

    /// Two apps saved one class, and the player called them separate. Whichever
    /// copy goes, the one that stays was the first class of its day.
    @Test("Deleting the first of two recordings of a class gives the second the full price", arguments: [false, true])
    func theClassThatStaysIsPricedAsTheFirst(onAnOlderServer: Bool) async throws {
        let both = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, minutes: 60, in: both)
        for server in [both, alone] {
            try await record(Self.second, .yoga, endingAt: Self.morning.addingTimeInterval(20), metres: nil, minutes: 60, in: server)
        }
        _ = try await answer(.separate, for: "health-\(Self.second)", hour: -1, both)

        let duplicate = "activity-health-\(Self.first)", kept = "activity-health-\(Self.second)"
        if onAnOlderServer {
            try await deleteOnAnOlderServer(duplicate, from: both)
        } else {
            try await delete(duplicate, from: both)
        }

        try await expectSameTotals(both, as: alone)
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: both).workout(id: kept, for: .owner))
        #expect(detail.activity?.revisions.map(\.reason) == [ActivityReceiptCopy.revisedSeparated.message,
                                                               "Updated when you deleted an earlier recording that day"])
    }

    /// The day's curve is read as each class arrives, so one that synced late
    /// can leave a class after it at the full price. Tidying up must not cost it.
    @Test("Deleting a recording never lowers another's price")
    func noOtherClassLosesXP() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        for server in [database, alone] {
            try await record(Self.second, .yoga, endingAt: Self.evening, metres: nil, minutes: 60, in: server)
            try await record(Self.first, .yoga, endingAt: Self.morning, metres: nil, minutes: 60, in: server)
        }
        let third = "33333333-7e9d-4a65-83ba-1e7c9d05f3a2"
        try await record(third, .yoga, endingAt: Self.morning.addingTimeInterval(4 * 3600), metres: nil, minutes: 60, in: database)

        try await delete("activity-health-\(third)", from: database)

        try await expectSameTotals(database, as: alone)
    }

    /// Older servers hid the row and went on paying it. The five-minute sweep
    /// puts those right once, in the inbox but without an alert.
    @Test("An activity an older server deleted is put right by the sweep, once")
    func theSweepPutsOldDeletionsRight() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await record(Self.first, .running, endingAt: Self.morning, in: database)
        for server in [database, alone] { try await record(Self.second, .running, endingAt: Self.evening, in: server) }

        try await deleteOnAnOlderServer("activity-health-\(Self.first)", from: database)

        try await expectSameTotals(database, as: alone)
        #expect(try await count("correction_event", database) == 1)
        #expect(try await count("correction_push_delivery", database) == 0)
        let runs = try await count("projection_run", database)
        _ = try await sweep(database, after: 2.1)
        #expect(try await count("projection_run", database) == runs)
    }

    /// This release changes no table, so its image can be rolled back. The old
    /// one pays the deleted activity again at its next replay.
    @Test("An older server that pays a deleted activity again is put right again")
    func theSweepWorksAgainAfterARollback() async throws {
        let database = try IronroadDatabase.inMemory(), alone = try IronroadDatabase.inMemory()
        try await record(Self.first, .running, endingAt: Self.morning, in: database)
        for server in [database, alone] { try await record(Self.second, .running, endingAt: Self.evening, in: server) }
        let id = "activity-health-\(Self.first)"
        let paid = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp, occurred_at FROM xp_event WHERE workout_id = ?", arguments: [id])
                .map { (skill: $0["skill"] as String, xp: $0["xp"] as Double, at: $0["occurred_at"] as Double) }
        }
        try await deleteOnAnOlderServer(id, from: database)

        try await database.writer.write { db in
            for row in paid {
                try db.execute(sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES (?, ?, ?, 'earned', ?, 'owner')",
                               arguments: [id, row.skill, row.xp, row.at])
            }
        }
        _ = try await sweep(database, after: 48)

        try await expectSameTotals(database, as: alone)
    }

    /// Before October 2026 an activity waited six hours for its reward roll.
    @Test("The sweep rolls no reward for an activity deleted while it waited")
    func aDeletedActivityIsNeverSettled() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            _ = try resolveActivity(healthRow(), causeKey: "test", recordedAt: t0, settleImmediately: false,
                                    bodyMassResolver: { _, _, _ in 80 }, in: db, for: .owner)
        }
        try await deleteOnAnOlderServer("activity-health-a", from: database)
        #expect(try await count("activity_settlement", database) == 0)
        #expect(try await count("game_event", database) == 0)
    }

    /// Once an Energy result has been scored, XP history is kept as an
    /// immutable first amount plus dated adjustments. The deletion must be one
    /// of those adjustments, so the skill page still adds up to the total.
    @Test("Under kept Energy history, the skill page still adds up")
    func protectedHistoryRecordsTheRemoval() async throws {
        let database = try IronroadDatabase.inMemory()
        let checks = SQLiteEnergyCheckReplayTests()
        try await checks.process(database, id: "lift", at: Self.morning, sets: 3, cached: true)
        try await answerEnergyCheck("lift", at: Self.morning, in: database)
        let before = try await totals(database)
        let id = "activity-health-\(Self.first)"
        try await record(Self.first, .running, endingAt: Self.evening, in: database)
        #expect(try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_source WHERE source_id = ?", arguments: [id])
        } == 1, "the activity's first amount is kept, or this test proves nothing")

        try await delete(id, from: database)

        let after = try await totals(database)
        for skill in Skill.allCases { #expect(abs((after[skill] ?? 0) - (before[skill] ?? 0)) < 1e-6, "\(skill)") }
        try await SQLiteEnergyCheckHistoryTests().assertCompleteHistory(database)
        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .endurance, awardLimit: 100, user: .owner)
        #expect(page.entries.contains { $0.workoutID == id && $0.sourceRemoved == true })
    }
}
