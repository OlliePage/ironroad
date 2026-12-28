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

/// Reads recorded Health workouts as diary outings: the Hills, Water,
/// Mobility and Cycling diaries' only evidence beyond what Hevy derives (spec
/// §4, plan Task 9 as amended — `DiaryOutingKind`, not the fixed `CardioActivity`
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
    /// Hevy's; HIIT and the rest score nothing here) — widen this table, with
    /// a test, rather than guess at a mapping. `isIndoor` is Health's own
    /// mark, and only a ride reads it: an indoor bike's distance is no measure.
    static func kind(for type: HKWorkoutActivityType, isIndoor: Bool = false) -> DiaryOutingKind? {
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
        case .cycling, .handCycling: isIndoor ? .indoorCycling : .cycling
        default: nil
        }
    }

    /// `nil` for an unmapped type or a non-positive duration — the route
    /// would refuse either anyway, so this never even sends them.
    static func payload(
        uuid: UUID, type: HKWorkoutActivityType, isIndoor: Bool = false, start: Date, end: Date,
        duration: TimeInterval, distanceMetres: Double?, ascentMetres: Double?
    ) -> DiaryOutingPayload? {
        guard let kind = kind(for: type, isIndoor: isIndoor), duration.isFinite, duration > 0 else { return nil }
        return DiaryOutingPayload(
            id: uuid.uuidString.lowercased(), kind: kind, startedAt: start, endedAt: end,
            durationSeconds: duration, distanceMetres: distanceMetres, ascentMetres: ascentMetres
        )
    }

    /// The single `HKSampleQuery` page size, oldest-end-date-first. Review
    /// N1: a phone that had logged more than this many workouts in the
    /// upload window used to read only the oldest `pageSize` of them, ever
    /// — the newest workout could go unread indefinitely. `outings` below
    /// pages past this cap rather than treating one page as the whole answer.
    static let pageSize = 1_000

    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        return try await Self.page(since: since, until: until) { windowStart, windowEnd in
            try await self.fetchOnePage(since: windowStart, until: windowEnd)
        }
    }

    /// Pages a `fetchPage(windowStart, windowEnd)` in windows of `pageSize`,
    /// oldest first, advancing the window's start to the *raw* latest end
    /// date each full page returns — not the latest end date among the
    /// mapped outings, which review N1 found could stall paging forever:
    /// a page entirely full of workout types diaries don't map (e.g.
    /// strength training) still counts as full and still has to move the
    /// window on, or the query would re-read the same 1,000 unmapped
    /// workouts every visit and never reach anything newer. Kept free of
    /// HealthKit types so a test can drive it with synthetic pages.
    static func page(
        since: Date, until: Date, pageSize: Int = HealthKitDiaryOutingClient.pageSize,
        fetchPage: (Date, Date) async throws -> (mapped: [DiaryOutingPayload], rawCount: Int, latestRawEnd: Date?)
    ) async throws -> [DiaryOutingPayload] {
        var results: [DiaryOutingPayload] = []
        var seenIDs = Set<String>()
        var windowStart = since
        while windowStart < until {
            let page = try await fetchPage(windowStart, until)
            for outing in page.mapped where !seenIDs.contains(outing.id) {
                seenIDs.insert(outing.id)
                results.append(outing)
            }
            guard page.rawCount >= pageSize, let latestRawEnd = page.latestRawEnd, latestRawEnd > windowStart else {
                break
            }
            windowStart = latestRawEnd
        }
        return results
    }

    private func fetchOnePage(
        since: Date, until: Date
    ) async throws -> (mapped: [DiaryOutingPayload], rawCount: Int, latestRawEnd: Date?) {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: until, options: .strictEndDate)
        let workouts: [HKWorkout] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(), predicate: predicate, limit: Self.pageSize,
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
        let mapped = workouts.compactMap { workout -> DiaryOutingPayload? in
            let ascent = (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?
                .doubleValue(for: .meter())
            return Self.payload(
                uuid: workout.uuid, type: workout.workoutActivityType,
                isIndoor: workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false,
                start: workout.startDate, end: workout.endDate, duration: workout.duration,
                distanceMetres: Self.metres(workout), ascentMetres: ascent
            )
        }
        return (mapped, workouts.count, workouts.map(\.endDate).max())
    }

    /// Health's own total. It has none for a row, whose distance is in its samples, so one Ironroad recorded is read there.
    private static func metres(_ workout: HKWorkout) -> Double? {
        var sum = workout.totalDistance
        if sum == nil, workout.workoutActivityType == .rowing, HealthWorkoutMapping.isIronroads(workout.sourceRevision.source.bundleIdentifier) {
            sum = workout.statistics(for: HKQuantityType(.distanceRowing))?.sumQuantity()
        }
        return sum?.doubleValue(for: .meter())
    }
}
