import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneWorkoutHistoryPolicyTests: XCTestCase {
    func testCurrentNeutralForecastKeepsSavedReducedWorkoutReceipt() async throws {
        let forecast = try XCTUnwrap(EnergyExplainer.forecastHeadline(balance: 0,
            published: .published(policy: .immediateNeutral), fallback: .energyEvidence, canWrite: true))
        XCTAssertEqual(forecast, "NEXT WORKOUT · FULL XP")
        let outcome = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        let host = try WorkoutViewHost(PhoneWorkoutXPContext(debit: nil, outcome: outcome))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "saved-workout-versus-current-forecast",
            until: { $0.contains("0.75") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("workout xp"), text)
        XCTAssertTrue(text.contains("0.75"), text)
        XCTAssertFalse(text.contains("next workout"), text)
        XCTAssertEqual(outcome.receiptCopy.explanation, nil)
    }

    func testSettledImmediateHistoryShowsNoRestatingNoticeAndNoEnergyCost() async throws {
        let text = try await renderedHistory(policy: .immediateNeutral, status: .neutralUnavailable,
            name: "immediate-history")
        XCTAssertFalse(text.contains("workout xp recorded"), text)
        XCTAssertFalse(text.contains("xp was added when this workout arrived"), text)
        XCTAssertFalse(text.contains("energy cost") || text.contains("recovery details"), text)
    }

    func testLegacyAndEvidenceHistoryShowOnlyTheMultiplier() async throws {
        for policy: WorkoutXPFinalizationPolicy? in [nil, .energyEvidence] {
            for status: RecoveryEnergyXPStatus in [.pending, .neutralUnavailable] {
                let text = try await renderedHistory(policy: policy, status: status,
                    name: "evidence-history-\(policy?.rawValue ?? "legacy")-\(status.rawValue)")
                XCTAssertTrue(text.contains("energy cost"), text)
                XCTAssertEqual(text.contains("1.00"), status == .neutralUnavailable, text)
                XCTAssertFalse(text.contains("verif") || text.contains("recovery details"), text)
                XCTAssertFalse(text.contains("workout xp recorded"), text)
            }
        }
    }

    func testImmediatePendingHistoryDoesNotAskForEnergyVerification() async throws {
        let text = try await renderedHistory(policy: .immediateNeutral, status: .pending,
            name: "immediate-history-processing")
        XCTAssertTrue(text.contains("your workout is being processed"), text)
        XCTAssertFalse(text.contains("energy") || text.contains("evidence"), text)
    }

    func testMultiplierLabelsUseTwoDecimalsAndTierColour() {
        let cases: [(RecoveryEnergyXPTier, Int, Int, String)] = [
            (.freshLegs, 11, 10, "\u{00D7}1.10"), (.normal, 1, 1, "\u{00D7}1.00"),
            (.lowEnergy, 3, 4, "\u{00D7}0.75"), (.exhausted, 1, 4, "\u{00D7}0.25")]
        for (tier, numerator, denominator, label) in cases {
            let outcome = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: 80, tier: tier,
                multiplier: .init(numerator: numerator, denominator: denominator), formulaVersion: 1,
                baseXP: 1234.5, awardedXP: 1543.2, finalizationPolicy: nil)
            XCTAssertEqual(outcome.multiplierLabel, label)
            XCTAssertEqual(outcome.multiplierColour, outcome.colour)
        }
    }

    func testPendingMultiplierIsAMutedDash() {
        let outcome = RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil, tier: nil,
            multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
            baseXP: 452, awardedXP: 452, finalizationPolicy: .energyEvidence)
        XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}\u{2014}")
        XCTAssertEqual(outcome.multiplierColour, IronroadStyle.muted)
    }

    func testCachedEstimateReceiptIsOnlyTheMultiplierAtEveryBalance() {
        for balance in [0, 22, 89, 100] {
            let tier = RecoveryEnergyXPCalculator.tier(for: balance)
            let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier)
            let outcome = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: balance,
                tier: tier, multiplier: multiplier, formulaVersion: 1, baseXP: 452,
                awardedXP: multiplier.applying(to: 452), finalizationPolicy: .energyEvidence,
                evidenceSource: "cachedSnapshot")
            XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}" + String(format: "%.2f", multiplier.value))
            for banned in ["Started at", "\u{2192}", "ORIGINAL", "/100"] {
                XCTAssertFalse(outcome.multiplierLabel.contains(banned), banned)
            }
        }
    }

    func testProvisionalReceiptIsFullXPMultiplier() throws {
        let outcome = try decodedOutcome(source: "none", status: .neutralUnavailable)
        XCTAssertEqual(outcome.multiplierLabel, "\u{00D7}1.00")
        XCTAssertEqual(outcome.multiplierColour, IronroadStyle.cream)
    }

    func testEvidenceSourceDoesNotChangeTheMultiplier() throws {
        for source: String? in [nil, "futureSource", "cachedSnapshot"] {
            let applied = try decodedOutcome(source: source, status: .applied)
            XCTAssertEqual(applied.multiplierLabel, "\u{00D7}0.75")
        }
    }

    func testCachedAndProvisionalHistoryRenderTheirMultiplierWithoutAnEnergyDebit() async throws {
        for (source, status, shown) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied, "0.75"),
                                        ("none", RecoveryEnergyXPStatus.neutralUnavailable, "1.00")] {
            let outcome = try decodedOutcome(source: source, status: status)
            let host = try WorkoutViewHost(PhoneWorkoutXPContext(debit: nil, outcome: outcome))
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "energy-history-\(source)",
                until: { $0.contains(shown) })
                .replacingOccurrences(of: "\u{0440}", with: "p")
            XCTAssertTrue(text.contains(shown), text)
            XCTAssertFalse(text.contains("started at") || text.contains("original") || text.contains("/100"), text)
            XCTAssertFalse(text.contains("energy cost"), text)
        }
    }

    func testCachedAndProvisionalHistoryKeepEnergyCostAndRenderMultiplier() async throws {
        for (source, status, shown) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied, "0.75"),
                                        ("none", RecoveryEnergyXPStatus.neutralUnavailable, "1.00")] {
            let outcome = try decodedOutcome(source: source, status: status)
            let text = try await renderedHistory(policy: .energyEvidence, status: status,
                name: "energy-history-with-debit-\(source)", outcome: outcome)
            XCTAssertTrue(text.contains("energy cost"), text)
            XCTAssertTrue(text.contains(shown), text)
            XCTAssertFalse(text.contains("started at") || text.contains("original") || text.contains("/100"), text)
        }
    }

    func testEnergyChecksDoNotChangeTheOriginalMultiplier() throws {
        for source in ["serverReestimate", "phoneAttestation"] {
            let original = try decodedOutcome(source: "cachedSnapshot", status: .applied)
            let checked = RecoveryEnergyXPOutcomePayload(status: original.status,
                preWorkoutBalance: original.preWorkoutBalance, tier: original.tier,
                multiplier: original.multiplier, formulaVersion: original.formulaVersion,
                baseXP: original.baseXP, awardedXP: original.awardedXP,
                finalizationPolicy: original.finalizationPolicy, evidenceSource: original.evidenceSource,
                energyChecks: [.init(id: "check", checkedAt: Date(), source: source, fromTier: .lowEnergy,
                    toTier: .normal, fromBalance: 22, fromProvisional: false, toBalance: 48,
                    xpChange: 113, levelKept: false)])
            XCTAssertEqual(checked.multiplierLabel, original.multiplierLabel)
            XCTAssertEqual(checked.awardedXP, original.awardedXP)
        }
    }

    func testEnergyReceiptCopyIsRegisteredAndPassesDisplayPolicy() throws {
        let labels = try [decodedOutcome(source: "cachedSnapshot", status: .applied),
            decodedOutcome(source: "none", status: .neutralUnavailable),
            RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil, tier: nil,
                multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
                baseXP: 452, awardedXP: 452, finalizationPolicy: .energyEvidence)].map(\.multiplierLabel)
        let registered = DisplayCopyRegistry.allDisplayStrings()
            .filter { $0.context == "energyReceipt" }.map(\.text)
        for text in labels + [EnergyExplainer.fullXPForNow] {
            XCTAssertTrue(registered.contains(text), text)
            XCTAssertTrue(DisplayCopyPolicy.violations(in: text, context: "energyReceipt").isEmpty, text)
        }
    }

    func testEnergyCheckRowsRenderSignedChangesWithoutClipping() async throws {
        let checks: [RecoveryEnergyCheckPayload] = [
            .init(id: "up", checkedAt: Date(), source: "phoneAttestation", fromTier: .lowEnergy, toTier: .normal,
                  fromBalance: 22, toBalance: 48, xpChange: 113.08, levelKept: false),
            .init(id: "down", checkedAt: Date(), source: "serverReestimate", fromTier: .normal, toTier: .exhausted,
                  fromBalance: 44, fromProvisional: false, toBalance: 7, xpChange: -186.1, levelKept: true),
            .init(id: "zero", checkedAt: Date(), source: "serverReestimate", fromTier: nil, toTier: .exhausted,
                  fromProvisional: true, toBalance: 7, xpChange: 0, levelKept: true),
            .init(id: "down-uncapped", checkedAt: Date(), source: "phoneAttestation", fromTier: .normal, toTier: .exhausted,
                  fromBalance: 44, toBalance: 7, xpChange: -240, levelKept: false)
        ]
        XCTAssertEqual(checks[0].historyLine, "Energy check · started at 48, not about 22 · +113 XP")
        XCTAssertEqual(checks[1].historyLine, "Energy check · started at about 7, not about 44 · −186 XP · level kept")
        XCTAssertEqual(checks[0].historyDirection, .increase)
        XCTAssertEqual(checks[1].historyDirection, .decrease)
        XCTAssertEqual(checks[2].historyDirection, .unchanged)
        let host = try WorkoutViewHost(VStack(spacing: 14) {
            ForEach(checks) { PhoneEnergyCheckRow(check: $0) }
        }.padding(16).frame(width: 320).background(IronroadStyle.background))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "task12-energy-check-up-down-zero", until: { $0.contains("186") && $0.contains("240") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("113"), text)
        XCTAssertTrue(text.contains("186"), text)
        XCTAssertTrue(text.contains("about 44"), text)
        XCTAssertNotNil(text.range(of: "le[vy]el\\s*kept", options: .regularExpression), text)
    }

    func testSkillHistoryRowsShowSignedCheckAndOrdinaryAdjustment() async throws {
        let rows: [SkillLedgerEntryPayload] = [
            .init(id: "down", workoutID: "w", workoutTitle: "Energy check", occurredAt: Date(), exerciseIndex: nil,
                exerciseTitle: nil, setCount: 0, xp: -186, kind: "energy_check", detailsAvailable: false,
                energyCheck: .init(id: "down", checkedAt: Date(), source: "phoneAttestation", fromTier: .normal,
                    toTier: .exhausted, fromBalance: 44, toBalance: 7, xpChange: -186, levelKept: true)),
            .init(id: "adjustment", workoutID: "projection:4", workoutTitle: "Progression adjustment", occurredAt: Date(),
                exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: -42, kind: "projection_adjustment", detailsAvailable: false)
        ]
        let host = try WorkoutViewHost(VStack(spacing: 14) {
            ForEach(rows) { PhoneSkillLedgerEntryRow(entry: $0, skill: .chest) }
        }.padding(16).frame(width: 320).background(IronroadStyle.background))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "task12-skill-history-signed", until: { $0.contains("186") })
            .replacingOccurrences(of: "\u{0440}", with: "p")
        XCTAssertTrue(text.contains("186"), text)
        XCTAssertTrue(text.contains("42"), text)
        XCTAssertNotNil(text.range(of: "le[vy]el\\s*kept", options: .regularExpression), text)
        XCTAssertFalse(text.contains("+186") || text.contains("+42"), text)
        XCTAssertEqual(EnergyHistoryPresentation.signedXP(0), "0")
    }

    func testEnergyHistoryCopyIsRegisteredAndPassesDisplayPolicy() {
        _ = EnergyHistoryPresentation.registration
        let strings = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "energyHistory" }
        XCTAssertGreaterThan(strings.count, 10)
        for string in strings { XCTAssertTrue(DisplayCopyPolicy.violations(in: string.text, context: string.context).isEmpty, string.text) }
    }

    private func decodedOutcome(source: String?, status: RecoveryEnergyXPStatus,
                                policy: WorkoutXPFinalizationPolicy? = .energyEvidence) throws
        -> RecoveryEnergyXPOutcomePayload {
        let applied = status == .applied
        let outcome = RecoveryEnergyXPOutcomePayload(status: status,
            preWorkoutBalance: applied ? 22 : nil, tier: applied ? .lowEnergy : nil,
            multiplier: applied ? .init(numerator: 3, denominator: 4) : .init(numerator: 1, denominator: 1),
            formulaVersion: 1, baseXP: 452, awardedXP: applied ? 339 : 452,
            finalizationPolicy: policy, evidenceSource: source)
        return try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self,
            from: JSONEncoder().encode(outcome)).validated()
    }

    private func renderedHistory(policy: WorkoutXPFinalizationPolicy?, status: RecoveryEnergyXPStatus,
                                 name: String, outcome: RecoveryEnergyXPOutcomePayload? = nil) async throws -> String {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = WorkoutSummaryPayload(id: "policy-history", title: "Stored workout",
            startedAt: date.addingTimeInterval(-1800), endedAt: date, exerciseCount: 1,
            attributions: status == .pending ? [] : [.init(skill: .chest, xp: outcome?.awardedXP ?? 83)], detailsAvailable: true,
            recoveryEnergyDebit: .init(workoutID: "policy-history", occurredAt: date,
                title: "Stored workout", cost: 8, formulaVersion: 1),
            recoveryEnergyXP: outcome ?? .init(status: status, preWorkoutBalance: nil, tier: nil,
                multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
                baseXP: 83, awardedXP: 83, finalizationPolicy: policy))
        // Exercise the real decoded history payload and row. Its stored policy
        // alone decides how a saved workout's finalization is explained.
        let payload = try JSONDecoder().decode(WorkoutListPayload.self,
            from: JSONEncoder().encode(WorkoutListPayload(workouts: [summary])))
        let model = fixture.history(api: ControlledWorkoutRead(payload))
        await model.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model))
        defer { host.close() }
        try await Task.sleep(for: .milliseconds(350))
        // The house pixel face's p reads to OCR as a Cyrillic р
        // (PhoneLevelUpPresentationTests narrows the same confusable).
        return try host.renderedText(test: self, name: name)
            .replacingOccurrences(of: "\u{0440}", with: "p")
    }
}
