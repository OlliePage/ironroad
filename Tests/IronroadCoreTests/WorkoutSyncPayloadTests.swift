import Foundation
import Testing
@testable import IronroadCore

@Suite("Workout sync policy payload")
struct WorkoutSyncPayloadTests {
    private let legacy = #"{"schemaVersion":1,"configured":false,"queuedCount":2,"processingCount":1,"failedCount":3,"scanPending":true}"#

    @Test func payloadWithoutPolicyDecodes() throws {
        let payload = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(legacy.utf8))
        #expect(payload.liveWorkoutXPFinalizationPolicy == nil)
    }

    @Test func unknownPolicyDecodesAsNil() throws {
        let json = legacy.dropLast() + #", "workoutXPFinalizationPolicy":"somethingNew"}"#
        let payload = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(json.utf8))
        #expect(payload.workoutXPFinalizationPolicy == "somethingNew")
        #expect(payload.liveWorkoutXPFinalizationPolicy == nil)
    }

    @Test(arguments: [WorkoutXPFinalizationPolicy.immediateNeutral, .energyEvidence])
    func policyRoundTripPreservesStatus(policy: WorkoutXPFinalizationPolicy) throws {
        let original = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(legacy.utf8))
        let updated = original.withLivePolicy(policy)
        let decoded = try JSONDecoder().decode(WorkoutSyncPayload.self, from: JSONEncoder().encode(updated))
        #expect(decoded.liveWorkoutXPFinalizationPolicy == policy)
        #expect(decoded.queuedCount == 2)
        #expect(decoded.processingCount == 1)
        #expect(decoded.failedCount == 3)
        #expect(decoded.scanPending)
        #expect(decoded.schemaVersion == 1)
    }
}
