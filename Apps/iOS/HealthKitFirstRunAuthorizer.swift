import HealthKit

/// Reusable permission logic for the deferred first-run presentation. This helper
/// neither enables a source nor changes connection preferences after a failure.
@MainActor
enum HealthKitFirstRunAuthorizer {
    static func readTypes(for sources: [FirstRunHealthSource]) -> Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for source in sources {
            switch source {
            case .activity: types.formUnion(HealthKitWorkoutClient.readAuthorizationTypes)
            case .mindful: types.insert(HKCategoryType(.mindfulSession))
            case .sleep: types.insert(HKCategoryType(.sleepAnalysis))
            case .weighIns: types.insert(HKQuantityType(.bodyMass))
            }
        }
        return types
    }

    static func requestRead(for sources: [FirstRunHealthSource]) async throws {
        try await requestRead(for: sources, isAvailable: HKHealthStore.isHealthDataAvailable()) { types in
            try await HKHealthStore().requestAuthorization(toShare: [], read: types)
        }
    }

    static func requestRead(for sources: [FirstRunHealthSource], isAvailable: Bool,
                            authorize: @MainActor (Set<HKObjectType>) async throws -> Void) async throws {
        guard isAvailable else { return }
        let types = readTypes(for: sources)
        guard !types.isEmpty else { return }
        try await authorize(types)
    }
}
