import Foundation
import Testing
@testable import IronroadCore

private func near(_ one: Double?, _ other: Double, _ within: Double = 0.05) -> Bool { one.map { abs($0 - other) <= within } ?? false }

/// Even running at this many metres a second, every ten seconds.
private func even(_ speed: Double, seconds: Double) -> [Double] { stride(from: 10.0, through: seconds, by: 10).map { $0 * speed } }

/// Two thousand seconds at 3 m a second, with a pause from 600 to 660.
private func recorded(_ kind: GhostKind = .lastTime) -> Ghost {
    let track = stride(from: 10.0, through: 2_060, by: 10).map { 3 * ($0 <= 600 ? $0 : max(600, $0 - 60)) }
    return Ghost(kind: kind, name: "Last time", track: track, raceSeconds: 2_060, distanceMetres: 6_000, headStartMetres: 9)
}

@Suite struct GhostScaleTests {
    /// The boards have 9 m at 41 points, 14 m at 64, 29 m at 122 and 36 m at 136.
    @Test(arguments: [(2.0, -9.2), (9, -41.2), (14, -63.4), (29, -118.2), (36, -135.2), (60, -162.7)])
    func theDrawingsPlaces(gap: Double, points: Double) {
        #expect(near(GhostScale.offset(gap: gap, width: 402), points))
        #expect(near(GhostScale.offset(gap: -gap, width: 402), -points))
        #expect(near(GhostScale.offset(gap: gap, width: 804), 2 * points, 0.1))
    }

    @Test func theWristHasItsOwn() {
        #expect(near(GhostScale.offset(gap: 14, width: 205), -40.4) && near(GhostScale.offset(gap: -48, width: 205), 78.2))
    }

    @Test func aFurtherGhostIsAlwaysDrawnFurther() {
        let places = stride(from: -500.0, through: 500, by: 0.25).map { GhostScale.offset(gap: $0, width: 402) }
        #expect(zip(places, places.dropFirst()).allSatisfy { $0 > $1 })
        #expect(places.allSatisfy { abs($0) < 0.437 * 402 })
    }

    @Test func itLeavesTheScreenBetween47And48Metres() {
        for side in [1.0, -1] {
            #expect(GhostScale.isOnScreen(gap: 47 * side))
            #expect(!GhostScale.isOnScreen(gap: 48 * side))
        }
    }

    @Test func aStoneGoesWithTheGhostsAndThenStraightOn() {
        #expect(GhostScale.stoneOffset(gap: -20, width: 402) == GhostScale.offset(gap: -20, width: 402))
        #expect(near(GhostScale.stoneOffset(gap: -48.01, width: 402), GhostScale.offset(gap: -48, width: 402)))
        // Off the side of the phone long before it is 160 m away, where a ghost would never be.
        #expect(GhostScale.stoneOffset(gap: -160, width: 402) > 201 + 60)
        #expect(GhostScale.stoneOffset(gap: 130, width: 402) == -GhostScale.stoneOffset(gap: -130, width: 402))
    }

    @Test func aSlideHasBothEnds() {
        #expect(near(GhostScale.between(300, -9, part: 0), 300, 1e-6) && near(GhostScale.between(300, -9, part: 1), -9, 1e-6))
        #expect(GhostScale.isOnScreen(gap: GhostScale.between(300, -9, part: 0.5)))
    }
}

@Suite struct CrownPaceTests {
    @Test("The crown stops at the fives and at the ghost's own pace, on the way there and on the way back")
    func stops() {
        func way(_ from: Double, _ isFaster: Bool, _ count: Int, own: Double?) -> [String] {
            var pace = from
            return (0..<count).map { _ in
                pace = PaceUnit.perKilometre.stepped(pace, isFaster: isFaster, stoppingAt: own)
                return PaceUnit.perKilometre.figure(pace)
            }
        }
        #expect(way(338, true, 3, own: 338) == ["5:35", "5:30", "5:25"])
        #expect(way(325, false, 4, own: 338.3) == ["5:30", "5:35", "5:38", "5:45"])
        #expect(way(345, true, 3, own: 338) == ["5:40", "5:38", "5:35"])
        #expect(way(335, false, 2, own: 335) == ["5:40", "5:45"] && way(335, false, 1, own: nil) == ["5:40"])
        #expect(way(155, true, 2, own: 338) == ["2:30", "2:30"] && way(895, false, 2, own: nil) == ["15:00", "15:00"])
    }
}

@Suite struct GhostRaceTests {
    @Test func theOneYouHadIsNeverMovedByAPause() {
        var race = GhostRace(ghost: recorded())
        #expect(race.metres(atRaceSeconds: 500, you: 1_400) == 1_500)
        race.choose(recorded())
        #expect(!race.isWaiting)
        // It ran on while you stood, and stands where its own run stood.
        #expect(race.metres(atRaceSeconds: 540, you: 1_400) == 1_620)
        #expect(race.isStanding(atRaceSeconds: 630) && !race.isStanding(atRaceSeconds: 700))
        race.resume(atRaceSeconds: 540, you: 1_400)
        #expect(race.metres(atRaceSeconds: 550, you: 1_430) == 1_650)
    }

    @Test func aChangedOneWaitsNineMetresAheadUntilResume() {
        var race = GhostRace(ghost: recorded())
        race.choose(.pace(330, kit: .running))
        for seconds in [900.0, 950] {
            #expect(race.metres(atRaceSeconds: seconds, you: 2_600) == 2_609)
            #expect(race.isWaiting && race.isStanding(atRaceSeconds: seconds))
        }
        race.resume(atRaceSeconds: 950, you: 2_600)
        #expect(near(race.metres(atRaceSeconds: 950, you: 2_600), 2_609))
        // 5:30 a kilometre from there, and not from START.
        #expect(near(race.metres(atRaceSeconds: 1_280, you: 3_500), 3_609))
        // The chart's early part is still by the first one.
        #expect(race.metres(atRaceSeconds: 500, you: 1_400) == 1_500)
    }

    @Test func aRecordedOneRunsOnFromThatMomentOfItsOwnRun() {
        var race = GhostRace(ghost: nil)
        #expect(race.ghost == nil && race.metres(atRaceSeconds: 100, you: 300) == nil)
        race.choose(recorded(.best))
        race.resume(atRaceSeconds: 100, you: 300)
        // With the minute it stood still in, so 540 seconds of running.
        #expect(near(race.metres(atRaceSeconds: 700, you: 0), 309 + 540 * 3))
        #expect(race.metres(atRaceSeconds: 50, you: 150) == nil)
    }

    @Test func theFirstOneComesBackToItsOwnPlace() {
        var race = GhostRace(ghost: recorded())
        race.choose(recorded(.best))
        race.resume(atRaceSeconds: 900, you: 2_600)
        race.choose(recorded())
        #expect(!race.isWaiting)
        #expect(race.metres(atRaceSeconds: 1_000, you: 2_600) == 2_820)
        race.resume(atRaceSeconds: 1_000, you: 2_600)
        #expect(race.metres(atRaceSeconds: 1_010, you: 2_600) == 2_850)
        #expect(race.ghost?.joined == nil)
    }

    @Test func choosingTheOneInUseTakesTheChangeBack() {
        var race = GhostRace(ghost: .pace(330, kit: .running))
        race.step(isFaster: true, present: nil, kit: .running)
        #expect(race.isWaiting && race.ghost?.name == "5:25 /km")
        race.step(isFaster: false, present: nil, kit: .running)
        #expect(!race.isWaiting && race.ghost?.name == "5:30 /km")
    }

    @Test(arguments: [(338.0, true, 335.0), (335, true, 330), (338, false, 345), (335, false, 340), (150, true, 150), (900, false, 900)])
    func fiveSecondsAtATime(from: Double, isFaster: Bool, to: Double) { #expect(PaceUnit.perKilometre.stepped(from, isFaster: isFaster) == to) }

    @Test("A ride is told and pressed in half kilometres an hour", arguments: [(30.0, true, "30.5"), (30.2, true, "30.5"), (30.2, false, "29.5"), (60, true, "60.0"), (5, false, "5.0")])
    func halfAKilometreAnHour(from: Double, isFaster: Bool, to: String) {
        #expect(PaceUnit.kilometresPerHour.figure(PaceUnit.kilometresPerHour.stepped(3_600 / from, isFaster: isFaster)) == to)
    }

    @Test func aRidesGhostWaitsFortyMetresAhead() {
        let kit = JourneyKit.cycling
        var race = GhostRace(ghost: .pace(120, kit: kit))
        #expect(race.metres(atRaceSeconds: 60, you: 0) == 500 && race.ghost?.name == "30.0 km/h")
        race.step(isFaster: true, present: nil, kit: kit)
        #expect(race.ghost?.name == "30.5 km/h" && race.metres(atRaceSeconds: 60, you: 480) == 520)
        // At sixty one press is only half a second a kilometre, and is a change all the same.
        var quick = GhostRace(ghost: .pace(60, kit: kit))
        quick.step(isFaster: false, present: nil, kit: kit)
        #expect(quick.ghost?.name == "59.5 km/h")
    }

    @Test func fasterFromJustAheadStartsFromYourOwnPace() {
        var race = GhostRace(ghost: recorded())
        race.choose(.justAhead(kit: .running))
        race.resume(atRaceSeconds: 100, you: 300)
        #expect(race.metres(atRaceSeconds: 900, you: 2_000) == 2_009)
        race.step(isFaster: true, present: 352, kit: .running)
        #expect(race.ghost?.name == "5:45 /km" && race.ghost?.kind == .setPace)
        var alone = GhostRace(ghost: nil)
        alone.step(isFaster: true, present: nil, kit: .walking)
        #expect(alone.ghost?.name == "10:35 /km")
    }

    @Test func aClosedAppReadsItBackWhole() throws {
        var race = GhostRace(ghost: recorded())
        race.choose(.pace(330, kit: .running))
        let back = try JSONDecoder().decode(GhostRace.self, from: JSONEncoder().encode(race))
        #expect(back == race && back.isWaiting)
    }
}

@Suite struct GhostGapTests {
    private func events(_ gaps: [Double], from start: Double = 100) -> Int {
        var lead = GhostGap()
        return gaps.enumerated().filter { lead.update(gap: $0.element, raceSeconds: start + Double($0.offset)) == .passed }.count
    }

    @Test func passingIsToldOnceAndNotAtEveryWobble() {
        #expect(events([-26, -12, -4, -1, 0.5, -1, 1, -2, 2]) == 1)
        #expect(events([-26, 1, -3.5, 1]) == 2)
        // Never behind, so nobody was passed.
        #expect(events([1, 4, 9, 2, -1, 3]) == 0)
    }

    @Test func nobodyLeadsInTheFirstTenSeconds() {
        #expect(events([-5, 2, -5, 2], from: 1) == 0)
        #expect(events([-5, 2], from: 9) == 0)
    }

    @Test func aNewOneInFrontCanBePassedAtOnce() {
        var lead = GhostGap()
        _ = lead.update(gap: 20, raceSeconds: 200)
        lead.changed(to: -9)
        #expect(lead.update(gap: 0.2, raceSeconds: 230) == .passed)
    }

    @Test func theChartKeepsBothEndsAndTheGapAtEach() {
        let race = GhostRace(ghost: Ghost(kind: .usual, name: "Your usual", raceSeconds: 1_000, distanceMetres: 3_000, headStartMetres: 9))
        let short = GapChart.points(yours: even(3.1, seconds: 60), you: 200, raceSeconds: 65, race: race)
        #expect(short.map(\.raceSeconds) == [0, 10, 20, 30, 40, 50, 60, 65])
        #expect(near(short[3].value, 3) && near(short[7].value, 5))
        let long = GapChart.points(yours: even(3.1, seconds: 7_200), you: 22_330, raceSeconds: 7_203, race: race)
        #expect(long.count == 120 && long.first?.raceSeconds == 0 && long.last?.raceSeconds == 7_203)
        #expect(zip(long, long.dropFirst()).allSatisfy { $0.raceSeconds < $1.raceSeconds })
    }

    @Test func withNobodyTheChartIsYourPaceAgainstYourAverage() {
        // A kilometre in 400 seconds, then one in 300, with a stop between them.
        let yours = even(2.5, seconds: 400) + Array(repeating: 1_000, count: 6) + even(1_000.0 / 300, seconds: 300).map { 1_000 + $0 }
        let points = GapChart.paces(yours: yours, raceSeconds: 760, average: 350)
        #expect(near(points.first { $0.raceSeconds == 200 }?.value, -50) && near(points.last?.value, 50))
        #expect(points.allSatisfy { abs($0.value) <= 120 })
    }

    @Test(arguments: [([3.0, -4.0], 20.0), ([14.0, -36.0], 50.0), ([70.0], 90.0), ([], 20.0)] as [([Double], Double)])
    func aSmallLeadNeverFillsTheChart(values: [Double], scale: Double) { #expect(GapChart.scale(values) == scale) }

    @Test func anEvenPaceIsASmallWave() {
        #expect(GapChart.scale([17, -15], least: 120) == 120 && GapChart.scale([-120], least: 120) == 150)
    }
}

@Suite struct GhostChoicesTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9))!

    private static func run(_ month: Int, _ day: Int, km: Double, seconds: Double, year: Int = 2026) -> RunHistoryItem {
        RunHistoryItem(id: "\(year)-\(month)-\(day)", recordID: nil, title: "Run",
                       startedAt: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 8))!, activeSeconds: seconds,
                       raceSeconds: seconds, distanceMetres: km * 1_000, hasTrack: false, source: "health")
    }

    private static let runs = [run(12, 22, km: 6, seconds: 2_028), run(12, 19, km: 5, seconds: 1_735), run(12, 9, km: 4.2, seconds: 1_470),
                               run(11, 30, km: 6, seconds: 2_100), run(7, 23, km: 6, seconds: 1_998),
                               run(9, 2, km: 0.6, seconds: 150, year: 2025)]

    private func offers(_ history: [RunHistoryItem], target: WorkoutTarget = .metres(6_000), picked: String? = nil) -> [GhostOffer] {
        GhostChoices.offers(from: history, target: target, activity: .running, pace: 330, picked: picked, now: Self.now, calendar: Self.calendar)
    }

    @Test func theSixRows() {
        let rows = offers(Self.runs)
        #expect(rows.map(\.name) == ["Last time", "Your usual", "Your best 6 km", "History", "Set a pace", "Nobody"])
        #expect(rows.map(\.detail) == ["Tuesday, 6 km", "Last six runs", "23 July", "All 6 runs", "33:00 for 6 km", "Just the road"])
        #expect(rows.map { $0.secondsPerKilometre.map(PaceUnit.perKilometre.figure) } == ["5:38", "5:41", "5:33", nil, "5:30", nil])
        #expect(offers(Self.runs, target: .none)[4].detail == "5 seconds at a time")
        // A row is on water.
        let row = GhostChoices.offers(from: [], target: .seconds(600), activity: .rowing, pace: 260, now: Self.now, calendar: Self.calendar)
        #expect(row.last?.detail == "Just the water" && RaceWords.alsoOnTheWay(.rowing) == "Also on the water")
        let picked = offers(Self.runs, picked: "2026-12-9")[3]
        #expect(picked.name == "9 December" && picked.detail == "4.2 km in 24:30" && picked.secondsPerKilometre == 350)
    }

    @Test("Your best is at the distance set as soon as one run belongs to it, and else at the nearest that has one",
          arguments: [(4_000.0, "Your best 4 km", "9 December"), (5_000, "Your best 5 km", "19 December"), (12_000, "Your best 6 km", "23 July")])
    func yourBest(planned: Double, name: String, day: String) {
        let best = offers(Self.runs, target: .metres(planned))[2]
        #expect(best.name == name && best.detail == day)
    }

    @Test("A pace says how far it goes in the time set, and your best is the one that takes nearest to it")
    func aPaceForATime() {
        #expect(offers(Self.runs, target: .seconds(900))[4].detail == "2.7 km in 15 min")
        #expect(offers(Self.runs, target: .metres(5_000))[4].detail == "27:30 for 5 km")
        #expect([900, 1_800, 3_600].map { offers(Self.runs, target: .seconds($0))[2].name } == ["Your best 4 km", "Your best 5 km", "Your best 6 km"])
    }

    @Test func withoutARunOnlyWhatCanBeRacedIsThere() {
        #expect(offers([]).map(\.row) == [.setPace, .nobody] && GhostChoices.first(of: offers([])) == .setPace)
        let one = offers([Self.runs[0]])
        #expect(one.map(\.row) == [.lastTime, .setPace, .nobody] && GhostChoices.first(of: one) == .lastTime)
    }

    @Test("A ride is offered its best at a ride's own distances, and a pace by its speed")
    func ridesToRace() {
        func rows(_ target: WorkoutTarget) -> [GhostOffer] {
            GhostChoices.offers(from: [Self.run(12, 12, km: 40, seconds: 4_800), Self.run(12, 4, km: 10, seconds: 1_200)], target: target,
                                activity: .cycling, isIndoor: true, pace: 144, now: Self.now, calendar: Self.calendar)
        }
        // Twenty is set, and there are bests at ten and at forty.
        let two = rows(.metres(20_000))
        #expect(two.first { $0.row == .best }?.name == "Your best 10 km" && two.first { $0.row == .setPace }?.detail == "48:00 for 20 km")
        #expect(two.first { $0.row == .history }?.detail == "All 2 rides")
        #expect(rows(.none).first { $0.row == .setPace }?.detail == "Half a km/h at a time")
    }

    @Test func theUsualIsTheLastTenByTheirWholeTimeAndDistance() {
        let slow = Self.run(1, 1, km: 10, seconds: 9_000), quick = (1...10).map { Self.run(12, $0, km: Double($0), seconds: 300 * Double($0)) }
        #expect(offers(quick + [slow])[1].secondsPerKilometre == 300)
        // One short quick run does not count for as much as a long slow one.
        #expect(near(offers([Self.run(12, 2, km: 1, seconds: 240), Self.run(12, 1, km: 9, seconds: 3_240)])[1].secondsPerKilometre, 348))
    }

    @Test func thePaceItOpensAt() {
        func opening(_ last: Double?, _ history: [RunHistoryItem], _ activity: ActivityType = .running) -> Double {
            GhostChoices.openingPace(lastSet: last, history: history, activity: activity)
        }
        #expect(opening(325, Self.runs) == 325 && opening(nil, Self.runs) == 340)
        #expect(opening(nil, []) == 360 && opening(nil, [], .walking) == 640 && opening(9_999, []) == 360)
        #expect(opening(nil, [], .cycling) == 144 && opening(120, [], .cycling) == 120)
    }

    @Test("A row is told in metres and for 500 m, and set in whole seconds")
    func onAMachine() {
        let rows = GhostChoices.offers(from: Self.runs, target: .metres(5_000), activity: .rowing, pace: 274, now: Self.now, calendar: Self.calendar)
        #expect(rows[0].detail == "Tuesday, 6,000 m" && rows[2].name == "Your best 5,000 m" && rows[4].detail == "22:50 for 5,000 m")
        #expect(GhostChoices.openingPace(lastSet: nil, history: [], activity: .rowing) == 300)
        #expect(PaceUnit.per500Metres.stepped(274, isFaster: true) == 272 && PaceUnit.per500Metres.figure(272) == "2:16")
    }

    @Test func theGhostOfEachRow() throws {
        let rows = offers(Self.runs)
        let track = ActivityTrackPayload(activeSeconds: 2_028, raceSeconds: 2_030, distanceMetres: 6_000, stepSeconds: 10, metres: even(3, seconds: 2_000))
        let last = try #require(GhostChoices.ghost(for: rows[0], track: track, activity: .running))
        #expect(last.kind == .lastTime && last.metres(atRaceSeconds: 100, you: 0) == 300)
        let plain = try #require(GhostChoices.ghost(for: rows[0], track: nil, activity: .running))
        #expect(near(plain.metres(atRaceSeconds: 1_014, you: 0), 3_000))
        #expect(near(GhostChoices.ghost(for: rows[1], track: nil, activity: .running)?.secondsPerKilometre, rows[1].secondsPerKilometre!))
        #expect(GhostChoices.ghost(for: rows[4], track: nil, activity: .running)?.name == "5:30 /km")
        #expect(GhostChoices.ghost(for: rows[3], track: nil, activity: .running) == nil)
        #expect(GhostChoices.ghost(for: rows[5], track: nil, activity: .running) == nil)
    }

    /// The finish's third line. Today's race was 20 seconds shorter than last time's.
    @Test func howFarAheadOfLastTime() {
        #expect(near(GhostChoices.againstLastTime(Self.runs[0], track: nil, metres: 6_000, raceSeconds: 2_008), 59, 0.5))
        #expect(GhostChoices.againstLastTime(nil, track: nil, metres: 6_000, raceSeconds: 2_008) == nil)
    }

    private func list(_ order: RunHistoryList.Order, planned: Double? = 6_000) -> [RunHistoryList.Section] {
        RunHistoryList(Self.runs, order: order, plannedMetres: planned, activity: .running, now: Self.now, calendar: Self.calendar).sections
    }

    @Test func theThreeOrders() {
        let newest = list(.newest)
        #expect(newest.map(\.heading) == ["December", "November", "July", "September 2025"])
        #expect(newest[0].rows.map(\.day) == ["Tuesday 22", "Saturday 19", "Wednesday 9"])

        let fastest = list(.fastest)
        #expect(fastest.map(\.heading) == ["6 km", "4 km", "5 km", "Under 1 km"])
        #expect(fastest[0].rows.map(\.day) == ["23 July", "22 December", "30 November"])
        #expect(list(.fastest, planned: 5_000).first?.heading == "5 km")

        let nearest = list(.nearest)
        #expect(nearest.count == 1 && nearest[0].heading == nil)
        // Three are 6 km, and the newest of them is first.
        #expect(nearest[0].rows.map(\.day) == ["22 December", "30 November", "23 July", "19 December", "9 December", "2 September 2025"])
    }

    @Test func theGapHasItsSign() {
        #expect([14, -9, 0.3, -0.3, 1_234].map(RaceWords.gap) == ["+14 m", "−9 m", "0 m", "0 m", "+1,234 m"])
    }
}
