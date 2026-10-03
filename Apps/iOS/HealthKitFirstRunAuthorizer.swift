import HealthKit

/// One Apple permission sheet for everything the welcome asks for. Each
/// store still makes its own request afterwards, which HealthKit answers
/// without a second sheet because the types are already decided. The type
/// lists are copied from the four HealthKit clients; keep them in step.
@MainActor
enum HealthKitFirstRunAuthorizer {
    static func readTypes(for sources: [FirstRunHealthSource]) -> Set<HKObjectType> {
        var types = Set<HKObjectType>()
        for source in sources {
            switch source {
            case .activity:
                types.formUnion(HealthKitWorkoutClient.readAuthorizationTypes)
            case .mindful:
                if let type = HKObjectType.categoryType(forIdentifier: .mindfulSession) { types.insert(type) }
            case .sleep:
                if let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(type) }
            case .weighIns:
                if let type = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(type) }
            }
        }
        return types
    }

    static func requestRead(for sources: [FirstRunHealthSource]) async throws {
        let types = readTypes(for: sources)
        guard HKHealthStore.isHealthDataAvailable(), !types.isEmpty else { return }
        try await HKHealthStore().requestAuthorization(toShare: [], read: types)
    }
}
