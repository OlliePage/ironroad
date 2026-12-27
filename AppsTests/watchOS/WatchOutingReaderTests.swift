import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch outings: reading Health")
struct WatchOutingReaderTests {
    @Test("It reads workouts and cycling power, and nothing else")
    func whatItReads() {
        #expect(HealthKitOutingReader.readTypes == [HKObjectType.workoutType(), HKQuantityType(.cyclingPower)])
    }

    @Test("A closed Health database means a locked Watch; anything else is a failure")
    func errors() {
        #expect(HealthKitOutingReader.readError(HKError(.errorDatabaseInaccessible)) == .locked)
        #expect(HealthKitOutingReader.readError(HKError(.errorAuthorizationNotDetermined)) == .failed)
        #expect(HealthKitOutingReader.readError(CocoaError(.fileReadUnknown)) == .failed)
    }

    @Test("A batch holds the workouts Ironroad knows and the place reached")
    func aBatch() throws {
        let end = Date(timeIntervalSince1970: 1_791_270_900)
        func workout(_ type: HKWorkoutActivityType) -> HKWorkout {
            HKWorkout(activityType: type, start: end.addingTimeInterval(-1_800), end: end, duration: 1_800,
                      totalEnergyBurned: nil, totalDistance: HKQuantity(unit: .meter(), doubleValue: 5_000), metadata: nil)
        }
        let run = workout(.running)
        let place = HKQueryAnchor(fromValue: 42)
        let batch = HealthKitOutingReader.batch([run, workout(.traditionalStrengthTraining)], place)
        #expect(batch.workouts.map(\.id) == [run.uuid.uuidString.lowercased()])
        #expect(try HealthKitOutingReader.anchor(#require(batch.anchor)) == place)
        #expect(HealthKitOutingReader.batch([], nil).anchor == nil)
    }

    @Test("A place that makes no sense says so before Health is read")
    func unreadablePlace() async {
        await #expect(throws: WatchOutingReadError.anchorUnreadable) {
            for try await _ in HealthKitOutingReader().batches(after: Data("broken".utf8)) {}
        }
    }
}
