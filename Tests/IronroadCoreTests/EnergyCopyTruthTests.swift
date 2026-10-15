import Foundation
import Testing
@testable import IronroadCore

@Suite("Energy copy truth")
struct EnergyCopyTruthTests {
    @Test(arguments: Array(-25...100))
    func neutralForecastHasNoTier(balance: Int) throws {
        let policy = WorkoutXPPolicyPayload.published(policy: .immediateNeutral)
        #expect(policy.isValid)
        #expect(policy.forecast(balance: balance)?.multiplier == .init(numerator: 1, denominator: 1))
        #expect(policy.forecastHeadline(balance: balance) == "NEXT WORKOUT · FULL XP")
    }

    @Test(arguments: Array(-25...100))
    func publishedTableUsesScoringRules(balance: Int) {
        let policy = WorkoutXPPolicyPayload.published(policy: .energyEvidence)
        let forecast = policy.forecast(balance: balance)
        let tier = RecoveryEnergyXPCalculator.tier(for: balance)
        #expect(forecast?.tier == tier)
        #expect(forecast?.multiplier == RecoveryEnergyXPCalculator.multiplier(for: tier))
        #expect(policy.forecastHeadline(balance: balance)?.hasPrefix("NEXT WORKOUT · ") == true)
    }

    @Test func invalidTablesAreAbsent() throws {
        let valid = WorkoutXPPolicyPayload.published(policy: .energyEvidence)
        let encoded = try JSONEncoder().encode(valid)
        let text = String(decoding: encoded, as: UTF8.self)
        for invalid in [text.replacingOccurrences(of: "energyEvidence", with: "futurePolicy"),
                        text.replacingOccurrences(of: "\"denominator\":10", with: "\"denominator\":0"),
                        text.replacingOccurrences(of: "\"maximumBalance\":100", with: "\"maximumBalance\":99")] {
            #expect(invalid != text)
            let decoded = try JSONDecoder().decode(WorkoutXPPolicyPayload.self, from: Data(invalid.utf8))
            #expect(!decoded.isValid)
            #expect(decoded.forecast(balance: 100) == nil)
        }
    }

    @Test func forecastAndExplanationUsePublishedFractions() {
        let rules = RecoveryEnergyXPRules(freshLegsMultiplier: .init(numerator: 12, denominator: 10))
        let policy = WorkoutXPPolicyPayload.published(policy: .energyEvidence, rules: rules)
        #expect(policy.forecastHeadline(balance: 100) == "NEXT WORKOUT · FRESH LEGS · 1.20× XP")
        #expect(policy.multiplierExplanation?.contains("100 Energy earns 1.20× XP") == true)
    }

    @Test func shortTitleIsDerived() {
        #expect(WorkoutDisplayTitle.make("Reintro - Full Body A (4 to 6 weeks)") == "Full Body A")
        #expect(WorkoutDisplayTitle.make("Programme [old] - Legs (week (one))") == "Legs")
        #expect(WorkoutDisplayTitle.make("Full-Body") == "Full-Body")
        #expect(WorkoutDisplayTitle.make("(Only a qualifier)") == "Workout")
    }

    @Test func savedNeutralOutcomeRemainsNeutral() {
        let outcome = RecoveryEnergyXPOutcomePayload(status: .neutralUnavailable, preWorkoutBalance: nil,
            tier: nil, multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
            baseXP: 120, awardedXP: 120, finalizationPolicy: .immediateNeutral)
        #expect(outcome.receiptCopy.multiplier == "×1.00")
        #expect(outcome.receiptCopy.explanation == nil)
        #expect(!outcome.receiptCopy.multiplier.lowercased().contains("unavailable"))
        #expect(!outcome.receiptCopy.multiplier.lowercased().contains("evidence"))
    }
}
