import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary judge: outings")
struct DiaryJudgeOutingTests {

    /// Monday 5 October 2026, 08:00 in London (BST), as a fixed origin.
    private static let origin: Date = {
        var components = DateComponents()
        components.year = 2026; components.month = 10; components.day = 5
        components.hour = 8
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: components)!
    }()

    private func at(hours: Double) -> Date { Self.origin.addingTimeInterval(hours * 3_600) }

    private func outing(
        _ id: String,
        _ kind: DiaryOutingKind,
        startHours: Double,
        minutes: Double,
        metres: Double? = nil,
        ascent: Double? = nil
    ) -> DiaryOutingEvidence {
        DiaryOutingEvidence(
            id: id, source: .health, kind: kind,
            startedAt: at(hours: startHours),
            endedAt: at(hours: startHours).addingTimeInterval(minutes * 60),
            durationSeconds: minutes * 60, distanceMetres: metres, ascentMetres: ascent
        )
    }

    private func standing(
        _ requirement: DiaryRequirement,
        _ outings: [DiaryOutingEvidence],
        sets: [DiarySetEvidence] = [],
        pauses: [DateInterval] = []
    ) -> DiaryStanding {
        let task = DiaryTask("test.outing", "road", .easy, "A test task.", requirement)
        let evidence = DiaryEvidence(sets: sets, healthOutings: outings, pauses: pauses, now: at(hours: 24 * 400))
        return DiaryJudge.evaluate(evidence, tasks: [task])[0]
    }

    @Test("A distance allows one per cent for GPS and no more")
    func distanceTolerance() {
        let short = standing(.outingDistance([.running], metres: 5_000),
                             [outing("a", .running, startHours: 0, minutes: 30, metres: 4_940)])
        #expect(short.completion == nil)
        #expect(short.progress?.text == "best 4.94 km of 5 km")
        #expect(short.progress?.shortfall == "Your best is Run 4.94 km in 30:00. It is 60 m short.")

        let parkrun = standing(.outingDistance([.running], metres: 5_000),
                               [outing("a", .running, startHours: 0, minutes: 30, metres: 4_960)])
        #expect(parkrun.completion?.summary == "Run 4.96 km in 30:00")
    }

    @Test("Pace is judged on the average pace of an outing at least that long")
    func pace() {
        let requirement = DiaryRequirement.outingPace([.running], metres: 5_000, seconds: 25 * 60)
        let tenK = standing(requirement, [outing("ten", .running, startHours: 0, minutes: 50, metres: 10_000)])
        #expect(tenK.completion?.evidenceRef == "ten")

        let slow = standing(requirement, [outing("slow", .running, startHours: 0, minutes: 25.5, metres: 5_000)])
        #expect(slow.completion == nil)
        #expect(slow.progress?.text == "best 25:30 of 25:00")
        #expect(slow.progress?.shortfall == "Your best is Run 5 km in 25:30. It is 0:30 too slow over 5 km.")

        let short = standing(requirement, [outing("short", .running, startHours: 0, minutes: 15, metres: 3_200)])
        #expect(short.progress?.text == "longest 3.2 km of 5 km")
        #expect(short.progress?.shortfall == "Your best is Run 3.2 km in 15:00. It is 1.8 km short.")

        let walk = standing(requirement, [outing("walk", .walking, startHours: 0, minutes: 20, metres: 5_000)])
        #expect(walk.completion == nil)
    }

    @Test("A swim, a row and a paddle tick on the third kind")
    func eachKind() {
        let requirement = DiaryRequirement.logEachOuting([[.swimming], [.rowing], [.paddling]])
        let partial = standing(requirement, [
            outing("swim", .swimming, startHours: 0, minutes: 20, metres: 800),
            outing("row", .rowing, startHours: 24, minutes: 10, metres: 2_000)
        ])
        #expect(partial.progress?.text == "2 of 3 logged")

        let done = standing(requirement, [
            outing("swim", .swimming, startHours: 0, minutes: 20, metres: 800),
            outing("row", .rowing, startHours: 24, minutes: 10, metres: 2_000),
            outing("paddle", .paddling, startHours: 48, minutes: 60, metres: 6_000)
        ])
        #expect(done.completion?.evidenceRef == "paddle")
    }

    @Test("Totals tick on the outing that crosses the line")
    func totals() {
        let outings = (0..<5).map { index in
            outing("run\(index)", .running, startHours: Double(index) * 24, minutes: 30, metres: 6_000)
        }
        let done = standing(.totalDistance(DiaryOutingKind.onFoot, metres: 25_000), outings)
        #expect(done.completion?.evidenceRef == "run4")
        #expect(done.completion?.summary == "30 km in all")

        let open = standing(.totalDistance(DiaryOutingKind.onFoot, metres: 100_000), outings)
        #expect(open.progress?.text == "30 km of 100 km")

        let hours = standing(.totalDuration(DiaryOutingKind.onFoot, seconds: 36_000), outings)
        #expect(hours.progress?.text == "2.5 of 10 hours")
    }

    @Test("Hours towards an open goal never read as the whole of it, nor as nothing once something counts")
    func hoursStopShortOfAnOpenGoal() {
        for (minutes, shown) in [(118.0, "1.9"), (119.9, "1.9"), (90, "1.5"), (2, "0.1")] {
            let open = standing(.totalDuration(DiaryOutingKind.mobility, seconds: 7_200),
                                [outing("yoga", .yoga, startHours: 0, minutes: minutes)])
            #expect(open.completion == nil)
            #expect(open.progress?.text == "\(shown) of 2 hours", "after \(minutes) minutes")
        }
        let none = standing(.totalDuration(DiaryOutingKind.mobility, seconds: 7_200), [])
        #expect(none.progress?.text == "0 of 2 hours")
    }

    @Test("Distance, climbing and pace towards an open goal never read as the goal itself")
    func outingsStopShortOfAnOpenGoal() {
        let climber = outing("a", .hiking, startHours: 0, minutes: 420, metres: 17_000, ascent: 1_344.7)
        let cases: [(DiaryRequirement, DiaryOutingEvidence, String)] = [
            (.totalDistance([.running], metres: 100_000), outing("a", .running, startHours: 0, minutes: 600, metres: 99_996),
             "99.99 km of 100 km"),
            (.totalDistance([.running], metres: 1_000), outing("a", .running, startHours: 0, minutes: 6, metres: 999.6),
             "999 m of 1 km"),
            (.outingAscent([.hiking], metres: 1_345), climber, "best 1,344 m of 1,345 m"),
            (.totalAscent([.hiking], metres: 1_345), climber, "1,344 m of 1,345 m"),
            (.ascentWithin([.hiking], metres: 1_345, windowSeconds: 86_400), climber, "best 1,344 m of 1,345 m inside 24 hours"),
            // A third of a second too slow.
            (.outingPace([.running], metres: 5_000, seconds: 1_500),
             outing("a", .running, startHours: 0, minutes: 1_500.3 / 60, metres: 5_000), "best 25:01 of 25:00")
        ]
        for (requirement, evidence, text) in cases {
            let open = standing(requirement, [evidence])
            #expect(open.completion == nil)
            #expect(open.progress?.text == text)
        }
    }

    @Test("A single outing's ascent and a long hike judge separately")
    func ascentAndDuration() {
        let hike = outing("ben", .hiking, startHours: 0, minutes: 420, metres: 17_000, ascent: 1_352)
        let climb = standing(.outingAscent(DiaryOutingKind.onFoot, metres: 1_345), [hike])
        #expect(climb.completion?.summary == "Hike with 1,352 m of ascent")

        let low = standing(.outingAscent(DiaryOutingKind.onFoot, metres: 1_345),
                           [outing("hill", .hiking, startHours: 0, minutes: 120, metres: 8_000, ascent: 320)])
        #expect(low.progress?.text == "best 320 m of 1,345 m")
        #expect(low.progress?.shortfall?.hasSuffix(" with 320 m of ascent. It is 1,025 m short.") == true)

        let yoga = standing(.outingDuration(DiaryOutingKind.mobility, seconds: 3_600),
                            [outing("yoga", .yoga, startHours: 0, minutes: 45)])
        #expect(yoga.progress?.text == "best 45 of 60 minutes")
        #expect(yoga.progress?.shortfall == "Your best is Yoga for 45 minutes. It is 15 minutes short.")
    }

    @Test("The Three Peaks window adds climbs that start and end inside 24 hours")
    func threePeaks() {
        let requirement = DiaryRequirement.ascentWithin(DiaryOutingKind.onFoot, metres: 3_064, windowSeconds: 86_400)
        let inside = standing(requirement, [
            outing("nevis", .hiking, startHours: 0, minutes: 300, ascent: 1_100),
            outing("scafell", .hiking, startHours: 10, minutes: 300, ascent: 1_000),
            outing("snowdon", .hiking, startHours: 18, minutes: 300, ascent: 1_000)
        ])
        #expect(inside.completion?.evidenceRef == "snowdon")
        #expect(inside.completion?.summary == "3,100 m inside 24 hours")

        let late = standing(requirement, [
            outing("nevis", .hiking, startHours: 0, minutes: 300, ascent: 1_100),
            outing("scafell", .hiking, startHours: 10, minutes: 300, ascent: 1_000),
            outing("snowdon", .hiking, startHours: 21, minutes: 240, ascent: 1_000)
        ])
        #expect(late.completion == nil)
        #expect(late.progress?.text == "best 2,100 m of 3,064 m inside 24 hours")
        #expect(late.progress?.shortfall == "Your best is 2,100 m inside 24 hours. It is 964 m short.")
    }

    @Test("Streak weeks run Monday to Sunday in London and break on an empty week")
    func weeksInARow() {
        let requirement = DiaryRequirement.weeksInARow(DiaryOutingKind.mobility, weeks: 3, minimumSecondsPerWeek: 600)
        let week = 7 * 24.0
        let unbroken = standing(requirement, [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w2", .stretching, startHours: week, minutes: 10),
            outing("w3", .pilates, startHours: 2 * week, minutes: 20)
        ])
        #expect(unbroken.completion?.evidenceRef == "w3")
        #expect(unbroken.completion?.summary == "3 weeks in a row")

        let broken = standing(requirement, [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w2", .yoga, startHours: week, minutes: 15),
            outing("w4", .yoga, startHours: 3 * week, minutes: 15)
        ])
        #expect(broken.completion == nil)
        #expect(broken.progress?.text == "best 2 of 3 weeks in a row")
        #expect(broken.progress?.shortfall == "Your best is 2 weeks in a row. It is 1 week short.")

        let thin = standing(requirement, [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w2", .yoga, startHours: week, minutes: 5),
            outing("w3", .yoga, startHours: 2 * week, minutes: 15)
        ])
        #expect(thin.completion == nil)
    }

    @Test("Weeks turn at midnight London time, not UTC")
    func weeksTurnInLondon() {
        let requirement = DiaryRequirement.weeksInARow(DiaryOutingKind.mobility, weeks: 2, minimumSecondsPerWeek: 600)
        // Wednesday 7 October, then Sunday 11 October 23:50 BST to Monday 00:20 BST.
        // In London the second belongs to the week of 12 October; in UTC it
        // would still be Sunday 23:20 and share the first one's week.
        let wednesday = outing("wed", .yoga, startHours: 2 * 24, minutes: 30)
        let midnight = outing("midnight", .yoga, startHours: 6 * 24 + 15 + 50.0 / 60, minutes: 30)
        let result = standing(requirement, [wednesday, midnight])
        #expect(result.completion?.evidenceRef == "midnight")
    }

    @Test("Clock-change weeks: the autumn change puts the last Sunday night and the next Monday in the right week")
    func clockChangeWeeksInAutumn() {
        // F9: the clocks went back on Sunday 25 October 2026. 23:30 GMT that
        // night is still the week of Monday 19 October; 00:30 GMT the next
        // morning is the week of Monday 26 October. A fixed 604,800-second
        // week (ignoring the extra hour the clocks gave back) would instead
        // push 23:30 into the following week, breaking the streak below.
        let requirement = DiaryRequirement.weeksInARow(DiaryOutingKind.mobility, weeks: 2, minimumSecondsPerWeek: 600)
        let sundayNight = mobilityOuting("sunday-2330", london(2026, 10, 25, 23, 30))
        let mondayMorning = mobilityOuting("monday-0030", london(2026, 10, 26, 0, 30))
        let result = standing(requirement, [sundayNight, mondayMorning])
        #expect(result.completion?.evidenceRef == "monday-0030")
        #expect(result.completion?.summary == "2 weeks in a row")
    }

    @Test("Clock-change weeks: the spring change puts a wall-clock Monday in its London week, not its UTC Sunday")
    func clockChangeWeeksInSpring() {
        // F9: 00:30 BST on Monday 30 March 2026 is 23:30 UTC on Sunday 29
        // March. A UTC-based week assignment would read that as Sunday,
        // landing it in the week of 23 March and leaving the week of 30
        // March empty, which would break the streak below.
        let requirement = DiaryRequirement.weeksInARow(DiaryOutingKind.mobility, weeks: 2, minimumSecondsPerWeek: 600)
        let mondayMorning = mobilityOuting("monday-0030-bst", london(2026, 3, 30, 0, 30))
        let nextWeek = mobilityOuting("next-week", london(2026, 4, 6, 12, 0))
        let result = standing(requirement, [mondayMorning, nextWeek])
        #expect(result.completion?.evidenceRef == "next-week")
        #expect(result.completion?.summary == "2 weeks in a row")
    }

    private func london(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = year; components.month = month; components.day = day
        components.hour = hour; components.minute = minute
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar.date(from: components)!
    }

    private func mobilityOuting(_ id: String, _ date: Date) -> DiaryOutingEvidence {
        DiaryOutingEvidence(id: id, source: .health, kind: .yoga, startedAt: date,
                            endedAt: date.addingTimeInterval(15 * 60), durationSeconds: 15 * 60,
                            distanceMetres: nil, ascentMetres: nil)
    }

    @Test("A week inside a pause neither breaks nor extends a streak")
    func pauseIsNeutral() {
        let requirement = DiaryRequirement.weeksInARow(DiaryOutingKind.mobility, weeks: 3, minimumSecondsPerWeek: 600)
        let week = 7 * 24.0
        let pause = DateInterval(start: at(hours: week + 24), duration: 4 * 24 * 3_600)
        let outings = [
            outing("w1", .yoga, startHours: 0, minutes: 15),
            outing("w3", .yoga, startHours: 2 * week, minutes: 15),
            outing("w4", .yoga, startHours: 3 * week, minutes: 15)
        ]
        let paused = standing(requirement, outings, pauses: [pause])
        #expect(paused.completion?.evidenceRef == "w4")

        let unpaused = standing(requirement, outings)
        #expect(unpaused.completion == nil)
    }

    @Test("One Hevy workout with Yoga, Pilates and Stretching exercises ticks all three, dated to the workout's end")
    func hevyMobilityExercisesTickIndependently() {
        // F1 (round 1): the old merge algorithm clustered every same-family
        // outing whatever its source, so one Hevy workout's Yoga, Pilates
        // and Stretching exercises (which all share the workout's own span)
        // collapsed into a single outing and this task could never tick.
        // R1 (round 2): a presence/single-outing requirement like this one
        // reads outings raw, with no de-duplication, even when a Watch
        // session over the same workout links all three into one *group*
        // for an aggregate requirement (asserted below).
        let workoutEnd = at(hours: 10)
        func mobilitySet(_ exercise: Int, _ title: String, seconds: Double) -> DiarySetEvidence {
            DiarySetEvidence(
                workoutID: "mobility-workout", startedAt: workoutEnd.addingTimeInterval(-3_600), occurredAt: workoutEnd,
                exerciseIndex: exercise, setIndex: 0, templateID: "t-\(title)", title: title,
                templateType: "duration", primaryMuscleGroup: "full_body", isCustom: false, setType: "normal",
                weightKilograms: nil, repetitions: nil, durationSeconds: seconds, distanceMetres: nil)
        }
        let sets = [
            mobilitySet(0, "Yoga", seconds: 900),
            mobilitySet(1, "Pilates", seconds: 900),
            mobilitySet(2, "Stretching", seconds: 900)
        ]
        let session = outing("watch-session", .mindAndBody, startHours: 9, minutes: 60)

        let requirement = DiaryRequirement.logEachOuting([[.yoga], [.pilates], [.stretching]])
        let result = standing(requirement, [session], sets: sets)
        #expect(result.completion?.occurredAt == workoutEnd)

        let total = standing(.totalDuration(DiaryOutingKind.mobility, seconds: 3_600), [session], sets: sets)
        #expect(total.completion != nil)   // the group's larger side: the Watch session's 60 minutes
        // S3: one second more than the larger side must not complete —
        // proof the total is exactly 3,600 s, not a double count (which
        // would reach 7,200 s, or a naive sum of both sides' 2,700 + 3,600).
        let doesNotComplete = standing(.totalDuration(DiaryOutingKind.mobility, seconds: 3_601), [session], sets: sets)
        #expect(doesNotComplete.completion == nil)
    }

    @Test("A run logged in Hevy and on the Watch counts once towards a total")
    func crossSourceCountsOnce() {
        let started = at(hours: 0)
        let ended = at(hours: 0.5)
        let hevyRun = DiarySetEvidence(
            workoutID: "hevy-run", startedAt: started.addingTimeInterval(-300), occurredAt: ended.addingTimeInterval(300),
            exerciseIndex: 0, setIndex: 0, templateID: "AC1BB830", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false,
            setType: "normal", weightKilograms: nil, repetitions: nil,
            durationSeconds: 1_800, distanceMetres: 5_000
        )
        let watchRun = outing("watch", .running, startHours: 0, minutes: 30, metres: 5_050)
        let result = standing(.totalDistance(DiaryOutingKind.onFoot, metres: 10_000), [watchRun], sets: [hevyRun])
        #expect(result.completion == nil)
        #expect(result.progress?.text == "5.05 km of 10 km")
    }

    @Test("R1: a Watch run over a Hevy walk-then-run workout totals the group once, not the walk plus the absorbed run")
    func groupedTotalDoesNotOverCount() {
        // The controller's F1 ruling (round 1) joined a Health outing to
        // only its best Hevy match, so the walk survived unabsorbed and a
        // total read 5 km instead of 4. Linking to every match and summing
        // each side fixes it.
        let workoutEnd = at(hours: 1)
        let hevySets = [
            DiarySetEvidence(
                workoutID: "w1", startedAt: at(hours: 0), occurredAt: workoutEnd,
                exerciseIndex: 0, setIndex: 0, templateID: "t-walk", title: "Walking",
                templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
                weightKilograms: nil, repetitions: nil, durationSeconds: 600, distanceMetres: 1_000),
            DiarySetEvidence(
                workoutID: "w1", startedAt: at(hours: 0), occurredAt: workoutEnd,
                exerciseIndex: 1, setIndex: 0, templateID: "t-run", title: "Running",
                templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
                weightKilograms: nil, repetitions: nil, durationSeconds: 1_200, distanceMetres: 3_000)
        ]
        let watchRun = outing("watch-run", .running, startHours: 0, minutes: 60, metres: 4_000)
        let completes = standing(.totalDistance(DiaryOutingKind.onFoot, metres: 4_000), [watchRun], sets: hevySets)
        #expect(completes.completion != nil)
        let doesNotComplete = standing(.totalDistance(DiaryOutingKind.onFoot, metres: 4_001), [watchRun], sets: hevySets)
        #expect(doesNotComplete.completion == nil)
    }

    @Test("R1: a Hevy hike and a Health hike of the same outing count their ascent once toward a total and inside a window")
    func groupedAscentCountsOnce() {
        let hevyHike = DiarySetEvidence(
            workoutID: "w1", startedAt: at(hours: 0), occurredAt: at(hours: 7),
            exerciseIndex: 0, setIndex: 0, templateID: "t-hike", title: "Hiking",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 25_200, distanceMetres: 17_000)
        let healthHike = outing("watch-hike", .hiking, startHours: 0, minutes: 7 * 60, metres: 17_200, ascent: 1_352)
        let total = standing(.totalAscent(DiaryOutingKind.onFoot, metres: 1_352), [healthHike], sets: [hevyHike])
        #expect(total.completion != nil)
        let within = standing(.ascentWithin(DiaryOutingKind.onFoot, metres: 1_352, windowSeconds: 86_400),
                              [healthHike], sets: [hevyHike])
        #expect(within.completion != nil)
        // S3: 1,353 m sits just above the single hike's own 1,352 m ascent
        // but far below what a wrongly doubled count (2,704 m) would reach,
        // so failing to complete here is proof the ascent was counted once,
        // not twice.
        let totalNotDoubled = standing(.totalAscent(DiaryOutingKind.onFoot, metres: 1_353), [healthHike], sets: [hevyHike])
        #expect(totalNotDoubled.completion == nil)
        let withinNotDoubled = standing(.ascentWithin(DiaryOutingKind.onFoot, metres: 1_353, windowSeconds: 86_400),
                                        [healthHike], sets: [hevyHike])
        #expect(withinNotDoubled.completion == nil)
    }

    @Test("R2: an absurd Hevy running set is unsound, so it ticks nothing in the Road diary")
    func unsoundHevyRunningSetTicksNothingInRoad() {
        let absurd = DiarySetEvidence(
            workoutID: "w1", startedAt: at(hours: 0), occurredAt: at(hours: 1),
            exerciseIndex: 0, setIndex: 0, templateID: "t-run", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 3_600, distanceMetres: 2_000_000)
        let evidence = DiaryEvidence(sets: [absurd], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.roadSample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    @Test("R2: an absurd Hevy Yoga set is unsound, so it ticks nothing in the Mobility diary")
    func unsoundHevyYogaSetTicksNothingInMobility() {
        let absurd = DiarySetEvidence(
            workoutID: "w1", startedAt: at(hours: 0), occurredAt: at(hours: 1),
            exerciseIndex: 0, setIndex: 0, templateID: "t-yoga", title: "Yoga",
            templateType: "duration", primaryMuscleGroup: "full_body", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 200_000, distanceMetres: nil)
        let evidence = DiaryEvidence(sets: [absurd], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.mobilitySample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    // MARK: - S1: raw outings are read in time order (it-diaries, 2026-09-23)

    @Test("S1: a single-outing completion dates to the earliest qualifying outing, not the first in array order")
    func rawOutingsAreTimeOrdered() {
        // Hevy outings always precede Health outings in the raw
        // concatenation before sorting, so a late-ending Hevy run placed
        // ahead of an earlier Health run only reads correctly if the
        // context sorts by `endedAt`.
        let lateHevyRun = DiarySetEvidence(
            workoutID: "w-late", startedAt: at(hours: 47), occurredAt: at(hours: 48),
            exerciseIndex: 0, setIndex: 0, templateID: "t-run", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 1_800, distanceMetres: 5_000)
        let earlyHealthRun = outing("early-run", .running, startHours: 0.5, minutes: 30, metres: 5_000)
        let result = standing(.outingDistance([.running], metres: 5_000), [earlyHealthRun], sets: [lateHevyRun])
        #expect(result.completion?.occurredAt == at(hours: 1))
        #expect(result.completion?.evidenceRef == "early-run")
    }

    @Test("S1: a swim, a row and a paddle in time order tick on the swim, not on submission order")
    func logEachOutingUsesTimeOrder() {
        let hevySwim = DiarySetEvidence(
            workoutID: "w-swim", startedAt: at(hours: 71.5), occurredAt: at(hours: 72),
            exerciseIndex: 0, setIndex: 0, templateID: "t-swim", title: "Swimming",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 1_800, distanceMetres: 1_000)
        let row = outing("row", .rowing, startHours: 0, minutes: 30, metres: 2_000)
        let paddle = outing("paddle", .paddling, startHours: 24.5, minutes: 30, metres: 3_000)
        // Unsorted array order is [swim (Hevy, always first), row, paddle]:
        // that order would satisfy all three groups on the paddle, at hour
        // 25, not the swim at hour 72.
        let requirement = DiaryRequirement.logEachOuting([[.swimming], [.rowing], [.paddling]])
        let result = standing(requirement, [row, paddle], sets: [hevySwim])
        #expect(result.completion?.occurredAt == at(hours: 72))
        #expect(result.completion?.evidenceRef == "hevy:w-swim:swimming")
    }

    @Test("S1: a Health-only history supplied newest-first still completes on the earliest qualifying outing")
    func healthOnlyNewestFirstStillCompletesOnEarliest() {
        let newer = outing("newer", .running, startHours: 48, minutes: 30, metres: 5_000)
        let older = outing("older", .running, startHours: 1, minutes: 30, metres: 5_000)
        let result = standing(.outingDistance([.running], metres: 5_000), [newer, older])
        #expect(result.completion?.evidenceRef == "older")
        #expect(result.completion?.occurredAt == at(hours: 1.5))
    }

    // MARK: - S2: implausible outings are skipped everywhere (it-diaries, 2026-09-23)

    @Test("S2: a Hevy outing whose average speed is impossible on foot is implausible, so it ticks nothing in Road")
    func implausibleSpeedHevyRunTicksNothingInRoad() {
        let absurd = DiarySetEvidence(
            workoutID: "w1", startedAt: at(hours: 0), occurredAt: at(hours: 1),
            exerciseIndex: 0, setIndex: 0, templateID: "t-run", title: "Running",
            templateType: "distance_duration", primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 3_600, distanceMetres: 1_000_000)
        let evidence = DiaryEvidence(sets: [absurd], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.roadSample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    @Test("S2: a Hevy outing longer than its own workout's span is implausible, so it ticks nothing in Mobility")
    func implausibleSpanHevyYogaTicksNothingInMobility() {
        let absurd = DiarySetEvidence(
            workoutID: "w1", startedAt: at(hours: 0), occurredAt: at(hours: 1),
            exerciseIndex: 0, setIndex: 0, templateID: "t-yoga", title: "Yoga",
            templateType: "duration", primaryMuscleGroup: "full_body", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: 172_800, distanceMetres: nil)
        let evidence = DiaryEvidence(sets: [absurd], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.mobilitySample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    @Test("S2: a Health mobility outing past four hours is implausible")
    func implausibleDurationHealthYogaTicksNothingInMobility() {
        let longYoga = outing("long-yoga", .yoga, startHours: 0, minutes: 5 * 60)
        let evidence = DiaryEvidence(sets: [], healthOutings: [longYoga], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.mobilitySample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    @Test("S2: a Health run with an impossible average speed (a 21 km/2.1 km typo) is implausible")
    func implausibleSpeedHealthRunTicksNothingInRoad() {
        let typo = outing("typo-run", .running, startHours: 0, minutes: 12, metres: 21_000)
        let evidence = DiaryEvidence(sets: [], healthOutings: [typo], now: at(hours: 24 * 400))
        let standings = DiaryJudge.evaluate(evidence, tasks: TestTasks.roadSample)
        #expect(standings.allSatisfy { $0.completion == nil })
    }

    @Test("S2: a genuine marathon-pace Health run still completes an elite marathon-distance task")
    func genuineMarathonStillCompletes() {
        let marathon = outing("marathon", .running, startHours: 0, minutes: 3 * 60 + 30, metres: 42_195)
        let evidence = DiaryEvidence(sets: [], healthOutings: [marathon], now: at(hours: 24 * 400))
        let result = DiaryJudge.evaluate(evidence, tasks: [TestTasks.marathon])[0]
        #expect(result.completion != nil)
    }
}
