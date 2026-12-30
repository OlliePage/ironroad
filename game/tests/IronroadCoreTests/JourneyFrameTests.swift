import Foundation
import Testing
@testable import IronroadCore

private func near(_ one: Double?, _ other: Double, _ within: Double = 0.05) -> Bool { one.map { abs($0 - other) <= within } ?? false }

@Suite struct JourneyFrameTests {
    private func frame(_ you: Double, ghosts: [JourneyGhost] = [], standing: Bool = false, width: Double = 402, height: Double = 318,
                       change: (inout RaceInstant) -> Void = { _ in }) -> JourneyFrame {
        var instant = RaceInstant(you: you)
        instant.ghosts = ghosts
        instant.isStanding = standing
        change(&instant)
        return JourneyFrame(instant, kit: .running, width: width, height: height)
    }

    @Test func theGroundGoesByAtTheRunnersOwnScale() {
        #expect(near(frame(1).ground, 29))
        #expect(near(frame(10).ground, 290 - 268))
        #expect(near(frame(100).hills, 2_900 / 25))
        #expect(frame(0).scale == 2 && frame(0, width: 1_194, height: 460).scale == 2.5 && frame(0, width: 208, height: 248).scale == 1)
    }

    /// Between one drawing and the next the ground goes as far as the foot on it.
    @Test func aStrideTakesItsOwnLengthOfRoad() {
        #expect(frame(0).you == .stride(0) && frame(1.1).you == .stride(6) && frame(2.2).you == .stride(0))
        let drawings = stride(from: 0, to: 2.2, by: 0.01).map { frame($0).you }
        #expect((0..<12).allSatisfy { drawings.contains(.stride($0)) })
    }

    /// A walk has drawings of its own and shorter strides. It stands as a runner does, and raises no dust.
    @Test func aWalkIsWalked() {
        func walk(_ metres: Double, standing: Bool = false) -> JourneyFrame {
            var instant = RaceInstant(you: metres)
            instant.isStanding = standing
            return JourneyFrame(instant, kit: .kit(for: .walking), width: 402, height: 318)
        }
        #expect(JourneyKit.walking.figure == .walker && JourneyKit.running.figure == .runner)
        #expect(walk(0).you == .stride(0) && walk(0.7).you == .stride(6) && walk(1.4).you == .stride(0))
        #expect(walk(3, standing: true).you == .standing && walk(3).yourMiddle == frame(3).yourMiddle && walk(3).yourTop == frame(3).yourTop)
        #expect(stride(from: 50, to: 52.8, by: 0.1).allSatisfy { walk($0).dust.isEmpty })
    }

    @Test func aGhostBesideYouIsOutOfStep() {
        #expect(frame(1.1, ghosts: [.init(metres: 1.1, isMain: true)]).ghosts.first?.pose == .stride(7))
        #expect(frame(1.1, ghosts: [.init(metres: 10, isMain: true, isStanding: true)]).ghosts.first?.pose == .standing)
        #expect(frame(1.1, standing: true).you == .standing)
    }

    @Test func severalGhostsTheNearestDrawnLast() {
        let race = frame(1_000, ghosts: [.init(metres: 990, isMain: true), .init(metres: 1_030, isMain: false, medal: .gold),
                                         .init(metres: 1_100, isMain: false, medal: .silver), .init(metres: 940, isMain: false, medal: .bronze)])
        #expect(race.ghosts.map(\.ghost.medal) == [.gold, nil])
        #expect(near(race.ghosts.last?.middle, 201 - 45.7))
        #expect(race.edges.map(\.ghost.medal) == [.silver, .bronze] && race.edges.map(\.side) == [.ahead, .behind])
    }

    /// Art pixels up from whoever you run with: boards `MedalRun` and `MedalRow`.
    @Test func onTheRiverTheQuickestBoatIsTheFurthestOff() {
        func further(_ kit: JourneyKit) -> [Medal: Double] {
            var instant = RaceInstant(you: 1_000)
            instant.ghosts = Medal.allCases.map { JourneyGhost(metres: 1_000, isMain: false, medal: $0, isStanding: true) }
            instant.ghosts.append(JourneyGhost(metres: 1_000, isMain: true, isStanding: true))
            let ghosts = JourneyFrame(instant, kit: kit, width: 402, height: 318).ghosts, main = ghosts.last?.top ?? 0
            return Dictionary(uniqueKeysWithValues: ghosts.compactMap { ghost in ghost.ghost.medal.map { ($0, ghost.top - main) } })
        }
        #expect(further(.rowing) == [.gold: 16, .silver: 9, .bronze: 5])
        #expect(further(.running) == [.gold: 4, .silver: 7.5, .bronze: 11])
    }

    @Test func aStoneSlidesInFromTheRightAndOutAtTheLeft() {
        func middle(_ away: Double) -> Double? { frame(1_000) { $0.stones = [.init(skill: .endurance, level: 62, atMetres: 1_000 + away)] }.stones.first?.middle }
        #expect(middle(300) == nil && middle(-300) == nil && middle(0) == 201)
        let places = stride(from: 120.0, through: -120, by: -1).compactMap(middle)
        #expect(places.first! > 402 && places.last! < 0 && zip(places, places.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test func fireworksHaveAnEnd() {
        func drawing(_ seconds: Double) -> Int? { frame(5) { $0.bursts = [.init(atMetres: 5, seconds: seconds)] }.fireworks.first?.drawing }
        #expect(drawing(0) == 0 && drawing(1) == 14 && drawing(2.34) == 33 && drawing(2.4) == nil)
    }

    /// The board changes phase at 22, 38 and 60 hundredths of a stroke.
    @Test func aStrokeReachesPullsLeansBackAndComesForward() {
        func river(_ strokes: Double, standing: Bool = false) -> JourneyFrame {
            var instant = RaceInstant(you: strokes * JourneyKit.rowing.metresPerCycle)
            instant.isStanding = standing
            instant.ghosts = [.init(metres: instant.you, isMain: true)]
            return JourneyFrame(instant, kit: .rowing, width: 402, height: 318)
        }
        let poses = [0, 0.21, 0.23, 0.39, 0.61, 1].map { river($0).you }
        #expect(poses == [.stride(0), .stride(2), .stride(3), .stride(6), .stride(9), .stride(0)])
        let samples = [0.0, 0.08, 0.15, 0.22, 0.28, 0.33, 0.38, 0.46, 0.53, 0.60, 0.74, 0.87]
        #expect(samples.map { river($0).you } == (0..<12).map(JourneyFrame.Pose.stride))
        #expect(BodyArtBook.drawings["TrainRowStroke"] == JourneyKit.rowing.drawings)
        // The pull pushes the boat on by 8 points and up by 2, and it eases back.
        #expect(near(river(0.45).yourMiddle - river(0).yourMiddle, 8) && near(river(0.45).yourTop - river(0).yourTop, 1))
        #expect(near(river(0.999).yourMiddle, river(0).yourMiddle))
        // 85 m is ten strokes, and the water goes by as the road does.
        #expect(near(85 / JourneyKit.rowing.metresPerCycle, 10, 1e-9) && near(river(10 / 8.5).ground, 290 - 268))
        #expect(river(0.3, standing: true).you == .standing && river(0.3).dust.isEmpty)
        #expect(river(0.3).ghosts.first?.pose != river(0.3).you)
    }

    /// The figures of board `MedalWatch` are 4, 6 and 8 points over the ghost's, and those on the iPhone up to 11.
    @Test func theMedalsRunALittleFurtherUpTheRoad() {
        let ghosts = [JourneyGhost(metres: 90, isMain: true)] + Medal.allCases.map { JourneyGhost(metres: 100, isMain: false, medal: $0) }
        func further(_ width: Double, _ height: Double) -> [Double] {
            let frame = frame(100, ghosts: ghosts, width: width, height: height), ghost = frame.ghosts.last?.top ?? 0
            return Medal.allCases.map { medal in (frame.ghosts.first { $0.ghost.medal == medal }?.top ?? 0) - ghost }
        }
        #expect(further(208, 143) == [4, 6, 8])
        #expect(further(402, 318) == [4, 7.5, 11])
    }

    /// The bar of the figures cuts the river off, and whoever is behind needs room at the left.
    @Test func onTheWristABoatStandsRightOfTheMiddleAndClearOfTheBar() {
        // At rest, for each pull moves a boat on and back.
        var instant = RaceInstant(you: 0)
        instant.isStanding = true
        func frame(_ kit: JourneyKit, width: Double, height: Double) -> JourneyFrame { JourneyFrame(instant, kit: kit, width: width, height: height) }
        #expect(frame(.rowing, width: 208, height: 143).yourMiddle == 122 && frame(.cycling, width: 208, height: 143).yourMiddle == 122)
        #expect(frame(.running, width: 208, height: 143).yourMiddle == 104)
        #expect(frame(.rowing, width: 208, height: 143).yourTop == frame(.rowing, width: 402, height: 318).yourTop + 16)
        #expect(frame(.rowing, width: 402, height: 318).yourMiddle == 212 && frame(.cycling, width: 402, height: 318).yourMiddle == 201)
    }

    @Test func aRowsPaceIsForFiveHundredMetres() {
        #expect(PaceUnit.per500Metres.words(274) == "2:17 /500 m")
        #expect(PaceUnit.per500Metres.stepped(274, isFaster: true) == 272 && PaceUnit.per500Metres.stepped(150, isFaster: true) == 150)
        #expect(JourneyKit.kit(for: .rowing) == .rowing && abs(PaceUnit.per500Metres.metresPerSecond(300) - JourneyKit.rowing.usualSpeed) < 1e-9)
    }

    @Test func thePedalsGoByTheMachinesCadenceAndTheRoadByTheMetres() {
        var turns = TurnCount()
        for second in 0..<60 { turns.take(90, at: Date(timeIntervalSince1970: Double(second))) }
        #expect(near(turns.count(at: Date(timeIntervalSince1970: 60)), 90, 1e-6) && turns.perMinute(at: Date(timeIntervalSince1970: 61)) == 90)
        // Three seconds without a word, and they stop. A pause stops them at once.
        #expect(near(turns.count(at: Date(timeIntervalSince1970: 300)), 93, 1e-6) && turns.perMinute(at: Date(timeIntervalSince1970: 300)) == nil)
        for second in 60..<70 { turns.pause(at: Date(timeIntervalSince1970: Double(second))) }
        #expect(near(turns.count(at: Date(timeIntervalSince1970: 300)), 90, 1e-6))
        // What was last heard stays to be read until the pedals go round again.
        #expect(turns.held == 90 && turns.perMinute(at: Date(timeIntervalSince1970: 70)) == 0)
        turns.take(84, at: Date(timeIntervalSince1970: 71))
        #expect(turns.held == nil && turns.perMinute(at: Date(timeIntervalSince1970: 71)) == 84)

        func ride(_ metres: Double, turns: Double? = nil, standing: Bool = false) -> JourneyFrame {
            var instant = RaceInstant(you: metres)
            instant.isStanding = standing
            instant.ghosts = [.init(metres: metres - 54, isMain: true)]
            return JourneyFrame(instant, kit: .cycling, yourCycles: turns, width: 402, height: 318)
        }
        #expect(ride(60).you == .stride(0) && ride(63).you == .stride(4) && ride(60, turns: 0.5).you == .stride(4))
        #expect(ride(60, turns: 0.5).ground == ride(60).ground && ride(61).ground != ride(60).ground)
        // Boards `Ride` and `Run`, at 35.4 km/h and at 5:38: about twice as fast.
        #expect(near(ride(35.4 / 3.6).ground / frame(1_000 / 338).ground, 2, 0.1))
        // At rest nobody gets off, no feet kick up dust, and 54 m is as near as 13.5 on foot.
        #expect(ride(63, standing: true).you == .stride(4) && ride(63).dust.isEmpty)
        #expect(near(ride(60).ghosts.first?.middle, 201 + GhostScale.offset(gap: 13.5, width: 402)))
    }

    /// Boards `Ride`, `RideGhost`, `RideBehind` and `RideLevel`; and `PadRide`, whose road holds more.
    @Test func aBicycleOffTheRoadIsAMarkerAtItsSide() {
        func ride(_ gap: Double, width: Double = 402, height: Double = 318) -> JourneyFrame {
            var instant = RaceInstant(you: 11_000)
            instant.ghosts = [.init(metres: 11_000 - gap, isMain: true)]
            return JourneyFrame(instant, kit: .cycling, width: width, height: height)
        }
        for gap in [54.0, -40, 100] { #expect(ride(gap).ghosts.count == 1 && ride(gap).edges.isEmpty) }
        #expect(ride(-124).ghosts.isEmpty && ride(-124).edges.first?.side == .ahead)
        #expect(ride(184).ghosts.isEmpty && ride(184).edges.first?.side == .behind)
        #expect(ride(150, width: 1_194, height: 417).ghosts.count == 1 && ride(184, width: 1_194, height: 417).edges.count == 1)
    }

    /// Board `MedalPad`: gold 34 m in front stands beside the map in the corner, and further on it is a tab.
    @Test func onAnIPadYouStandLeftOfTheMiddleAndNobodyIsUnderTheMap() {
        func race(_ ahead: Double, width: Double = 1_210, covered: Double = 228) -> JourneyFrame {
            var instant = RaceInstant(you: 4_300)
            instant.ghosts = [.init(metres: 4_300 + ahead, isMain: false, medal: .gold)]
            return JourneyFrame(instant, kit: .running, width: width, height: 430, covered: covered)
        }
        #expect(near(race(34, width: 1_194).yourMiddle, 518, 1) && race(34, width: 834, covered: 0).yourMiddle == 417)
        #expect(race(34).ghosts.count == 1 && race(34).edges.isEmpty)
        // 17 of a coin, clear of 228 at the right.
        for ahead in 1...47 { #expect(race(Double(ahead)).ghosts.allSatisfy { $0.middle + 17 < 1_210 - 228 }) }
        #expect(race(45).ghosts.isEmpty && race(45).edges.first?.side == .ahead)
        // With no map there the road goes on to its end.
        #expect(race(45, covered: 0).ghosts.count == 1)
    }

    @Test func dustIsOnlyKickedUpByFeet() {
        #expect(frame(50, standing: true).dust.isEmpty && frame(0).dust.isEmpty)
        #expect(stride(from: 50, to: 52.2, by: 0.1).contains { !frame($0).dust.isEmpty })
        #expect(stride(from: 50, to: 52.2, by: 0.01).flatMap { frame($0).dust }.allSatisfy { $0.y >= 0 && $0.opacity > 0 })
    }
}

@Suite struct RoadGlideTests {
    @Test func theRoadRunsOnBetweenReadingsAndThenWaits() {
        var road = RoadGlide()
        road.read(metres: 100, at: 40, speed: 3)
        #expect(near(road.drawn(at: 41), 103) && near(road.drawn(at: 41.5), 104.5))
        #expect(near(road.drawn(at: 60), 109) && !road.isMoving(at: 60) && road.isMoving(at: 41))
    }

    @Test func itNeverGoesBackAndNeverJumpsShortOfALongSleep() {
        var road = RoadGlide(), last = 0.0
        // Readings that come early, late, short and long of the pace.
        for (index, metres) in [3.0, 5, 11, 11, 13, 20, 21, 24].enumerated() {
            road.read(metres: metres, at: Double(index), speed: 3)
            for part in 0..<30 {
                let now = road.drawn(at: Double(index) + Double(part) / 30)
                #expect(now >= last - 1e-9 && now - last < 1)
                last = now
            }
        }
        #expect(abs(road.drawn(at: 8) - 27) < 3)
        road.read(metres: 900, at: 200, speed: 3)
        #expect(road.drawn(at: 200) == 900)
    }
}

@Suite struct LevelStonesTests {
    private let ahead = [LevelAhead(skill: .endurance, level: 62, atMetres: 5_000), LevelAhead(skill: .calves, level: 50, atMetres: 2_300)]

    @Test func aLevelComesOnceAndNotAgainAfterTheAppWasClosed() throws {
        var stones = LevelStones(levels: [.endurance: 61, .calves: 49])
        #expect(stones.update(metres: 2_290, ahead: ahead, reached: [(.endurance, 61), (.calves, 49)]).isEmpty)
        #expect(stones.ahead.map(\.level) == [50, 62])
        #expect(stones.update(metres: 2_301, ahead: ahead, reached: [(.endurance, 61), (.calves, 50)])
            == [LevelPassed(skill: .calves, level: 50, atMetres: 2_301)])
        var back = try JSONDecoder().decode(LevelStones.self, from: JSONEncoder().encode(stones))
        #expect(back.update(metres: 2_310, ahead: ahead, reached: [(.endurance, 61), (.calves, 50)]).isEmpty)
        #expect(back.ahead.map(\.level) == [62] && back.passed.count == 1)
    }

    @Test func aLevelWhoseXPIsLostIsAheadAgain() {
        var stones = LevelStones(levels: [.endurance: 61, .calves: 49])
        #expect(stones.update(metres: 2_301, ahead: ahead, reached: [(.endurance, 61), (.calves, 50)]).count == 1)
        let slower = LevelAhead(skill: .calves, level: 50, atMetres: 2_360)
        #expect(stones.update(metres: 2_310, ahead: [slower], reached: [(.endurance, 61), (.calves, 49)]).isEmpty)
        #expect(stones.passed.isEmpty && stones.ahead == [slower])
        #expect(stones.update(metres: 2_362, ahead: [], reached: [(.endurance, 61), (.calves, 50)]).map(\.atMetres) == [2_362])
    }

    @Test func twoLevelsOfOneSkillAreOneMilestone() {
        var stones = LevelStones(levels: [.endurance: 61, .calves: 49])
        #expect(stones.update(metres: 9, ahead: [], reached: [(.endurance, 63), (.calves, 50)]).map(\.level) == [63, 50])
    }

    @Test func theStripKeepsItsEndUntilItIsReached() {
        var stones = LevelStones(levels: [.endurance: 61, .calves: 49])
        _ = stones.update(metres: 100, ahead: ahead, reached: [])
        #expect(stones.end == 2_300)
        _ = stones.update(metres: 900, ahead: [LevelAhead(skill: .calves, level: 50, atMetres: 2_420)], reached: [])
        #expect(stones.end == 2_300)
        _ = stones.update(metres: 2_420, ahead: [ahead[0]], reached: [(.calves, 50)])
        #expect(stones.end == 5_000)
        let open = RunStrip(you: 2_500, ghosts: [.init(metres: 9_000, isMain: true)], plannedMetres: nil, stones: stones)
        #expect(open.end == 5_000 && open.you == 0.5 && open.ghost == 1 && !open.hasFlag)
        #expect(open.levels.map(\.isPassed) == [true, false] && open.kilometres == [0.2, 0.4, 0.6, 0.8])
    }

    @Test func aRidesStripIsMarkedEveryFiveKilometres() {
        let stones = LevelStones(levels: [:], stretch: 5_000)
        #expect(stones.end == 5_000)
        #expect(RunStrip(you: 13_900, ghosts: [], plannedMetres: 20_000, stones: stones, every: JourneyKit.cycling.splitMetres).kilometres == [0.25, 0.5, 0.75])
        var splits = RunSplits(splitMetres: 5_000)
        for minute in 1...40 { splits.add(metres: Double(minute) * 500, activeSeconds: Double(minute) * 60) }
        #expect(splits.done.map(\.kilometre) == [5, 10, 15, 20] && splits.done.allSatisfy { abs($0.seconds - 600) < 0.001 })
    }

    /// A stone is never behind you before its level has come.
    @Test func aLevelThatIsLateWaitsBesideYou() {
        var stones = LevelStones(levels: [.endurance: 61])
        _ = stones.update(metres: 5_040, ahead: ahead, reached: [(.endurance, 61)])
        #expect(stones.ahead.allSatisfy { $0.atMetres >= 5_040 })
    }
}

/// A whole run, told a reading a second.
@Suite struct RaceStateTests {
    @Test("Until the first fix you stand still, and then the road runs up to you")
    func looking() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: start, distanceSource: .gps)
        body.race = RaceState(activity: .running, plannedMetres: nil, ghost: .pace(360, kit: .running))
        for second in 1...5 { body.reachRace(at: start + Double(second), isLooking: true) }
        #expect(body.race?.instant(atRaceSeconds: 5).you == 0 && body.race?.instant(atRaceSeconds: 5).isStanding == true)
        body.reach(15, at: start + 5)
        body.reachRace(at: start + 5)
        let first = body.race?.instant(atRaceSeconds: 5.1).you ?? 99, settled = body.race?.instant(atRaceSeconds: 6).you ?? 0
        #expect(first < 3 && settled >= 15 && body.race?.gap(at: 5) != nil)
    }

    private let last = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 2_000, distanceMetres: 6_000, headStartMetres: 9)

    /// `speed` is by the second, for as many as there are.
    private func run(_ race: inout RaceState, from: Int, metres: Double, speeds: [Double]) -> Double {
        var metres = metres
        for (index, speed) in speeds.enumerated() {
            metres += speed
            race.read(metres: metres, raceSeconds: Double(from + index + 1), activeSeconds: Double(from + index + 1), speed: speed)
        }
        return metres
    }

    @Test func theRoadTheStripAndTheFiguresAgree() {
        var race = RaceState(activity: .running, plannedMetres: 6_000, ghost: last)
        let you = run(&race, from: 0, metres: 0, speeds: Array(repeating: 2.9, count: 200))
        let instant = race.instant(atRaceSeconds: 200)
        #expect(near(instant.you, you) && near(instant.gap, -20) && near(instant.ghost, 600) && instant.name == "Last time")
        #expect(near(race.strip(instant, flagMetres: 6_000).ghost, 0.1) && race.strip(instant, flagMetres: 6_000).hasFlag)
        #expect(instant.inFrontFor == nil && !instant.isStanding)
    }

    @Test func youGoPastWhereTheGhostStandsBesideYou() {
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: last)
        var you = run(&race, from: 0, metres: 0, speeds: Array(repeating: 2.5, count: 60)), told: [Double] = []
        for second in 61...200 {
            you = run(&race, from: second - 1, metres: you, speeds: [3.5])
            let instant = race.instant(atRaceSeconds: Double(second))
            if instant.inFrontFor == 0 {
                told.append(instant.gap)
                #expect(near(instant.ghost, instant.you, 0.6))
            }
        }
        #expect(told.count == 1 && told[0] >= 0 && told[0] < 0.6)
    }

    /// The wrist measures every five seconds. In between you have not stopped.
    @Test func readingsFarApartAreJudgedWhereTheyWereTaken() {
        func passes(isSteady: Bool = false, _ gap: (Int) -> Double) -> (count: Int, least: Double, most: Double) {
            var race = RaceState(activity: .running, plannedMetres: nil, ghost: last), count = 0, passedAt: Double?, gaps: [Double] = []
            var told = 0.0
            for second in 1...200 {
                if second % 5 == 0 { told = Double(second) }
                race.read(metres: max(0, 3 * told + gap(Int(told))), raceSeconds: Double(second), activeSeconds: Double(second), speed: 3, measuredAt: told)
                if let passed = race.passedAt, passed != passedAt { (passedAt, count) = (passed, count + 1) }
                if second > 20 {
                    let instant = race.instant(atRaceSeconds: Double(second))
                    gaps.append(instant.gap)
                    if isSteady { #expect(near(instant.ghost.map { instant.you - $0 }, instant.gap, 0.6), "the picture and the figure at \(second)") }
                }
            }
            return (count, gaps.min() ?? 0, gaps.max() ?? 0)
        }
        let behind = passes(isSteady: true) { _ in -8 }
        #expect(behind.count == 0 && near(behind.least, -8, 0.6) && near(behind.most, -8, 0.6))
        #expect(passes { $0 < 100 ? -8 : 4 }.count == 1)
        #expect(passes { $0 < 100 ? -8 : $0 % 10 == 0 ? 2 : -2 }.count == 1)
        // Ten seconds with nothing new: you may be standing still.
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: last)
        for second in 1...30 { race.read(metres: Double(min(second, 20)) * 3, raceSeconds: Double(second), activeSeconds: Double(second), speed: 3, measuredAt: Double(min(second, 20))) }
        #expect(near(race.instant(atRaceSeconds: 30).gap, -30))
    }

    /// Being passed is told as well as going past, and no more often than every twenty seconds.
    @Test func eachTurnIsToldAndNotTooOften() {
        func turns(_ gap: (Int) -> Double) -> [(second: Int, turn: GhostTurn)] {
            var race = RaceState(activity: .running, plannedMetres: nil, ghost: last), told: [(second: Int, turn: GhostTurn)] = []
            for second in 1...200 {
                let before = race
                race.read(metres: max(0, 3 * Double(second) + gap(second)), raceSeconds: Double(second), activeSeconds: Double(second), speed: 3)
                if let turn = race.turn(since: before) { told.append((second, turn)) }
            }
            return told
        }
        let once = turns { $0 < 50 ? -8 : $0 < 120 ? 6 : -6 }
        #expect(once.map(\.turn) == [.youPassed, .itPassed] && once.first?.second == 50)
        // Neck and neck, four seconds each.
        let close = turns { $0 < 20 ? -8 : ($0 / 4) % 2 == 0 ? 5 : -5 }
        #expect(close.count > 3 && zip(close, close.dropFirst()).allSatisfy { $1.second - $0.second >= 20 && $1.turn != $0.turn })
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: last)
        for second in 1...60 { race.read(metres: 3 * Double(second) + (second < 50 ? 8 : -8), raceSeconds: Double(second), activeSeconds: Double(second), speed: 3) }
        let fell = race.wasPassedAt ?? 0
        #expect(race.instant(atRaceSeconds: fell + 0.5).behindFor == 0.5 && race.instant(atRaceSeconds: fell + 2).behindFor == nil)
    }

    @Test func whileYouStandTheGhostRunsOn() {
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: last)
        let you = run(&race, from: 0, metres: 0, speeds: Array(repeating: 3, count: 100))
        race.pause(atRaceSeconds: 100)
        let later = race.instant(atRaceSeconds: 110)
        #expect(later.you == you && later.isStanding && near(later.gap, -30) && later.ghosts.first?.isStanding == false)
        race.step(isFaster: true, present: nil, atRaceSeconds: 110)
        // It slides back to you, and does not jump.
        #expect(near(race.instant(atRaceSeconds: 110).ghost, 330) && near(race.instant(atRaceSeconds: 110.45).ghost, 309))
        let between = race.instant(atRaceSeconds: 110.1).ghost ?? 0
        #expect(between > 309 && between < 330)
        #expect(race.instant(atRaceSeconds: 140).gap == -9 && race.instant(atRaceSeconds: 140).ghosts.first?.isStanding == true)
        race.resume(atRaceSeconds: 140)
        // 5:30 a kilometre, by a runner at 4 m a second.
        _ = run(&race, from: 140, metres: you, speeds: Array(repeating: 4, count: 5))
        let ghostMetres = 5.0 * 1_000 / 330
        #expect(near(race.instant(atRaceSeconds: 145).gap, 20 - 9 - ghostMetres))
    }

    @Test func withNoDistanceTheRoadMovesAndNobodyIsRaced() {
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: .pace(330, kit: .running))
        for second in 1...60 { race.read(metres: nil, raceSeconds: Double(second), activeSeconds: Double(second), speed: 0) }
        let blind = race.instant(atRaceSeconds: 60)
        #expect(near(blind.you, 60_000 / 330) && blind.ghosts.isEmpty && blind.name == nil && !blind.isStanding)
        // The sky answers after a minute: the real distance, and somebody to race.
        race.read(metres: 170, raceSeconds: 61, activeSeconds: 61, speed: 3)
        let found = race.instant(atRaceSeconds: 61)
        #expect(found.you == 170 && near(found.gap, 170 - 61_000 / 330) && found.ghosts.count == 1)
    }

    @Test func twoLevelsAtOnceGoUpOneAfterTheOther() {
        var race = RaceState(activity: .running, plannedMetres: nil, ghost: nil, levels: [.endurance: 61, .calves: 49])
        race.read(metres: 100, raceSeconds: 40, activeSeconds: 40, speed: 3, reached: [(.endurance, 62), (.calves, 50)])
        #expect(race.instant(atRaceSeconds: 41).bursts.count == 1)
        #expect(near(race.instant(atRaceSeconds: 43).bursts.first?.seconds, 0.65) && race.instant(atRaceSeconds: 45).bursts.isEmpty)
        #expect(race.instant(atRaceSeconds: 41).stones.map(\.level) == [62, 50])
    }
}
