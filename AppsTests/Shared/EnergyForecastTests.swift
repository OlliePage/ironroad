import Foundation
import Testing
@testable import Ironroad
import IronroadCore

@Suite("Energy forecast")
struct EnergyForecastTests {
    @Test("With bonuses off, every balance forecasts full XP", arguments: [RecoveryEnergyXPTier.freshLegs, .normal, .lowEnergy, .exhausted])
    func neutral(tier: RecoveryEnergyXPTier) {
        #expect(tier.nextWorkoutHeadline(policy: .immediateNeutral) == "NEXT WORKOUT · FULL XP")
    }

    @Test("With bonuses on, the tiers keep their multipliers")
    func evidence() {
        #expect(RecoveryEnergyXPTier.freshLegs.nextWorkoutHeadline(policy: .energyEvidence) == "FRESH LEGS · 1.10× XP")
        #expect(RecoveryEnergyXPTier.exhausted.nextWorkoutHeadline(policy: .energyEvidence) == "EXHAUSTED · 0.25× XP")
    }

    @Test("Before any workout is stored, nothing is promised")
    func unknown() {
        #expect(RecoveryEnergyXPTier.freshLegs.nextWorkoutHeadline(policy: nil) == nil)
        #expect(EnergyExplainer.howItWorks(policy: nil).hasPrefix("When Energy bonuses are on:"))
    }

    @Test("The explainer says bonuses are off when they are")
    func explainerNeutral() {
        let text = EnergyExplainer.howItWorks(policy: .immediateNeutral)
        #expect(text.contains("Energy bonuses are switched off, so every workout earns full XP."))
        #expect(!text.contains("1.10"))
    }

    private func workout(_ id: String, policy: WorkoutXPFinalizationPolicy?, hasOutcome: Bool = true) -> WorkoutSummaryPayload {
        let outcome = hasOutcome ? RecoveryEnergyXPOutcomePayload(
            status: .neutralUnavailable, preWorkoutBalance: nil, tier: nil,
            multiplier: RecoveryEnergyXPRules.default.normalMultiplier,
            formulaVersion: 1, baseXP: 10, awardedXP: 10, finalizationPolicy: policy) : nil
        return WorkoutSummaryPayload(id: id, title: id, startedAt: nil, endedAt: Date(timeIntervalSince1970: 0),
                                     exerciseCount: 0, attributions: [], detailsAvailable: false,
                                     recoveryEnergyXP: outcome)
    }

    @Test("The card follows the newest workout that saved a policy, passing over rows without one")
    func newestSavedPolicy() {
        let workouts = [
            workout("health-only", policy: nil, hasOutcome: false),
            workout("cached-before-policies", policy: nil),
            workout("newest-scored", policy: .energyEvidence),
            workout("older", policy: .immediateNeutral)
        ]
        #expect(EnergyExplainer.newestSavedPolicy(in: workouts) == .energyEvidence)
        #expect(EnergyExplainer.newestSavedPolicy(in: Array(workouts.dropFirst(3))) == .immediateNeutral)
        #expect(EnergyExplainer.newestSavedPolicy(in: Array(workouts.prefix(2))) == nil)
    }
}
