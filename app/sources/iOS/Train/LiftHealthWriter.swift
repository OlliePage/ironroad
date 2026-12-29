import Foundation
import HealthKit

/// Saves a lift logged here as a strength workout in Apple Health. It holds
/// when the lift began and ended and Ironroad's ID for it, and no energy: a
/// number of calories would be a guess.
@MainActor
final class LiftHealthWriter: LiftHealthKeeping {
    /// Neither scored nor counted when it is read back from Health
    /// (`HealthWorkoutMapping`, `HealthKitDiaryOutingClient`): the lift is paid
    /// as what was logged.
    nonisolated static let activity = HKWorkoutActivityType.traditionalStrengthTraining

    private let store = HKHealthStore()

    var isAllowed: Bool? {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        return switch store.authorizationStatus(for: .workoutType()) {
        case .notDetermined: nil
        case .sharingAuthorized: true
        default: false
        }
    }

    func ask() async {
        // Saving alone. An app may always read what it wrote itself, and asking to
        // read adds a page on how many days of the player's workouts to share.
        try? await store.requestAuthorization(toShare: [.workoutType()], read: [])
    }

    func holds(_ id: String) async throws -> Bool {
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id]),
            HKQuery.predicateForObjects(from: .default()),
        ])
        return try await !HKSampleQueryDescriptor(predicates: [.workout(mine)], sortDescriptors: [], limit: 1).result(for: store).isEmpty
    }

    func save(_ lift: LiftForHealth) async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activity
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: lift.startedAt)
            try await builder.addMetadata([HKMetadataKeyExternalUUID: lift.id])
            try await builder.endCollection(at: lift.endedAt)
            try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw error
        }
    }
}
