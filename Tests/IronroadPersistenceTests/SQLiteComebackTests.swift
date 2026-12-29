import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private let base = Date(timeIntervalSince1970: 1_800_000_000)
private func day(_ value: Double) -> Date { base.addingTimeInterval(value * 86_400) }
private let mass: ProjectionBodyMassResolver = { _, _, _ in 80 }

private struct Templates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        [
            "bench": HevyExerciseTemplate(id: "bench", title: "Bench", type: "weight_reps", primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false),
            "squat": HevyExerciseTemplate(id: "squat", title: "Squat", type: "weight_reps", primaryMuscleGroup: .quadriceps, secondaryMuscleGroups: [], isCustom: false),
            "0222DB42": HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration", primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        ].filter { ids.contains($0.key) }
    }
}

private func gym(_ id: String, ends end: Date, minutes: Double = 30, started: Bool = true, lift: String = "bench", sets: Int = 3,
                 row: Bool = false) -> HevyWorkout {
    let format = ISO8601DateFormatter()
    var exercises = [HevyExercise(title: lift, exerciseTemplateID: lift, sets: (0..<sets).map { _ in HevySet(type: .normal, weightKg: 60, reps: 8) })]
    if row { exercises.append(.init(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [.init(type: .normal, distanceMeters: 1000, durationSeconds: 300)])) }
    return HevyWorkout(id: id, title: id, startTime: started ? format.string(from: end.addingTimeInterval(-minutes * 60)) : nil,
                       endTime: format.string(from: end), exercises: exercises)
}

private func processor(_ workout: HevyWorkout, _ database: IronroadDatabase, receivedAt: Date, version: ScoringVersion = .current,
                       policy: WorkoutXPFinalizationPolicy = .immediateNeutral, user: UserID = .owner) -> ScoringWorkoutProcessor {
    ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: Templates(),
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: mass, workoutXPFinalizationPolicy: policy,
                                            now: { receivedAt }, user: user, pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
}

/// Scores one gym workout the way ingest does, by default as it ends.
private func score(_ workout: HevyWorkout, _ database: IronroadDatabase, receivedAt: Date? = nil, version: ScoringVersion = .current,
                   policy: WorkoutXPFinalizationPolicy = .immediateNeutral, user: UserID = .owner) async throws {
    try await processor(workout, database, receivedAt: receivedAt ?? workout.endDate!, version: version, policy: policy, user: user)
        .process(workoutID: workout.id!)
}

/// Records one Watch session through the real Health store.
@discardableResult
private func watch(_ number: Int, _ activity: ActivityType = .running, from start: Date, minutes: Double = 30, metres: Double = 5000,
                   _ database: IronroadDatabase, receivedAt: Date? = nil) async throws -> ActivityLinkState {
    let uuid = watchUUID(number), end = start.addingTimeInterval(minutes * 60), now = receivedAt ?? end
    let submission = HealthActivitySubmission(submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: activity,
        startedAt: start, endedAt: end, activeSeconds: minutes * 60, distanceMetres: metres, averageWatts: nil,
        method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: ScoringVersion.current.id)
    let result = try await SQLiteHealthActivityStore(database: database, bodyMassResolver: mass, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
        .record(submission, record: try HealthActivities.validate(submission, now: now), receivedAt: now, for: .owner)
    guard case .recorded(let receipt) = result else { throw UnexpectedResult() }
    return receipt.linkState
}
private struct UnexpectedResult: Error {}
private func watchUUID(_ number: Int) -> String { HealthSessionTestSupport.uuid(number).uuidString.lowercased() }
private func watchActivity(_ number: Int) -> String { "activity-health-\(watchUUID(number))" }

/// A one-kilometre row in the middle of a gym workout that logged the same
/// row (a sure match), or one that logged a different one (a doubtful match).
private func watchRow(_ number: Int, inWorkoutEnding end: Date, doubtful: Bool = false, _ database: IronroadDatabase,
                      receivedAt: Date? = nil) async throws -> ActivityLinkState {
    try await watch(number, .rowing, from: end.addingTimeInterval(-900), minutes: doubtful ? 10 : 5, metres: doubtful ? 1500 : 1000,
                    database, receivedAt: receivedAt)
}

private func bonus(_ database: IronroadDatabase, enabled: Bool, at date: Date = day(-400)) async throws {
    try await SQLiteComebackStore(database: database).configure(enabled: enabled, at: date)
}

/// A history scored with the bonus on, or off.
private func scored(enabled: Bool = true, _ play: (IronroadDatabase) async throws -> Void) async throws -> IronroadDatabase {
    let database = try IronroadDatabase.inMemory()
    try await bonus(database, enabled: enabled)
    try await play(database)
    return database
}

/// The same history both ways.
private func offAndOn(_ play: (IronroadDatabase) async throws -> Void) async throws -> (off: IronroadDatabase, on: IronroadDatabase) {
    (try await scored(enabled: false, play), try await scored(play))
}

/// What one session earned, muscle memory included, before Energy.
private func xp(_ id: String, _ database: IronroadDatabase) async throws -> Double {
    let total = try await database.writer.read { db throws in
        try Double.fetchOne(db, sql: """
            SELECT COALESCE((SELECT SUM(xp) FROM xp_event WHERE workout_id = ? AND kind = 'earned'), 0)
                 + COALESCE((SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE workout_id = ?), 0)
            """, arguments: [id, id]) ?? 0
    }
    #expect(total > 0, "\(id) earned nothing")
    return total
}

private func hasNoXP(_ id: String, _ database: IronroadDatabase) async throws -> Bool {
    try await database.writer.read { db throws in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = ?", arguments: [id]) == 0
    }
}

private struct Stamp: Equatable {
    let factor: Double
    let previousEnd: Date?
}

private func stamps(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> [String: Stamp] {
    try await database.writer.read { db throws in
        try Row.fetchAll(db, sql: "SELECT source_id, factor, previous_ended_at FROM comeback_source WHERE user_id = ?", arguments: [user.rawValue])
            .reduce(into: [:]) { result, row in
                result[row["source_id"]] = Stamp(factor: row["factor"], previousEnd: (row["previous_ended_at"] as Double?).map(Date.init(timeIntervalSince1970:)))
            }
    }
}

private func replayAll(_ database: IronroadDatabase, now: Date = day(1)) async throws {
    try await database.writer.write { db throws in
        _ = try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: mass)
    }
}

private func remove(_ id: String, _ database: IronroadDatabase, at date: Date = day(1)) async throws {
    _ = try await SQLiteWorkoutScoreStore(database: database, bodyMassResolver: mass, user: .owner)
        .markDeleted(workoutID: id, causeKey: "removed:\(id)", at: date)
}

/// What Delete in the Adventure Log does, to a gym workout and a recording alike.
private func removeFromLog(_ id: String, _ database: IronroadDatabase, at date: Date) async throws {
    let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: mass, now: { date })
    #expect(try await log.recentWorkouts(limit: 50, for: .owner).contains { $0.id == id }, "\(id) is not on the log")
    #expect(try await log.removeWorkout(id: id, for: .owner))
    #expect(try await !log.recentWorkouts(limit: 50, for: .owner).contains { $0.id == id })
}

/// Records an award the phone scored itself, as every build once did.
private func award(_ sourceID: String, xp: Double, at date: Date, _ database: IronroadDatabase) async throws {
    let source = try #require(DerivedAwardSources.source(id: sourceID))
    _ = try await SQLiteDerivedAwardStore(database: database, bodyMassResolver: mass, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
        .record(DerivedAwardRequest(awardID: awardID, source: source.id, skill: source.skills.first!, xp: xp, occurredAt: date, formulaVersion: 1),
                source: source, receivedAt: date, for: .owner)
}
private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func answer(_ recordID: String, _ answer: ActivityAnswer, _ database: IronroadDatabase, at date: Date = day(1)) async throws {
    let outcome = try await database.writer.write { db throws in
        try answerActivityQuestion(recordID: recordID, answer: answer, answeredAt: date, bodyMassResolver: mass, in: db, for: .owner)
    }
    guard case .answered = outcome else { throw UnexpectedResult() }
}

@Suite struct SQLiteComebackTests {

    // MARK: What it pays

    @Test func theFirstSessionBackPaysDoubleAndTheNextPaysNormally() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10)), database, policy: .energyEvidence)
            try await score(gym("next", ends: day(-9), lift: "squat"), database, policy: .energyEvidence)
        }
        #expect(try await xp("before", on) == xp("before", off))
        #expect(try await xp("back", on) == xp("back", off) * 2)
        #expect(try await xp("next", on) == xp("next", off))
        #expect(try await stamps(on) == ["before": Stamp(factor: 1, previousEnd: nil), "back": Stamp(factor: 2, previousEnd: day(-20)),
                                         "next": Stamp(factor: 1, previousEnd: day(-10))])

        // Every payload that names a bonus weekend names this too.
        let comeback = Comeback(gapStartedAt: day(-20))
        let history = SQLiteWorkoutHistoryStore(database: on)
        #expect(try await history.workout(id: "back", for: .owner)?.comeback == comeback)
        #expect(try await history.workout(id: "back", frozenOriginal: true, for: .owner)?.comeback == comeback)
        #expect(try await history.workout(id: "next", for: .owner)?.comeback == nil)
        #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.comeback) == [nil, comeback, nil])
        func outcomes(_ database: IronroadDatabase) async throws -> [String: WorkoutOutcomePayload] {
            Dictionary(uniqueKeysWithValues: try await SQLiteGameEventStore(database: database).unseen(limit: 10, for: .owner).outcomes.map { ($0.sourceWorkoutID, $0) })
        }
        let paid = try await outcomes(on), normal = try await outcomes(off)
        #expect(paid.mapValues(\.comeback) == ["before": nil, "back": comeback, "next": nil])
        #expect(try #require(paid["back"]).totalXP == (try #require(normal["back"]).totalXP * 2))
    }

    @Test func trainingEveryEighthDayIsDoubledAtMostOnceEveryFourWeeks() async throws {
        let on = try await scored { database in
            for number in 0...9 {
                try await score(gym("workout-\(number)", ends: day(Double(number) * 8 - 100)), database)
            }
        }
        let doubled = try await stamps(on).filter { $0.value.factor == 2 }.keys.sorted()
        #expect(doubled == ["workout-1", "workout-5", "workout-9"])
    }

    @Test func theGapRunsFromTheLastEndToTheNewStart() async throws {
        for (secondsShort, factor) in [(0.0, 2.0), (1.0, 1.0)] {
            let on = try await scored { database in
                try await score(gym("before", ends: day(-10)), database)
                try await score(gym("back", ends: day(-3).addingTimeInterval(1800 - secondsShort)), database)
            }
            #expect(try await stamps(on)["back"] == Stamp(factor: factor, previousEnd: day(-10)))
        }
    }

    @Test func aWeekendAndAComebackPayThreeTimes() async throws {
        let off = try IronroadDatabase.inMemory(), on = try IronroadDatabase.inMemory()
        try await SQLiteBonusWeekendStore(database: on).configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        try await bonus(on, enabled: true)
        let weekend = try await on.writer.read { db throws in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
        }
        let before = weekend.addingTimeInterval(-20 * 86_400), end = weekend.addingTimeInterval(3600)
        for database in [off, on] {
            try await score(gym("before", ends: before), database, policy: .energyEvidence)
            try await score(gym("back", ends: end, row: true), database, policy: .energyEvidence)
        }
        for id in ["back", "activity-hevy-back-1"] {
            #expect(abs(try await xp(id, on) - xp(id, off) * 3) < 1e-8, "\(id)")
        }
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: on).workout(id: "back", for: .owner))
        #expect(detail.bonusWeekend?.startsAt == weekend && detail.comeback?.gapStartedAt == before)
        #expect(detail.activities?.map(\.comeback) == [Comeback(gapStartedAt: before)])
        // The workout names both, and so does the receipt of the row inside it.
        #expect(detail.bonuses.map(\.name) == ["Bonus weekend", "Comeback bonus"])
        let row = try #require(detail.activities?.first)
        #expect(row.bonuses == detail.bonuses)
        #expect(row.basis?.weekendMultiplier == 1.5 && row.basis?.comebackMultiplier == 2)

        // The receipt names each factor, and says nothing when there is none.
        let receipts = try await on.writer.read { db throws in
            try Row.fetchAll(db, sql: "SELECT workout_id, calculation_context_json, source_workout_json FROM workout_calculation_receipt")
                .reduce(into: [String: (context: [String: Any], source: [String: Any])]()) { result, row in
                    func object(_ column: String) throws -> [String: Any] {
                        try #require(try JSONSerialization.jsonObject(with: Data((row[column] as String).utf8)) as? [String: Any])
                    }
                    result[row["workout_id"]] = (try object("calculation_context_json"), try object("source_workout_json"))
                }
                .mapValues { ($0.context["training_multiplier"] as? Double, $0.context["comeback_multiplier"] as? Double, $0.source["comeback"] != nil) }
        }
        #expect(receipts["back"]?.0 == 1.5 && receipts["back"]?.1 == 2 && receipts["back"]?.2 == true)
        #expect(receipts["before"]?.0 == 1 && receipts["before"]?.1 == nil && receipts["before"]?.2 == false)
    }

    @Test func movePointsIgnoreIt() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10), sets: 12, row: true), database)
        }
        func movePoints(_ database: IronroadDatabase) async throws -> [String: Int] {
            try await database.writer.read { db throws in
                Dictionary(uniqueKeysWithValues: try SQLiteJourneyStore(database: database).readAwards(db, for: .owner).map { ($0.workoutID, $0.movePoints) })
            }
        }
        let points = try await movePoints(on)
        #expect(points == (try await movePoints(off)))
        #expect(try #require(points["back"]) > 0)
        #expect(try await xp("back", on) == xp("back", off) * 2)
    }

    // MARK: Once stamped, always paid

    @Test func replaysEnergyChecksEditsAndRescoresKeepIt() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-1), row: true), database, policy: .energyEvidence)
        }
        let paid = try await xp("back", on)
        try await replayAll(on, now: day(-1))
        #expect(try await xp("back", on) == paid)

        var credited: [Double] = []
        for database in [off, on] {
            let store = SQLiteRecoveryEnergyXPStore(database: database, bodyMassResolver: mass, now: { day(-1) })
            let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first)
            let phone = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1, workoutID: "back", challenge: challenge.challenge,
                preWorkoutBalance: 7, energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 1, workoutCursor: challenge.requiredDebitCursor,
                computedAt: day(-1), evidenceStatus: .complete)
            credited.append(try await database.writer.write { db throws in
                func total() throws -> Double {
                    try readEnergyHistoryContributions(in: db, for: .owner)
                        .filter { $0.key.sourceID == "back" || $0.key.sourceID == "activity-hevy-back-1" }.values.reduce(0) { $0 + $1.amount }
                }
                let before = try total()
                guard case .changed = try applyEnergyCheck(workoutID: "back", evidence: .init(balance: 7, source: .phoneAttestation, attestation: phone),
                                                           at: day(-1), for: .owner, in: db, bodyMassResolver: mass) else { throw UnexpectedResult() }
                #expect(try total() < before)
                return try total()
            })
        }
        #expect(abs(credited[1] - credited[0] * 2) < 1e-8)

        // An edit that closes the gap, with more sets: same factor, new XP.
        let edited = gym("back", ends: day(-19), sets: 5, row: true)
        for database in [off, on] {
            _ = try await processor(edited, database, receivedAt: day(0), policy: .energyEvidence).reingest(workoutID: "back", causeKey: "edit", at: day(0))
        }
        #expect(try await xp("back", on) == xp("back", off) * 2)
        #expect(try await xp("back", on) != paid)

        // So does pricing everything again under another scoring version.
        for database in [off, on] {
            _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: mass)
                .rescore(toScoringVersion: 2, operationID: "reprice", now: day(0), for: .owner)
        }
        #expect(try await xp("back", on) == xp("back", off) * 2)
        #expect(try await stamps(on)["back"] == Stamp(factor: 2, previousEnd: day(-20)))
    }

    @Test func theSwitchChangesNothingAlreadyScored() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-50)), database)
            try await score(gym("back", ends: day(-40)), database)
        }
        let paid = try await xp("back", on), plain = try await xp("back", off)
        try await bonus(on, enabled: false, at: day(-39))
        try await bonus(off, enabled: true, at: day(-39))
        for database in [off, on] { try await replayAll(database) }
        #expect(try await xp("back", on) == paid)
        #expect(try await xp("back", off) == plain)

        // Scored while it was off: normal for good, even once it is on again.
        try await score(gym("quiet", ends: day(-20)), on)
        #expect(try await stamps(on)["quiet"] == Stamp(factor: 1, previousEnd: nil))
        try await bonus(on, enabled: true, at: day(-19))
        let quiet = try await xp("quiet", on)
        try await replayAll(on)
        #expect(try await xp("quiet", on) == quiet)
        #expect(try await stamps(on)["quiet"]?.factor == 1)
        // And the next return is paid.
        try await score(gym("again", ends: day(-5)), on)
        #expect(try await stamps(on)["again"] == Stamp(factor: 2, previousEnd: day(-20)))
    }

    @Test func aSessionFinishedBeforeTheSwitchIsNeverDoubled() async throws {
        for (secondsEarly, stamp) in [(1.0, Stamp(factor: 1, previousEnd: nil)), (0.0, Stamp(factor: 2, previousEnd: day(-20)))] {
            let database = try IronroadDatabase.inMemory()
            try await bonus(database, enabled: true, at: day(-10))
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10).addingTimeInterval(-secondsEarly)), database, receivedAt: day(-9))
            #expect(try await stamps(database)["back"] == stamp)
        }
    }

    @Test func aRepeatedDeliveryPaysOnce() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10), row: true), database)
        }
        let paid = try await xp("back", on), stamped = try await stamps(on)
        await #expect(throws: DuplicateXPAppend.self) { try await score(gym("back", ends: day(-10), row: true), on, receivedAt: day(-1)) }
        #expect(try await xp("back", on) == paid)
        #expect(try await stamps(on) == stamped)
    }

    // MARK: One gap pays once

    @Test func aLateSessionInsideAPaidGapChangesNothing() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-80)), database)
            try await score(gym("back", ends: day(-30)), database)
            // Nineteen days after "before", and over four weeks before "back":
            // the gap it closes has already paid.
            try await score(gym("late", ends: day(-61)), database, receivedAt: day(-2))
        }
        #expect(try await stamps(on) == ["before": Stamp(factor: 1, previousEnd: nil), "back": Stamp(factor: 2, previousEnd: day(-80)),
                                         "late": Stamp(factor: 1, previousEnd: day(-80))])
        #expect(try await xp("late", on) == xp("late", off))
        #expect(try await xp("back", on) == xp("back", off) * 2)
        // The next real gap pays.
        try await score(gym("again", ends: day(-1)), on)
        #expect(try await stamps(on)["again"] == Stamp(factor: 2, previousEnd: day(-30)))
    }

    @Test func aRemovedPredecessorLeavesTheStampAndDoesNotReopenTheGap() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("oldest", ends: day(-100)), database)
            try await score(gym("before", ends: day(-70)), database)
            try await score(gym("back", ends: day(-30)), database)
            try await remove("before", database)
        }
        #expect(try await xp("back", on) == xp("back", off) * 2)
        #expect(try await stamps(on)["back"] == Stamp(factor: 2, previousEnd: day(-70)))
        try await score(gym("late", ends: day(-65)), on, receivedAt: day(1))
        #expect(try await stamps(on)["late"] == Stamp(factor: 1, previousEnd: day(-100)))
    }

    @Test func aRemovedReturnNoLongerCountsAsASession() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-30)), database)
            try await score(gym("back", ends: day(-10)), database)
            try await score(gym("next", ends: day(-9)), database)
            try await remove("back", database)
        }
        // What was scored stays as it was scored.
        #expect(try await stamps(on)["back"]?.factor == 2)
        #expect(try await stamps(on)["next"] == Stamp(factor: 1, previousEnd: day(-10)))
        #expect(try await hasNoXP("back", on))

        // Removed before anything followed it, its gap is still waiting.
        let waiting = try await scored { database in
            try await score(gym("before", ends: day(-30)), database)
            try await score(gym("back", ends: day(-10)), database)
            try await remove("back", database, at: day(-9.5))
            try await score(gym("next", ends: day(-9)), database)
        }
        #expect(try await stamps(waiting)["next"] == Stamp(factor: 2, previousEnd: day(-30)))

        // A cardio row keeps its XP when its workout is removed, doubled, so
        // that gap has paid.
        let kept = try await scored { database in
            try await score(gym("before", ends: day(-60)), database)
            try await score(gym("back", ends: day(-40), row: true), database)
            let paid = try await xp("activity-hevy-back-1", database)
            try await remove("back", database, at: day(-39.5))
            #expect(try await xp("activity-hevy-back-1", database) == paid)
            try await score(gym("next", ends: day(-1)), database)
        }
        #expect(try await stamps(kept)["next"] == Stamp(factor: 2, previousEnd: day(-40)))
    }

    /// A deleted recording did not happen. Its XP goes back, double and all,
    /// so its gap waits for the next session and is never paid twice.
    @Test func aRecordingRemovedFromTheLogLeavesItsGapWaiting() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-30)), database)
            for (number, start) in [(1, -10.0), (2, -9.0), (3, -8.0)] {
                try await watch(number, from: day(start), database)
                _ = try await xp(watchActivity(number), database)
                try await removeFromLog(watchActivity(number), database, at: day(start + 0.5))
                #expect(try await hasNoXP(watchActivity(number), database))
            }
        }
        let stamped = try await stamps(on)
        for number in 1...3 {
            #expect(stamped[watchActivity(number)] == Stamp(factor: 2, previousEnd: day(-30)), "recording \(number)")
        }
    }

    @Test func aDeletedWorkoutAndItsRemovedCardioRowLeaveTheirGapWaiting() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-30)), database)
            try await score(gym("back", ends: day(-10), row: true), database)
            try await remove("back", database, at: day(-9.9))
            // Its row still stands, doubled, until that is deleted as well.
            _ = try await xp("activity-hevy-back-1", database)
            try await removeFromLog("activity-hevy-back-1", database, at: day(-9.8))
            #expect(try await hasNoXP("activity-hevy-back-1", database))
            try await score(gym("next", ends: day(-9)), database)
        }
        #expect(try await stamps(on)["next"] == Stamp(factor: 2, previousEnd: day(-30)))
    }

    @Test func aRecordingRemovedFromTheLogEndsNoGap() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-20)), database)
            try await watch(1, from: day(-15), database)
            try await removeFromLog(watchActivity(1), database, at: day(-14.5))
            // Five days after the run, ten after the gym workout.
            try await score(gym("next", ends: day(-10)), database)
        }
        #expect(try await stamps(on)["next"] == Stamp(factor: 2, previousEnd: day(-20)))
    }

    /// Deleting a recording leaves the row it was joined to counting on its
    /// own, still part of the workout that logged it.
    @Test func aRowLeftBehindByADeletedRecordingKeepsItsWorkoutsFactor() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            #expect(try await watchRow(1, inWorkoutEnding: day(-10), database) == .founding)
            try await score(gym("back", ends: day(-10), row: true), database)
            let log = SQLiteWorkoutHistoryStore(database: database, bodyMassResolver: mass, now: { day(-9.9) })
            #expect(try await log.removeWorkout(id: watchActivity(1), for: .owner))
            #expect(try await hasNoXP(watchActivity(1), database))
        }
        #expect(try await stamps(on)["activity-hevy-back-1"] == Stamp(factor: 2, previousEnd: day(-20)))
        #expect(try await xp("activity-hevy-back-1", on) == xp("activity-hevy-back-1", off) * 2)
    }

    /// A recording that waits on "Same activity?" has earned nothing, so its gap
    /// is judged when it comes to count: here, once the workout it was asked
    /// about has gone and given its double back.
    @Test func aRecordingLeftWaitingByADeletedWorkoutTakesTheGap() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10), row: true), database)
            #expect(try await watchRow(1, inWorkoutEnding: day(-10), doubtful: true, database, receivedAt: day(-9.9)) == .pending)
            for id in ["back", "activity-hevy-back-1"] { try await removeFromLog(id, database, at: day(-9.8)) }
        }
        #expect(try await stamps(on)[watchActivity(1)] == Stamp(factor: 2, previousEnd: day(-20)))
        #expect(try await xp(watchActivity(1), on) == xp(watchActivity(1), off) * 2)
    }

    /// Twice what level 66 pays is exactly what level 99 pays, so a sum that
    /// left the comeback out would name a level the player never held.
    @Test func aDoubledActivitysSumKeepsTheLevelHeldBeforeIt() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await database.writer.write { db throws in
                let lampAt = day(-11).timeIntervalSince1970
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'lamp', 'granted', ?)",
                               arguments: [lampAt])
                try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'lamp', 'conditioning', ?, 'granted', ?)",
                               arguments: [Double(LevelCurve.xp(forLevel: 66)), lampAt])
            }
            try await watch(1, .tennis, from: day(-10), database)
        }
        func receipt(_ database: IronroadDatabase) async throws -> ActivityReceiptPayload {
            try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: watchActivity(1), for: .owner)?.activity)
        }
        let normal = try #require(try await receipt(off).basis), doubled = try #require(try await receipt(on).basis)
        #expect(normal.skills.map(\.levelBefore) == [66] && normal.comebackMultiplier == nil)
        #expect(doubled.skills.map(\.levelBefore) == [66] && doubled.comebackMultiplier == 2)
        #expect(doubled.baseXP == normal.baseXP)
    }

    /// The total, the skill rows and the sum under them are one figure: on a
    /// run's own page and in the Log, and for a row inside a gym workout, both
    /// before and after the entry is saved.
    @Test func theStepsRowsAndTotalOfADoubledActivityAgree() async throws {
        let on = try await scored { database in
            // Long enough ago to have faded, so there is muscle memory to double.
            try await watch(9, from: day(-160), minutes: 180, metres: 36_000, database)
            try await score(gym("before", ends: day(-75)), database)
            try await score(gym("back", ends: day(-40), row: true), database)
            try await watch(1, from: day(-2), database)
        }
        let run = watchActivity(1), log = SQLiteWorkoutHistoryStore(database: on)
        func save(_ ids: [String]) async throws {
            try await on.writer.write { db throws in
                for id in ids { #expect(try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: day(-1)), in: db, for: .owner)) }
            }
        }
        func lines(_ receipt: ActivityReceiptPayload?, bonus: [WorkoutXPAttributionPayload]?, total: Double) throws -> [String] {
            let receipt = try #require(receipt), working = try #require(receipt.working(bonus: bonus))
            #expect(receipt.bonuses.map(\.kind) == [.comeback])
            #expect(working.steps.last?.text == "Comeback bonus, × 2")
            #expect(working.credits.compactMap(\.xp).reduce(0, +) == working.total)
            #expect(XPFormat.whole(working.total) == XPFormat.whole(receipt.credits(bonus: bonus).reduce(0) { $0 + $1.xp }))
            #expect(XPFormat.whole(working.total) == XPFormat.whole(total))
            return (working.steps + working.credits).map { "\($0.text) = \($0.xp ?? 0)" }
        }

        // The tiles carry muscle memory once any entry is saved.
        try await save([watchActivity(9)])
        var live: [String] = []
        for saved in [false, true] {
            if saved { try await save(["back", "activity-hevy-back-1", run]) }
            let workout = try #require(try await log.workout(id: "back", for: .owner))
            let row = try #require(workout.activities?.first)
            #expect(workout.bonuses.map(\.kind) == [.comeback])
            let page = try #require(try await log.workout(id: run, for: .owner))
            let entry = try #require(try await log.recentWorkouts(limit: 10, for: .owner).first { $0.id == run })
            #expect(page.bonuses.isEmpty && entry.bonuses.map(\.kind) == [.comeback])
            #expect(entry.totalXPIncludingMuscleMemory > entry.totalXP + 1, "without muscle memory this proves less")

            let read = try lines(row, bonus: nil, total: row.credited.reduce(0) { $0 + $1.xp })
                + lines(page.activity, bonus: page.bonusAttributions, total: entry.totalXPIncludingMuscleMemory)
            if saved { #expect(read == live) } else { live = read }
        }
    }

    /// A corrected date keeps the double already paid, for the gap already paid.
    @Test func movingADoubledWorkoutToAnEarlierDateDoesNotReopenItsGap() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-60)), database)
            try await score(gym("back", ends: day(-40)), database)
            _ = try await processor(gym("back", ends: day(-59)), database, receivedAt: day(-39.5))
                .reingest(workoutID: "back", causeKey: "edit", at: day(-39.5))
            try await score(gym("next", ends: day(-39)), database)
            // The next real gap pays.
            try await score(gym("again", ends: day(-1)), database)
        }
        let stamped = try await stamps(on)
        #expect(stamped["back"] == Stamp(factor: 2, previousEnd: day(-60)))
        #expect(stamped["next"] == Stamp(factor: 1, previousEnd: day(-59)))
        #expect(stamped["again"] == Stamp(factor: 2, previousEnd: day(-39)))
    }

    /// Nor does a small correction cost the next return, which is measured
    /// from where the paid gap ended.
    @Test func correctingADoubledWorkoutsTimeDoesNotCostTheNextReturn() async throws {
        let on = try await scored { database in
            try await score(gym("before", ends: day(-60)), database)
            try await score(gym("back", ends: day(-50)), database)
            // It ended an hour earlier than it first said.
            _ = try await processor(gym("back", ends: day(-50).addingTimeInterval(-3600)), database, receivedAt: day(-49.5))
                .reingest(workoutID: "back", causeKey: "edit", at: day(-49.5))
            try await score(gym("next", ends: day(-9)), database)
        }
        // It started half an hour before its end when it was doubled.
        #expect(try await stamps(on)["next"] == Stamp(factor: 2, previousEnd: day(-50).addingTimeInterval(-1800)))
    }

    // MARK: What is one session

    /// Logged afterwards, a workout can start and end at the same moment.
    @Test(arguments: [30, 0] as [Double])
    func aGymWorkoutAndItsCardioRowsAreOneSession(minutes: Double) async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10), minutes: minutes, row: true), database)
        }
        for id in ["back", "activity-hevy-back-1"] { #expect(try await xp(id, on) == xp(id, off) * 2, "\(id)") }
        let stamped = try await stamps(on)
        for id in ["back", "activity-hevy-back-1", "activity-record:hevy-back-1"] {
            #expect(stamped[id] == Stamp(factor: 2, previousEnd: day(-20)), "\(id)")
        }
    }

    @Test(arguments: [false, true])
    func aLinkedWatchRecordingSharesTheFactor(watchFirst: Bool) async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            if watchFirst {
                #expect(try await watchRow(1, inWorkoutEnding: day(-10), database) == .founding)
                try await score(gym("back", ends: day(-10), row: true), database)
            } else {
                try await score(gym("back", ends: day(-10), row: true), database)
                #expect(try await watchRow(1, inWorkoutEnding: day(-10), database, receivedAt: day(-9.9)) == .linked)
            }
        }
        let activityID = watchFirst ? watchActivity(1) : "activity-hevy-back-1"
        let stamped = try await stamps(on)
        for id in ["back", activityID, "activity-record:hevy-back-1", "activity-record:health-\(watchUUID(1))"] {
            #expect(stamped[id] == Stamp(factor: 2, previousEnd: day(-20)), "\(id)")
        }
        for id in ["back", activityID] { #expect(try await xp(id, on) == xp(id, off) * 2, "\(id)") }
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: on).workout(id: "back", for: .owner))
        #expect(detail.comeback == Comeback(gapStartedAt: day(-20)))
        #expect(detail.activities?.map(\.comeback) == [Comeback(gapStartedAt: day(-20))])
        // The day after is a normal session.
        try await score(gym("next", ends: day(-9)), on)
        #expect(try await stamps(on)["next"]?.factor == 1)
    }

    @Test func aDoubtfulRecordingNeverPaysTheGapTwice() async throws {
        // The gym workout first: whatever the answer, only it is doubled.
        for reply in [ActivityAnswer.same, .separate] {
            let (off, on) = try await offAndOn { database in
                try await score(gym("before", ends: day(-20)), database)
                try await score(gym("back", ends: day(-10), row: true), database)
                #expect(try await watchRow(1, inWorkoutEnding: day(-10), doubtful: true, database, receivedAt: day(-9.9)) == .pending)
                try await answer("health-\(watchUUID(1))", reply, database)
            }
            #expect(try await stamps(on)["activity-record:health-\(watchUUID(1))"] == Stamp(factor: 1, previousEnd: nil))
            #expect(try await xp("activity-hevy-back-1", on) == xp("activity-hevy-back-1", off) * 2)
            if reply == .separate { #expect(try await stamps(on)[watchActivity(1)] == Stamp(factor: 1, previousEnd: nil)) }
        }
        // The Watch first: it took the gap, so the gym workout is not doubled.
        let on = try await scored { database in
            try await score(gym("before", ends: day(-20)), database)
            #expect(try await watchRow(1, inWorkoutEnding: day(-10), doubtful: true, database) == .founding)
            try await score(gym("back", ends: day(-10), row: true), database)
            try await answer("hevy-back-1", .separate, database)
        }
        #expect(try await stamps(on)[watchActivity(1)] == Stamp(factor: 2, previousEnd: day(-20)))
        for id in ["back", "activity-record:hevy-back-1", "activity-hevy-back-1"] {
            #expect(try await stamps(on)[id] == Stamp(factor: 1, previousEnd: day(-20)), "\(id)")
        }
    }

    @Test func aRowKeptSeparateStillSharesItsWorkoutsFactor() async throws {
        // Switched on between the end of the Watch row and the end of the
        // workout around it, so the workout is the one that is doubled.
        let database = try IronroadDatabase.inMemory()
        try await bonus(database, enabled: true, at: day(-10).addingTimeInterval(-60))
        try await score(gym("before", ends: day(-20)), database)
        #expect(try await watchRow(1, inWorkoutEnding: day(-10), doubtful: true, database) == .founding)
        try await score(gym("back", ends: day(-10), row: true), database)
        try await answer("hevy-back-1", .separate, database)
        let stamped = try await stamps(database)
        #expect(stamped[watchActivity(1)] == Stamp(factor: 1, previousEnd: nil))
        for id in ["back", "activity-record:hevy-back-1", "activity-hevy-back-1"] {
            #expect(stamped[id] == Stamp(factor: 2, previousEnd: day(-20)), "\(id)")
        }
    }

    @Test func aRowCorrectedLaterTakesItsWorkoutsFactor() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database, version: .v5)
            try await score(gym("back", ends: day(-10), row: true), database, version: .v5)
            try await score(gym("next", ends: day(-2)), database)
            let corrections = SQLiteActivityCorrectionStore(database: database, bodyMassResolver: mass)
            let preview = try await corrections.preview(workoutID: "back", exerciseIndex: 1, now: day(0), for: .owner)
            _ = try await corrections.apply(workoutID: "back", exerciseIndex: 1, digest: preview.digest, operationID: "op", now: day(0), for: .owner)
        }
        #expect(try await stamps(on)["activity-hevy-back-1"] == Stamp(factor: 2, previousEnd: day(-20)))
        #expect(try await xp("activity-hevy-back-1", on) == xp("activity-hevy-back-1", off) * 2)
    }

    @Test func aRecordedActivityOnItsOwnEarnsItAndEndsAGap() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-30)), database)
            // The Watch's clock is a minute ahead of the server's.
            #expect(try await watch(1, from: day(-15), database, receivedAt: day(-15).addingTimeInterval(1740)) == .founding)
            try await score(gym("next", ends: day(-9)), database)
        }
        #expect(try await xp(watchActivity(1), on) == xp(watchActivity(1), off) * 2)
        #expect(try await stamps(on) == ["before": Stamp(factor: 1, previousEnd: nil), watchActivity(1): Stamp(factor: 2, previousEnd: day(-30)),
                                         "activity-record:health-\(watchUUID(1))": Stamp(factor: 2, previousEnd: day(-30)),
                                         "next": Stamp(factor: 1, previousEnd: day(-15).addingTimeInterval(1800))])
        #expect(try await SQLiteWorkoutHistoryStore(database: on).workout(id: watchActivity(1), for: .owner)?.activity?.comeback
                == Comeback(gapStartedAt: day(-30)))
    }

    @Test func mindfulMinutesNeitherEndAGapNorEarnIt() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await award("healthkit.mindful-minutes", xp: 100, at: day(-5), database)
            try await score(gym("back", ends: day(-4)), database)
        }
        #expect(try await xp(awardID, on) == xp(awardID, off))
        #expect(try await stamps(on)[awardID] == nil)
        #expect(try await stamps(on)["back"] == Stamp(factor: 2, previousEnd: day(-20)))
    }

    /// It says when the session ended and not when it began, so there is no
    /// gap to double it for.
    @Test(arguments: ["healthkit.workout.endurance", "healthkit.workout.conditioning", "healthkit.flexibility"], [false, true])
    func everyOtherDerivedAwardEndsAGapWhileItsXPStandsAndIsNeverDoubled(sourceID: String, removed: Bool) async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await award(sourceID, xp: 300, at: day(-12), database)
        }
        #expect(try await xp(awardID, on) == xp(awardID, off))
        if removed {
            try await removeFromLog(awardID, on, at: day(-11))
            #expect(try await hasNoXP(awardID, on))
        }
        // Six days after the recording, fourteen after the gym workout.
        try await score(gym("next", ends: day(-6)), on)
        #expect(try await stamps(on)["next"] == (removed ? Stamp(factor: 2, previousEnd: day(-20)) : Stamp(factor: 1, previousEnd: day(-12))))
    }

    @Test func aWorkoutWithNoStartIsNeverDoubledButEndsAGap() async throws {
        let (off, on) = try await offAndOn { database in
            try await score(gym("before", ends: day(-20)), database)
            try await score(gym("back", ends: day(-10), started: false), database)
            try await score(gym("next", ends: day(-9)), database)
        }
        #expect(try await xp("back", on) == xp("back", off))
        #expect(try await stamps(on)["back"]?.factor == 1)
        #expect(try await stamps(on)["next"] == Stamp(factor: 1, previousEnd: day(-10)))
    }

    @Test func oneAccountsSessionsNeverTouchAnothers() async throws {
        let other = try UserID("other")
        let (off, on) = try await offAndOn { database in
            try await database.writer.write { db in try provisionDefaultNotificationPreferences(for: other, at: day(-60), in: db) }
            // The other account's gap lies inside the owner's paid one.
            try await score(gym("before", ends: day(-30)), database)
            try await score(gym("other-before", ends: day(-28)), database, user: other)
            try await score(gym("back", ends: day(-15)), database)
            try await score(gym("other-back", ends: day(-18)), database, user: other)
        }
        #expect(try await stamps(on) == ["before": Stamp(factor: 1, previousEnd: nil), "back": Stamp(factor: 2, previousEnd: day(-30))])
        #expect(try await stamps(on, for: other) == ["other-before": Stamp(factor: 1, previousEnd: nil), "other-back": Stamp(factor: 2, previousEnd: day(-28))])
        for id in ["back", "other-back"] { #expect(try await xp(id, on) == xp(id, off) * 2, "\(id)") }
    }

    @Test("Coming back before a player joined pays no bonus, and coming back after does. The owner played before there were accounts, so theirs was paid")
    func beforeJoining() async throws {
        let friend = try UserID("friend")
        for user in [friend, .owner] {
            let database = try await scored { database in
                try await database.writer.write { db in
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                                   arguments: [user.rawValue, String(repeating: "a", count: 64), day(-10).timeIntervalSince1970])
                    if user != .owner { try provisionDefaultNotificationPreferences(for: user, at: day(-10), in: db) }
                }
                try await score(gym("older", ends: day(-30)), database, receivedAt: day(-10), user: user)
                try await score(gym("before", ends: day(-12)), database, receivedAt: day(-10), user: user)
                try await score(gym("since", ends: day(1)), database, user: user)
            }
            let kept = try await stamps(database, for: user)
            #expect(kept["before"]?.factor == (user == .owner ? 2 : 1), "\(user.rawValue)")
            // Paid once in four weeks at most, so the owner, paid 13 days before, is not paid again.
            #expect(kept["since"] == Stamp(factor: user == .owner ? 1 : 2, previousEnd: day(-12)), "\(user.rawValue)")
        }
    }

    // MARK: Storage

    @Test func aStampCannotBeChangedOrInvented() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(gym("before", ends: day(-20)), database)
        func insert(_ values: String) -> String {
            "INSERT INTO comeback_source(user_id, source_id, factor, previous_ended_at, started_at) VALUES ('owner', 'x', \(values))"
        }
        // A double holds both ends of the gap it paid for.
        let allowed = insert("2, 1, 2")
        let refused = ["UPDATE comeback_source SET factor = 2, previous_ended_at = 1, started_at = 2"]
            + ["2, NULL, 2", "2, 1, NULL", "3, 1, 2", "1.5, 1, 2", "0, 1, 2"].map(insert)
        for sql in refused {
            await #expect(throws: (any Error).self, "\(sql)") { try await database.writer.write { db in try db.execute(sql: sql) } }
        }
        #expect(try await stamps(database) == ["before": Stamp(factor: 1, previousEnd: nil)])
        try await database.writer.write { db in try db.execute(sql: allowed) }
    }

    @Test func historyFromBeforeTheMigrationIsNeverRepriced() async throws {
        let database = try IronroadDatabase.inMemory()
        // The database as it was before v82.
        try await database.writer.write { db in
            try db.execute(sql: "DROP TABLE comeback_source; DROP TABLE comeback_state; DELETE FROM grdb_migrations WHERE identifier = 'v82-comeback-source'")
        }
        try await score(gym("before", ends: day(-20)), database)
        try await score(gym("back", ends: day(-10), row: true), database)
        #expect(try await watchRow(1, inWorkoutEnding: day(-10), doubtful: true, database, receivedAt: day(-9.9)) == .pending)
        try await watch(2, from: day(-2), database)
        let paid = try await xp("back", database)

        try IronroadDatabase.migrator.migrate(database.writer)
        let sources = ["before", "back", "activity-hevy-back-1", watchActivity(2)]
            + ["hevy-back-1", "health-\(watchUUID(1))", "health-\(watchUUID(2))"].map { "activity-record:\($0)" }
        #expect(try await stamps(database) == Dictionary(uniqueKeysWithValues: sources.map { ($0, Stamp(factor: 1, previousEnd: nil)) }))
        try await bonus(database, enabled: true)
        try await replayAll(database)
        #expect(try await xp("back", database) == paid)
        // Its sessions still count towards the next gap.
        try await score(gym("again", ends: day(10)), database)
        #expect(try await stamps(database)["again"] == Stamp(factor: 2, previousEnd: day(-2).addingTimeInterval(1800)))
    }

    /// Off, the only difference from a database that has never heard of the
    /// bonus is the neutral stamp itself.
    @Test func switchedOffEveryRowAndPayloadIsAsItWas() async throws {
        let off = try IronroadDatabase.inMemory(), without = try IronroadDatabase.inMemory()
        try await bonus(off, enabled: false)
        try await without.writer.write { db in try db.execute(sql: "DROP TABLE comeback_source; DROP TABLE comeback_state") }
        for database in [off, without] {
            try await score(gym("before", ends: day(-20)), database, policy: .energyEvidence)
            try await score(gym("back", ends: day(-10), row: true), database, policy: .energyEvidence)
            _ = try await watchRow(1, inWorkoutEnding: day(-10), database, receivedAt: day(-9.9))
            try await watch(2, from: day(-1), database)
        }
        /// The stored receipts keep their keys in whatever order they were written.
        @Sendable func sorted(_ json: String) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: try JSONSerialization.jsonObject(with: Data(json.utf8)), options: .sortedKeys), as: UTF8.self)
        }
        func everything(_ database: IronroadDatabase) async throws -> [String] {
            var lines = try await database.writer.read { db throws in
                try ["xp_event", "muscle_memory_event", "workout_set_xp", "workout_base_award", "skill_decay_event", "kinetics_forge",
                     "energy_history_origin_amount", "workout_calculation_skill", "workout_calculation_set", "bonus_weekend_source"]
                    .flatMap { try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.debugDescription) }
                    + Row.fetchAll(db, sql: "SELECT calculation_context_json, source_workout_json FROM workout_calculation_receipt ORDER BY rowid")
                    .flatMap { try [sorted($0[0]), sorted($0[1])] }
            }
            let history = SQLiteWorkoutHistoryStore(database: database)
            func add(_ value: some Encodable) throws { lines.append(String(decoding: try APIJSONCoding.encode(value), as: UTF8.self)) }
            for id in ["before", "back", watchActivity(2)] {
                for original in [false, true] { try add(try await history.workout(id: id, frozenOriginal: original, for: .owner)) }
            }
            try add(try await history.recentWorkouts(limit: 10, for: .owner))
            try add(try await SQLiteGameEventStore(database: database).unseen(limit: 10, for: .owner).outcomes)
            // Event ids are random, and a session's skills are written in no fixed order.
            return lines.map { $0.replacingOccurrences(of: "evt_[0-9a-f]{32}", with: "evt", options: .regularExpression) }.sorted()
        }
        let rows = try await everything(off)
        #expect(rows.count > 60)
        #expect(rows == (try await everything(without)))
        #expect(!rows.contains { $0.contains("comeback") })
        let stamped = try await stamps(off)
        #expect(stamped.count == 7)
        #expect(stamped.values.allSatisfy { $0 == Stamp(factor: 1, previousEnd: nil) })
    }
}
