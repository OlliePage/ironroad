import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Recovery Energy payloads")
struct RecoveryEnergyPayloadTests {
    private let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)

    @Test("A debit payload round-trips every authoritative source fact")
    func debitRoundTrip() throws {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: "w1",
            occurredAt: occurredAt,
            title: "Push Day",
            cost: 20,
            formulaVersion: 1
        )
        let payload = RecoveryEnergyWorkoutDebitPayload(
            sequence: 42,
            debit: debit
        )

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(
            RecoveryEnergyWorkoutDebitPayload.self,
            from: data
        )

        #expect(decoded == payload)
        #expect(try decoded.validated() == decoded)
        #expect(decoded.debit == debit)
        #expect(decoded.event.id == "workout:w1")
        #expect(decoded.event.requestedDelta == -20)

        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(Set(object.keys) == [
            "sequence", "workoutID", "occurredAt", "title", "cost",
            "formulaVersion"
        ])
    }

    @Test("A debit page has a stable flat version-1 wire shape")
    func pageRoundTrip() throws {
        let debit = RecoveryEnergyWorkoutDebitPayload(
            sequence: 7,
            workoutID: "w7",
            occurredAt: occurredAt,
            title: "Leg Day",
            cost: 26,
            formulaVersion: 1
        )
        let page = RecoveryEnergyWorkoutDebitPagePayload(
            debits: [debit],
            nextCursor: 7,
            hasMore: true
        )

        let data = try JSONEncoder().encode(page)
        let decoded = try JSONDecoder().decode(
            RecoveryEnergyWorkoutDebitPagePayload.self,
            from: data
        )

        #expect(decoded == page)
        #expect(decoded.schemaVersion == 1)
        #expect(try decoded.validated() == decoded)

        let object = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(Set(object.keys) == [
            "schemaVersion", "debits", "nextCursor", "hasMore"
        ])
    }

    @Test("An empty page retains the caller's cursor")
    func emptyPage() throws {
        let page = RecoveryEnergyWorkoutDebitPagePayload(
            debits: [],
            nextCursor: 135,
            hasMore: false
        )
        #expect(try page.validated().nextCursor == 135)
        #expect(try page.validated(after: 135).nextCursor == 135)

        #expect(throws: RecoveryEnergyValidationError.cursorDoesNotMatchPage) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                debits: [],
                nextCursor: 136,
                hasMore: false
            ).validated(after: 135)
        }
        #expect(throws: RecoveryEnergyValidationError.cursorDoesNotMatchPage) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                debits: [],
                nextCursor: 135,
                hasMore: true
            ).validated(after: 135)
        }
    }

    @Test("Payload validation rejects unsafe cursors and source facts")
    func invalidPayloads() {
        let valid = RecoveryEnergyWorkoutDebitPayload(
            sequence: 1,
            workoutID: "w1",
            occurredAt: occurredAt,
            title: "Workout",
            cost: 20,
            formulaVersion: 1
        )

        #expect(throws: RecoveryEnergyValidationError.invalidSequence(0)) {
            try RecoveryEnergyWorkoutDebitPayload(
                sequence: 0,
                workoutID: valid.workoutID,
                occurredAt: valid.occurredAt,
                title: valid.title,
                cost: valid.cost,
                formulaVersion: valid.formulaVersion
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.invalidWorkoutID) {
            try RecoveryEnergyWorkoutDebitPayload(
                sequence: 1,
                workoutID: "  ",
                occurredAt: valid.occurredAt,
                title: valid.title,
                cost: valid.cost,
                formulaVersion: valid.formulaVersion
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.invalidWorkoutCost(101)) {
            try RecoveryEnergyWorkoutDebitPayload(
                sequence: 1,
                workoutID: valid.workoutID,
                occurredAt: valid.occurredAt,
                title: valid.title,
                cost: 101,
                formulaVersion: valid.formulaVersion
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.invalidFormulaVersion(0)) {
            try RecoveryEnergyWorkoutDebitPayload(
                sequence: 1,
                workoutID: valid.workoutID,
                occurredAt: valid.occurredAt,
                title: valid.title,
                cost: valid.cost,
                formulaVersion: 0
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.unsupportedSchemaVersion(2)) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                schemaVersion: 2,
                debits: [],
                nextCursor: 0,
                hasMore: false
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.invalidCursor(-1)) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                debits: [],
                nextCursor: -1,
                hasMore: false
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.nonAscendingSequence) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                debits: [
                    valid,
                    RecoveryEnergyWorkoutDebitPayload(
                        sequence: 1,
                        workoutID: "w2",
                        occurredAt: occurredAt,
                        title: "Workout 2",
                        cost: 20,
                        formulaVersion: 1
                    )
                ],
                nextCursor: 1,
                hasMore: false
            ).validated()
        }
        #expect(throws: RecoveryEnergyValidationError.cursorDoesNotMatchPage) {
            try RecoveryEnergyWorkoutDebitPagePayload(
                debits: [valid],
                nextCursor: 1,
                hasMore: false
            ).validated(after: 1)
        }
    }

    @Test("A replay snapshot round-trips only derived ledger facts")
    func snapshotRoundTrip() throws {
        let event = RecoveryEnergyEvent(
            id: "workout:w1",
            kind: .workout,
            effectiveAt: occurredAt,
            requestedDelta: -20,
            title: "Push Day",
            detail: nil,
            sleepDurationSeconds: nil
        )
        let snapshot = try RecoveryEnergyLedger.replay([event])
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(
            RecoveryEnergySnapshot.self,
            from: data
        )

        #expect(decoded == snapshot)
        #expect(decoded.balance == 80)
        #expect(decoded.band == .energized)
        #expect(decoded.latestEntry?.id == event.id)
    }
}
