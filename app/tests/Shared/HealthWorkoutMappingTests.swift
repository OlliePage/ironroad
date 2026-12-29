import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

/// The iPhone and the Watch read a Health workout through one mapping. This
/// file is compiled into both apps' tests against the same written-out bytes,
/// so the two can never send different figures for one outing.
@Suite("Health workout mapping")
struct HealthWorkoutMappingTests {
    /// 6 October 2026, 07:15:00.250 UTC.
    private static let start = Date(timeIntervalSince1970: 1_791_270_900.25)

    /// Forty minutes from start to end with two and a half paused.
    private static func standIn(_ type: HKWorkoutActivityType, metres: Double?, isIndoor: Bool? = nil) -> HKWorkout {
        HKWorkout(
            activityType: type, start: start, end: start.addingTimeInterval(2_400), duration: 2_250,
            totalEnergyBurned: nil, totalDistance: metres.map { HKQuantity(unit: .meter(), doubleValue: $0) },
            metadata: isIndoor.map { [HKMetadataKeyIndoorWorkout: $0] })
    }

    private static func body(_ workout: HKWorkout) throws -> String? {
        let recorded = try #require(HealthWorkoutMapping.workout(from: workout))
        guard case .submit(let submission, _) = try HealthActivityAdapter.outcome(
            for: recorded, maximumHeartRate: nil, restingHeartRate: nil, version: .v9,
            now: recorded.end.addingTimeInterval(60)) else { return nil }
        return String(decoding: try APIJSONCoding.encode(submission), as: UTF8.self)
    }

    @Test("One run gives exactly these bytes")
    func aRunGivesTheseBytes() throws {
        let workout = Self.standIn(.running, metres: 7_250.5)
        let id = workout.uuid.uuidString.lowercased()
        #expect(try Self.body(workout) == #"{"activeSeconds":2250,"activity":"running","averageWatts":null,"distanceMetres":7250.5,"endedAt":"2026-10-06T07:55:00.250Z","formulaVersion":9,"heartRateBaseXP":null,"method":"performanceDistance","sourceRevision":1,"startedAt":"2026-10-06T07:15:00.250Z","submissionID":"health-"#
            + id + #"","workoutUUID":""# + id + #""}"#)
    }

    @Test("An outdoor ride keeps its distance, and one marked indoor does not")
    func onlyAnIndoorRideLosesItsDistance() throws {
        let outdoor = try #require(HealthWorkoutMapping.workout(from: Self.standIn(.cycling, metres: 15_300, isIndoor: false)))
        #expect(outdoor.scoredDistanceMetres == 15_300)
        let indoor = try #require(HealthWorkoutMapping.workout(from: Self.standIn(.cycling, metres: 15_300, isIndoor: true)))
        #expect(indoor.isIndoor)
        #expect(indoor.distanceMetres == 15_300)
        #expect(indoor.scoredDistanceMetres == nil)
    }

    @Test("A workout carries its paused time and nothing Ironroad has not read")
    func aMappedWorkoutCarriesNoReadings() throws {
        let recorded = try #require(HealthWorkoutMapping.workout(from: Self.standIn(.hiking, metres: 4_000)))
        #expect(recorded.activity == .hiking && recorded.activityType == .hiking)
        #expect(recorded.activeSeconds == 2_250)
        #expect(recorded.duration == 2_400)
        #expect(recorded.activeEnergyKilocalories == nil && recorded.averageWatts == nil)
        #expect(CardioWorkoutScoring.segments(for: recorded).isEmpty)
    }

    @Test("Lifting is not an outing unless it is asked for")
    func liftingIsLeftOut() {
        let lifting = Self.standIn(.traditionalStrengthTraining, metres: nil)
        #expect(HealthWorkoutMapping.workout(from: lifting) == nil)
        #expect(HealthWorkoutMapping.workout(from: lifting, includingUnscoredActivities: true)?.activity == .other)
    }

    @Test("What Ironroad saved to Health itself is never paid or asked about, and every other app's workout still is",
          arguments: [HKWorkoutActivityType.running, .walking, .traditionalStrengthTraining])
    func ironroadsOwnIsLeftOut(_ type: HKWorkoutActivityType) {
        let workout = Self.standIn(type, metres: nil)
        for own in ["uk.co.ollie.ironroad", "uk.co.ollie.ironroad.watch"] {
            #expect(HealthWorkoutMapping.workout(from: workout, sourceBundle: own) == nil)
            #expect(HealthWorkoutMapping.workout(from: workout, includingUnscoredActivities: true, sourceBundle: own) != nil)
        }
        for other in ["com.apple.health.7C1F", "uk.co.ollie.ironroadside"] {
            #expect((HealthWorkoutMapping.workout(from: workout, sourceBundle: other) == nil) == (type == .traditionalStrengthTraining))
        }
    }
}
