import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Energy snapshot upload policy")
struct RecoveryEnergySnapshotUploadPolicyTests {
    let instant = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Changed facts and the hourly heartbeat upload; write keys and durable passive recovery gate it")
    func uploadDecision() {
        let last = LastSnapshotUpload(storeInstanceID: "store", revision: 4, uploadedAt: instant)
        #expect(RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: nil, storeInstanceID: "store", revision: 4,
            now: instant, passiveIsDurable: true, hasWriteConfiguration: true))
        #expect(RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: last, storeInstanceID: "store", revision: 5,
            now: instant, passiveIsDurable: true, hasWriteConfiguration: true))
        #expect(RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: last, storeInstanceID: "replacement", revision: 4,
            now: instant, passiveIsDurable: true, hasWriteConfiguration: true))
        #expect(!RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: last, storeInstanceID: "store", revision: 4,
            now: instant.addingTimeInterval(3599), passiveIsDurable: true, hasWriteConfiguration: true))
        #expect(RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: last, storeInstanceID: "store", revision: 4,
            now: instant.addingTimeInterval(3600), passiveIsDurable: true, hasWriteConfiguration: true))
        #expect(!RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: nil, storeInstanceID: "store", revision: 4,
            now: instant, passiveIsDurable: false, hasWriteConfiguration: true))
        #expect(!RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: nil, storeInstanceID: "store", revision: 4,
            now: instant, passiveIsDurable: true, hasWriteConfiguration: false))
    }

    @Test("Snapshot JSON contains only the nine bounded fields, with activation anchor and captured cursor")
    func payloadContract() throws {
        var document = RecoveryEnergyLocalDocument(activationAt: instant.addingTimeInterval(-10800))
        document.storeInstanceID = "store"
        document.revision = 7
        document.workoutCursor = 19
        let payload = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8")
        let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(payload)) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "snapshotID", "storeInstanceID", "ledgerRevision",
            "energyRulesVersion", "balance", "asOf", "workoutCursor", "passiveAnchor"])
        #expect(payload.passiveAnchor == instant.addingTimeInterval(-10800))
        #expect(payload.workoutCursor == 19)
        #expect(payload.balance == 73)
        #expect(payload.ledgerRevision == 7)
        #expect(try payload.validated() == payload)
    }

    @Test("After a rules switch the snapshot states v2 and the v2 passive anchor; the schedule round-trips")
    func payloadAfterSwitch() throws {
        var document = RecoveryEnergyLocalDocument(activationAt: instant.addingTimeInterval(-10800))
        let switchAt = instant.addingTimeInterval(-3600)
        document.rulesSchedule = RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: switchAt)])
        let payload = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: -12, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8")
        #expect(payload.energyRulesVersion == 2)
        #expect(payload.passiveAnchor == switchAt)
        #expect(try payload.validated() == payload)
        let before = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 40,
            asOf: switchAt.addingTimeInterval(-1), snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8")
        #expect(before.energyRulesVersion == 1)
        #expect(before.passiveAnchor == document.activationAt)
        let decoded = try JSONDecoder().decode(RecoveryEnergyLocalDocument.self, from: JSONEncoder().encode(document))
        #expect(decoded == document)
        #expect(try decoded.validated() == decoded)
    }

    @Test("Protected documents saved before snapshot upload bookkeeping still decode")
    func oldDocumentDecodes() throws {
        let data = try JSONEncoder().encode(RecoveryEnergyLocalDocument(activationAt: instant))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "lastSnapshotUpload")
        let document = try JSONDecoder().decode(RecoveryEnergyLocalDocument.self,
            from: JSONSerialization.data(withJSONObject: object))
        #expect(document.lastSnapshotUpload == nil)
        #expect(try document.validated() == document)
    }
}
