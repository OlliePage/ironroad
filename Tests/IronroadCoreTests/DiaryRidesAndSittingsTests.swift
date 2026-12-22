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
        minutes: Double, metres: Double?
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: workout, startedAt: Self.morning,
            occurredAt: Self.morning.addingTimeInterval(minutes * 60),
            exerciseIndex: 0, setIndex: 0, templateID: "t-\(title)", title: title, templateType: type,
            primaryMuscleGroup: "cardio", isCustom: false, setType: "normal",
            weightKilograms: nil, repetitions: nil, durationSeconds: minutes * 60, distanceMetres: metres)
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

    @Test("A ride averaging over 60 km/h is refused by either app's route, and one at 60 or under counts",
          arguments: [(59.0, true), (60.0, true), (61.0, false)])
    func rideSpeedLimit(kilometresPerHour: Double, counts: Bool) {
        let metres = kilometresPerHour * 1_000
        #expect(ticked(health: [outing("ride", .cycling, minutes: 60, metres: metres)]).isEmpty != counts)
        #expect(ticked(sets: [hevyRide(minutes: 60, metres: metres)]).isEmpty != counts)
    }

    @Test("An indoor bike's own distance is no measure: it neither refuses the ride nor is quoted for it")
    func indoorBikeDistanceIsIgnored() {
        // 45 km in half an hour is a bike's display, not a speed.
        let watch = standings(TestTasks.rideSample, health: [outing("watch", .indoorCycling, minutes: 30, metres: 45_000)])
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
