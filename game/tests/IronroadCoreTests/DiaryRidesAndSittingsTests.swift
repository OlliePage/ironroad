import Foundation
import Testing

@testable import IronroadCore

/// The Cycling and Prayer diaries' evidence: rides from Hevy and Health, and
/// mindful sittings read back from the Prayer awards the server already holds.
@Suite("Diary rides and mindful sittings")
struct DiaryRidesAndSittingsTests {
    private static let morning = Date(timeIntervalSince1970: 1_790_000_000)
    private static let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private func hevyRide(
        _ title: String = "Cycling", type: String = "distance_duration", workout: String = "w1",
        minutes: Double, metres: Double?, timed: Bool = true
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: Self.morning,
            occurredAt: Self.morning.addingTimeInterval(minutes * 60),
            exerciseIndex: 0, setIndex: 0, templateID: "t-\(title)", title: title, templateType: type,
            primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: timed ? minutes * 60 : nil,
            distanceMetres: metres)
    }

    private func outing(
        _ id: String, _ kind: DiaryOutingKind, startMinutes: Double = 0, minutes: Double,
        metres: Double? = nil, ascent: Double? = nil
    ) -> DiaryOutingEvidence {
        let start = Self.morning.addingTimeInterval(startMinutes * 60)
        return DiaryOutingEvidence(
            id: id, source: .health, kind: kind, startedAt: start, endedAt: start.addingTimeInterval(minutes * 60),
            durationSeconds: minutes * 60, distanceMetres: metres, ascentMetres: ascent)
    }

    private func standings(
        _ tasks: [DiaryTask], sets: [DiarySetEvidence] = [], health: [DiaryOutingEvidence] = []
    ) -> [DiaryStanding] {
        DiaryJudge.evaluate(
            DiaryEvidence(sets: sets, healthOutings: health, now: Self.morning.addingTimeInterval(400 * 86_400)),
            tasks: tasks)
    }

    private func ticked(sets: [DiarySetEvidence] = [], health: [DiaryOutingEvidence] = []) -> [String] {
        standings(TestTasks.rideSample, sets: sets, health: health).filter { $0.completion != nil }.map(\.taskID)
    }

    // MARK: - Rides

    @Test("Hevy's Cycling is a ride; the two bikes it lists that never leave the building are indoor rides", arguments: [
        ("Cycling", "distance_duration", DiaryOutingKind.cycling),
        ("Recumbent Bike", "distance_duration", .indoorCycling),
        ("Spinning", "duration", .indoorCycling)
    ])
    func hevyTitles(title: String, type: String, kind: DiaryOutingKind) {
        let outings = DiaryOutings.fromHevy(sets: [hevyRide(title, type: type, minutes: 30, metres: nil)])
        #expect(outings.map(\.kind) == [kind])
        #expect(outings.first?.durationSeconds == 1_800)
    }

    @Test("One ride in both Hevy and Health counts once in a total, at the larger distance")
    func rideInBothAppsCountsOnce() {
        let total = DiaryTask("test.total", "cycling", .easy, "Cover 100 km by bike in all.",
                              .totalDistance([.cycling], metres: 100_000))
        for (hevy, health) in [(20_400.0, 20_000.0), (20_000, 20_400)] {
            let logged = hevyRide(minutes: 60, metres: hevy)
            let recorded = outing("watch", .cycling, startMinutes: 1, minutes: 58, metres: health)
            #expect(standings([total], sets: [logged], health: [recorded]).first?.progress?.text == "20.4 km of 100 km")

            let evening = outing("evening", .cycling, startMinutes: 600, minutes: 30, metres: 9_600)
            #expect(standings([total], sets: [logged], health: [recorded, evening]).first?.progress?.text
                == "30 km of 100 km")
        }
    }

    @Test("A ride one app calls indoor and another does not is still one ride, never a second one")
    func indoorAndOutdoorCopiesAreOneActivity() {
        #expect(DiaryOutingKind.cycling.family == DiaryOutingKind.indoorCycling.family)
        #expect(DiaryOutingKind.allCases.filter { $0.family == DiaryOutingKind.cycling.family }
            == [.cycling, .indoorCycling])
        #expect(DiaryOutingKind.allCases.filter { $0.family == DiaryOutingKind.mindful.family } == [.mindful])
    }

    @Test("An indoor ride ticks the task any ride ticks and no distance, pace or climb task, whichever app recorded it")
    func indoorRideOnlyLogs() {
        // Far, fast and high enough for every task, had it been outdoors.
        #expect(ticked(health: [outing("road", .cycling, minutes: 240, metres: 120_000, ascent: 1_500)])
            == TestTasks.rideSample.map(\.id))

        #expect(ticked(health: [outing("watch", .indoorCycling, minutes: 240, metres: 120_000, ascent: 1_500)])
            == ["test.ride.log"])
        #expect(ticked(sets: [hevyRide("Recumbent Bike", minutes: 240, metres: 120_000)]) == ["test.ride.log"])
        #expect(ticked(sets: [hevyRide("Spinning", type: "duration", minutes: 240, metres: 120_000)])
            == ["test.ride.log"])
    }

    @Test("A ride Health marks as indoor is indoor in every copy of it, whichever app wrote the copy")
    func indoorMarkReachesEveryCopy() {
        // Hevy's Cycling cannot say where the bike stood, and the second app
        // left Health's mark off. Either copy alone ticks what a road would.
        let logged = hevyRide(minutes: 240, metres: 120_000)
        let watch = outing("watch", .indoorCycling, startMinutes: 1, minutes: 238, metres: 110_000, ascent: 1_500)
        let app = outing("app", .cycling, startMinutes: 1, minutes: 239, metres: 120_000, ascent: 1_500)
        #expect(ticked(sets: [logged]).count == 4)
        #expect(ticked(health: [app]).count == 5)

        #expect(ticked(sets: [logged], health: [watch]) == ["test.ride.log"])
        #expect(ticked(health: [app, watch]) == ["test.ride.log"])
        #expect(ticked(sets: [logged], health: [watch, app]) == ["test.ride.log"])

        // A ride the Watch recorded in two halves, neither of them most of it.
        let halves = [
            outing("first", .indoorCycling, minutes: 115), outing("second", .indoorCycling, startMinutes: 120, minutes: 115)
        ]
        #expect(ticked(sets: [logged], health: halves) == ["test.ride.log"])

        // A distance and no time, in a session three times as long as the ride.
        let untimed = hevyRide(minutes: 240, metres: 120_000, timed: false)
        #expect(ticked(sets: [untimed]).count == 3)
        #expect(ticked(sets: [untimed], health: [outing("watch", .indoorCycling, minutes: 80)]) == ["test.ride.log"])
    }

    @Test("An indoor mark takes nothing from another ride, nor from a long one it covers only a little of")
    func indoorMarkStaysWithItsOwnRide() {
        let road = outing("road", .cycling, minutes: 240, metres: 120_000, ascent: 1_500)
        let all = TestTasks.rideSample.map(\.id)
        for other in [
            // The evening's spin after the day's ride.
            outing("spin", .indoorCycling, startMinutes: 300, minutes: 45),
            // The wrong kind picked on the Watch, and put right two minutes in.
            outing("slip", .indoorCycling, startMinutes: 3, minutes: 2)
        ] {
            #expect(ticked(health: [road, other]) == all, "\(other.id)")
        }

        // Two apps marked the same 70 minutes of it, which are not 140.
        let twice = ["watch", "app"].map { outing($0, .indoorCycling, minutes: 70) }
        #expect(ticked(health: [road] + twice) == all)

        // A distance and no time has nothing to cover, whatever was ridden another day.
        let untimed = hevyRide(minutes: 240, metres: 120_000, timed: false)
        let anotherDay = outing("spin", .indoorCycling, startMinutes: 3_000, minutes: 45)
        #expect(ticked(sets: [untimed], health: [anotherDay]).count == 3)

        // One Hevy session with a warm-up on the gym's bike and a ride on the road.
        let warmUp = outing("warm-up", .indoorCycling, minutes: 10)
        #expect(ticked(sets: [hevyRide(minutes: 240, metres: 120_000)], health: [warmUp]).count == 4)

        // The same two with no time typed in: 120 km takes two hours at the
        // least, and neither short record covers half of that.
        for short in [warmUp, outing("slip", .indoorCycling, startMinutes: 3, minutes: 2)] {
            #expect(ticked(sets: [untimed], health: [short]).count == 3, "\(short.id)")
        }

        // Hevy's own indoor bikes say nothing of a ride Health calls a road
        // one: a session left open covers the ride home as well.
        let spinning = hevyRide("Spinning", type: "duration", minutes: 240, metres: nil)
        #expect(ticked(sets: [spinning], health: [road]) == all)
    }

    @Test("A ride averaging over 60 km/h is refused by either app's route, and one at 60 or under counts",
          arguments: [(59.0, true), (60.0, true), (61.0, false)])
    func rideSpeedLimit(kilometresPerHour: Double, counts: Bool) {
        let metres = kilometresPerHour * 1_000
        #expect(ticked(health: [outing("ride", .cycling, minutes: 60, metres: metres)]).isEmpty != counts)
        #expect(ticked(sets: [hevyRide(minutes: 60, metres: metres)]).isEmpty != counts)
    }

    @Test("An indoor bike's own distance and climb are no measure: they neither refuse the ride nor are quoted for it")
    func indoorBikeDistanceIsIgnored() {
        // 45 km in half an hour is a bike's display, not a speed.
        let bike = outing("watch", .indoorCycling, minutes: 30, metres: 45_000, ascent: 600)
        #expect(bike.distanceMetres == nil)
        #expect(bike.ascentMetres == nil)
        let watch = standings(TestTasks.rideSample, health: [bike])
        #expect(watch.first?.completion?.summary == "Indoor ride for 30 minutes")
        let hevy = standings(TestTasks.rideSample, sets: [hevyRide("Recumbent Bike", minutes: 30, metres: 45_000)])
        #expect(hevy.first?.completion?.summary == "Indoor ride for 30 minutes")
        let untimed = standings(TestTasks.rideSample, sets: [hevyRide("Recumbent Bike", minutes: 0, metres: 8_000)])
        #expect(untimed.first?.completion?.summary == "Indoor ride")
        let road = standings(TestTasks.rideSample, health: [outing("road", .cycling, minutes: 30, metres: 9_000)])
        #expect(road.first?.completion?.summary == "Ride 9 km in 30:00")
    }

    // MARK: - Mindful sittings

    /// The sitting read back from the award the phone builds for `minutes`,
    /// taken after `dayMinutes` already credited that day.
    private func sitting(
        minutes: Double, after dayMinutes: Double = 0, version: ScoringVersion = .current
    ) throws -> DiaryOutingEvidence? {
        DiaryOutings.mindfulSitting(
            awardID: Self.awardID,
            xp: try PrayerCredit.awardXP(sessionMinutes: minutes, dayMinutesBefore: dayMinutes, constants: version.cardio),
            endedAt: Self.morning, formulaVersion: version.id)
    }

    @Test("A Prayer award reads back as the sitting it was paid for")
    func awardIsASitting() throws {
        let sitting = try #require(try sitting(minutes: 12))
        #expect(sitting.id == "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        #expect(sitting.source == .health)
        #expect(sitting.kind == .mindful)
        #expect(sitting.endedAt == Self.morning)
        #expect(sitting.startedAt == Self.morning.addingTimeInterval(-720))
        #expect(sitting.durationSeconds == 720)
        #expect(sitting.distanceMetres == nil)
        #expect(sitting.ascentMetres == nil)
        #expect(DiaryJudge.summary(of: sitting) == "Mindful time for 12 minutes")
    }

    @Test("Each award divides by the rate of the version the phone priced it with",
          arguments: ScoringVersion.registry.keys.sorted())
    func everyVersionReadsBackInMinutes(id: Int) throws {
        let version = try #require(ScoringVersion.supported(id: id))
        #expect(try sitting(minutes: 10, version: version)?.durationSeconds == 600)
    }

    @Test("Past a day's first hour a sitting reads as the minutes it was credited, never more than it lasted")
    func halfRateReadsAsFewerMinutes() throws {
        #expect(try sitting(minutes: 20, after: 60)?.durationSeconds == 600)
        #expect(try sitting(minutes: 20, after: 50)?.durationSeconds == 900)
        // 75 credited minutes is a day's ceiling: nothing is left to pay.
        #expect(try sitting(minutes: 20, after: 90) == nil)
    }

    @Test("Ten minutes stay ten minutes wherever in the day's first hour they fell")
    func roundingLosesNothing() throws {
        // An award is the difference between two points on the day's curve, so
        // it carries a hair of rounding: 1,359.9999999999998 XP is still ten
        // minutes, and must not miss a ten-minute task.
        let starts = (0..<497).map { Double($0) / 10 + 1.0 / 3 }
        #expect(try starts.contains { try PrayerCredit.awardXP(
            sessionMinutes: 10, dayMinutesBefore: $0, constants: ScoringVersion.current.cardio) < 1_360 })
        #expect(try starts.filter { try sitting(minutes: 10, after: $0)?.durationSeconds != 600 } == [])
    }

    private static let sittingTasks = [
        DiaryTask("test.sitting.log", "prayer", .easy, "Log mindful time.", .logOuting([.mindful])),
        DiaryTask("test.sitting.ten", "prayer", .easy, "Do ten minutes of mindful time in one sitting.",
                  .outingDuration([.mindful], seconds: 600)),
        DiaryTask("test.sitting.hour", "prayer", .easy, "Do one hour of mindful time in all.",
                  .totalDuration([.mindful], seconds: 3_600))
    ]

    /// Each of `sittingTasks`' own line: what ticked it, or how far it has got.
    private func lines(sittingSeconds seconds: Double) throws -> [String?] {
        let sitting = try #require(try sitting(minutes: seconds / 60))
        #expect(sitting.durationSeconds == seconds)
        return standings(Self.sittingTasks, health: [sitting]).map { $0.completion?.summary ?? $0.progress?.text }
    }

    @Test("A sitting just short of its task never reads as the whole of it, nor the line beside it as longer",
          arguments: [(330.0, "5"), (540, "9"), (571, "9"), (580, "9"), (598, "9"), (599.999, "9")])
    func shortSittingReadsShort(seconds: Double, minutes: String) throws {
        let shown = try lines(sittingSeconds: seconds)
        #expect(shown[0] == "Mindful time for \(minutes) minutes")
        #expect(shown[1] == "best \(minutes) of 10 minutes")
    }

    @Test("Mindful time just short of an hour never reads as the hour")
    func shortHourReadsShort() throws {
        let short = try lines(sittingSeconds: 3_420)
        #expect(short[2] == "0.9 of 1 hour")
        let whole = try lines(sittingSeconds: 3_600)
        #expect(whole[2] == "1 hour in all")
    }

    @Test("A sitting of less than a minute says so, never that it lasted 0 minutes",
          arguments: [(0.4, "under a minute"), (6, "under a minute"), (20, "under a minute"), (29, "under a minute"),
                      (59.999, "under a minute"), (60, "1 minute"), (119, "1 minute")])
    func briefSitting(seconds: Double, words: String) throws {
        let shown = try lines(sittingSeconds: seconds)
        #expect(shown[0] == "Mindful time for \(words)")
    }

    @Test("An award with no XP, no usable number or a version nobody registered is no sitting")
    func unreadableAwardsAreSkipped() {
        func sitting(xp: Double, version: Int = ScoringVersion.current.id) -> DiaryOutingEvidence? {
            DiaryOutings.mindfulSitting(awardID: Self.awardID, xp: xp, endedAt: Self.morning, formulaVersion: version)
        }
        #expect(sitting(xp: 1_360) != nil)
        #expect(sitting(xp: 0) == nil)
        #expect(sitting(xp: -1_360) == nil)
        #expect(sitting(xp: .nan) == nil)
        #expect(sitting(xp: .infinity) == nil)
        #expect(sitting(xp: 1_360, version: 0) == nil)
        #expect(sitting(xp: 1_360, version: 9_999) == nil)
    }

    // MARK: - Every other diary

    @Test("Rides and sittings move nothing in a task that does not name them")
    func otherTasksStandAsBefore() {
        let new: Set<String> = [
            DiaryOutingKind.cycling.rawValue, DiaryOutingKind.indoorCycling.rawValue, DiaryOutingKind.mindful.rawValue
        ]
        let others = Set(DiaryCatalogue.builtIn.document.tasks
            .filter { ContentList.split($0.activities).allSatisfy { !new.contains($0) } }.map(\.id))
        let tasks = DiaryCatalogue.builtIn.tasks.filter { others.contains($0.id) }

        // Two weeks of ordinary training, then the same with rides and
        // sittings laid straight over it.
        let sets = [
            hevyRide("Running", workout: "run", minutes: 30, metres: 6_000),
            hevyRide("Yoga", type: "duration", workout: "yoga", minutes: 45, metres: nil)
        ]
        let before = (0..<14).flatMap { day -> [DiaryOutingEvidence] in
            let start = Double(day) * 1_440
            return [
                outing("hike\(day)", .hiking, startMinutes: start, minutes: 120, metres: 9_000, ascent: 400),
                outing("stretch\(day)", .stretching, startMinutes: start + 200, minutes: 15),
                outing("swim\(day)", .swimming, startMinutes: start + 300, minutes: 30, metres: 1_000)
            ]
        }
        let added = (0..<14).flatMap { day -> [DiaryOutingEvidence] in
            let start = Double(day) * 1_440
            return [
                outing("ride\(day)", .cycling, startMinutes: start, minutes: 120, metres: 60_000, ascent: 2_000),
                outing("bike\(day)", .indoorCycling, startMinutes: start + 300, minutes: 30, metres: 20_000),
                outing("sit\(day)", .mindful, startMinutes: start + 200, minutes: 15)
            ]
        }
        let standing = standings(tasks, sets: sets, health: before)
        #expect(standing.contains { $0.completion != nil })
        #expect(standing.contains { $0.completion == nil })
        #expect(standings(tasks, sets: sets + [hevyRide(workout: "bike", minutes: 60, metres: 25_000)],
                          health: before + added) == standing)
    }
}
