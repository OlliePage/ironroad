import IronroadCore
import Foundation
import HealthKit

struct BodyMassHealthSample: Sendable, Equatable {
    /// The HealthKit sample's own UUID, lowercased. `BodyMassHealthSyncStore`
    /// stamps this as the reading id (`mass-<uuid>`), so the exact same
    /// Health entry always produces the exact same server reading id and a
    /// resend is a duplicate, never a second measurement.
    let id: String
    let kilograms: Double
    let measuredAt: Date
}

struct HealthKitBodyMassChanges: Sendable {
    let addedSamples: [BodyMassHealthSample]
    let deletedSampleIDs: [String]
    let anchorData: Data?
}

/// The seam `BodyMassHealthSyncStore` reads Health through, so its tests can
/// hand it samples without a HealthKit store or a simulator — the same shape
/// `CardioHealthReading` gives `CardioAwardStore`. The one production
/// conformer is `HealthKitBodyMassClient` below.
@MainActor
protocol BodyMassHealthReading: AnyObject {
    var isHealthDataAvailable: Bool { get }
    var changeHandler: (() async -> Void)? { get set }
    func requestReadAuthorization() async throws
    func startObserving() async
    func stopObserving() async
    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitBodyMassChanges
}

/// Reads body-mass (weight) samples from Apple Health, following
/// `HealthKitSleepClient`'s shape exactly: an observer query plus
/// best-effort background delivery drive `changeHandler`, and an anchored
/// object query hands back only what has not been read before. A weight is
/// a single quantity, not a series, so there is no scoring step here — the
/// store downstream turns each sample straight into a `BodyMassReadingRequest`
/// and posts it through the same route the manual field uses.
@MainActor
final class HealthKitBodyMassClient: BodyMassHealthReading {
    static let shared = HealthKitBodyMassClient()

    private static let enabledPreferenceKey = "ironroad.bodyMassHealthSyncEnabled"
    private static let kilogramUnit = HKUnit.gramUnit(with: .kilo)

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

    func requestReadAuthorization() async throws {
        guard isHealthDataAvailable else {
            throw HealthKitBodyMassClientError.healthDataUnavailable
        }
        let bodyMassType = try requiredBodyMassType()
        try await healthStore.requestAuthorization(toShare: [], read: [bodyMassType])
    }

    func startObserving() async {
        guard isHealthDataAvailable,
              let bodyMassType = HKObjectType.quantityType(forIdentifier: .bodyMass)
        else { return }

        if observerQuery == nil {
            let query = HKObserverQuery(sampleType: bodyMassType, predicate: nil) { [weak self] _, completion, error in
                let completion = HealthKitBodyMassObserverCompletion(completion)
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

        // Background delivery is best-effort, exactly as the sleep client
        // treats it: foreground reconciliation on the next launch or refresh
        // always catches up regardless.
        try? await healthStore.enableBackgroundDelivery(for: bodyMassType, frequency: .immediate)
    }

    func stopObserving() async {
        if let observerQuery {
            healthStore.stop(observerQuery)
            self.observerQuery = nil
        }
        guard let bodyMassType = HKObjectType.quantityType(forIdentifier: .bodyMass) else { return }
        try? await healthStore.disableBackgroundDelivery(for: bodyMassType)
    }

    func changes(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitBodyMassChanges {
        guard isHealthDataAvailable else {
            throw HealthKitBodyMassClientError.healthDataUnavailable
        }
        let bodyMassType = try requiredBodyMassType()
        let anchor = try decodeAnchor(anchorData)
        let predicate = HKQuery.predicateForSamples(withStart: activationAt, end: nil, options: [])
        // Resolved on the actor before the closure, exactly as
        // `HealthKitWorkoutClient.restingHeartRate` resolves its own unit:
        // the anchored query's completion runs off the actor, so a static
        // property this class's `@MainActor` isolation would otherwise guard
        // must arrive as an already-evaluated, capturable value.
        let unit = Self.kilogramUnit

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HealthKitBodyMassChanges, Error>) in
            let query = HKAnchoredObjectQuery(
                type: bodyMassType,
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let additions: [BodyMassHealthSample] = (samples ?? []).compactMap { sample in
                    guard let quantitySample = sample as? HKQuantitySample else { return nil }
                    return Self.makeSample(quantitySample, unit: unit)
                }
                let deletedIDs = (deletedObjects ?? []).map { $0.uuid.uuidString.lowercased() }
                let encodedAnchor = newAnchor.flatMap { anchor in
                    try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true)
                }
                continuation.resume(returning: HealthKitBodyMassChanges(
                    addedSamples: additions,
                    deletedSampleIDs: deletedIDs,
                    anchorData: encodedAnchor
                ))
            }
            healthStore.execute(query)
        }
    }

    private func requiredBodyMassType() throws -> HKQuantityType {
        guard let type = HKObjectType.quantityType(forIdentifier: .bodyMass) else {
            throw HealthKitBodyMassClientError.bodyMassTypeUnavailable
        }
        return type
    }

    private func decodeAnchor(_ data: Data?) throws -> HKQueryAnchor? {
        guard let data else { return nil }
        do {
            return try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
        } catch {
            throw HealthKitBodyMassClientError.invalidSavedAnchor
        }
    }

    /// The HealthKit-to-domain mapping, pulled out of the anchored query's
    /// closure so a test can drive it directly with a real `HKQuantitySample`
    /// (constructible without a health store or a save) — the unit
    /// conversion and the sample's own uuid becoming the reading identity are
    /// exactly what a test needs to prove, not just assume.
    nonisolated static func makeSample(_ sample: HKQuantitySample, unit: HKUnit) -> BodyMassHealthSample? {
        let kilograms = sample.quantity.doubleValue(for: unit)
        guard kilograms.isFinite, kilograms > 0 else { return nil }
        return BodyMassHealthSample(
            id: sample.uuid.uuidString.lowercased(),
            kilograms: kilograms,
            measuredAt: sample.startDate
        )
    }
}

enum HealthKitBodyMassClientError: Error {
    case healthDataUnavailable
    case bodyMassTypeUnavailable
    case invalidSavedAnchor
}

/// HealthKit's legacy observer completion closure predates Swift concurrency.
/// It is system-owned and explicitly designed to be called from the async
/// reconciliation handoff, so this narrow wrapper supplies that annotation.
private final class HealthKitBodyMassObserverCompletion: @unchecked Sendable {
    private let block: () -> Void

    init(_ block: @escaping () -> Void) {
        self.block = block
    }

    func call() { block() }
}
