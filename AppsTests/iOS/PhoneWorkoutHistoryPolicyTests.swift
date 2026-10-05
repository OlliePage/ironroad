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

    private func renderedHistory(policy: WorkoutXPFinalizationPolicy?, status: RecoveryEnergyXPStatus,
                                 name: String) async throws -> String {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = WorkoutSummaryPayload(id: "policy-history", title: "Stored workout",
            startedAt: date.addingTimeInterval(-1800), endedAt: date, exerciseCount: 1,
            attributions: status == .pending ? [] : [.init(skill: .chest, xp: 83)], detailsAvailable: true,
            recoveryEnergyDebit: .init(workoutID: "policy-history", occurredAt: date,
                title: "Stored workout", cost: 8, formulaVersion: 1),
            recoveryEnergyXP: .init(status: status, preWorkoutBalance: nil, tier: nil,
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
