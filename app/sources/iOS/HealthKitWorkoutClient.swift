import IronroadCore
import Foundation
import HealthKit
import UIKit

struct HealthKitWorkoutChanges: Sendable {
    let addedWorkouts: [RecordedCardioWorkout]
    let deletedWorkoutIDs: [String]
    let anchorData: Data?
}

/// The seam `CardioAwardStore` reads Health through, so the store's tests can
/// hand it recorded workouts without a HealthKit store or a simulator. The
/// one production conformer is `HealthKitWorkoutClient` below.
@MainActor
protocol CardioHealthReading: AnyObject {
    var isHealthDataAvailable: Bool { get }
    var changeHandler: (() async -> Void)? { get set }
    func requestReadAuthorization() async throws
    func startObserving() async
    func stopObserving() async
    /// Every workout recorded since `activationAt` that the saved anchor has
    /// not yet delivered, each with its own bounded heart-rate series.
    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitWorkoutChanges
    /// Re-read particular workouts, for one that arrived before its
    /// heart-rate series did.
    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout]
    /// The highest heart rate held for half a minute inside any workout
    /// recorded in the twelve months ending at `end`, or nil when there is
    /// none. The spec's maximum-heart-rate input: one number, reached from
    /// samples bounded by each workout's own interval, and never scored.
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double?
    /// The age-formula fallback's input, when Health knows a date of birth.
    func ageInYears(at date: Date) throws -> Double?
    /// Health's resting heart rate: the median of the daily figures the
    /// Watch wrote in the `days` ending at `end`, or nil when there are
    /// none. The reserve scale's second input (decision 38), and the same
    /// figure Fitness measures its own zones from. A daily summary written
    /// by the Watch, never a heart-rate sample, and never scored as effort.
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double?
}

/// Reads recorded workouts, and only recorded workouts, from Apple Health.
///
/// Decision 16: heart-rate minutes inside a workout recorded in Health are
/// the only cardio evidence, and ambient heart rate never scores. Every
/// heart-rate *sample* query this client makes is bounded by one workout's
/// start and end (`boundedHeartRateSamples`), including the reads
/// `maximumHeartRate(inYearEnding:)` makes per recorded workout to answer
/// one sustained maximum; nothing ambient is ever fetched. The one other
/// heart-rate figure read here, `restingHeartRate(inDaysEnding:days:)`, is
/// the Watch's daily resting summary — a single number a day that Fitness
/// itself measures its zones from — and it is an input to the scale, never
/// a minute that scores. Raw samples are translated into
/// `RecordedCardioWorkout` values here and go no further than
/// `CardioAwardStore`'s in-memory scoring; nothing raw is persisted or
/// sent.
@MainActor
final class HealthKitWorkoutClient: CardioHealthReading {
    static let shared = HealthKitWorkoutClient()

    private static let enabledPreferenceKey = "ironroad.cardioAwardsEnabled"
    private static let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())

    var changeHandler: (() async -> Void)?

    private let healthStore: HKHealthStore
    private var observerQuery: HKObserverQuery?

    init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static func setEnabledPreference(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledPreferenceKey)
    }

    static var isEnabledInPreferences: Bool {
        UserDefaults.standard.bool(forKey: enabledPreferenceKey)
    }

    func resumeBackgroundObservationIfEnabled() async {
        guard Self.isEnabledInPreferences else { return }
        await startObserving()
    }

    /// Shared with the first-run union so later client requests ask for the same types.
    static var readAuthorizationTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            // The reserve scale's resting rate: a daily figure the Watch
            // writes, read as a median over the last fortnight.
            HKQuantityType(.restingHeartRate)
        ]
        // Review finding 13 (PR #187, 28 Sep 2026): Stage 3's D6 summary
        // (averageWatts, cycling workouts only) is the one change while the
        // activity flag is off a player could actually notice — an
        // unexplained new permission prompt. Gated on the phone's own
        // switch, exactly like the route that would use it.
        if ScoringVersion.current.activity != nil {
            types.insert(HKQuantityType(.cyclingPower))
        }
        // The age formula is the maximum-heart-rate fallback only; asking
        // for it here means a phone with no heart-rate history can still
        // score its first workout.
        types.insert(HKCharacteristicType(.dateOfBirth))
        return types
    }

    func requestReadAuthorization() async throws {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        try await healthStore.requestAuthorization(toShare: [], read: Self.readAuthorizationTypes)
    }

    func startObserving() async {
        guard isHealthDataAvailable else { return }
        let workoutType = HKObjectType.workoutType()

        if observerQuery == nil {
            let query = HKObserverQuery(
                sampleType: workoutType,
                predicate: nil
            ) { [weak self] _, completion, error in
                let completion = HealthKitWorkoutObserverCompletion(completion)
                Task { @MainActor in
                    guard error == nil else {
                        completion.call()
                        return
                    }
                    await self?.changeHandler?()
                    completion.call()
                }
            }
            observerQuery = query
            healthStore.execute(query)
        }

        // Background delivery is best-effort. Foreground refresh is always
        // performed by CardioAwardStore even when this request fails.
        try? await healthStore.enableBackgroundDelivery(
            for: workoutType,
            frequency: .immediate
        )
    }

    func stopObserving() async {
        if let observerQuery {
            healthStore.stop(observerQuery)
            self.observerQuery = nil
        }
        try? await healthStore.disableBackgroundDelivery(for: HKObjectType.workoutType())
    }

    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitWorkoutChanges
    {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        let anchor = try decodeAnchor(anchorData)
        let predicate = HKQuery.predicateForSamples(
            withStart: activationAt,
            end: nil,
            options: []
        )

        let page: AnchoredWorkoutPage = try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(
                type: HKObjectType.workoutType(),
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let stubs = (samples ?? []).compactMap { sample -> WorkoutStub? in
                    guard let workout = sample as? HKWorkout else { return nil }
                    return HealthWorkoutMapping.workout(from: workout)
                }
                let deletedIDs = (deletedObjects ?? []).map {
                    $0.uuid.uuidString.lowercased()
                }
                let encodedAnchor = newAnchor.flatMap { anchor in
                    try? NSKeyedArchiver.archivedData(
                        withRootObject: anchor,
                        requiringSecureCoding: true
                    )
                }
                continuation.resume(returning: AnchoredWorkoutPage(
                    stubs: stubs,
                    deletedIDs: deletedIDs,
                    anchorData: encodedAnchor
                ))
            }
            healthStore.execute(query)
        }

        var workouts: [RecordedCardioWorkout] = []
        workouts.reserveCapacity(page.stubs.count)
        for stub in page.stubs {
            workouts.append(try await describe(stub))
        }
        return HealthKitWorkoutChanges(
            addedWorkouts: workouts,
            deletedWorkoutIDs: page.deletedIDs,
            anchorData: page.anchorData
        )
    }

    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        let uuids = Set(ids.compactMap { UUID(uuidString: $0) })
        guard !uuids.isEmpty else { return [] }
        let predicate = HKQuery.predicateForObjects(with: uuids)
        let stubs: [WorkoutStub] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples ?? []).compactMap { sample in
                    guard let workout = sample as? HKWorkout else { return nil }
                    return HealthWorkoutMapping.workout(from: workout)
                })
            }
            healthStore.execute(query)
        }
        var workouts: [RecordedCardioWorkout] = []
        for stub in stubs {
            workouts.append(try await describe(stub))
        }
        return workouts
    }

    /// The highest heart rate held for half a minute inside any workout
    /// recorded in the year ending at `end`, whatever the workout's kind.
    ///
    /// Not a statistics maximum over every heart-rate sample in Health:
    /// that answered with single spikes (a slipped strap, a cadence lock, a
    /// reading from another app) and put a year of sessions a band low.
    /// Every sample read here is bounded by one recorded workout's
    /// interval, and `CardioWorkoutScoring.sustainedMaximumHeartRate` only
    /// believes a rate that was actually held.
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        let start = Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: end)
            ?? end.addingTimeInterval(-365 * 86_400)
        var best: Double?
        var unreadable = 0
        var lastError: Error?
        let stubs = try await workoutStubs(from: start, to: end)
        for stub in stubs {
            let workout: RecordedCardioWorkout
            do {
                workout = try await describe(stub)
            } catch {
                // One workout that will not read must not cost the year's
                // figure: keep the others, and fail only when none could be
                // read at all, so the store keeps its cached maximum rather
                // than falling to the age formula on a partial failure.
                unreadable += 1
                lastError = error
                continue
            }
            let segments = CardioWorkoutScoring.segments(for: workout)
            if let held = CardioWorkoutScoring.sustainedMaximumHeartRate(segments: segments),
               held > (best ?? 0) {
                best = held
            }
        }
        if best == nil, unreadable > 0, unreadable == stubs.count, let lastError {
            throw lastError
        }
        return best
    }

    /// Every workout recorded in an interval, most recent first, of any
    /// kind: a maximum is a maximum whether it was reached on a bike or in
    /// a strength session. Bounded to the newest four hundred so a decade
    /// of history cannot turn a daily read into a long one.
    private func workoutStubs(from start: Date, to end: Date) async throws -> [WorkoutStub] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 400,
                sortDescriptors: [
                    NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
                ]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples ?? []).compactMap { sample in
                    guard let workout = sample as? HKWorkout else { return nil }
                    return HealthWorkoutMapping.workout(from: workout, includingUnscoredActivities: true)
                })
            }
            healthStore.execute(query)
        }
    }

    /// The median of Health's daily resting heart rates over the trailing
    /// `days`. A median, not the latest: the Watch's daily figure wobbles
    /// by a few beats with sleep and a late coffee, and a band boundary is
    /// only a few beats wide. Nil when Health has none (no Watch, or one
    /// that never wrote the figure), which the store answers with the
    /// version's assumed rate and says so on the page.
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        let start = end.addingTimeInterval(-Double(max(days, 1)) * 86_400)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let unit = Self.beatsPerMinute
        let readings: [Double] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKQuantityType(.restingHeartRate),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples ?? []).compactMap { sample in
                    guard let quantity = sample as? HKQuantitySample else { return nil }
                    let value = quantity.quantity.doubleValue(for: unit)
                    return value.isFinite && value > 0 ? value : nil
                })
            }
            healthStore.execute(query)
        }
        let ordered = readings.sorted()
        guard !ordered.isEmpty else { return nil }
        let middle = ordered.count / 2
        return ordered.count.isMultiple(of: 2)
            ? (ordered[middle - 1] + ordered[middle]) / 2
            : ordered[middle]
    }

    func ageInYears(at date: Date) throws -> Double? {
        guard isHealthDataAvailable else {
            throw HealthKitWorkoutClientError.healthDataUnavailable
        }
        let components: DateComponents
        do {
            components = try healthStore.dateOfBirthComponents()
        } catch {
            // Not granted, or never entered: the fallback simply has no input.
            return nil
        }
        let calendar = Calendar(identifier: .gregorian)
        guard let birthday = calendar.date(from: components) else { return nil }
        let years = date.timeIntervalSince(birthday) / (365.25 * 86_400)
        guard years.isFinite, years > 0 else { return nil }
        return years
    }

    // MARK: - One workout

    /// One workout as `HealthWorkoutMapping` gives it, without its heart rate.
    /// It is made inside HealthKit's callback, so no `HKWorkout` ever crosses
    /// an isolation boundary.
    private typealias WorkoutStub = RecordedCardioWorkout

    private struct AnchoredWorkoutPage: Sendable {
        let stubs: [WorkoutStub]
        let deletedIDs: [String]
        let anchorData: Data?
    }

    private func describe(_ stub: WorkoutStub) async throws -> RecordedCardioWorkout {
        let samples = try await boundedHeartRateSamples(from: stub.start, to: stub.end)
        return RecordedCardioWorkout(
            id: stub.id,
            activity: stub.activity,
            start: stub.start,
            end: stub.end,
            heartRateSamples: samples,
            activeEnergyKilocalories: stub.activeEnergyKilocalories,
            distanceMetres: stub.distanceMetres,
            activityType: stub.activityType,
            activeSeconds: stub.activeSeconds,
            averageWatts: stub.averageWatts,
            isIndoor: stub.isIndoor,
            isFromWatch: stub.isFromWatch
        )
    }

    // MARK: - Older rides, to race by heart rate

    /// The newest rides on a gym bike in the last year that somebody can be raced on, whoever recorded
    /// them. Each is read inside its own start and end, held in memory, and kept and sent nowhere.
    /// Health does not say when it has been refused: there are then none.
    func gymBikeRides(most: Int, before end: Date) async -> [HeartFairness.Ride] {
        let year = HKQuery.predicateForSamples(withStart: end.addingTimeInterval(-365 * 86_400), end: end, options: [])
        let rides = HKQuery.predicateForWorkouts(with: .cycling)
        let query = HKSampleQueryDescriptor(predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: [year, rides]))],
                                            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 200)
        guard isHealthDataAvailable, let found = try? await query.result(for: healthStore) else { return [] }
        var kept: [HeartFairness.Ride] = []
        for workout in found where workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool == true {
            guard kept.count < most, !Task.isCancelled else { break }
            if let ride = await heart(of: workout) { kept.append(ride) }
        }
        return kept
    }

    /// One of them again, after the app was closed in the middle of a race against it.
    func gymBikeRide(_ id: UUID) async -> HeartTrace? {
        let query = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
        guard isHealthDataAvailable, let workout = try? await query.result(for: healthStore).first else { return nil }
        return await heart(of: workout)?.trace
    }

    private func heart(of workout: HKWorkout) async -> HeartFairness.Ride? {
        guard let samples = try? await boundedHeartRateSamples(from: workout.startDate, to: workout.endDate) else { return nil }
        let turns = (workout.workoutEvents ?? []).compactMap { event -> (at: Date, isPause: Bool)? in
            switch event.type {
            case .pause: (event.dateInterval.start, true)
            case .resume: (event.dateInterval.start, false)
            default: nil
            }
        }
        let trace = HeartTrace(startedAt: workout.startDate, endedAt: workout.endDate,
                               readings: samples.map { HeartRateReading(beats: $0.beatsPerMinute, at: $0.at) }, turns: turns)
        return trace.canBeRaced ? .init(id: workout.uuid, startedAt: workout.startDate, trace: trace) : nil
    }

    /// The only heart-rate *sample* query in the app, and its predicate is
    /// the gate: strictly inside one recorded workout's interval. A test in
    /// the app target greps for any other.
    private func boundedHeartRateSamples(from start: Date, to end: Date) async throws
        -> [HeartRateSample]
    {
        let predicate = HKQuery.predicateForSamples(
            withStart: start,
            end: end,
            options: [.strictStartDate, .strictEndDate]
        )
        let unit = Self.beatsPerMinute
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKQuantityType(.heartRate),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [
                    NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
                ]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples ?? []).compactMap { sample in
                    guard let quantity = sample as? HKQuantitySample else { return nil }
                    return HeartRateSample(
                        at: quantity.startDate,
                        beatsPerMinute: quantity.quantity.doubleValue(for: unit)
                    )
                })
            }
            healthStore.execute(query)
        }
    }

    // MARK: - The activity table

    /// The tables are in `HealthWorkoutMapping`, which the Watch uses too.
    nonisolated static func activity(for type: HKWorkoutActivityType) -> CardioActivity? {
        HealthWorkoutMapping.activity(for: type)
    }

    nonisolated static func activityType(for type: HKWorkoutActivityType) -> ActivityType? {
        HealthWorkoutMapping.activityType(for: type)
    }

    private func decodeAnchor(_ data: Data?) throws -> HKQueryAnchor? {
        guard let data else { return nil }
        do {
            return try NSKeyedUnarchiver.unarchivedObject(
                ofClass: HKQueryAnchor.self,
                from: data
            )
        } catch {
            throw HealthKitWorkoutClientError.invalidSavedAnchor
        }
    }
}

enum HealthKitWorkoutClientError: Error {
    case healthDataUnavailable
    case invalidSavedAnchor
}

/// HealthKit's legacy observer completion closure predates Swift concurrency.
/// It is system-owned and explicitly designed to be called from the async
/// refresh handoff, so this narrow wrapper supplies that annotation.
private final class HealthKitWorkoutObserverCompletion: @unchecked Sendable {
    private let block: () -> Void

    init(_ block: @escaping () -> Void) {
        self.block = block
    }

    func call() { block() }
}
