import Foundation
import HealthKit
import IronroadCore

/// The seam `PhoneDiaryStore` reads Health outings through, so its tests can
/// hand it fixed payloads with no HealthKit store or simulator. The one
/// production conformer is `HealthKitDiaryOutingClient` below.
protocol DiaryOutingHealthReading: Sendable {
    /// Every Health workout that ended in the interval and maps to a diary
    /// outing kind, oldest first. Requests no authorisation of its own —
    /// diary outings ride on whichever read access Cardio's own Health
    /// permission flow (`HealthKitWorkoutClient.requestReadAuthorization`)
    /// already asked for, since `.workoutType()` is already in that set
    /// (review of PR #125: "the same Health permissions pattern the app
    /// already uses"). A phone that has never granted it simply reads back
    /// nothing, exactly as any other unauthorised HealthKit read does.
    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload]
}

/// Reads recorded Health workouts as diary outings: the Hills, Water and
/// Mobility diaries' only evidence beyond what Hevy derives (spec §4, plan
/// Task 9 as amended — `DiaryOutingKind`, not the fixed `CardioActivity`
/// cardio scoring reads, since diaries distinguish paddling, yoga, pilates,
/// stretching and mind-and-body sessions cardio scoring deliberately
/// collapses or excludes). Raw `HKWorkout` samples never leave this file:
/// only the bounded summary `DiaryOutingPayload` carries is ever uploaded.
final class HealthKitDiaryOutingClient: DiaryOutingHealthReading, @unchecked Sendable {
    private let healthStore: HKHealthStore

    init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    /// `nil` for a workout type diaries have no use for (strength work is
    /// Hevy's; cycling, HIIT and the rest score nothing here) — widen this
    /// table, with a test, rather than guess at a mapping.
    static func kind(for type: HKWorkoutActivityType) -> DiaryOutingKind? {
        switch type {
        case .running, .trackAndField: .running
        case .walking: .walking
        case .hiking: .hiking
        case .swimming, .waterFitness: .swimming
        case .rowing: .rowing
        case .paddleSports: .paddling
        case .yoga: .yoga
        case .pilates: .pilates
        case .flexibility, .cooldown: .stretching
        case .mindAndBody, .taiChi: .mindAndBody
        default: nil
        }
    }

    /// `nil` for an unmapped type or a non-positive duration — the route
    /// would refuse either anyway, so this never even sends them.
    static func payload(
        uuid: UUID, type: HKWorkoutActivityType, start: Date, end: Date,
        duration: TimeInterval, distanceMetres: Double?, ascentMetres: Double?
    ) -> DiaryOutingPayload? {
        guard let kind = kind(for: type), duration.isFinite, duration > 0 else { return nil }
        return DiaryOutingPayload(
            id: uuid.uuidString.lowercased(), kind: kind, startedAt: start, endedAt: end,
            durationSeconds: duration, distanceMetres: distanceMetres, ascentMetres: ascentMetres
        )
    }

    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: until, options: .strictEndDate)
        let workouts: [HKWorkout] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(), predicate: predicate, limit: 1_000,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples ?? []).compactMap { $0 as? HKWorkout })
            }
            healthStore.execute(query)
        }
        return workouts.compactMap { workout in
            let ascent = (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?
                .doubleValue(for: .meter())
            return Self.payload(
                uuid: workout.uuid, type: workout.workoutActivityType, start: workout.startDate,
                end: workout.endDate, duration: workout.duration,
                distanceMetres: workout.totalDistance?.doubleValue(for: .meter()), ascentMetres: ascent
            )
        }
    }
}
