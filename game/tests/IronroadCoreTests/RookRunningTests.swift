import Foundation
import Testing

@testable import IronroadCore

@Suite("Rook on a run")
struct RookRunningTests {
    @Test("GPS fixes straddle both lines. You beat your last 5 km but Rook gets there first")
    func betweenFixes() throws {
        let start = Date(timeIntervalSince1970: 1_798_394_400)
        let id = try #require(UUID(uuidString: "B5387F8A-7583-417B-A7C3-7F4E69630000"))
        let last = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 1_500, distanceMetres: 5_000,
                         headStartMetres: 0, runID: "previous-run")
        var run = RunBody(runID: id, activity: .running, isIndoor: false, plannedMetres: 5_000, startedAt: start, distanceSource: .gps)
        run.race = RaceState(activity: .running, plannedMetres: 5_000, ghost: last)

        func fix(_ metres: Double, at seconds: Double) {
            run.reach(metres, at: start + seconds)
            run.reachRace(at: start + seconds)
        }

        fix(2_490, at: 747)
        #expect(run.race?.instant(atRaceSeconds: 747).rival == nil)
        fix(2_510, at: 753)
        let rival = try #require(run.race?.instant(atRaceSeconds: 753).rival)
        #expect(abs(rival.joinedFor - 3) < 0.001)

        fix(4_990, at: 1_487)
        #expect(run.rivalResult(at: start + 1_487) == nil)
        fix(5_010, at: 1_493)
        let end = start + 1_493
        let result = try #require(run.rivalResult(at: end))
        #expect(abs(result.yourSeconds - 1_490) < 0.001)
        #expect(!result.youWon)
        #expect(run.raceWinner(at: end) == .you)
    }
}
