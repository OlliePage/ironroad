import Foundation
import Testing

@testable import IronroadCore

@Suite("Energy workout XP")
struct RecoveryEnergyXPTests {
    @Test("Formula v1 has exact boundary tiers and rational multipliers")
    func exactBoundaries() {
        let cases: [(Int, RecoveryEnergyXPTier, RecoveryEnergyXPMultiplier)] = [
            (100, .freshLegs, .init(numerator: 11, denominator: 10)),
            (99, .normal, .init(numerator: 1, denominator: 1)),
            (30, .normal, .init(numerator: 1, denominator: 1)),
            (29, .lowEnergy, .init(numerator: 3, denominator: 4)),
            (10, .lowEnergy, .init(numerator: 3, denominator: 4)),
            (9, .exhausted, .init(numerator: 1, denominator: 4)),
            (0, .exhausted, .init(numerator: 1, denominator: 4))
        ]

        for (balance, tier, multiplier) in cases {
            #expect(RecoveryEnergyXPCalculator.tier(for: balance) == tier)
            #expect(RecoveryEnergyXPCalculator.multiplier(for: tier) == multiplier)
        }
    }

    @Test("Legacy challenges decode with their own debit as the high-water")
    func legacyChallengeCompatibility() throws {
        let data = Data(#"{"workoutID":"legacy","challenge":"c","debitSequence":7}"#.utf8)
        let challenge = try JSONDecoder().decode(
            RecoveryEnergyXPChallengePayload.self,
            from: data
        )

        #expect(challenge.requiredDebitCursor == 7)
        #expect(challenge.formulaVersion == 1)
        #expect(challenge.energyRulesVersion == 1)
        #expect(challenge.evidenceVersion == 1)
        #expect(challenge.deadlineAt == nil)
        try challenge.validated()
    }

    @Test("Legacy omitted XP versions stay frozen at v1")
    func legacyAttestationVersionCompatibility() throws {
        let data = Data(
            #"{"schemaVersion":1,"workoutID":"legacy","challenge":"c","preWorkoutBalance":100,"energyRulesVersion":1,"storeInstanceID":"store","ledgerRevision":1,"workoutCursor":1,"computedAt":1000,"evidenceStatus":"complete"}"#.utf8
        )
        let attestation = try JSONDecoder().decode(
            RecoveryEnergyXPAttestationPayload.self,
            from: data
        )

        #expect(attestation.formulaVersion == RecoveryEnergyXPRules.v1.formulaVersion)
        #expect(attestation.evidenceVersion == RecoveryEnergyXPRules.v1.evidenceVersion)
        try attestation.validated()
    }

    @Test("Fresh legs is consumed naturally by the first workout debit")
    func freshLegsOnlyAtFullBalance() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let debit = RecoveryEnergyEvent(
            id: "workout:first",
            kind: .workout,
            effectiveAt: now,
            requestedDelta: -8,
            title: "First workout",
            detail: nil,
            sleepDurationSeconds: nil
        )

        #expect(RecoveryEnergyXPCalculator.tier(for: 100) == .freshLegs)
        let after = try RecoveryEnergyLedger.replay([debit]).balance
        #expect(after == 92)
        #expect(RecoveryEnergyXPCalculator.tier(for: after) == .normal)
    }

    @Test("Multipliers apply to base XP without blocking any tier")
    func appliesMultipliers() {
        let base = 120.0
        #expect(RecoveryEnergyXPCalculator.multiplier(for: .freshLegs).applying(to: base) == 132)
        #expect(RecoveryEnergyXPCalculator.multiplier(for: .normal).applying(to: base) == 120)
        #expect(RecoveryEnergyXPCalculator.multiplier(for: .lowEnergy).applying(to: base) == 90)
        #expect(RecoveryEnergyXPCalculator.multiplier(for: .exhausted).applying(to: base) == 30)
    }

    @Test("Pre-workout replay uses a strict start boundary and excludes its target")
    func preWorkoutBoundary() throws {
        let start = Date(timeIntervalSince1970: 10_000)
        let events = [
            RecoveryEnergyEvent(
                id: "workout:prior",
                kind: .workout,
                effectiveAt: start.addingTimeInterval(-1),
                requestedDelta: -20,
                title: "Prior",
                detail: nil,
                sleepDurationSeconds: nil
            ),
            RecoveryEnergyEvent(
                id: "sleep:v1:tie",
                kind: .sleep,
                effectiveAt: start,
                requestedDelta: 20,
                title: "Sleep recovery",
                detail: nil,
                sleepDurationSeconds: 8 * 60 * 60
            ),
            RecoveryEnergyEvent(
                id: "workout:target",
                kind: .workout,
                effectiveAt: start.addingTimeInterval(-0.5),
                requestedDelta: -35,
                title: "Target with legacy timestamp",
                detail: nil,
                sleepDurationSeconds: nil
            )
        ]

        let snapshot = try RecoveryEnergyLedger.replayImmediatelyBeforeWorkout(
            startedAt: start,
            excludingWorkoutID: "target",
            events: events
        )
        #expect(snapshot.balance == 80)
        #expect(snapshot.entries.map(\.id) == ["workout:prior"])
    }

    @Test("Attestations cannot represent raw health data or ambiguous balance")
    func attestationValidation() throws {
        let complete = RecoveryEnergyXPAttestationPayload(
            workoutID: "workout-1",
            challenge: "challenge-1",
            preWorkoutBalance: 9,
            energyRulesVersion: 1,
            storeInstanceID: "store-1",
            ledgerRevision: 7,
            workoutCursor: 4,
            computedAt: Date(timeIntervalSince1970: 20_000),
            evidenceStatus: .complete
        )
        try complete.validated()

        let data = try JSONEncoder().encode(complete)
        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(Set(object.keys) == [
            "schemaVersion", "workoutID", "challenge", "preWorkoutBalance",
            "energyRulesVersion", "storeInstanceID", "ledgerRevision",
            "workoutCursor", "computedAt", "evidenceStatus",
            "evidenceVersion", "formulaVersion"
        ])
        for forbidden in ["sleep", "stage", "sample", "anchor", "source", "uuid"] {
            #expect(object.keys.allSatisfy { !$0.lowercased().contains(forbidden) })
        }

        #expect(throws: RecoveryEnergyXPValidationError.inconsistentEvidence) {
            try RecoveryEnergyXPAttestationPayload(
                workoutID: "workout-1",
                challenge: "challenge-1",
                preWorkoutBalance: nil,
                energyRulesVersion: 1,
                storeInstanceID: "store-1",
                ledgerRevision: 7,
                workoutCursor: 4,
                computedAt: Date(timeIntervalSince1970: 20_000),
                evidenceStatus: .complete
            ).validated()
        }
        #expect(throws: RecoveryEnergyXPValidationError.inconsistentEvidence) {
            try RecoveryEnergyXPAttestationPayload(
                workoutID: "workout-1",
                challenge: "challenge-1",
                preWorkoutBalance: 0,
                energyRulesVersion: 1,
                storeInstanceID: "store-1",
                ledgerRevision: 7,
                workoutCursor: 4,
                computedAt: Date(timeIntervalSince1970: 20_000),
                evidenceStatus: .recoveryUnavailable
            ).validated()
        }
    }

    @Test("A persisted attestation re-encodes to identical request bytes")
    func attestationByteStableRoundTrip() throws {
        let attestation = RecoveryEnergyXPAttestationPayload(
            workoutID: "workout-byte-stable",
            challenge: "challenge-byte-stable",
            preWorkoutBalance: 29,
            energyRulesVersion: 1,
            storeInstanceID: "store-byte-stable",
            ledgerRevision: 12,
            workoutCursor: 8,
            computedAt: Date(timeIntervalSince1970: 1_788_395_123.125),
            evidenceStatus: .complete
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let beforeRestart = try encoder.encode(attestation)
        let restored = try JSONDecoder().decode(
            RecoveryEnergyXPAttestationPayload.self,
            from: beforeRestart
        )
        let afterRestart = try encoder.encode(restored)

        #expect(afterRestart == beforeRestart)
    }

    @Test("Typed outcome proves base and awarded XP")
    func outcomeValidation() throws {
        let applied = RecoveryEnergyXPOutcomePayload(
            status: .applied,
            preWorkoutBalance: 100,
            tier: .freshLegs,
            multiplier: .init(numerator: 11, denominator: 10),
            formulaVersion: 1,
            baseXP: 270,
            awardedXP: 297
        )
        try applied.validated()

        #expect(throws: RecoveryEnergyXPValidationError.inconsistentOutcome) {
            try RecoveryEnergyXPOutcomePayload(
                status: .applied,
                preWorkoutBalance: 9,
                tier: .exhausted,
                multiplier: .init(numerator: 1, denominator: 4),
                formulaVersion: 1,
                baseXP: 270,
                awardedXP: 270
            ).validated()
        }
    }

    @Test("Legacy Energy history keeps an unknown policy and rejects invented new policy values")
    func legacyHistoryPolicyCompatibility() throws {
        let data = Data(#"{"status":"neutralUnavailable","multiplier":{"numerator":1,"denominator":1},"formulaVersion":1,"baseXP":120,"awardedXP":120}"#.utf8)
        let restored = try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self, from: data)
        #expect(restored.finalizationPolicy == nil)
        try restored.validated()
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["finalizationPolicy"] = "guessedFromCurrentMode"
        let unknown = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(RecoveryEnergyXPOutcomePayload.self, from: unknown)
        }
    }

    @Test("An immediate policy cannot claim an evidence-based Energy bonus")
    func immediatePolicyRejectsAppliedEnergy() throws {
        let impossible = RecoveryEnergyXPOutcomePayload(
            status: .applied, preWorkoutBalance: 100, tier: .freshLegs,
            multiplier: .init(numerator: 11, denominator: 10), formulaVersion: 1,
            baseXP: 270, awardedXP: 297, finalizationPolicy: .immediateNeutral)
        #expect(throws: RecoveryEnergyXPValidationError.inconsistentOutcome) {
            try impossible.validated()
        }
    }
}
