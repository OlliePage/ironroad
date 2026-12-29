import Foundation
import Testing
@testable import IronroadCore

@Suite("Recovery Energy snapshot payload")
struct RecoveryEnergySnapshotTests {
    private let origin = Date(timeIntervalSince1970: 1_788_264_000)

    @Test func uploadPayloadKeysArePinned() throws {
        let payload = makePayload()
        let data = try APIJSONCoding.encode(payload)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == Set([
            "schemaVersion", "snapshotID", "storeInstanceID", "ledgerRevision",
            "energyRulesVersion", "balance", "asOf", "workoutCursor", "passiveAnchor"
        ]))
        #expect((json["asOf"] as? String)?.hasSuffix(".000Z") == true)
        #expect(try APIJSONCoding.decode(RecoveryEnergySnapshotUploadPayload.self, from: data) == payload)
        #expect(try payload.validated() == payload)
    }

    @Test(arguments: [RecoveryEnergySnapshotReceiptPayload.Disposition.stored, .duplicate])
    func receiptRoundTrips(disposition: RecoveryEnergySnapshotReceiptPayload.Disposition) throws {
        let receipt = RecoveryEnergySnapshotReceiptPayload(
            snapshotID: makePayload().snapshotID, disposition: disposition, receivedAt: origin
        )
        let data = try APIJSONCoding.encode(receipt)
        #expect(try APIJSONCoding.decode(RecoveryEnergySnapshotReceiptPayload.self, from: data) == receipt)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == Set(["snapshotID", "disposition", "receivedAt"]))
    }

    @Test func uploadValidationRejectsBadSchema() {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(schema: 2).validated() }
    }
    @Test func uploadValidationRejectsBadRulesVersion() {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(rules: 4).validated() }
    }
    // Rules v2 allows Energy debt down to -25 (10 Oct 2026).
    @Test(arguments: [-26, 101, Int.min, Int.max])
    func uploadValidationRejectsBadBalance(balance: Int) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(balance: balance).validated() }
    }
    @Test func uploadValidationRejectsAnchorAfterAsOf() {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) {
            try makePayload(anchor: origin.addingTimeInterval(1)).validated()
        }
    }
    @Test(arguments: ["", "not-a-uuid", "9E2D35E7-100A-42DE-8BAB-DC09E81CB705"])
    func uploadValidationRejectsNonCanonicalUUID(id: String) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(id: id).validated() }
    }
    @Test(arguments: ["", " ", String(repeating: "é", count: 129)])
    func uploadValidationRejectsBadStoreIdentity(store: String) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(store: store).validated() }
    }
    @Test func uploadValidationRejectsNegativeRevisionAndCursor() {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(revision: -1).validated() }
        #expect(throws: RecoveryEnergySnapshotValidationError.self) { try makePayload(cursor: -1).validated() }
    }
    @Test(arguments: [Double.nan, Double.infinity, -Double.infinity])
    func uploadValidationRejectsNonFiniteDates(seconds: Double) {
        #expect(throws: RecoveryEnergySnapshotValidationError.self) {
            try makePayload(asOf: Date(timeIntervalSince1970: seconds)).validated()
        }
        #expect(throws: RecoveryEnergySnapshotValidationError.self) {
            try makePayload(anchor: Date(timeIntervalSince1970: seconds)).validated()
        }
    }
    @Test(arguments: [0, 100])
    func uploadValidationAcceptsBounds(balance: Int) throws {
        #expect(try makePayload(store: String(repeating: "é", count: 128), balance: balance).validated().balance == balance)
    }

    private func makePayload(
        schema: Int = 1, id: String = "9e2d35e7-100a-42de-8bab-dc09e81cb705",
        store: String = "ledger", revision: Int64 = 0, rules: Int = 1,
        balance: Int = 41, asOf: Date? = nil, cursor: Int64 = 120, anchor: Date? = nil
    ) -> RecoveryEnergySnapshotUploadPayload {
        RecoveryEnergySnapshotUploadPayload(
            schemaVersion: schema, snapshotID: id, storeInstanceID: store,
            ledgerRevision: revision, energyRulesVersion: rules, balance: balance,
            asOf: asOf ?? origin, workoutCursor: cursor, passiveAnchor: anchor ?? origin
        )
    }
}
