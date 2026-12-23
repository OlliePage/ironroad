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
        // A split's day is not a name by itself, so it keeps what it is a day of.
        #expect(WorkoutDisplayTitle.make("Upper - A") == "Upper - A")
        #expect(WorkoutDisplayTitle.make("Push - 2") == "Push - 2")
        #expect(WorkoutDisplayTitle.make("Phase 1 - Upper - B (deload)") == "Phase 1 - Upper - B")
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

    @Test func onlyProvenDeadlineReceiptsUseTheConciseExplanation() throws {
        func outcome(status: RecoveryEnergyXPStatus = .neutralUnavailable,
                     policy: WorkoutXPFinalizationPolicy? = .energyEvidence,
                     source: String? = nil, reason: String? = "readingDeadlinePassed",
                     awarded: Double = 120, version: Int = 1) -> RecoveryEnergyXPOutcomePayload {
            .init(status: status, preWorkoutBalance: nil, tier: nil,
                  multiplier: .init(numerator: 1, denominator: 1), formulaVersion: version,
                  baseXP: 120, awardedXP: awarded, finalizationPolicy: policy,
                  evidenceSource: source, neutralReason: reason)
        }
        let proven = outcome()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(proven)
        #expect(proven.receiptCopy.explanation == "Energy timed out. Full XP.")
        #expect(proven.receiptCopy.multiplier == "×1.00")
        #expect(try encoder.encode(proven) == before)
        for unproven in [outcome(policy: nil), outcome(policy: .immediateNeutral),
                         outcome(source: "none"), outcome(source: "cached"),
                         outcome(source: "phoneUnavailable"), outcome(source: "futureSource"),
                         outcome(reason: nil), outcome(reason: "futureReason"),
                         outcome(awarded: 119), outcome(version: 999), outcome(status: .applied)] {
            #expect(unproven.receiptCopy.explanation == nil)
        }
    }

    @Test func deadlineMetadataDoesNotReplacePendingCopy() {
        for policy in [WorkoutXPFinalizationPolicy.energyEvidence, .immediateNeutral] {
            let pending = RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil,
                tier: nil, multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
                baseXP: 120, awardedXP: 120, finalizationPolicy: policy,
                neutralReason: "readingDeadlinePassed")
            #expect(pending.receiptCopy.explanation == (policy == .immediateNeutral
                ? "Your workout is being processed." : "Base XP is recorded while Energy is checked."))
        }
    }
}
