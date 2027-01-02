import Foundation
import Testing

@testable import IronroadCore

@Suite("A road race with Rook")
struct RoadRookTests {
    private let start = Date(timeIntervalSince1970: 1_798_394_400)

    @Test("A paired treadmill or bike keeps the draw through a reload. A later reading cannot overturn a win",
          arguments: [ActivityType.running, .walking, .cycling])
    func paired(_ activity: ActivityType) throws {
        let id = try #require(UUID(uuidString: "33E4F259-ED82-443F-B5AA-1F3B4AD49A00"))
        var body = RunBody(runID: id, activity: activity, isIndoor: true, plannedMetres: 1_000,
                           startedAt: start, distanceSource: .machine)
        let kind = try #require(body.kind.machine)
        let seconds: Double = activity == .cycling ? 120 : activity == .walking ? 720 : 300
        let ghost = Ghost(kind: .best, name: "Best", raceSeconds: seconds, distanceMetres: 1_000, headStartMetres: 0, runID: "best")
        body.machine = SavedMachine(id: id, odometer: MachineOdometer(kind: kind))
        body.race = RaceState(activity: activity, plannedMetres: 1_000, ghost: ghost)
        let half = seconds / 2
        body.reach(500, at: start + half)
        body.reachRace(at: start + half)
        let meeting = try #require(body.race?.instant(atRaceSeconds: half).rival)
        let lines = try #require(RoadRook.forFigure(JourneyKit.kit(for: activity).figure))
        #expect(lines.speech(meeting, onWrist: true) != nil)
        body = try JSONDecoder().decode(RunBody.self, from: JSONEncoder().encode(body))
        let quiet = try #require(body.race?.instant(atRaceSeconds: half + 5).rival)
        #expect(lines.speech(quiet) == nil)
        let finish = start + seconds * 0.93
        body.reach(1_000, at: finish)
        body.reachRace(at: finish)
        let result = try #require(body.rivalResult(at: finish))
        #expect(result.youWon)
        #expect(result.roadFinish.hasPrefix("You beat Rook"))
        body.reach(1_100, at: finish + 120)
        #expect(body.rivalResult(at: finish + 120) == result)
        body.typedMetres = 1_100
        #expect(body.rivalResult(at: finish + 120) == nil)
    }

    @Test("The two labels describe opposite leads, including a dead heat by the displayed metre")
    func directions() {
        #expect(RoadRook.gap(-2.2) == "2 m ahead")
        #expect(RoadRook.gap(0.4) == "level")
        #expect(RoadRook.gap(1.6) == "2 m behind")
    }
}

extension RoadRookTests {
    @Test("The swim target uses elapsed time and the corrected distance, without creating a race")
    func swimTarget() throws {
        let id = try #require(UUID(uuidString: "33E4F259-ED82-443F-B5AA-1F3B4AD49A00"))
        var body = RunBody(runID: id, activity: .swimming, isIndoor: true, plannedMetres: 1_200,
                           startedAt: start, distanceSource: .typed)
        func previous(indoor: Bool = true, distance: Double = 1_200) -> RunHistoryItem {
            RunHistoryItem(id: "past", recordID: nil, title: "Pool swim", startedAt: start - 86_400,
                           activeSeconds: 1_730, raceSeconds: 1_740, distanceMetres: distance,
                           hasTrack: false, source: "ironroad", isIndoor: indoor)
        }
        body.typedMetres = 1_200
        #expect(SwimChallenge(body, previous: previous()) == nil)
        body.clock.pause(at: start + 1_640)
        body.finishPressedAt = start + 1_656
        let result = try #require(SwimChallenge(body, previous: previous()))
        #expect(result.elapsed == 1_656 && result.target == 1_657)
        #expect(result.comparison == "1 s under target")
        #expect(SwimChallenge(body, previous: previous(indoor: false)) == nil)
        #expect(SwimChallenge(body, previous: previous(distance: 900)) == nil)
        body.typedMetres = 1_100
        let revised = try #require(SwimChallenge(body, previous: previous()))
        #expect(revised.target == 1_519)
        #expect(body.race == nil && body.rivalResult(at: start + 1_656) == nil)
        body.typedMetres = nil
        #expect(SwimChallenge(body, previous: previous()) == nil)
    }
}

@Suite("Rook on a phone road and a wide road")
struct RookRoadLayoutTests {
    @Test("Three bicycles fit in race order on either side of a pass", arguments: [320.0, 375, 402, 440])
    func bikes(width: Double) throws {
        var instant = RaceInstant(you: 1_000)
        for (rook, ghost) in [(17.0, -73.0), (-17, 73), (5, 10), (10, 5), (-10, -5), (-5, -10)] {
            instant.rival = RowRivalInstant(metres: 1_000 + rook, gap: -rook, metresPerSecond: 8, joinedFor: 3)
            instant.ghosts = [JourneyGhost(metres: 1_000 + ghost, isMain: true)]
            let frame = JourneyFrame(instant, kit: .cycling, width: width, height: 318)
            let lanes = try #require(PhoneBikeLanes(frame, instant: instant, figure: .bicycle))
            let earlier = try #require(lanes.ghost)
            let ordered = [(0.0, lanes.player), (rook, lanes.rook), (ghost, earlier)].sorted { $0.0 < $1.0 }
            let bike = JourneyKit.Figure.bicycle.size.width * PhoneBikeLanes.scale(width: width, pixels: frame.scale)
            let inset = min(ordered[0].1, width - ordered[2].1) - bike / 2
            #expect(inset >= 8 - 1e-9)
            #expect(ordered[1].1 - ordered[0].1 >= bike + 6)
            #expect(ordered[2].1 - ordered[1].1 >= bike + 6)
        }
    }

    @Test("Only enabled medal efforts over the planned distance appear beside the live race")
    func efforts() throws {
        let start = Date(timeIntervalSince1970: 1_798_394_400)
        let id = try #require(UUID(uuidString: "33E4F259-ED82-443F-B5AA-1F3B4AD49A00"))
        var body = RunBody(runID: id, activity: .running, isIndoor: false, plannedMetres: 1_000,
                           startedAt: start, distanceSource: .gps)
        func effort(_ key: String, _ seconds: Double, _ distance: Double) -> Ghost {
            Ghost(kind: .past(id: key), name: key, raceSeconds: seconds, distanceMetres: distance,
                  headStartMetres: 0, runID: key)
        }
        let last = effort("last", 300, 1_000)
        let gold = MedalGhost(medal: .gold, ghost: effort("best", 270, 1_000))
        let other = MedalGhost(medal: .silver, ghost: effort("short", 280, 980))
        let bronze = MedalGhost(medal: .bronze, ghost: last)
        body.race = RaceState(activity: .running, plannedMetres: 1_000, ghost: last, medals: [gold, other, bronze])
        let before = try #require(body.race)
        #expect(RoadMedalTime.rows(before, at: 0).isEmpty)
        body.reach(500, at: start + 150)
        body.reachRace(at: start + 150)
        var race = try #require(body.race)
        let rows = RoadMedalTime.rows(race, at: 150)
        #expect(rows.map(\.id) == [.gold, .bronze])
        #expect(rows.map(\.seconds) == [270, 300])
        #expect(rows.first?.gap.rounded() == -56)
        #expect(rows.map(\.isMain) == [false, true])
        // Two medals can have exactly the same gap. Only the listed effort loses its tab.
        var instant = RaceInstant(you: 100)
        instant.ghosts = [JourneyGhost(metres: 600, isMain: false, medal: .gold),
                          JourneyGhost(metres: 600, isMain: false, medal: .silver),
                          JourneyGhost(metres: 700, isMain: true, medal: .bronze)]
        let road = JourneyFrame(instant, kit: .running, width: 1_210, height: 430, listedMedals: Set(rows.map(\.id)))
        #expect(road.edges.count == 2)
        #expect(road.edges.contains { $0.ghost.isMain })
        #expect(road.edges.contains { $0.ghost.medal == .silver && $0.row == 0 })
        let plain = JourneyFrame(instant, kit: .running, width: 1_210, height: 430)
        #expect(plain.edges.count == 3)
        race.race(medals: [])
        #expect(RoadMedalTime.rows(race, at: 150).isEmpty)
    }
}

extension RoadRookTests {
    @Test("Only an active profile with visits left can confirm this week's invitation")
    func reservedVisit() {
        func profile(_ state: RivalSettings.State, count: Int = 0, revision: Int = 4, week: Date? = nil) -> RivalProfile {
            RivalProfile(settings: .init(revision: revision, state: state, name: "Cato", weeklyLimit: 1),
                         weekStart: week ?? start, trainingDays: [], meetingsThisWeek: count)
        }
        let open = profile(.active), filled = profile(.active, count: 1)
        #expect(open.confirmsCardioVisit(filled))
        #expect(!filled.canMeetForCardio)
        #expect(!open.confirmsCardioVisit(open))
        #expect(!open.confirmsCardioVisit(profile(.active, count: 1, revision: 5)))
        #expect(!open.confirmsCardioVisit(profile(.active, count: 1, week: start + 604_800)))
        for state in [RivalSettings.State.deferred, .paused, .unintroduced] {
            #expect(!profile(state).canMeetForCardio)
            #expect(!open.confirmsCardioVisit(profile(state, count: 1)))
        }
    }

    @Test("An invited rival crosses halfway once and retains the player's chosen name on the wrist")
    func namedRide() throws {
        let id = try #require(UUID(uuidString: "89025ED8-B5ED-4EF6-9277-FCE10EC1A800"))
        let ghost = Ghost(kind: .best, name: "Best", raceSeconds: 2_000, distanceMetres: 20_000, headStartMetres: 0, runID: "best")
        var ride = RunBody(runID: id, activity: .cycling, isIndoor: false, plannedMetres: 20_000, startedAt: start, distanceSource: .gps)
        ride.requiresRivalMeeting = true
        ride.race = RaceState(activity: .cycling, plannedMetres: 20_000, ghost: ghost)
        #expect(!ride.canInviteRaceRival)
        func fix(_ body: inout RunBody, _ metres: Double) {
            let now = start + metres / 10
            body.reach(metres, at: now)
            body.reachRace(at: now)
        }
        fix(&ride, 100)
        #expect(ride.canInviteRaceRival)
        var quiet = ride
        quiet.race?.meetRival(.init(state: .paused), id: id)
        fix(&quiet, 10_000)
        #expect(quiet.race?.instant(atRaceSeconds: 1_000).rival == nil)
        #expect(!quiet.canInviteRaceRival)

        let levels = FriendLevels(levelsBySkill: [.forearms: 15, .quads: 86, .chest: 42])
        var season = RivalCareer(seed: 5, daysPerWeek: 2, weeklyXP: 0, levels: levels.skills, difficulty: .hardcore).season
        season.equipped = ["leather_hood", "ironbound_barbell", "wayfarer_shield", "unknown"]
        let expected = OwnBody(levels: [.forearms: 15, .quads: 86, .chest: 42], worn: [.head: "leather_hood", .weapon: "ironbound_barbell"])
        quiet.race?.meetRival(.init(state: .paused), id: id, season: season)
        #expect(quiet.race?.rivalBody == nil)
        ride.race?.meetRival(.init(state: .active, name: "Cato", difficulty: .hardcore), id: id, season: season)
        #expect(!ride.canInviteRaceRival)
        fix(&ride, 9_900)
        #expect(ride.race?.instant(atRaceSeconds: 990).rival == nil)
        ride = try JSONDecoder().decode(RunBody.self, from: JSONEncoder().encode(ride))
        season.equipped = []
        ride.race?.meetRival(.init(state: .active, name: "Other"), id: id, season: season)
        #expect(ride.race?.rivalBody == expected)
        fix(&ride, 10_000)
        let joined = try #require(ride.race?.instant(atRaceSeconds: 1_000).rival)
        #expect(joined.joinedFor == 0 && joined.metres == 10_000)
        let now = start + 1_000
        let message = BesideState(ride, race: .init(ride, at: now)).numbered(2).of("owner")
        let data = try #require(message.data)
        #expect(data.count < BesideState.mostBytes)
        var road = BesideRoad()
        road.take(BesideState(data), at: now)
        #expect(road.instant(at: now)?.rivalName == "Cato")
        #expect(road.instant(at: now)?.rivalBody == expected)
        fix(&ride, 20_000)
        ride.finish(at: start + 2_000)
        let finish = BesideState(ride)
        #expect(finish.rivalName == "Cato" && finish.over.rivalName == nil)
        #expect(finish.rivalBody == expected && finish.over.rivalBody == nil)
        let result = try #require(finish.rivalResult)
        #expect(result.roadFinish(name: "Cato").hasPrefix("Cato won"))
    }
}
