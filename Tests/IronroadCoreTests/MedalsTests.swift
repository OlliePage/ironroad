import Foundation
import Testing
@testable import IronroadCore

private func effort(_ id: String, day: Int, km: Double, seconds: Double, workout: String? = nil) -> MedalEffort {
    MedalEffort(id: id, workoutID: workout ?? id, startedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                raceSeconds: seconds, metres: km * 1_000)
}

/// The 47 made-up runs of the board `RunPick`, newest first.
private let boardRuns: [MedalEffort] = """
    22-December:6:2028 19-December:5:1735 15-December:10.4:3661 13-December:4.2:1432 9-December:4.2:1470 6-December:10:3390 \
    4-December:8.2:2919 1-December:3:1029 29-November:6.4:2214 25-November:4.2:1420 22-November:4.2:1541 18-November:3:1104 \
    14-November:5:1595 11-November:10:3410 7-November:10:3630 5-November:5:1670 1-November:5:1750 28-October:5:1830 \
    26-October:10:3570 22-October:10.4:3630 20-October:10:3740 15-October:5:1775 13-October:8.2:2755 9-October:3:1113 \
    6-October:7.1:2599 2-October:6:2166 28-September:7.1:2520 25-September:5:1715 20-September:5:1685 16-September:6:2190 \
    12-September:6:2160 9-September:10:3420 7-September:8.2:2936 4-September:6:2046 31-August:6.4:2138 26-August:4.2:1541 \
    22-August:6:2118 17-August:6:2220 13-August:10:3670 11-August:4.2:1466 7-August:12:4104 5-August:12:4284 31-July:10:3660 \
    28-July:12:4344 23-July:6:1998 19-July:6:2052 15-July:4.2:1525
    """.split(separator: " ").enumerated().map { place, run in
        let part = run.split(separator: ":")
        return effort(String(part[0]), day: 100 - place, km: Double(part[1])!, seconds: Double(part[2])!)
    }

private func names(_ holders: [MedalHolder]) -> [String] { holders.map { "\($0.medal.rawValue) \($0.effort.id)" } }

@Suite struct MedalsTests {
    @Test func theBoardsRuns() {
        #expect(boardRuns.count == 47)
        #expect(names(Medals(boardRuns, kind: .running).holders(at: 6_000))
            == ["gold 23-July", "silver 22-December", "bronze 4-September"])
    }

    @Test func aMedalHasBeatenSomething() {
        let runs = [effort("a", day: 1, km: 6, seconds: 2_100), effort("b", day: 2, km: 6, seconds: 2_000),
                    effort("c", day: 3, km: 6, seconds: 2_200), effort("d", day: 4, km: 6, seconds: 2_300)]
        func held(_ count: Int) -> [String] { names(Medals(Array(runs.prefix(count)), kind: .running).holders(at: 6_000)) }
        #expect(held(1) == [])
        #expect(held(2) == ["gold b"])
        #expect(held(3) == ["gold b", "silver a"])
        #expect(held(4) == ["gold b", "silver a", "bronze c"])
    }

    /// Ollie, 28 December 2026: otherwise sprints with ten-minute rests between
    /// them would be a two-hour marathon.
    @Test func restsCountTowardsAMedal() {
        let rested = effort("sprints and rests", day: 1, km: 42.195, seconds: 7_200 + 10_800)
        let steady = effort("steady", day: 2, km: 42.195, seconds: 16_200)
        #expect(names(Medals([rested, steady], kind: .running).holders(at: 42_195)) == ["gold steady"])
    }

    @Test func aTieKeepsTheOlder() {
        let medals = Medals([effort("new", day: 9, km: 6.003, seconds: 2_001), effort("old", day: 1, km: 6, seconds: 2_000)], kind: .running)
        #expect(names(medals.holders(at: 6_000)) == ["gold old"])
    }

    @Test(arguments: [
        (MedalKind.running, 10_400.0, 10_000.0 as Double?), (.running, 6_400, 6_500), (.running, 5_300, 5_500), (.running, 5_250, 5_000),
        (.running, 21_000, 21_097.5), (.running, 960, 1_000), (.running, 760, nil), (.running, 400, nil), (.running, .nan, nil),
        (.rowing, 500, 500), (.rowing, 5_900, 6_000), (.rowing, 400, nil),
        (.swimming, 820, 800), (.swimming, 760, 750), (.swimming, 150, nil),
        (.outdoorCycling, 24_083, 24_000), (.indoorCycling, 20_900, 20_000),
    ])
    func eachEffortBelongsToOneDistance(_ kind: MedalKind, metres: Double, distance: Double?) {
        #expect(kind.distance(of: metres) == distance)
    }

    @Test func deletingGoldMovesTheOthersUp() {
        let left = boardRuns.filter { $0.id != "23-July" }
        #expect(names(Medals(left, kind: .running).holders(at: 6_000)) == ["gold 22-December", "silver 4-September", "bronze 19-July"])
    }

    @Test func intervalsTakeOnePlace() {
        let sets = (0..<5).map { effort("set-\($0)", day: 5, km: 1, seconds: 240 + Double($0), workout: "intervals") }
        let medals = Medals(sets + [effort("a", day: 1, km: 1, seconds: 300), effort("b", day: 2, km: 1, seconds: 310)], kind: .running)
        #expect(names(medals.holders(at: 1_000)) == ["gold set-0", "silver a"])
        #expect(medals.holders(at: 5_000).isEmpty)
        #expect(names(medals.medals(ofWorkout: "intervals")) == ["gold set-0"])
    }

    @Test func whatNobodyCouldRunIsIgnored() {
        let runs = [effort("typed wrong", day: 3, km: 6, seconds: 840), effort("a", day: 1, km: 6, seconds: 2_000),
                    effort("b", day: 2, km: 6, seconds: 2_100), effort("no time", day: 4, km: 6, seconds: 0)]
        #expect(names(Medals(runs, kind: .running).holders(at: 6_000)) == ["gold a"])
    }

    @Test func kindsNeverMix() {
        #expect(MedalKind(.cycling, isIndoor: true) == .indoorCycling)
        #expect(MedalKind(.cycling, isIndoor: false) == .outdoorCycling)
        #expect(MedalKind(.running, isIndoor: true) == MedalKind(.running, isIndoor: false))
        #expect(MedalKind(.walking, isIndoor: false) == .walking)
        #expect(MedalKind(.yoga, isIndoor: true) == nil)
    }

    // The six rows of "When medals are missing", then no distance set.

    @Test func offerWithMedalsHere() throws {
        let offer = try #require(Medals(boardRuns, kind: .running).offer(for: .metres(6_000)))
        #expect(offer.distance == 6_000 && offer.best.id == "23-July" && !offer.isElsewhere && offer.prompt == nil)
        #expect(offer.holders.count == 3)
    }

    @Test(arguments: [(2, 1), (3, 2)])
    func offerWithTwoOrThreeHere(_ runs: Int, medals: Int) throws {
        let here = (0..<runs).map { effort("\($0)", day: $0, km: 6, seconds: 2_000 + Double($0)) }
        #expect(try #require(Medals(here, kind: .running).offer(for: .metres(6_000))).holders.count == medals)
    }

    @Test func offerFromTheNearestDistance() throws {
        let runs = [effort("lone", day: 9, km: 6, seconds: 1_900)]
            + [4.0, 8.0, 12.0].flatMap { km in (0..<2).map { effort("\(Int(km))-\($0)", day: $0, km: km, seconds: km * 340 + Double($0)) } }
        let offer = try #require(Medals(runs, kind: .running).offer(for: .metres(6_000)))
        #expect(offer.distance == 4_000 && offer.isElsewhere && offer.best.id == "4-0" && offer.prompt == nil)
        #expect(try #require(Medals(runs, kind: .running).offer(for: .metres(11_000))).distance == 12_000)
    }

    /// The medals look elsewhere then, and "Your best" does not.
    @Test func theBestAtADistanceNeedsOnlyOneRun() throws {
        let medals = Medals([effort("lone", day: 9, km: 6, seconds: 1_900), effort("a", day: 1, km: 4, seconds: 1_300), effort("b", day: 2, km: 4, seconds: 1_310)],
                            kind: .running)
        let here = try #require(medals.best(for: .metres(6_000))), near = try #require(medals.best(for: .metres(8_000)))
        #expect(here.distance == 6_000 && here.effort.id == "lone" && near.distance == 6_000)
        #expect(medals.best(for: .none)?.effort.id == "a" && medals.best(for: .metres(4_000))?.effort.id == "a")
        #expect(Medals([], kind: .running).best(for: .metres(6_000)) == nil)
    }

    @Test func offerWithOneHereAndNoMedals() throws {
        let runs = [effort("a", day: 1, km: 6, seconds: 2_000), effort("b", day: 2, km: 10, seconds: 3_500)]
        let offer = try #require(Medals(runs, kind: .running).offer(for: .metres(6_000)))
        #expect(offer.best.id == "a" && offer.holders.isEmpty && !offer.isElsewhere && offer.prompt == .again(metres: 6_000))
    }

    @Test func offerWithNoneHereAndNoMedals() throws {
        let offer = try #require(Medals([effort("b", day: 2, km: 10, seconds: 3_500)], kind: .running).offer(for: .metres(6_000)))
        #expect(offer.best.id == "b" && offer.isElsewhere && offer.prompt == .anyTwice)
        #expect(Medals([], kind: .running).offer(for: .metres(6_000)) == nil)
    }

    @Test func offerWithNoDistanceSetIsTheOneDoneMost() throws {
        // Nine runs belong to 6 km, and ten to 10 km with its two of 10.4.
        #expect(try #require(Medals(boardRuns, kind: .running).offer(for: .none)).distance == 10_000)
        let level = [effort("a", day: 1, km: 5, seconds: 1_700), effort("b", day: 2, km: 5, seconds: 1_710),
                     effort("c", day: 3, km: 3, seconds: 1_000), effort("d", day: 4, km: 3, seconds: 1_010)]
        #expect(try #require(Medals(level, kind: .running).offer(for: .none)).distance == 3_000)
    }

    /// AD-069. Ten kilometres is run most often here, and goes with no time but its own.
    @Test(arguments: [(15.0, 5_000.0, "5-1"), (30, 5_000, "5-1"), (41, 5_000, "5-1"), (42, 10_000, "10-0"), (60, 10_000, "10-0")])
    func aTimeIsRacedAtTheDistanceWhoseBestIsNearest(_ minutes: Double, distance: Double, best id: String) throws {
        let runs = [1_640.0, 1_595].enumerated().map { effort("5-\($0)", day: $0, km: 5, seconds: $1) }
            + [3_390.0, 3_410, 3_420, 3_570].enumerated().map { effort("10-\($0)", day: 10 + $0, km: 10, seconds: $1) }
        let medals = Medals(runs, kind: .running), target = WorkoutTarget.seconds(minutes * 60)
        let offer = try #require(medals.offer(for: target)), best = try #require(medals.best(for: target))
        #expect(offer.distance == distance && offer.best.id == id && offer.holders.first?.effort.id == id && !offer.isElsewhere)
        #expect(best.distance == distance && best.effort.id == id)
    }

    /// One run is a best and no medal yet, so the medals come from elsewhere and say so, as they do for a distance.
    @Test func aTimeWhoseBestHasNoMedal() throws {
        let medals = Medals([effort("lone", day: 9, km: 5, seconds: 1_595), effort("a", day: 1, km: 10, seconds: 3_390), effort("b", day: 2, km: 10, seconds: 3_410)],
                            kind: .running)
        let offer = try #require(medals.offer(for: .seconds(900)))
        #expect(medals.best(for: .seconds(900))?.effort.id == "lone" && offer.distance == 10_000 && offer.isElsewhere)
    }

    @Test func aTimeWithNoBestYet() {
        let none = Medals([], kind: .running)
        #expect(none.distance(for: .seconds(1_800), usualPace: 360) == 5_000 && none.distance(for: .seconds(900), usualPace: 360) == 2_500)
        #expect(none.distance(for: .seconds(1_800)) == 1_000 && none.distance(for: .seconds(120), usualPace: 360) == 1_000)
        #expect(none.offer(for: .seconds(1_800), usualPace: 360) == nil && none.best(for: .seconds(1_800), usualPace: 360) == nil)
    }
}

@Suite struct MedalWinTests {
    /// Runs of 6 km in the order they were done.
    private func win(_ seconds: [Double], km: Double = 6) -> MedalWin? {
        Medals(seconds.enumerated().map { effort("\($0)", day: $0, km: km, seconds: $1) }, kind: .running).win(ofWorkout: "\(seconds.count - 1)")
    }

    @Test func aNewBronze() throws {
        let won = try #require(win([2_000, 2_010, 2_030, 2_040, 2_020]))
        #expect(won.medal == .bronze && won.workouts == 5 && won.story == .upFrom(place: 4, medal: nil))
        #expect(names(won.before) == ["gold 0", "silver 1", "bronze 2"])
        #expect(names(won.after) == ["gold 0", "silver 1", "bronze 4"])
    }

    @Test func bronzeToSilver() throws {
        let won = try #require(win([2_000, 2_010, 2_040, 2_020, 2_005]))
        #expect(won.medal == .silver && won.story == .upFrom(place: 3, medal: .bronze))
    }

    @Test func gold() throws {
        #expect(try #require(win([2_000, 2_010, 1_990])).story == .upFrom(place: 2, medal: nil))
        #expect(try #require(win([2_030, 2_010, 1_990])).story == .fastest(place: 1, of: 3))
    }

    @Test func theFirstAtThisDistance() throws {
        let won = try #require(win([2_000, 1_990]))
        #expect(won.medal == .gold && won.before.isEmpty && won.story == .first)
        #expect(win([1_990, 2_000]) == nil)
        #expect(win([2_000]) == nil)
    }

    @Test func fromGoldDownToSilver() throws {
        let won = try #require(win([2_010, 2_020, 2_000, 2_005]))
        #expect(won.medal == .silver && won.story == .downFrom(.gold))
        #expect(MedalWords.story(won, kind: .running) == "Down from gold last time" && MedalWords.short(won, kind: .running) == "6 km, down from gold")
    }

    /// Ollie, 29 December 2026: "you have corrupted my app by making sure the user can never fall over and hides the fact of losing".
    @Test func whoeverIsPushedDownIsNamed() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        let calendar = london, start = Date(timeIntervalSince1970: 1_796_900_000), now = start + 20 * 86_400
        // Gold from the 10th, silver from the 11th and bronze from the 12th of December, a slower one, and one on the 28th.
        func runs(_ last: Double) -> Medals {
            let days: [(day: Double, seconds: Double)] = [(0, 2_009), (1, 2_020), (2, 2_030), (3, 2_100), (18, last)]
            return Medals(days.map { day, seconds in
                MedalEffort(id: "\(day)", workoutID: "\(day)", startedAt: start + day * 86_400, raceSeconds: seconds, metres: 6_000)
            }, kind: .running)
        }
        func said(_ last: Double) throws -> [String] {
            MedalWords.pushed(by: try #require(runs(last).win(ofWorkout: "18.0")), now: now, calendar: calendar)
        }
        #expect(try said(2_000) == ["Your gold of 10 December is silver now, by 0:09.", "Your silver of 11 December is bronze now, by 0:20.",
                                    "Your bronze of 12 December is gone, by 0:30."])
        #expect(try said(2_025) == ["Your bronze of 12 December is gone, by 0:05."])

        let lost = runs(2_000).lost
        #expect(Set(lost.keys) == ["0.0", "1.0", "2.0"] && lost["0.0"]?.now == .silver && lost["2.0"]?.now == nil)
        #expect(lost["0.0"].map { MedalWords.until($0, now: now, calendar: calendar) } == "Gold until 28 December, by 0:09")
        // A tie takes nothing, and the first run of all had beaten nobody yet.
        #expect(runs(2_009).lost["0.0"] == nil)
        #expect(Medals([effort("a", day: 1, km: 6, seconds: 2_100), effort("b", day: 2, km: 6, seconds: 2_000)], kind: .running).lost.isEmpty)
    }

    @Test func aRunWithNoMedalHasItsPlace() throws {
        func standing(_ seconds: [Double]) -> MedalStanding? {
            Medals(seconds.enumerated().map { effort("\($0)", day: $0, km: 6, seconds: $1) }, kind: .running).standing(ofWorkout: "\(seconds.count - 1)")
        }
        let fallen = try #require(standing([2_010, 2_020, 2_030, 2_100, 2_000, 2_050]))
        #expect(MedalWords.place(fallen, kind: .running) == "5th of 6 at 6 km" && MedalWords.down(fallen) == "Down from gold last time")
        let slowest = try #require(standing([2_010, 2_020, 2_030, 2_040, 2_050]))
        #expect(MedalWords.place(slowest, kind: .running) == "Slowest of 5 at 6 km" && MedalWords.down(slowest) == "Down from 4th last time")
        #expect(standing([2_000]).map { MedalWords.place($0, kind: .running) } == "Your first at 6 km")
        // It has a medal, and the climb tells of that.
        #expect(standing([2_010, 2_020, 2_000]) == nil)
        #expect([1, 2, 3, 4, 11, 12, 21, 102, 113].map(MedalWords.figure) == ["1st", "2nd", "3rd", "4th", "11th", "12th", "21st", "102nd", "113th"])
    }

    @Test func thirdOfThreeHeldNoMedal() throws {
        #expect(try #require(win([2_000, 2_010, 2_020, 1_990])).story == .upFrom(place: 3, medal: nil))
    }

    @Test func aPlaceTooFarBackIsNotNamed() throws {
        let ten = (0..<10).map { 2_000 + Double($0) }
        #expect(try #require(win(ten + [2_100, 2_000.5])).story == .fastest(place: 2, of: 12))
    }

    @Test func theBetterOfTwoPlays() throws {
        let before = [effort("a", day: 1, km: 1, seconds: 240), effort("b", day: 2, km: 1, seconds: 300), effort("c", day: 1, km: 3, seconds: 900)]
        let today = [effort("one", day: 5, km: 1, seconds: 250, workout: "today"), effort("three", day: 5, km: 3, seconds: 880, workout: "today")]
        let medals = Medals(before + today, kind: .running)
        #expect(names(medals.medals(ofWorkout: "today")) == ["gold three", "silver one"])
        #expect(try #require(medals.win(ofWorkout: "today")).distance == 3_000)
    }

    @Test func goesOverTheWireWhole() throws {
        let won = try #require(win([2_000, 2_010, 2_040, 2_020, 2_005]))
        #expect(try JSONDecoder().decode(MedalWin.self, from: JSONEncoder().encode(won)) == won)
    }
}

@Suite struct MarkerStackTests {
    /// A 6 km run on the iPhone's strip, at every 10 m of it.
    @Test func neverMovedAlongTheStrip() {
        let width = 342.0, whole = 6_000.0
        for metres in stride(from: 0.0, through: whole, by: 10) {
            let seconds = metres * 0.335, you = metres / whole * width
            let theirs = [Medal.gold: 0.333, .silver: 0.338, .bronze: 0.341].mapValues { seconds / $0 }
            let placed = MarkerStack.place(theirs.map { StripMarker(id: $0, x: $1 / whole * width, gap: metres - $1) },
                                           you: you, width: width)
            #expect(placed.count == 3)
            for marker in placed {
                let real = theirs[marker.id]!
                #expect(abs(marker.x - min(real, whole) / whole * width) < 0.5)
                #expect(real > metres ? marker.lift <= 0 : marker.lift >= 0)
            }
            for (place, one) in placed.enumerated() {
                #expect(one.lift != 0 || abs(one.x - you) >= 17 || marksTheEnd(one.x, width), "hidden behind you at \(metres) m")
                for other in placed.dropFirst(place + 1) {
                    #expect(abs(one.x - other.x) >= 14 || one.lift != other.lift, "one hides another at \(metres) m")
                }
            }
        }
    }

    private func marksTheEnd(_ x: Double, _ width: Double) -> Bool { x == width }

    @Test func thoseWhoHaveFinishedDoNotHideEachOther() {
        let placed = MarkerStack.place([.init(id: "gold", x: 380, gap: -1_600), .init(id: "silver", x: 350, gap: -1_100)],
                                       you: 285, width: 342)
        #expect(placed == [.init(id: "silver", x: 342, lift: 0), .init(id: "gold", x: 342, lift: -12)])
    }

    @Test func theNearestStandsClosestToTheLine() {
        let placed = MarkerStack.place([.init(id: "far", x: 108, gap: -140), .init(id: "near", x: 101, gap: -20), .init(id: "behind", x: 96, gap: 70)],
                                       you: 100, width: 342)
        #expect(placed == [.init(id: "near", x: 101, lift: -12), .init(id: "behind", x: 96, lift: 12), .init(id: "far", x: 108, lift: -18)])
    }

    /// Board `MedalWatch`: gold 34 m in front, silver 30 m and bronze 67 m behind, on 164 points for 6 km.
    @Test func onTheWristTheyStandALittleCloserToTheLine() {
        let ghosts = [JourneyGhost(metres: 4_272, isMain: true, medal: .silver), JourneyGhost(metres: 4_336, isMain: false, medal: .gold),
                      JourneyGhost(metres: 4_235, isMain: false, medal: .bronze)]
        let strip = RunStrip(you: 4_302, ghosts: ghosts, plannedMetres: 6_000, stones: LevelStones(levels: [:]))
        let places = strip.places(width: 164, by: .init(touching: 17, first: 10, each: 5))
        #expect(places.map(\.id) == [.silver, .gold, .bronze])
        #expect(places.map(\.lift) == [10, -10, 15])
        #expect(strip.ghost == nil, "silver stands for whoever you race")
    }

    /// The iPhone's map, in points.
    private let page = MarkerStack.Steps(touching: 20, first: 17, each: 11)

    /// Board `MedalMap` at 4.35 km: gold a step up, silver one down and bronze two.
    @Test func onThePageTheyStandWhereTheBoardHasThem() {
        let placed = MarkerStack.place([PagePoint(x: 348.43, y: 153.86), PagePoint(x: 355.26, y: 146.87), PagePoint(x: 357.83, y: 141.73)],
                                       gaps: [-29.4, 36, 74], you: PagePoint(x: 351.8, y: 151.1), by: page)
        let board = [(348.43, 136.86), (355.26, 163.87), (357.83, 169.73)]
        for (one, there) in zip(placed, board) { #expect(abs(one.x - there.0) < 0.01 && abs(one.y - there.1) < 0.01) }
        let clear = [PagePoint(x: 40, y: 100), PagePoint(x: 100, y: 160)]
        #expect(MarkerStack.place(clear, gaps: [-150, 45], you: PagePoint(x: 100, y: 100), by: page) == clear)
    }

    /// The road runs every way, down the page too, where a step up is a step back to you.
    @Test func onNoRoadIsACoinHidden() {
        let you = PagePoint(x: 0, y: 0)
        var toYou = Double.infinity, apart = Double.infinity
        for turn in stride(from: 0.0, to: 360, by: 30) {
            let across = cos(turn / 180 * .pi), down = sin(turn / 180 * .pi)
            for near in stride(from: 0.0, to: 60, by: 1) {
                for further in stride(from: 0.0, to: 60, by: 3) {
                    for side in [-1.0, 1] {
                        let roads = [near, near + further].map { PagePoint(x: across * $0, y: down * $0) }
                        let placed = MarkerStack.place(roads, gaps: [side * (near + 1), side * (near + further + 2)], you: you, by: page)
                        toYou = min(toYou, placed[0].distance(to: you), placed[1].distance(to: you))
                        apart = min(apart, placed[0].distance(to: placed[1]))
                    }
                }
            }
        }
        // More than half your square, and enough of a coin's edge to see that there are two.
        #expect(toYou > 11 && apart > 3.6, "\(toYou) from you, \(apart) from each other")
    }
}
