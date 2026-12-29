import IronroadCore
import Foundation
import HealthKit
import UIKit

struct HealthKitMindfulChanges: Sendable {
    let added: [PrayerCredit.Session]
    let deletedSampleIDs: [String]
    let anchorData: Data?
}

/// The seam `PrayerAwardStore` reads Health through, so the store's tests can
/// hand it mindful sessions without a HealthKit store or a simulator. The
/// one production conformer is `HealthKitMindfulClient` below.
@MainActor
protocol MindfulHealthReading: AnyObject {
    var isHealthDataAvailable: Bool { get }
    var changeHandler: (() async -> Void)? { get set }
    func requestReadAuthorization() async throws
    func startObserving() async
    func stopObserving() async
    /// Every mindful session recorded since `activationAt` that the saved
    /// anchor has not yet delivered.
    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitMindfulChanges
}

/// Reads mindful sessions (`HKCategoryTypeIdentifier.mindfulSession`) from
/// Apple Health. Mirrors `HealthKitSleepClient` — anchored object query,
/// observer query, anchor coding — with the sleep-specific value mapping
/// dropped: a mindful session sample carries no `value`, only its interval.
@MainActor
final class HealthKitMindfulClient: MindfulHealthReading {
    static let shared = HealthKitMindfulClient()

    private static let enabledPreferenceKey = "ironroad.prayerAwardsEnabled"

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
            throw HealthKitMindfulClientError.healthDataUnavailable
        }
        let mindfulType = try requiredMindfulType()
        try await healthStore.requestAuthorization(
            toShare: [],
            read: [mindfulType]
        )
    }

    func startObserving() async {
        guard isHealthDataAvailable,
              let mindfulType = HKObjectType.categoryType(
                  forIdentifier: .mindfulSession
              )
        else { return }

        if observerQuery == nil {
            let query = HKObserverQuery(
                sampleType: mindfulType,
                predicate: nil
            ) { [weak self] _, completion, error in
                let completion = HealthKitMindfulObserverCompletion(completion)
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

        // Background delivery is best-effort. Foreground reconciliation is
        // always performed by PrayerAwardStore even when this request fails.
        try? await healthStore.enableBackgroundDelivery(
            for: mindfulType,
            frequency: .immediate
        )
    }

    func stopObserving() async {
        if let observerQuery {
            healthStore.stop(observerQuery)
            self.observerQuery = nil
        }
        guard let mindfulType = HKObjectType.categoryType(
            forIdentifier: .mindfulSession
        ) else { return }
        try? await healthStore.disableBackgroundDelivery(for: mindfulType)
    }

    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitMindfulChanges
    {
        guard isHealthDataAvailable else {
            throw HealthKitMindfulClientError.healthDataUnavailable
        }
        let mindfulType = try requiredMindfulType()
        let anchor = try decodeAnchor(anchorData)
        let predicate = HKQuery.predicateForSamples(
            withStart: activationAt,
            end: nil,
            options: []
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HealthKitMindfulChanges, Error>) in
            let query = HKAnchoredObjectQuery(
                type: mindfulType,
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                let additions: [PrayerCredit.Session] = (samples ?? []).compactMap { sample in
                    guard let category = sample as? HKCategorySample else {
                        return nil
                    }
                    return Self.makeSession(category)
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
                continuation.resume(returning: HealthKitMindfulChanges(
                    added: additions,
                    deletedSampleIDs: deletedIDs,
                    anchorData: encodedAnchor
                ))
            }
            healthStore.execute(query)
        }
    }

    /// Exact UUID lookup only. Source metadata stays on this device.
    func detail(sampleID: String) async throws -> MindfulHealthDetail? {
        guard isHealthDataAvailable else {
            throw HealthKitMindfulClientError.healthDataUnavailable
        }
        guard let uuid = UUID(uuidString: sampleID) else { return nil }
        let type = try requiredMindfulType()
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: HKQuery.predicateForObject(with: uuid),
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                guard let sample = samples?.first as? HKCategorySample,
                      sample.uuid == uuid else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: MindfulHealthDetail(
                    sampleID: sample.uuid.uuidString.lowercased(),
                    start: sample.startDate,
                    end: sample.endDate,
                    sourceName: sample.sourceRevision.source.name,
                    sourceBundle: sample.sourceRevision.source.bundleIdentifier,
                    device: sample.device?.name
                ))
            }
            healthStore.execute(query)
        }
    }

    private func requiredMindfulType() throws -> HKCategoryType {
        guard let type = HKObjectType.categoryType(forIdentifier: .mindfulSession) else {
            throw HealthKitMindfulClientError.mindfulTypeUnavailable
        }
        return type
    }

    private func decodeAnchor(_ data: Data?) throws -> HKQueryAnchor? {
        guard let data else { return nil }
        do {
            return try NSKeyedUnarchiver.unarchivedObject(
                ofClass: HKQueryAnchor.self,
                from: data
            )
        } catch {
            throw HealthKitMindfulClientError.invalidSavedAnchor
        }
    }

    private nonisolated static func makeSession(
        _ sample: HKCategorySample
    ) -> PrayerCredit.Session {
        PrayerCredit.Session(
            id: sample.uuid.uuidString.lowercased(),
            start: sample.startDate,
            end: sample.endDate
        )
    }
}

enum HealthKitMindfulClientError: Error {
    case healthDataUnavailable
    case mindfulTypeUnavailable
    case invalidSavedAnchor
}

/// HealthKit's legacy observer completion closure predates Swift concurrency.
/// It is system-owned and explicitly designed to be called from the async
/// reconciliation handoff, so this narrow wrapper supplies that annotation.
private final class HealthKitMindfulObserverCompletion: @unchecked Sendable {
    private let block: () -> Void

    init(_ block: @escaping () -> Void) {
        self.block = block
    }

    func call() { block() }
}

struct MindfulHealthDetail: Sendable, Equatable {
    let sampleID: String
    let start: Date
    let end: Date
    let sourceName: String
    let sourceBundle: String
    let device: String?
}
