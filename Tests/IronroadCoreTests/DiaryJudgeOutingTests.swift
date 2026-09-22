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
        let task = DiaryTask("test.outing", .road, .easy, "A test task.", requirement)
        let evidence = DiaryEvidence(sets: sets, healthOutings: outings, pauses: pauses, now: at(hours: 24 * 400))
        return DiaryJudge.evaluate(evidence, tasks: [task])[0]
    }

    @Test("A distance allows one per cent for GPS and no more")
    func distanceTolerance() {
        let short = standing(.outingDistance([.running], metres: 5_000),
                             [outing("a", .running, startHours: 0, minutes: 30, metres: 4_940)])
        #expect(short.completion == nil)
        #expect(short.progress?.text == "best 4.94 km of 5 km")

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

        let short = standing(requirement, [outing("short", .running, startHours: 0, minutes: 15, metres: 3_200)])
        #expect(short.progress?.text == "longest 3.2 km of 5 km")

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

    @Test("A single outing's ascent and a long hike judge separately")
    func ascentAndDuration() {
        let hike = outing("ben", .hiking, startHours: 0, minutes: 420, metres: 17_000, ascent: 1_352)
        let climb = standing(.outingAscent(DiaryOutingKind.onFoot, metres: 1_345), [hike])
        #expect(climb.completion?.summary == "Hike with 1,352 m of ascent")

        let low = standing(.outingAscent(DiaryOutingKind.onFoot, metres: 1_345),
                           [outing("hill", .hiking, startHours: 0, minutes: 120, metres: 8_000, ascent: 320)])
        #expect(low.progress?.text == "best 320 m of 1,345 m")

        let yoga = standing(.outingDuration(DiaryOutingKind.mobility, seconds: 3_600),
                            [outing("yoga", .yoga, startHours: 0, minutes: 45)])
        #expect(yoga.progress?.text == "best 45 of 60 minutes")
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
}
