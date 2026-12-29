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

    @Test func malformedTableDoesNotDiscardSyncOrLegacyPolicy() throws {
        for table in [#"{"bands":"wrong"}"#, #"{"policy":"future"}"#, "42", "null"] {
            let json = legacy.dropLast() + #", "workoutXPFinalizationPolicy":"immediateNeutral", "workoutXPPolicy":"# + table + "}"
            let payload = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(json.utf8))
            #expect(payload.liveWorkoutXPPolicy == nil)
            #expect(payload.liveWorkoutXPFinalizationPolicy == .immediateNeutral)
            #expect(payload.queuedCount == 2)
        }
    }

    @Test func currentTableWinsOverOlderPolicyField() throws {
        let table = String(decoding: try JSONEncoder().encode(WorkoutXPPolicyPayload.published(policy: .immediateNeutral)), as: UTF8.self)
        let json = legacy.dropLast() + #", "workoutXPFinalizationPolicy":"energyEvidence", "workoutXPPolicy":"# + table + "}"
        let payload = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(json.utf8))
        #expect(payload.liveWorkoutXPFinalizationPolicy == .immediateNeutral)
        #expect(payload.liveWorkoutXPPolicy?.forecastHeadline(balance: 0) == "NEXT WORKOUT · FULL XP")
    }

    @Test(arguments: [WorkoutXPFinalizationPolicy.immediateNeutral, .energyEvidence])
    func policyRoundTripPreservesStatus(policy: WorkoutXPFinalizationPolicy) throws {
        let original = try JSONDecoder().decode(WorkoutSyncPayload.self, from: Data(legacy.utf8))
        let updated = original.withLivePolicy(policy)
        let decoded = try JSONDecoder().decode(WorkoutSyncPayload.self, from: JSONEncoder().encode(updated))
        #expect(decoded.liveWorkoutXPFinalizationPolicy == policy)
        #expect(decoded.liveWorkoutXPPolicy == .published(policy: policy))
        #expect(decoded.queuedCount == 2)
        #expect(decoded.processingCount == 1)
        #expect(decoded.failedCount == 3)
        #expect(decoded.scanPending)
        #expect(decoded.schemaVersion == 1)
    }
}
