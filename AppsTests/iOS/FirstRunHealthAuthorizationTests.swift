import HealthKit
import Testing
@testable import Ironroad

@MainActor
@Suite("First-run Health permission union")
struct FirstRunHealthAuthorizationTests {
    @Test("One request contains every selected client type and no unselected category")
    func oneUnion() async throws {
        var calls: [Set<HKObjectType>] = []
        try await HealthKitFirstRunAuthorizer.requestRead(for: FirstRunHealthSource.allCases,
            isAvailable: true, authorize: { calls.append($0) })
        var expected = HealthKitWorkoutClient.readAuthorizationTypes
        expected.insert(HKCategoryType(.mindfulSession))
        expected.insert(HKCategoryType(.sleepAnalysis))
        expected.insert(HKQuantityType(.bodyMass))
        #expect(calls == [expected])
    }
    @Test("Read-only setup asks only for the locally supported sleep source")
    func readOnly() async throws {
        var choices = FirstRunHealthChoice(canWrite: false)
        for source in FirstRunHealthSource.allCases { choices.set(source, on: true) }
        var calls: [Set<HKObjectType>] = []
        try await HealthKitFirstRunAuthorizer.requestRead(for: choices.orderedChosen,
            isAvailable: true, authorize: { calls.append($0) })
        #expect(calls == [[HKCategoryType(.sleepAnalysis)]])
    }
    @Test("Empty selection or unavailable Health never opens a sheet")
    func noSheet() async throws {
        var calls = 0
        try await HealthKitFirstRunAuthorizer.requestRead(for: [], isAvailable: true,
            authorize: { _ in calls += 1 })
        try await HealthKitFirstRunAuthorizer.requestRead(for: FirstRunHealthSource.allCases,
            isAvailable: false, authorize: { _ in calls += 1 })
        #expect(calls == 0)
    }
    @Test("Permission failure is propagated without retrying or changing the choices")
    func denied() async throws {
        enum Denied: Error { case denied }
        var choices = FirstRunHealthChoice(canWrite: true)
        for source in FirstRunHealthSource.allCases { choices.set(source, on: true) }
        var calls = 0
        do {
            try await HealthKitFirstRunAuthorizer.requestRead(for: choices.orderedChosen,
                isAvailable: true, authorize: { _ in calls += 1; throw Denied.denied })
            Issue.record("Expected the authorization error")
        } catch Denied.denied { }
        #expect(calls == 1)
        #expect(choices.orderedChosen == FirstRunHealthSource.allCases)
    }
}
