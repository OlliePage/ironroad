import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

@MainActor
final class PhoneWorkoutHistoryPolicyTests: XCTestCase {
    func testSettledImmediateHistoryShowsNoRestatingNoticeAndNoEnergyCost() async throws {
        let text = try await renderedHistory(policy: .immediateNeutral, status: .neutralUnavailable,
            name: "immediate-history")
        XCTAssertFalse(text.contains("workout xp recorded"), text)
        XCTAssertFalse(text.contains("xp was added when this workout arrived"), text)
        XCTAssertFalse(text.contains("energy cost") || text.contains("recovery details"), text)
    }

    func testLegacyAndEvidenceHistoryKeepTheirEnergyExplanation() async throws {
        for policy: WorkoutXPFinalizationPolicy? in [nil, .energyEvidence] {
            for status: RecoveryEnergyXPStatus in [.pending, .neutralUnavailable] {
                let text = try await renderedHistory(policy: policy, status: status,
                    name: "evidence-history-\(policy?.rawValue ?? "legacy")-\(status.rawValue)")
                XCTAssertTrue(text.contains("energy cost"), text)
                if status == .pending {
                    XCTAssertTrue(text.contains("energy xp pending"), text)
                    XCTAssertNotNil(text.range(of: "verifies pre-\\s*workout energy",
                                              options: .regularExpression), text)
                } else {
                    XCTAssertTrue(text.contains("recovery details were incomplete"), text)
                }
                XCTAssertFalse(text.contains("workout xp recorded"), text)
            }
        }
    }

    func testImmediatePendingHistoryDoesNotAskForEnergyVerification() async throws {
        let text = try await renderedHistory(policy: .immediateNeutral, status: .pending,
            name: "immediate-history-processing")
        XCTAssertTrue(text.contains("workout xp processing"), text)
        XCTAssertTrue(text.contains("your workout is being processed"), text)
        XCTAssertFalse(text.contains("energy") || text.contains("evidence"), text)
    }

    func testAppliedEnergyLineShowsWholeGroupedXP() {
        let outcome = RecoveryEnergyXPOutcomePayload(status: .applied, preWorkoutBalance: 80, tier: .normal,
            multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1,
            baseXP: 1234.5, awardedXP: 1543.2, finalizationPolicy: nil)
        XCTAssertEqual(outcome.explanation, "Started at 80/100 Energy · 1,234 → 1,543 XP")
    }

    func testCachedEnergyReceiptNamesEstimateAndCheck() throws {
        let outcome = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        XCTAssertEqual(outcome.headline, "LOW ENERGY · 0.75× XP")
        XCTAssertEqual(outcome.explanation,
            "Started at about 22/100 Energy · 452 → 339 XP. Checked next time you open Ironroad.")
    }

    func testProvisionalEnergyReceiptExplainsFullXPForNow() throws {
        let outcome = try decodedOutcome(source: "none", status: .neutralUnavailable)
        XCTAssertEqual(outcome.headline, "FULL XP FOR NOW")
        XCTAssertEqual(outcome.explanation,
            "No Energy reading yet, so you earned full XP. Ironroad checks it next time you open the app.")
    }

    func testUnknownAndLegacySourcesKeepExistingReceiptCopy() throws {
        for source: String? in [nil, "futureSource"] {
            let applied = try decodedOutcome(source: source, status: .applied)
            XCTAssertEqual(applied.headline, "LOW ENERGY · 0.75× XP")
            XCTAssertEqual(applied.explanation, "Started at 22/100 Energy · 452 → 339 XP")
            let neutral = try decodedOutcome(source: source, status: .neutralUnavailable)
            XCTAssertEqual(neutral.headline, "ENERGY UNAVAILABLE · BASE XP")
            XCTAssertEqual(neutral.explanation,
                "Recovery details were incomplete, so no bonus or reduction was applied.")
        }
    }

    func testEvidenceSourceCannotRelabelLegacyOrImmediatePolicy() throws {
        for policy: WorkoutXPFinalizationPolicy? in [nil, .immediateNeutral] {
            let outcome = try decodedOutcome(source: "none", status: .neutralUnavailable, policy: policy)
            XCTAssertEqual(outcome.headline, policy == .immediateNeutral
                ? "WORKOUT XP RECORDED" : "ENERGY UNAVAILABLE · BASE XP")
            XCTAssertFalse(outcome.explanation.contains("for now"))
            XCTAssertFalse(outcome.explanation.contains("checks"))
        }
    }

    func testCachedAndProvisionalHistoryRenderTheirReceiptWithoutAnEnergyDebit() async throws {
        for (source, status) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied),
                                 ("none", RecoveryEnergyXPStatus.neutralUnavailable)] {
            let outcome = try decodedOutcome(source: source, status: status)
            let host = try WorkoutViewHost(PhoneWorkoutXPContext(debit: nil, outcome: outcome))
            defer { host.close() }
            let text = try await host.renderedText(test: self, name: "energy-history-\(source)",
                until: { $0.contains(source == "none" ? "full" : "about") })
                .replacingOccurrences(of: "\u{0440}", with: "p")
            XCTAssertTrue(text.contains(source == "none" ? "original result" : "about 22/100"), text)
            XCTAssertFalse(text.contains("next time you open"), text)
            XCTAssertFalse(text.contains("energy cost"), text)
        }
    }

    func testCachedAndProvisionalHistoryKeepEnergyCostAndRenderReceipt() async throws {
        for (source, status) in [("cachedSnapshot", RecoveryEnergyXPStatus.applied),
                                 ("none", RecoveryEnergyXPStatus.neutralUnavailable)] {
            let outcome = try decodedOutcome(source: source, status: status)
            let text = try await renderedHistory(policy: .energyEvidence, status: status,
                name: "energy-history-with-debit-\(source)", outcome: outcome)
            XCTAssertTrue(text.contains("energy cost"), text)
            XCTAssertNotNil(text.range(of: source == "none" ? "original result" : "about\\s*22/100",
                options: .regularExpression), text)
            XCTAssertFalse(text.contains("next time you open"), text)
        }
    }

    func testHistoricalOriginalUsesPastCopyRegardlessOfOpenServerChecksOrPhoneConfirmation() throws {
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
            XCTAssertEqual(checked.historyHeadline, "ORIGINAL ENERGY ESTIMATE")
            XCTAssertEqual(checked.historyExplanation, "Started at about 22/100 Energy · 452 → 339 XP")
            XCTAssertFalse(checked.historyExplanation.lowercased().contains("confirmed"))
            XCTAssertFalse(checked.historyExplanation.contains("next time"))
            XCTAssertEqual(checked.awardedXP, original.awardedXP)
        }
    }

    func testEnergyReceiptCopyIsRegisteredAndPassesDisplayPolicy() throws {
        let estimated = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        let provisional = try decodedOutcome(source: "none", status: .neutralUnavailable)
        let expected = [estimated.headline, estimated.explanation, provisional.headline, provisional.explanation,
            estimated.historyHeadline, estimated.historyExplanation, provisional.historyHeadline, provisional.historyExplanation]
        let registered = DisplayCopyRegistry.allDisplayStrings()
            .filter { $0.context == "energyReceipt" }.map(\.text)
        for text in expected {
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
