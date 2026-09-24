import Foundation
import Testing

@testable import IronroadCore

@Suite("Skill ledger payload")
struct SkillLedgerPayloadTests {
    @Test("The shared ledger contract round-trips forward-compatible vocabulary")
    func roundTrip() throws {
        let expiry = Date(timeIntervalSince1970: 1_788_356_400)
        let payload = SkillLedgerPayload(
            skill: "biceps",
            displayName: "Biceps",
            activeEffects: [SkillActiveEffectPayload(
                id: "future-effect",
                title: "Future buff",
                detail: "+10% XP",
                sourceKind: "future_source",
                effectKind: "future_effect",
                expiresAt: expiry
            )],
            entries: [SkillLedgerEntryPayload(
                id: "xp-1-exercise-0",
                workoutID: "w1",
                workoutTitle: "Pull Day",
                occurredAt: Date(timeIntervalSince1970: 1_788_270_000),
                exerciseIndex: 0,
                exerciseTitle: "Barbell Curl",
                setCount: 3,
                xp: 125.5,
                kind: "future_kind",
                detailsAvailable: true
            )],
            hasMore: true
        )

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SkillLedgerPayload.self, from: data)

        #expect(decoded == payload)
        #expect(decoded.activeEffects[0].sourceKind == "future_source")
        #expect(decoded.activeEffects[0].effectKind == "future_effect")
        #expect(decoded.entries[0].kind == "future_kind")
    }

    @Test("A truthful legacy row carries no invented exercise fields")
    func legacyShape() throws {
        let entry = SkillLedgerEntryPayload(
            id: "xp-2",
            workoutID: "legacy",
            workoutTitle: "Workout",
            occurredAt: .distantPast,
            exerciseIndex: nil,
            exerciseTitle: nil,
            setCount: 0,
            xp: 80,
            kind: "earned",
            detailsAvailable: false
        )

        let decoded = try JSONDecoder().decode(
            SkillLedgerEntryPayload.self,
            from: JSONEncoder().encode(entry)
        )

        #expect(decoded.exerciseIndex == nil)
        #expect(decoded.exerciseTitle == nil)
        #expect(decoded.setCount == 0)
        #expect(decoded.detailsAvailable == false)
    }

    @Test("An Atrophy row is a negative, untraced entry that reconciles to SkillTotals.total (D3)")
    func decayRowReconciles() throws {
        let entry = SkillLedgerEntryPayload(
            id: "decay-1",
            workoutID: "decay-2026-09-24",
            workoutTitle: "Atrophy",
            occurredAt: Date(timeIntervalSince1970: 1_788_270_000),
            exerciseIndex: nil,
            exerciseTitle: nil,
            setCount: 0,
            xp: -13,
            kind: SkillLedgerEntryKind.decay,
            detailsAvailable: false
        )
        let decoded = try JSONDecoder().decode(
            SkillLedgerEntryPayload.self,
            from: JSONEncoder().encode(entry)
        )
        #expect(decoded == entry)
        #expect(decoded.kind == "decay")
        #expect(decoded.exerciseIndex == nil)
        #expect(decoded.detailsAvailable == false)

        // The reconciliation invariant D3 promises: earned + granted rows
        // plus every negative decay row sums to exactly SkillTotals.total,
        // the same total `/skills` reports.
        let earned = SkillLedgerEntryPayload(id: "xp-1", workoutID: "w1", workoutTitle: "Push Day",
            occurredAt: .distantPast, exerciseIndex: nil, exerciseTitle: nil, setCount: 0,
            xp: 408, kind: "earned", detailsAvailable: false)
        let decayOne = entry
        let decayTwo = SkillLedgerEntryPayload(id: "decay-2", workoutID: "decay-2026-09-23",
            workoutTitle: "Atrophy", occurredAt: .distantPast, exerciseIndex: nil, exerciseTitle: nil,
            setCount: 0, xp: -13, kind: SkillLedgerEntryKind.decay, detailsAvailable: false)
        let decayThree = SkillLedgerEntryPayload(id: "decay-3", workoutID: "decay-2026-09-22",
            workoutTitle: "Atrophy", occurredAt: .distantPast, exerciseIndex: nil, exerciseTitle: nil,
            setCount: 0, xp: -4, kind: SkillLedgerEntryKind.decay, detailsAvailable: false)
        let rows = [earned, decayOne, decayTwo, decayThree]
        let total = SkillTotals(skill: .prayer, earned: 408, granted: 0, decayed: 30)
        #expect(rows.reduce(0) { $0 + $1.xp } == total.total)
        #expect(total.total == 378)
    }
}
