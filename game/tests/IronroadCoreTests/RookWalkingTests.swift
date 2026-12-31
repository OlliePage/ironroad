import Foundation
import Testing

@testable import IronroadCore

@Suite("Rook on a walk")
struct RookWalkingTests {
    private let start = Date(timeIntervalSince1970: 1_798_394_400)

    private func walk(_ source: ActivityDistanceSource) throws -> RunBody {
        let id = try #require(UUID(uuidString: "8915964E-EE19-4474-AB59-44DD11223300"))
        var body = RunBody(runID: id, activity: .walking, isIndoor: source == .steps, plannedMetres: 5_000,
                           startedAt: start, distanceSource: source)
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 3_600, distanceMetres: 5_000,
                          headStartMetres: 0, runID: "earlier-walk")
        body.race = RaceState(activity: .walking, plannedMetres: 5_000, ghost: ghost)
        return body
    }

    private func reach(_ body: inout RunBody, _ metres: Double, _ seconds: Double) {
        body.reach(metres, at: start + seconds)
        body.reachRace(at: start + seconds)
    }

    @Test("A twelve-minute kilometre brings Rook alongside on Watch. Beating the earlier walk still counts when Rook wins")
    func watchWalk() throws {
        var body = try walk(.watch)
        reach(&body, 2_500, 1_800)
        let halfway = try #require(body.race?.instant(atRaceSeconds: 1_800))
        let rival = try #require(halfway.rival)
        #expect((1.458...1.459).contains(rival.metresPerSecond))
        #expect(halfway.ghosts.count == 1 && halfway.name == "Last time")

        reach(&body, 5_000, 3_550)
        let finish = start + 3_550
        let result = try #require(body.rivalResult(at: finish))
        #expect(!result.youWon)
        #expect(body.raceWinner(at: finish) == .you)
    }

    @Test("A treadmill distance estimated from steps cannot start or settle an encounter")
    func stepEstimate() throws {
        var body = try walk(.steps)
        reach(&body, 2_500, 1_800)
        #expect(body.race?.instant(atRaceSeconds: 1_800).rival == nil)
        reach(&body, 5_000, 3_550)
        #expect(body.rivalResult(at: start + 3_550) == nil)
    }
}
