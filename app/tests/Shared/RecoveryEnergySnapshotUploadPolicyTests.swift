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

    @Test("A changed cost-revision cursor or sleep source uploads even when the revision and clock have not moved")
    func revisionCursorAndSleepSourceTriggerUpload() {
        let last = LastSnapshotUpload(storeInstanceID: "store", revision: 4, uploadedAt: instant,
            costRevisionCursor: 2, sleepSource: "assumed")
        func decide(cursor: Int64?, source: String?) -> Bool {
            RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: last, storeInstanceID: "store", revision: 4,
                now: instant, passiveIsDurable: true, hasWriteConfiguration: true,
                costRevisionCursor: cursor, sleepSource: source)
        }
        #expect(!decide(cursor: 2, source: "assumed"))
        #expect(decide(cursor: 3, source: "assumed"))
        #expect(decide(cursor: 2, source: "measured"))
        // A receipt saved before rules v3 states neither, so the first v3
        // refresh uploads once to tell the server.
        let legacy = LastSnapshotUpload(storeInstanceID: "store", revision: 4, uploadedAt: instant)
        #expect(RecoveryEnergySnapshotUploadPolicy.shouldUpload(last: legacy, storeInstanceID: "store", revision: 4,
            now: instant, passiveIsDurable: true, hasWriteConfiguration: true,
            costRevisionCursor: 0, sleepSource: "assumed"))
    }

    @Test("The v3 payload names the sleep source, time zone and applied revision cursor")
    func v3PayloadFields() throws {
        var document = RecoveryEnergyLocalDocument(activationAt: instant.addingTimeInterval(-10800))
        document.costRevisionCursor = 12
        document.serverServesCostRevisions = true
        let off = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8", timeZoneIdentifier: "Europe/London")
        #expect(off.sleepSource == .assumed)
        #expect(off.timeZoneIdentifier == "Europe/London")
        #expect(off.costRevisionCursor == 12)
        #expect(try off.validated() == off)
        document.sleepRecoveryEnabled = true
        let on = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8", timeZoneIdentifier: "Europe/London")
        #expect(on.sleepSource == .assumed, "Standard nights count until Health has shown a real one.")
        document.hasSeenRealNight = true
        let measuring = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8", timeZoneIdentifier: "Europe/London")
        #expect(measuring.sleepSource == .measured)
        // A ledger that has applied nothing says so with 0, never by omission.
        document.costRevisionCursor = nil
        let none = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8", timeZoneIdentifier: "Europe/London")
        #expect(none.costRevisionCursor == 0)
    }

    @Test("Snapshot JSON has the nine bounded fields until the server serves cost revisions, then the three v3 fields too")
    func payloadContract() throws {
        let nine: Set<String> = ["schemaVersion", "snapshotID", "storeInstanceID", "ledgerRevision",
            "energyRulesVersion", "balance", "asOf", "workoutCursor", "passiveAnchor"]
        var document = RecoveryEnergyLocalDocument(activationAt: instant.addingTimeInterval(-10800))
        document.storeInstanceID = "store"
        document.revision = 7
        document.workoutCursor = 19
        document.costRevisionCursor = 3
        func keys() throws -> Set<String> {
            let payload = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
                snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8")
            let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(payload)) as? [String: Any])
            return Set(object.keys)
        }
        // The production server before v3 answers 400 to any other key.
        #expect(try keys() == nine)
        document.serverServesCostRevisions = false
        #expect(try keys() == nine)
        document.serverServesCostRevisions = true
        #expect(try keys() == nine.union(["sleepSource", "timeZoneIdentifier", "costRevisionCursor"]))
        let payload = RecoveryEnergySnapshotUploadPolicy.payload(from: document, balance: 73, asOf: instant,
            snapshotID: "5b0df2de-c6e0-48ed-b150-512edb774af8")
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
