import Foundation
import Testing

@testable import IronroadCore

/// `DiaryJudge.evaluate(strikes:)`: a struck task ignores the evidence
/// named against it and nothing else, whatever shape of requirement it is.
/// Hand-built tasks and evidence only, the same rule `DiaryJudgeLiftTests`
/// and `DiaryJudgeOutingTests` follow (the plan's Global Constraints) — a
/// row Ollie edits in DataGrip can never change what this suite asserts.
@Suite("Diary judge: strikes")
struct DiaryStrikeTests {

    // MARK: - Lift-shaped evidence (workout ids, day offsets)

    private static let liftDay: TimeInterval = 86_400
    private static let liftStart = Date(timeIntervalSince1970: 1_790_000_000)

    private func at(_ days: Double) -> Date { Self.liftStart.addingTimeInterval(days * Self.liftDay) }

    private func set(
        _ workout: String, day: Double, exercise: Int = 0, index: Int = 0,
        title: String = "Bench Press (Barbell)", type: String = "weight_reps", primary: String = "chest",
        kg: Double? = nil, reps: Double? = nil
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: at(day).addingTimeInterval(-3_600), occurredAt: at(day),
            exerciseIndex: exercise, setIndex: index, templateID: "id-\(title)", title: title,
            templateType: type, primaryMuscleGroup: primary, isCustom: false, setType: "normal",
            weightKilograms: kg, repetitions: reps, durationSeconds: nil, distanceMetres: nil
        )
    }

    private let configured80: @Sendable (Date) -> BodyMassReading? = { _ in
        BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured)
    }

    // MARK: - Outing-shaped evidence (London-timezone origin, hour offsets)

    /// Monday 5 October 2026, 08:00 in London (BST) — the same fixed origin
    /// `DiaryJudgeOutingTests` uses, so week-boundary arithmetic is proven.
    private static let outingOrigin: Date = {
        var components = DateComponents()
        components.year = 2026; components.month = 10; components.day = 5
        components.hour = 8
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: components)!
    }()

    private func at(hours: Double) -> Date { Self.outingOrigin.addingTimeInterval(hours * 3_600) }

    private func outing(
        _ id: String, _ kind: DiaryOutingKind, startHours: Double, minutes: Double, metres: Double? = nil
    ) -> DiaryOutingEvidence {
        DiaryOutingEvidence(
            id: id, source: .health, kind: kind, startedAt: at(hours: startHours),
            endedAt: at(hours: startHours).addingTimeInterval(minutes * 60),
            durationSeconds: minutes * 60, distanceMetres: metres, ascentMetres: nil
        )
    }

    /// A Hevy cardio set that `DiaryOutings.fromHevy` turns into a running
    /// outing `"hevy:\(workout):running"`, on the same London origin as
    /// `outing(...)`, so a Hevy and a Health recording can be placed in the
    /// same or a different time window deliberately.
    private func hevyRunningSet(_ workout: String, startHours: Double, minutes: Double, metres: Double? = nil) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: at(hours: startHours),
            occurredAt: at(hours: startHours).addingTimeInterval(minutes * 60),
            exerciseIndex: 0, setIndex: 0, templateID: "id-running", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: minutes * 60, distanceMetres: metres
        )
    }

    // MARK: - Tests

    @Test("Striking a lift task's workout unticks it; a later workout re-ticks it dated to itself")
    func strikingALiftWorkoutUnticksThenAnotherRetick() {
        let task = DiaryTask("test.lift", "barbell", .easy, "A test task.", .logLift(TestMovements.bench))
        let fromA = [set("A", day: 2, kg: 60, reps: 8)]

        let ticked = DiaryJudge.evaluate(DiaryEvidence(sets: fromA, bodyMass: configured80, now: at(100)), tasks: [task])[0]
        #expect(ticked.completion?.evidenceRef == "A")

        let struckOnA = DiaryJudge.evaluate(DiaryEvidence(sets: fromA, bodyMass: configured80, now: at(100)),
            tasks: [task], strikes: ["test.lift": ["A"]])[0]
        #expect(struckOnA.completion == nil)

        let fromAAndB = fromA + [set("B", day: 5, kg: 65, reps: 6)]
        let retick = DiaryJudge.evaluate(DiaryEvidence(sets: fromAAndB, bodyMass: configured80, now: at(100)),
            tasks: [task], strikes: ["test.lift": ["A"]])[0]
        #expect(retick.completion?.evidenceRef == "B")
        #expect(retick.completion?.occurredAt == at(5))
    }

    @Test("Striking a single-outing task's outing unticks it, with no progress to show")
    func strikingASingleOutingUnticks() {
        let task = DiaryTask("test.outing", "road", .easy, "A test task.", .logOuting([.running]))
        let run = outing("run-a", .running, startHours: 0, minutes: 30, metres: 5_000)
        let evidence = DiaryEvidence(sets: [], healthOutings: [run], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        #expect(ticked.completion?.evidenceRef == "run-a")

        let struck = DiaryJudge.evaluate(evidence, tasks: [task], strikes: ["test.outing": ["run-a"]])[0]
        #expect(struck.completion == nil)
        #expect(struck.progress == nil)
    }

    @Test("Striking a totalDistance task's crossing group drops that group's whole distance; new activity re-crosses the line")
    func strikingATotalDistanceCrossingGroupUnticksUntilMoreActivity() {
        let task = DiaryTask("test.total", "road", .medium, "A test task.", .totalDistance([.running], metres: 10_000))
        let r1 = outing("r1", .running, startHours: 0, minutes: 30, metres: 6_000)
        let r2 = outing("r2", .running, startHours: 240, minutes: 30, metres: 5_000)
        let evidenceTwo = DiaryEvidence(sets: [], healthOutings: [r1, r2], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidenceTwo, tasks: [task])[0]
        #expect(ticked.completion?.evidenceRef == "r2")
        #expect(ticked.completion?.summary == "11 km in all")

        // Striking the crossing group (r2) removes its 5 km outright, not
        // just the crossing itself: what is left is r1's 6 km alone.
        let struck = DiaryJudge.evaluate(evidenceTwo, tasks: [task], strikes: ["test.total": ["r2"]])[0]
        #expect(struck.completion == nil)
        #expect(struck.progress?.text == "6 km of 10 km")

        let r3 = outing("r3", .running, startHours: 480, minutes: 30, metres: 5_000)
        let evidenceThree = DiaryEvidence(sets: [], healthOutings: [r1, r2, r3], now: at(hours: 24 * 400))
        let retick = DiaryJudge.evaluate(evidenceThree, tasks: [task], strikes: ["test.total": ["r2"]])[0]
        #expect(retick.completion?.evidenceRef == "r3")
    }

    @Test("Striking a streak's completing group unticks it")
    func strikingAStreakCompletingGroupUnticks() {
        let task = DiaryTask("test.streak", "mobility", .hard, "A test task.",
                             .weeksInARow(DiaryOutingKind.mobility, weeks: 3, minimumSecondsPerWeek: 600))
        let week = 7 * 24.0
        let outings = [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w2", .stretching, startHours: week, minutes: 10),
            outing("w3", .pilates, startHours: 2 * week, minutes: 20)
        ]
        let evidence = DiaryEvidence(sets: [], healthOutings: outings, now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        #expect(ticked.completion?.evidenceRef == "w3")
        #expect(ticked.completion?.summary == "3 weeks in a row")

        let struck = DiaryJudge.evaluate(evidence, tasks: [task], strikes: ["test.streak": ["w3"]])[0]
        #expect(struck.completion == nil)
        #expect(struck.progress?.text == "best 2 of 3 weeks in a row")
    }

    @Test("Striking one task on a workout leaves a different task ticked by the same workout")
    func strikingOneTaskLeavesAnotherTaskOnTheSameWorkoutTicked() {
        let taskX = DiaryTask("test.x", "barbell", .easy, "Task X.", .logLift(TestMovements.bench))
        let taskY = DiaryTask("test.y", "barbell", .easy, "Task Y.", .logLift(TestMovements.squat))
        let sets = [
            set("A", day: 2, exercise: 0, title: "Bench Press (Barbell)", kg: 60, reps: 8),
            set("A", day: 2, exercise: 1, title: "Squat (Barbell)", primary: "quadriceps", kg: 80, reps: 5)
        ]
        let evidence = DiaryEvidence(sets: sets, bodyMass: configured80, now: at(100))

        let standings = DiaryJudge.evaluate(evidence, tasks: [taskX, taskY], strikes: ["test.x": ["A"]])
        #expect(standings.first { $0.taskID == "test.x" }?.completion == nil)
        #expect(standings.first { $0.taskID == "test.y" }?.completion?.evidenceRef == "A")
    }

    // MARK: - Fix round 1: evidence identity is the activity, not the recording

    @Test("A single-outing task ticked by a run recorded twice (Hevy and a duplicate Health copy) stays struck while both exist; a genuinely separate later run re-ticks it")
    func strikingASingleOutingHevyAndHealthDuplicateHolds() throws {
        let task = DiaryTask("test.dup1", "road", .easy, "A test task.", .logOuting([.running]))
        let hevy = hevyRunningSet("w1", startHours: 0, minutes: 30, metres: 5_000)
        let healthDup = outing("h1", .running, startHours: 0, minutes: 30, metres: 5_100)
        let evidence = DiaryEvidence(sets: [hevy], healthOutings: [healthDup], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        let evidenceRef = try #require(ticked.completion?.evidenceRef)
        #expect(ticked.completion?.linkedRefs == ["hevy:w1:running", "h1"])

        // Strike whichever copy ticked it — both recordings still exist.
        let struck = DiaryJudge.evaluate(evidence, tasks: [task], strikes: ["test.dup1": [evidenceRef]])[0]
        #expect(struck.completion == nil)

        // A genuinely separate, non-overlapping later run re-ticks it.
        let laterRun = outing("h2", .running, startHours: 240, minutes: 30, metres: 5_000)
        let evidenceWithLater = DiaryEvidence(sets: [hevy], healthOutings: [healthDup, laterRun], now: at(hours: 24 * 400))
        let retick = DiaryJudge.evaluate(evidenceWithLater, tasks: [task], strikes: ["test.dup1": [evidenceRef]])[0]
        #expect(retick.completion?.evidenceRef == "h2")
    }

    @Test("The same for a Health-Health pair (two apps recording one run)")
    func strikingASingleOutingHealthHealthDuplicateHolds() throws {
        let task = DiaryTask("test.dup2", "road", .easy, "A test task.", .logOuting([.running]))
        let watch = outing("watch", .running, startHours: 0, minutes: 30, metres: 5_000)
        let phone = outing("phone", .running, startHours: 0, minutes: 30, metres: 5_050)
        let evidence = DiaryEvidence(sets: [], healthOutings: [watch, phone], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        let evidenceRef = try #require(ticked.completion?.evidenceRef)
        // "watch" loses the survivor election (smaller distance) and is
        // folded away — not a `member` of the group — but the strike must
        // still find it through the cluster.
        #expect(ticked.completion?.linkedRefs == ["watch", "phone"])

        let struck = DiaryJudge.evaluate(evidence, tasks: [task], strikes: ["test.dup2": [evidenceRef]])[0]
        #expect(struck.completion == nil)

        let laterRun = outing("later", .running, startHours: 240, minutes: 30, metres: 5_000)
        let evidenceWithLater = DiaryEvidence(sets: [], healthOutings: [watch, phone, laterRun], now: at(hours: 24 * 400))
        let retick = DiaryJudge.evaluate(evidenceWithLater, tasks: [task], strikes: ["test.dup2": [evidenceRef]])[0]
        #expect(retick.completion?.evidenceRef == "later")
    }

    @Test("A group strike keeps holding when a better Health copy of the same activity arrives afterwards and becomes the survivor")
    func strikingAGroupHoldsWhenABetterHealthCopyLaterBecomesSurvivor() throws {
        let task = DiaryTask("test.group-dup", "road", .medium, "A test task.", .totalDistance([.running], metres: 3_000))
        let hevy = hevyRunningSet("w1", startHours: 0, minutes: 30, metres: 3_000)
        let hOld = outing("h-old", .running, startHours: 0, minutes: 30, metres: 3_500)
        let firstEvidence = DiaryEvidence(sets: [hevy], healthOutings: [hOld], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(firstEvidence, tasks: [task])[0]
        let struckRef = try #require(ticked.completion?.evidenceRef)

        // A better copy of the very same activity arrives afterwards and
        // becomes the group's survivor — "h-old" is no longer even a member.
        let hNew = outing("h-new", .running, startHours: 0, minutes: 30, metres: 4_000)
        let laterEvidence = DiaryEvidence(sets: [hevy], healthOutings: [hOld, hNew], now: at(hours: 24 * 400))

        let struck = DiaryJudge.evaluate(laterEvidence, tasks: [task], strikes: ["test.group-dup": [struckRef]])[0]
        #expect(struck.completion == nil)
        #expect(struck.progress?.fraction == 0)
    }

    @Test("Striking a two-member group drops the whole group's contribution, not just the named member — groups are never rebuilt from what is left")
    func strikingATwoMemberGroupDropsItWhollyRatherThanRegrouping() {
        let task = DiaryTask("test.two-member", "road", .medium, "A test task.", .totalDistance([.running], metres: 6_000))
        let hevy = hevyRunningSet("w1", startHours: 0, minutes: 30, metres: 3_000)
        let health = outing("h1", .running, startHours: 0, minutes: 30, metres: 4_000)   // same window: groups with hevy
        let separateLater = outing("h2", .running, startHours: 240, minutes: 30, metres: 3_000)   // its own group
        let evidence = DiaryEvidence(sets: [hevy], healthOutings: [health, separateLater], now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        #expect(ticked.completion != nil)   // the pair's 4,000 + h2's 3,000 = 7,000 ≥ 6,000

        // Striking the pair via the Health member's own id. Regrouping what
        // is left (rather than dropping the whole group) would let the Hevy
        // outing survive alone: 3,000 (hevy) + 3,000 (h2) would still tick.
        let struck = DiaryJudge.evaluate(evidence, tasks: [task], strikes: ["test.two-member": ["h1"]])[0]
        #expect(struck.completion == nil)
        #expect(struck.progress?.text == "3 km of 6 km")
    }

    @Test("Two tasks struck on different refs in one evaluation each use their own struck context")
    func twoTasksStruckOnDifferentRefsUseIndependentContexts() {
        let taskX = DiaryTask("test.cache-x", "barbell", .easy, "Task X.", .logLift(TestMovements.bench))
        let taskY = DiaryTask("test.cache-y", "barbell", .easy, "Task Y.", .logLift(TestMovements.squat))
        let sets = [
            set("A", day: 1, title: "Bench Press (Barbell)", kg: 60, reps: 8),
            set("B", day: 2, exercise: 1, title: "Squat (Barbell)", primary: "quadriceps", kg: 80, reps: 5),
            set("C", day: 3, title: "Bench Press (Barbell)", kg: 65, reps: 6),
            set("D", day: 4, exercise: 1, title: "Squat (Barbell)", primary: "quadriceps", kg: 85, reps: 5)
        ]
        let evidence = DiaryEvidence(sets: sets, bodyMass: configured80, now: at(100))

        let standings = DiaryJudge.evaluate(evidence, tasks: [taskX, taskY],
                                            strikes: ["test.cache-x": ["A"], "test.cache-y": ["B"]])
        #expect(standings.first { $0.taskID == "test.cache-x" }?.completion?.evidenceRef == "C")
        #expect(standings.first { $0.taskID == "test.cache-y" }?.completion?.evidenceRef == "D")
    }

    @Test("linkedRefs is the workout id alone for a lift, the outing's own duplicate cluster for a raw outing, and the group's whole folded set for a total")
    func linkedRefsPerEvidenceFamily() {
        // Lift: just the workout id.
        let liftTask = DiaryTask("test.linked.lift", "barbell", .easy, "A test task.", .logLift(TestMovements.bench))
        let liftEvidence = DiaryEvidence(sets: [set("W", day: 1, kg: 60, reps: 8)], bodyMass: configured80, now: at(100))
        let liftStanding = DiaryJudge.evaluate(liftEvidence, tasks: [liftTask])[0]
        #expect(liftStanding.completion?.linkedRefs == ["W"])

        // A raw outing with no duplicate: just its own id.
        let outingTask = DiaryTask("test.linked.outing", "road", .easy, "A test task.", .logOuting([.running]))
        let soloRun = outing("solo", .running, startHours: 0, minutes: 30, metres: 5_000)
        let soloEvidence = DiaryEvidence(sets: [], healthOutings: [soloRun], now: at(hours: 24 * 400))
        let soloStanding = DiaryJudge.evaluate(soloEvidence, tasks: [outingTask])[0]
        #expect(soloStanding.completion?.linkedRefs == ["solo"])

        // A raw outing with a duplicate: the whole cluster, not just
        // whichever copy happened to tick it first.
        let dupA = outing("dup-a", .running, startHours: 0, minutes: 30, metres: 5_000)
        let dupB = outing("dup-b", .running, startHours: 0, minutes: 30, metres: 5_100)
        let dupEvidence = DiaryEvidence(sets: [], healthOutings: [dupA, dupB], now: at(hours: 24 * 400))
        let dupStanding = DiaryJudge.evaluate(dupEvidence, tasks: [outingTask])[0]
        #expect(dupStanding.completion?.linkedRefs == ["dup-a", "dup-b"])

        // A group (a total): the group's whole folded id set, the same pair.
        let totalTask = DiaryTask("test.linked.total", "road", .medium, "A test task.", .totalDistance([.running], metres: 5_000))
        let groupStanding = DiaryJudge.evaluate(dupEvidence, tasks: [totalTask])[0]
        #expect(groupStanding.completion?.linkedRefs == ["dup-a", "dup-b"])
    }

    // MARK: - Fix round 2: notices remember the whole activity; streaks date to the crossing session

    @Test("A notice announced on one duplicate copy is not re-announced when that copy is deleted and its twin ticks alone")
    func noticeSurvivesADuplicateCopyBeingDeleted() throws {
        let task = DiaryTask("test.notice-dup", "road", .easy, "A test task.", .logOuting([.running]))
        let watch = outing("watch", .running, startHours: 0, minutes: 30, metres: 5_000)
        let phone = outing("phone", .running, startHours: 0, minutes: 30, metres: 5_050)
        let firstEvidence = DiaryEvidence(sets: [], healthOutings: [watch, phone], now: at(hours: 24 * 400))

        let firstTick = DiaryJudge.evaluate(firstEvidence, tasks: [task])[0]
        let firstCompletion = try #require(firstTick.completion)
        #expect(firstCompletion.evidenceRef == "phone")   // sorts before "watch" on an equal end time

        let announceAt = at(hours: 1)
        let announced = DiaryBook.noticeUpdates(standings: [firstTick], states: [], at: announceAt)
        #expect(announced.count == 1)

        // "phone" is deleted; "watch" ticks alone, its own `linkedRefs`
        // today naming only itself.
        let afterDeletion = DiaryEvidence(sets: [], healthOutings: [watch], now: at(hours: 24 * 400))
        let secondTick = DiaryJudge.evaluate(afterDeletion, tasks: [task])[0]
        #expect(secondTick.completion?.evidenceRef == "watch")
        #expect(secondTick.completion?.linkedRefs == ["watch"])

        // No fresh announcement: whatever comes back is a re-point, its own
        // `noticedAt` still the original announcement time, never the call's.
        let afterDeletionUpdates = DiaryBook.noticeUpdates(standings: [secondTick], states: announced, at: at(hours: 2))
        #expect(afterDeletionUpdates.allSatisfy { $0.noticedAt == announceAt })
    }

    @Test("A notice announced on a group tick is not re-announced when the group's last-ending member — its evidenceRef — is deleted")
    func noticeSurvivesAGroupsLastEndingMemberBeingDeleted() throws {
        let task = DiaryTask("test.notice-group", "road", .medium, "A test task.", .totalDistance([.running], metres: 3_000))
        let hevy = hevyRunningSet("w1", startHours: 0, minutes: 20, metres: 3_000)
        let health = outing("h1", .running, startHours: 0, minutes: 30, metres: 3_500)   // ends later: the group's id
        let firstEvidence = DiaryEvidence(sets: [hevy], healthOutings: [health], now: at(hours: 24 * 400))

        let firstTick = DiaryJudge.evaluate(firstEvidence, tasks: [task])[0]
        let firstCompletion = try #require(firstTick.completion)
        #expect(firstCompletion.evidenceRef == "h1")

        let announceAt = at(hours: 1)
        let announced = DiaryBook.noticeUpdates(standings: [firstTick], states: [], at: announceAt)
        #expect(announced.count == 1)

        // "h1" is deleted; the Hevy side alone still reaches 3,000 m, as its
        // own new one-member group.
        let afterDeletion = DiaryEvidence(sets: [hevy], healthOutings: [], now: at(hours: 24 * 400))
        let secondTick = DiaryJudge.evaluate(afterDeletion, tasks: [task])[0]
        #expect(secondTick.completion?.evidenceRef == "hevy:w1:running")

        let afterDeletionUpdates = DiaryBook.noticeUpdates(standings: [secondTick], states: announced, at: at(hours: 2))
        #expect(afterDeletionUpdates.allSatisfy { $0.noticedAt == announceAt })
    }

    @Test("A streak dates to the session that crosses the week's minimum, not the last of the week; a later session in the same week does not move it")
    func weeksInARowDatesToTheCrossingSessionNotTheLastOfTheWeek() {
        let task = DiaryTask("test.streak-date", "mobility", .hard, "A test task.",
                             .weeksInARow(DiaryOutingKind.mobility, weeks: 3, minimumSecondsPerWeek: 600))
        let week = 7 * 24.0
        let week3Crossing = outing("w3-cross", .yoga, startHours: 2 * week, minutes: 12)   // 720s ≥ 600s: crosses alone
        let baseOutings = [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w2", .stretching, startHours: week, minutes: 10),
            week3Crossing
        ]
        let baseEvidence = DiaryEvidence(sets: [], healthOutings: baseOutings, now: at(hours: 24 * 400))
        let baseTicked = DiaryJudge.evaluate(baseEvidence, tasks: [task])[0]
        #expect(baseTicked.completion?.evidenceRef == "w3-cross")
        let baseOccurredAt = baseTicked.completion?.occurredAt

        // A later session in the SAME completing week, well after the one
        // that already crossed the minimum on its own.
        let week3Later = outing("w3-later", .pilates, startHours: 2 * week + 24, minutes: 20)
        let laterEvidence = DiaryEvidence(sets: [], healthOutings: baseOutings + [week3Later], now: at(hours: 24 * 400))
        let laterTicked = DiaryJudge.evaluate(laterEvidence, tasks: [task])[0]
        #expect(laterTicked.completion?.evidenceRef == "w3-cross")
        #expect(laterTicked.completion?.occurredAt == baseOccurredAt)
    }

    @Test("A streak's completing week dates to whichever session's cumulative duration first reaches the minimum, even when that is neither the first nor the last session of the week")
    func weeksInARowDatesToTheCumulativeCrossingSession() {
        let task = DiaryTask("test.streak-cumulative", "mobility", .hard, "A test task.",
                             .weeksInARow(DiaryOutingKind.mobility, weeks: 2, minimumSecondsPerWeek: 600))
        let week = 7 * 24.0
        // The completing week (the second) holds three separate sessions:
        // s1 (300s) alone is short of 600s; s1 + s2 (420s) reaches 720s — s2
        // is the crossing session; s3 (180s) arrives even later and must
        // not move the tick.
        let s1 = outing("s1", .yoga, startHours: week, minutes: 5)
        let s2 = outing("s2", .stretching, startHours: week + 3, minutes: 7)
        let s3 = outing("s3", .pilates, startHours: week + 6, minutes: 3)
        let outings = [outing("w1", .yoga, startHours: 0, minutes: 15), s1, s2, s3]
        let evidence = DiaryEvidence(sets: [], healthOutings: outings, now: at(hours: 24 * 400))

        let ticked = DiaryJudge.evaluate(evidence, tasks: [task])[0]
        #expect(ticked.completion?.evidenceRef == "s2")
    }
}
