import IronroadCore
import Foundation
import HealthKit
import UIKit

struct HealthKitSleepChanges: Sendable {
    let addedSamples: [SleepRecoverySample]
    let deletedSampleIDs: [String]
    let anchorData: Data?
}

@MainActor
final class HealthKitSleepClient {
    static let shared = HealthKitSleepClient()

    /// The open account's setting, for readers outside the Energy store. It is
    /// held in memory only: opening an account must never change the choices
    /// `SleepRecoverySettingPolicy` saves. Nil until an account has opened.
    static var openAccountHasSleepOn: Bool?

    var changeHandler: (() async -> Void)?

    private let healthStore: HKHealthStore
    private var observerQuery: HKObserverQuery?

    init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The open account's setting. Before one opens, as in a background launch,
    /// whether the player has sleep on for any account.
    static var isRecoveryEnabledInPreferences: Bool {
        openAccountHasSleepOn
            ?? SleepRecoverySettingPolicy(defaults: .standard).isOnForAnyAccount
    }

    func resumeBackgroundObservationIfEnabled() async {
        guard Self.isRecoveryEnabledInPreferences else { return }
        await startObserving()
    }

    func requestSleepReadAuthorization() async throws {
        guard isHealthDataAvailable else {
            throw HealthKitSleepClientError.healthDataUnavailable
        }
        let sleepType = try requiredSleepType()
        try await healthStore.requestAuthorization(
            toShare: [],
            read: [sleepType]
        )
    }

    /// Whether iOS has already put its Health question about sleep to the player
    /// on this phone, whatever they answered: Health never says which. False
    /// when iOS can't tell. This never shows the question itself.
    func sleepAccessWasRequested() async -> Bool {
        guard isHealthDataAvailable, let sleepType = try? requiredSleepType() else { return false }
        let status = try? await healthStore.statusForAuthorizationRequest(
            toShare: [],
            read: [sleepType]
        )
        return status == .unnecessary
    }

    func startObserving() async {
        guard isHealthDataAvailable,
              let sleepType = HKObjectType.categoryType(
                  forIdentifier: .sleepAnalysis
              )
        else { return }

        if observerQuery == nil {
            let query = HKObserverQuery(
                sampleType: sleepType,
                predicate: nil
            ) { [weak self] _, completion, error in
                let completion = HealthKitObserverCompletion(completion)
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
        // always performed by RecoveryEnergyStore even when this request fails.
        try? await healthStore.enableBackgroundDelivery(
            for: sleepType,
            frequency: .immediate
        )
    }

    func stopObserving() async {
        if let observerQuery {
            healthStore.stop(observerQuery)
            self.observerQuery = nil
        }
        guard let sleepType = HKObjectType.categoryType(
            forIdentifier: .sleepAnalysis
        ) else { return }
        try? await healthStore.disableBackgroundDelivery(for: sleepType)
    }

    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitSleepChanges
    {
        guard isHealthDataAvailable else {
            throw HealthKitSleepClientError.healthDataUnavailable
        }
        let sleepType = try requiredSleepType()
        let anchor = try decodeAnchor(anchorData)
        let predicate = HKQuery.predicateForSamples(
            withStart: activationAt,
            end: nil,
            options: []
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HealthKitSleepChanges, Error>) in
            let query = HKAnchoredObjectQuery(
                type: sleepType,
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                let additions: [SleepRecoverySample] = (samples ?? []).compactMap { sample in
                    guard let category = sample as? HKCategorySample else {
                        return nil
                    }
                    return Self.makeDescriptor(category)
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
                continuation.resume(returning: HealthKitSleepChanges(
                    addedSamples: additions,
                    deletedSampleIDs: deletedIDs,
                    anchorData: encodedAnchor
                ))
            }
            healthStore.execute(query)
        }
    }

    /// The `start...end` of every sleep sample overlapping `interval` whose
    /// value maps to `.asleep`, using the same value mapping `changes(after:
    /// since:)` already has. A plain (non-anchored) sample query: this reads
    /// history to exclude one mindful session's sleep overlap, not a change
    /// feed, so it carries no anchor of its own and does not touch the
    /// anchored query above.
    func asleepIntervals(overlapping interval: DateInterval) async throws -> [DateInterval] {
        guard isHealthDataAvailable else {
            throw HealthKitSleepClientError.healthDataUnavailable
        }
        let sleepType = try requiredSleepType()
        let predicate = HKQuery.predicateForSamples(
            withStart: interval.start,
            end: interval.end,
            options: []
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[DateInterval], Error>) in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let intervals: [DateInterval] = (samples ?? []).compactMap { sample in
                    guard let category = sample as? HKCategorySample,
                          category.endDate >= category.startDate,
                          Self.makeDescriptor(category)?.value == .asleep
                    else { return nil }
                    return DateInterval(start: category.startDate, end: category.endDate)
                }
                continuation.resume(returning: intervals)
            }
            healthStore.execute(query)
        }
    }

    private func requiredSleepType() throws -> HKCategoryType {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw HealthKitSleepClientError.sleepTypeUnavailable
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
            throw HealthKitSleepClientError.invalidSavedAnchor
        }
    }

    private nonisolated static func makeDescriptor(
        _ sample: HKCategorySample
    ) -> SleepRecoverySample? {
        let analysis = HKCategoryValueSleepAnalysis(rawValue: sample.value)
        let value: SleepRecoverySampleValue
        let stage: SleepRecoveryStage?
        let hasSleepStage: Bool
        switch analysis {
        case .asleepUnspecified:
            value = .asleep
            stage = nil
            hasSleepStage = false
        case .asleepCore:
            value = .asleep
            stage = .core
            hasSleepStage = true
        case .asleepDeep:
            value = .asleep
            stage = .deep
            hasSleepStage = true
        case .asleepREM:
            value = .asleep
            stage = .rem
            hasSleepStage = true
        case .awake:
            value = .awake
            stage = nil
            hasSleepStage = false
        default:
            // Time-in-bed and unknown future values are not recovery inputs.
            return nil
        }

        let source = sample.sourceRevision.source
        let sourceKey = source.bundleIdentifier.isEmpty
            ? source.name
            : source.bundleIdentifier
        guard !sourceKey.isEmpty else { return nil }

        let productType = sample.sourceRevision.productType ?? ""
        let isAppleWatch = productType.localizedCaseInsensitiveContains("watch")
            || source.name.localizedCaseInsensitiveContains("watch")
        let isUserEntered = sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool
            ?? false

        return SleepRecoverySample(
            id: sample.uuid.uuidString.lowercased(),
            start: sample.startDate,
            end: sample.endDate,
            value: value,
            stage: stage,
            sourceKey: sourceKey,
            isUserEntered: isUserEntered,
            hasSleepStage: hasSleepStage,
            isAppleWatchSource: isAppleWatch
        )
    }
}

enum HealthKitSleepClientError: Error {
    case healthDataUnavailable
    case sleepTypeUnavailable
    case invalidSavedAnchor
}

/// HealthKit's legacy observer completion closure predates Swift concurrency.
/// It is system-owned and explicitly designed to be called from the async
/// reconciliation handoff, so this narrow wrapper supplies that annotation.
private final class HealthKitObserverCompletion: @unchecked Sendable {
    private let block: () -> Void

    init(_ block: @escaping () -> Void) {
        self.block = block
    }

    func call() { block() }
}
