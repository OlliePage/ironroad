import Foundation
import Testing
@testable import Ironroad
import IronroadCore

@Suite("Energy forecast")
struct EnergyForecastTests {
    @Test("Home hides only the redundant settled immediate receipt")
    func homeReceiptVisibility() {
        func outcome(_ status: RecoveryEnergyXPStatus,
                     policy: WorkoutXPFinalizationPolicy?) -> RecoveryEnergyXPOutcomePayload {
            RecoveryEnergyXPOutcomePayload(status: status, preWorkoutBalance: nil, tier: nil,
                multiplier: RecoveryEnergyXPRules.default.normalMultiplier, formulaVersion: 1, baseXP: 10, awardedXP: 10,
                finalizationPolicy: policy)
        }
        #expect(!outcome(.neutralUnavailable, policy: .immediateNeutral).showsHomeEnergyContext)
        #expect(outcome(.pending, policy: .immediateNeutral).showsHomeEnergyContext)
        #expect(outcome(.neutralUnavailable, policy: .energyEvidence).showsHomeEnergyContext)
        #expect(outcome(.applied, policy: .energyEvidence).showsHomeEnergyContext)
        #expect(outcome(.neutralUnavailable, policy: nil).showsHomeEnergyContext)
    }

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
    @Test func livePolicyOnBeatsSavedNeutral() {
        let policy = EnergyExplainer.effectivePolicy(live: .energyEvidence,
            workouts: [workout("old", policy: .immediateNeutral)])
        #expect(RecoveryEnergyXPCalculator.tier(for: 8).nextWorkoutHeadline(policy: policy) == "EXHAUSTED · 0.25× XP")
    }
    @Test func livePolicyOffBeatsSavedEvidence() {
        let policy = EnergyExplainer.effectivePolicy(live: .immediateNeutral,
            workouts: [workout("old", policy: .energyEvidence)])
        #expect(RecoveryEnergyXPTier.exhausted.nextWorkoutHeadline(policy: policy) == "NEXT WORKOUT · FULL XP")
        #expect(EnergyExplainer.howItWorks(policy: policy).contains("Energy bonuses are switched off"))
    }
    @Test func absentLivePolicyFallsBackToSaved() {
        #expect(EnergyExplainer.effectivePolicy(live: nil,
            workouts: [workout("old", policy: .energyEvidence)]) == .energyEvidence)
        #expect(EnergyExplainer.effectivePolicy(live: nil, workouts: []) == nil)
    }
    @Test func unknownLivePolicyFallsBackToSaved() {
        let payload = WorkoutSyncPayload(configured: true, workoutXPFinalizationPolicy: "future")
        #expect(EnergyExplainer.effectivePolicy(live: payload.liveWorkoutXPFinalizationPolicy,
            workouts: [workout("old", policy: .immediateNeutral)]) == .immediateNeutral)
    }
    @Test func connectionCopyIsRegistered() {
        EnergyExplainer.registerDisplayCopy()
        let copy = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "energyForecast" }.map(\.text)
        #expect(copy.contains("FULL XP FOR NOW"))
        #expect(copy.contains("Connect fully in Settings → Connection to use Energy."))
    }

    @Test func noWriteKeyUnderEvidenceSaysFullXPForNow() {
        #expect(RecoveryEnergyXPTier.exhausted.nextWorkoutHeadline(policy: .energyEvidence, canWrite: false) == "FULL XP FOR NOW")
        #expect(EnergyExplainer.howItWorks(policy: .energyEvidence, canWrite: false).contains("Connect fully in Settings → Connection to use Energy."))
        #expect(RecoveryEnergyXPTier.exhausted.nextWorkoutHeadline(policy: .immediateNeutral, canWrite: false) == "NEXT WORKOUT · FULL XP")
    }

}
