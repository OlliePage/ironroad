import Foundation
import Testing
@testable import IronroadCore

@Suite("Scoring version 6 carries the activity rules")
struct ScoringVersionV6Tests {

    @Test func v6IsRegistered() {
        // v6 was current from 28 September 2026 until v7 (pre-session best);
        // workouts stamped v6 keep replaying under it.
        #expect(ScoringVersion.supported(id: 6) == .v6)
    }

    @Test func v6IsV5PlusActivityRules() {
        let v5 = ScoringVersion.v5
        let v6 = ScoringVersion.v6
        #expect(v6.id == 6)
        #expect(v6.lifting == v5.lifting)
        #expect(v6.levelMultiplierCoefficient == v5.levelMultiplierCoefficient)
        #expect(v6.strengthExponent == v5.strengthExponent)
        #expect(v6.skillsTakingLevelMultiplier == v5.skillsTakingLevelMultiplier)
        #expect(v6.muscleMemory == v5.muscleMemory)
        #expect(v6.decay == v5.decay)
        #expect(v6.cardio == v5.cardio)
        #expect(v6.activity == .v6)
    }

    @Test func earlierVersionsHaveNoActivityRules() {
        for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5] {
            #expect(version.activity == nil, "v\(version.id) must stay frozen")
        }
    }

    @Test func everyActivityOutsideFlexibilityHasARegistryEntry() {
        let rules = ActivityScoring.Rules.v6
        for activity in ActivityType.allCases where activity != .pilates && activity != .yoga {
            #expect(rules.registry[activity] != nil, "\(activity) has no v6 entry")
        }
    }

    /// The signed-off "How a reference minute is priced" table.
    @Test func referenceMinutesArePricedByIntensity() throws {
        let rules = ActivityScoring.Rules.v6
        let cardio = ScoringVersion.v6.cardio
        func rate(_ activity: ActivityType) throws -> Double {
            try #require(rules.registry[activity]?.referenceMinuteXP(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET))
        }
        #expect(try rate(.rowing) == 140)
        #expect(try rate(.running) == 210)
        #expect(try rate(.walking) == 70)
        #expect(try rate(.hiking) == 70)
        #expect(try rate(.swimming) == 140)
        #expect(try rate(.cycling) == 210)
        let cyclingPower = try #require(
            rules.registry[.cycling]?.referenceMinuteXPForPower(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET)
        )
        #expect(cyclingPower == 140)
    }

    @Test func rowingReferencePowerIsConcept2AtTwoThirty() throws {
        let watts = try #require(ActivityScoring.Rules.v6.registry[.rowing]?.referenceWatts)
        #expect(abs(watts - 103.7037) < 0.001)
    }
}
