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
}
