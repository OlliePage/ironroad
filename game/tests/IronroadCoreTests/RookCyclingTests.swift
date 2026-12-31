import Foundation
import Testing

@testable import IronroadCore

@Suite("Rook on a measured ride")
struct RookCyclingTests {
    private let start = Date(timeIntervalSince1970: 1_798_394_400)

    private func ride(previousSeconds: Double = 2_000, source: ActivityDistanceSource = .gps) throws -> RunBody {
        let id = try #require(UUID(uuidString: "89025ED8-B5ED-4EF6-9277-FCE10EC1A800"))
        var body = RunBody(runID: id, activity: .cycling, isIndoor: false, plannedMetres: 20_000,
                           startedAt: start, distanceSource: source)
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: previousSeconds, distanceMetres: 20_000,
                          headStartMetres: 0, runID: "previous-ride")
        body.race = RaceState(activity: .cycling, plannedMetres: 20_000, ghost: ghost)
        return body
    }

    private func reach(_ ride: inout RunBody, metres: Double, seconds: Double) {
        ride.reach(metres, at: start + seconds)
        ride.reachRace(at: start + seconds)
    }

    @Test("At 36 km/h the rider can beat the ghost and lose to Rook, with both gaps on the Watch")
    func fastRide() throws {
        var body = try ride()
        reach(&body, metres: 10_000, seconds: 1_000)
        reach(&body, metres: 10_610, seconds: 1_060)
        let now = start + 1_060
        let rival = try #require(body.race?.instant(atRaceSeconds: 1_060).rival)
        #expect(rival.metresPerSecond == 10.5)
        let message = BesideState(body, race: .init(body, at: now)).numbered(1)
        let data = try #require(message.data)
        var road = BesideRoad()
        road.take(BesideState(data), at: now)
        let wrist = try #require(road.instant(at: now))
        #expect(wrist.gap == 10)
        #expect(wrist.rival?.gap == -20)

        reach(&body, metres: 20_000, seconds: 1_980)
        let finish = start + 1_980
        let result = try #require(body.rivalResult(at: finish))
        #expect(!result.youWon)
        #expect(body.raceWinner(at: finish) == .you)
    }

    @Test("A 72 km/h ghost or a typed distance leaves the rider alone with their ghost")
    func ineligibleRide() throws {
        for var body in try [ride(previousSeconds: 1_000), ride(source: .typed)] {
            reach(&body, metres: 10_000, seconds: 1_000)
            #expect(body.race?.instant(atRaceSeconds: 1_000).rival == nil)
            reach(&body, metres: 20_000, seconds: 2_000)
            #expect(body.rivalResult(at: start + 2_000) == nil)
        }
    }
}
