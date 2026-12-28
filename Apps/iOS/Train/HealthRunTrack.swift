import Foundation
import HealthKit
import IronroadCore

/// How a run that Ironroad did not record went, from the distances Apple Health
/// keeps for it. It asks for no permission of its own: while distances may not
/// be read there are none, and the ghost keeps to its average pace.
enum HealthRunTrack {
    static func read(_ run: RunHistoryItem, _ activity: ActivityType, from store: HKHealthStore = HKHealthStore()) async -> ActivityTrackPayload? {
        guard HKHealthStore.isHealthDataAvailable(), let id = workoutID(of: run),
              let workout = try? await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
              .result(for: store).first,
              let samples = try? await HKSampleQueryDescriptor(
                  predicates: [.quantitySample(type: distance(activity), predicate: HKQuery.predicateForObjects(from: workout))],
                  sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        else { return nil }
        let metres = Ghost.track(from: samples.map { ($0.startDate, $0.endDate, $0.quantity.doubleValue(for: .meter())) }, startedAt: run.startedAt,
                                 raceSeconds: run.raceSeconds, distanceMetres: run.distanceMetres)
        guard !metres.isEmpty else { return nil }
        return ActivityTrackPayload(activeSeconds: run.activeSeconds, raceSeconds: run.raceSeconds, distanceMetres: run.distanceMetres,
                                    stepSeconds: ActivityTrackSubmission.stepSeconds, metres: metres)
    }

    private static func distance(_ activity: ActivityType) -> HKQuantityType {
        switch activity {
        case .rowing: HKQuantityType(.distanceRowing)
        case .cycling: HKQuantityType(.distanceCycling)
        default: HKQuantityType(.distanceWalkingRunning)
        }
    }

    /// Health's own ID for it, which the server's is made from.
    static func workoutID(of run: RunHistoryItem) -> UUID? {
        for (id, prefix) in [(run.recordID, "health-"), (run.id, "outing-")] {
            if let id, id.hasPrefix(prefix) { return UUID(uuidString: String(id.dropFirst(prefix.count))) }
        }
        return nil
    }
}
