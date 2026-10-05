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
            XCTAssertTrue(text.contains(source == "none" ? "full xp for now" : "about 22/100"), text)
            XCTAssertTrue(text.contains("next time you open"), text)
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
            XCTAssertNotNil(text.range(of: source == "none" ? "full xp for now" : "about\\s*22/100",
                options: .regularExpression), text)
            XCTAssertTrue(text.contains("next time you open"), text)
        }
    }

    func testEnergyReceiptCopyIsRegisteredAndPassesDisplayPolicy() throws {
        let estimated = try decodedOutcome(source: "cachedSnapshot", status: .applied)
        let provisional = try decodedOutcome(source: "none", status: .neutralUnavailable)
        let expected = [estimated.headline, estimated.explanation, provisional.headline, provisional.explanation]
        let registered = DisplayCopyRegistry.allDisplayStrings()
            .filter { $0.context == "energyReceipt" }.map(\.text)
        for text in expected {
            XCTAssertTrue(registered.contains(text), text)
            XCTAssertTrue(DisplayCopyPolicy.violations(in: text, context: "energyReceipt").isEmpty, text)
        }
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
