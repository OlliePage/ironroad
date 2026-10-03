import Foundation
import Testing

@testable import IronroadCore

/// Audit PC7 (F05, F15, F42): the Energy forecast and the workout outcome
/// copy are read from the server's published policy, never from a table the
/// app hard-codes.
@Suite("Published workout XP policy")
struct WorkoutXPPolicyTests {
    private static let neutral = WorkoutXPPolicyPayload.published(policy: .immediateNeutral)
    private static let evidence = WorkoutXPPolicyPayload.published(policy: .energyEvidence)
    private static let multiplierFigures = ["1.10", "0.75", "0.25", "0.5", "1.1"]

    // MARK: - The guard: a neutral policy never promises a multiplier

    @Test("Under a neutral policy, every balance from 0 to 100 forecasts exactly full XP")
    func neutralForecastIsFullAtEveryBalance() {
        for balance in 0...100 {
            let forecast = RecoveryEnergyForecast(balance: balance, policy: Self.neutral)
            #expect(forecast.multiplier?.isFull == true, "balance \(balance)")
            #expect(forecast.multiplier?.displayText == "1.00", "balance \(balance)")
            #expect(forecast.effectiveTier == nil, "balance \(balance)")
            #expect(forecast.headline == RecoveryEnergyForecast.fullXPHeadline, "balance \(balance)")
            for figure in Self.multiplierFigures {
                #expect(forecast.headline?.contains(figure) == false, "balance \(balance)")
            }
        }
    }

    @Test("Under a neutral policy, the explainer says bonuses are off and quotes no multiplier")
    func neutralExplainerQuotesNoMultiplier() {
        let text = RecoveryEnergyForecast.explainer(policy: Self.neutral)
        #expect(text.contains("Energy bonuses are switched off, so every workout earns full XP."))
        #expect(!text.contains("×"))
        for figure in Self.multiplierFigures {
            #expect(!text.contains(figure))
        }
    }

    @Test("A neutral published table pays 1.00× in every row and covers every balance once")
    func neutralTableShape() {
        #expect(Self.neutral.isValid)
        #expect(Self.neutral.isNeutral)
        #expect(Self.neutral.tiers.allSatisfy { $0.multiplier.displayText == "1.00" })
    }

    // MARK: - Evidence policy keeps the scored tiers

    @Test("Under the evidence policy the forecast follows formula v1's boundaries")
    func evidenceForecastBoundaries() {
        let cases: [(Int, String)] = [
            (100, "FRESH LEGS · 1.10× XP"),
            (99, RecoveryEnergyForecast.fullXPHeadline),
            (30, RecoveryEnergyForecast.fullXPHeadline),
            (29, "LOW ENERGY · 0.75× XP"),
            (10, "LOW ENERGY · 0.75× XP"),
            (9, "EXHAUSTED · 0.25× XP"),
            (0, "EXHAUSTED · 0.25× XP")
        ]
        for (balance, headline) in cases {
            #expect(RecoveryEnergyForecast(balance: balance, policy: Self.evidence).headline == headline)
        }
        #expect(Self.evidence.isValid)
        #expect(!Self.evidence.isNeutral)
    }

    @Test("Every evidence row's multiplier is the calculator's, so table and award cannot drift")
    func evidenceTableMatchesCalculator() {
        for balance in 0...100 {
            let tier = RecoveryEnergyXPCalculator.tier(for: balance)
            #expect(Self.evidence.row(forBalance: balance)?.tier == tier)
            #expect(Self.evidence.row(forBalance: balance)?.multiplier
                == RecoveryEnergyXPCalculator.multiplier(for: tier))
        }
    }

    @Test("The evidence explainer is written from the table")
    func evidenceExplainer() {
        let text = RecoveryEnergyForecast.explainer(policy: Self.evidence)
        #expect(text.contains("100 earns 1.10× XP; 30–99 earns full XP; 10–29 earns 0.75× XP; and below 10 earns 0.25× XP."))
    }

    @Test("With no policy known the forecast promises nothing")
    func unknownPolicyPromisesNothing() {
        let forecast = RecoveryEnergyForecast(balance: 100, policy: nil)
        #expect(forecast.headline == nil)
        #expect(forecast.multiplier == nil)
        #expect(RecoveryEnergyForecast.explainer(policy: nil).hasPrefix("When Energy bonuses are on:"))
    }

    @Test("Multipliers render to two places from integer arithmetic")
    func multiplierText() {
        #expect(RecoveryEnergyXPMultiplier(numerator: 11, denominator: 10).displayText == "1.10")
        #expect(RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1).displayText == "1.00")
        #expect(RecoveryEnergyXPMultiplier(numerator: 3, denominator: 4).displayText == "0.75")
        #expect(RecoveryEnergyXPMultiplier(numerator: 1, denominator: 4).displayText == "0.25")
        #expect(RecoveryEnergyXPMultiplier(numerator: 105, denominator: 100).displayText == "1.05")
    }

    // MARK: - Malformed tables and the older-server fallback

    @Test("A table with a gap, an overlap or a zero denominator is not trusted")
    func malformedTablesAreInvalid() throws {
        let full = RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1)
        let gap = WorkoutXPPolicyPayload(finalizationPolicy: .immediateNeutral, formulaVersion: 1, tiers: [
            .init(tier: .normal, minimumBalance: 10, maximumBalance: 100, multiplier: full)
        ])
        let overlap = WorkoutXPPolicyPayload(finalizationPolicy: .immediateNeutral, formulaVersion: 1, tiers: [
            .init(tier: .normal, minimumBalance: 0, maximumBalance: 100, multiplier: full),
            .init(tier: .freshLegs, minimumBalance: 100, maximumBalance: 100, multiplier: full)
        ])
        let zero = try JSONDecoder().decode(WorkoutXPPolicyPayload.self, from: Data("""
            {"finalizationPolicy":"energyEvidence","formulaVersion":1,"tiers":[
              {"tier":"normal","minimumBalance":0,"maximumBalance":100,
               "multiplier":{"numerator":1,"denominator":0}}]}
            """.utf8))
        #expect(!gap.isValid)
        #expect(!overlap.isValid)
        #expect(!zero.isValid)
        // An untrusted table falls back exactly as an absent one does.
        #expect(WorkoutXPPolicyPayload.resolved(published: zero, newestSavedPolicy: nil) == nil)
    }

    @Test("An older server's list falls back to the newest workout's saved policy, then to nothing")
    func olderServerFallback() {
        #expect(WorkoutXPPolicyPayload.resolved(published: Self.evidence, newestSavedPolicy: .immediateNeutral)
            == Self.evidence)
        #expect(WorkoutXPPolicyPayload.resolved(published: nil, newestSavedPolicy: .immediateNeutral)
            == Self.neutral)
        #expect(WorkoutXPPolicyPayload.resolved(published: nil, newestSavedPolicy: nil) == nil)
    }

    // MARK: - Wire compatibility

    @Test("A workout list from an older server decodes with no policy")
    func olderServerListDecodes() throws {
        let list = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(#"{"workouts":[]}"#.utf8))
        #expect(list.workouts.isEmpty)
        #expect(list.xpPolicy == nil)
    }

    @Test("A policy this build cannot read never costs the player their log")
    func unknownPolicyKeepsTheList() throws {
        let json = #"{"workouts":[],"xpPolicy":{"finalizationPolicy":"somethingNew","formulaVersion":2,"tiers":[]}}"#
        let list = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(json.utf8))
        #expect(list.workouts.isEmpty)
        #expect(list.xpPolicy == nil)
    }

    @Test("The published policy round-trips, and a list without one encodes no key")
    func roundTrip() throws {
        let published = WorkoutListPayload(workouts: [], xpPolicy: Self.neutral)
        let decoded = try JSONDecoder().decode(
            WorkoutListPayload.self, from: JSONEncoder().encode(published)
        )
        #expect(decoded == published)
        let bare = String(decoding: try JSONEncoder().encode(WorkoutListPayload(workouts: [])), as: UTF8.self)
        #expect(!bare.contains("xpPolicy"))
    }

    // MARK: - The one outcome copy

    private func outcome(
        _ status: RecoveryEnergyXPStatus,
        saved: WorkoutXPFinalizationPolicy?,
        tier: RecoveryEnergyXPTier? = nil
    ) -> RecoveryEnergyXPOutcomePayload {
        let multiplier = tier.map { RecoveryEnergyXPCalculator.multiplier(for: $0) }
            ?? RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1)
        let balance: Int? = switch tier {
        case .freshLegs: 100
        case .normal: 50
        case .lowEnergy: 20
        case .exhausted: 0
        case nil: nil
        }
        return RecoveryEnergyXPOutcomePayload(
            status: status,
            preWorkoutBalance: balance,
            tier: tier,
            multiplier: multiplier,
            formulaVersion: 1,
            baseXP: 1_000,
            awardedXP: multiplier.applying(to: 1_000),
            finalizationPolicy: saved
        )
    }

    @Test("Under a neutral policy no outcome copy says 'unavailable' or 'evidence'")
    func neutralOutcomeCopyGuard() {
        let saved: [WorkoutXPFinalizationPolicy?] = [nil, .energyEvidence, .immediateNeutral]
        var outcomes: [RecoveryEnergyXPOutcomePayload] = []
        for policy in saved {
            outcomes.append(outcome(.pending, saved: policy))
            outcomes.append(outcome(.neutralUnavailable, saved: policy))
            for tier in RecoveryEnergyXPTier.allCases {
                outcomes.append(outcome(.applied, saved: policy, tier: tier))
            }
        }
        for item in outcomes {
            let copy = item.copy(currentPolicy: .immediateNeutral)
            for text in [copy.headline, copy.explanation, copy.pendingHistoryExplanation ?? ""] {
                #expect(!text.lowercased().contains("unavailable"), "\(item)")
                #expect(!text.lowercased().contains("evidence"), "\(item)")
            }
        }
    }

    @Test("A legacy row saved before v33 reads as an ordinary award once the deployment is neutral")
    func legacyRowIsNormalised() {
        let legacy = outcome(.neutralUnavailable, saved: .energyEvidence)
        let neutral = legacy.copy(currentPolicy: .immediateNeutral)
        #expect(neutral.headline == "WORKOUT XP RECORDED")
        #expect(neutral.isNeutral)
        // With bonuses on, the same row still tells the truth about itself.
        let evidence = legacy.copy(currentPolicy: .energyEvidence)
        #expect(evidence.headline == "ENERGY UNAVAILABLE · BASE XP")
        #expect(!evidence.isNeutral)
    }

    @Test("An applied outcome shows the multiplier it paid, from its own stored fraction")
    func appliedOutcomeShowsWhatItPaid() {
        let exhausted = outcome(.applied, saved: .energyEvidence, tier: .exhausted)
        let copy = exhausted.copy(currentPolicy: .immediateNeutral)
        #expect(copy.headline == "EXHAUSTED · 0.25× XP")
        #expect(copy.explanation == "Started at 0/100 Energy · 1,000 → 250 XP")
        #expect(!copy.isNeutral)
    }

    @Test("A workout saved neutral reads neutral even when the policy is unknown")
    func savedNeutralWithoutCurrentPolicy() {
        #expect(outcome(.pending, saved: .immediateNeutral).copy(currentPolicy: nil).headline
            == "WORKOUT XP PROCESSING")
        #expect(outcome(.neutralUnavailable, saved: .immediateNeutral).copy(currentPolicy: nil).headline
            == "WORKOUT XP RECORDED")
    }
}
