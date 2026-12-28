import Foundation
import Testing
@testable import IronroadCore

@Suite struct SetRoadTests {
    @Test func onlyWhatCanBeDrawnHasARoad() {
        #expect(SetRoad(activity: .running)?.kit == .running)
        for activity in [ActivityType.walking, .hiking] { #expect(SetRoad(activity: activity)?.kit == .walking) }
        #expect(SetRoad(activity: .rowing)?.kit == .rowing)
        // A runner beside "Stationary Bike" would be wrong, and a lift has no activity at all.
        for activity in [ActivityType.cycling, .swimming, .elliptical, .stairClimbing, nil] { #expect(SetRoad(activity: activity) == nil) }
    }

    @Test func theRoadPassesAtLastTimesPaceWhenThereIsOne() {
        func speed(_ metres: Double?, _ seconds: Double?) -> Double? {
            SetRoad(activity: .running, last: LoggedSet(kind: "normal", durationSeconds: seconds, distanceMetres: metres))?.speed
        }
        #expect(speed(1_000, 300) == 1_000.0 / 300)
        // Nobody runs a kilometre in a minute, and a time with no distance has no pace.
        let usual = JourneyKit.running.usualSpeed
        #expect(speed(1_000, 60) == usual && speed(nil, 300) == usual && speed(0, 300) == usual && speed(1_000, nil) == usual)
    }

    @Test func theRunnerMovesByTheClockAndRacesNobody() {
        let road = SetRoad(activity: .walking)!
        #expect(abs(road.instant(seconds: 642).you - 1_000) < 1e-9)
        // The phone's clock can be put back.
        #expect(road.instant(seconds: -5).you == 0)
        #expect(road.instant(seconds: 60).ghosts.isEmpty && !road.instant(seconds: 60).isStanding)
    }
}
