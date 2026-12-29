import Foundation
import Testing

@testable import IronroadCore

@Suite("Skill ledger payload")
struct SkillLedgerPayloadTests {
    @Test func oldPageOmitsContinuationAndHistoryFields() throws {
        let data = Data(#"{"skill":"chest","displayName":"Chest","activeEffects":[],"entries":[],"hasMore":false}"#.utf8)
        let page = try JSONDecoder().decode(SkillLedgerPayload.self, from: data)
        #expect(page.nextCursor == nil && page.entries.isEmpty)
    }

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
                exerciseTemplateID: "A5AC6449",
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

    @Test("An Atrophy row is a negative, untraced entry with the frozen wire shape (D3)")
    func decayRowShape() throws {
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

        // The reconciliation invariant itself (rows sum to `SkillTotals
        // .total`, and its known muscle-memory gap) is a claim about the
        // real store's output against a real `SkillTotals` computation, not
        // about this payload type in isolation — hand-building both sides
        // here proved nothing about the store (second review, should-fix).
        // See `SQLiteSkillLedgerStoreTests.decayRowsMergeAndReconcile` and
        // `.rowSumDoesNotReconcileWhenMuscleMemoryContributed`.
    }

    @Test("A ledger from a server older than the template ID still decodes")
    func decodesWithoutTemplateID() throws {
        let json = """
        {"id":"xp-1-exercise-0","workoutID":"w1","workoutTitle":"Pull Day",
         "occurredAt":0,"exerciseIndex":0,"exerciseTitle":"Barbell Curl",
         "setCount":3,"xp":125.5,"kind":"earned","detailsAvailable":true}
        """

        let entry = try JSONDecoder().decode(
            SkillLedgerEntryPayload.self,
            from: Data(json.utf8)
        )

        #expect(entry.exerciseTitle == "Barbell Curl")
        #expect(entry.exerciseTemplateID == nil)
    }
}
