import Foundation
import Testing
@testable import IronroadCore

@Suite("Mindful award identity")
struct MindfulAwardIdentityTests {
    private let sample = "a1100000-0000-0000-0000-000000000001"
    @Test func stableAndLegacyIdentity() {
        #expect(MindfulAwardIdentity.sampleID(awardID: "derived-\(sample)", creditedSessions: [:]) == sample)
        #expect(MindfulAwardIdentity.sampleID(awardID: "derived-legacy", creditedSessions: [sample: "derived-legacy"]) == sample)
        #expect(MindfulAwardIdentity.sampleID(awardID: "derived-legacy", creditedSessions: [:]) == nil)
    }
    @Test func legacyMapWinsOverRandomUUIDAndAmbiguityFailsClosed() {
        let oldAward = "derived-b2200000-0000-0000-0000-000000000002"
        #expect(MindfulAwardIdentity.sampleID(awardID: oldAward, creditedSessions: [sample: oldAward]) == sample)
        #expect(MindfulAwardIdentity.sampleID(awardID: oldAward, creditedSessions: [sample: oldAward, "c3300000-0000-0000-0000-000000000003": oldAward]) == nil)
        #expect(MindfulAwardIdentity.sampleID(awardID: "derived-legacy", creditedSessions: ["not-a-uuid": "derived-legacy"]) == nil)
        #expect(MindfulAwardIdentity.sampleID(awardID: "workout-\(sample)", creditedSessions: [:]) == nil)
    }
}
