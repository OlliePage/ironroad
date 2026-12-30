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
