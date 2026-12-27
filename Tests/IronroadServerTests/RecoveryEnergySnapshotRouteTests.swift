import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing
@testable import IronroadServer

@Suite("Energy snapshot routes")
struct RecoveryEnergySnapshotRouteTests {
    static let now = Date(timeIntervalSince1970: 1_791_158_400.123)
    static let id = "6d70a9e5-3f73-4d55-bb55-8f904873c36c"
    static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    actor Store: RecoveryEnergySnapshotStore {
        let result: RecoveryEnergySnapshotStoreResult
        let held: RecoveryEnergyReadingPayload
        var calls = 0
        init(_ result: RecoveryEnergySnapshotStoreResult, held: RecoveryEnergyReadingPayload = .init(keeper: nil, reading: nil)) {
            self.result = result
            self.held = held
        }
        func reading(for user: UserID) -> RecoveryEnergyReadingPayload { held }
        func store(_ payload: RecoveryEnergySnapshotUploadPayload, body: Data, receivedAt: Date, for user: UserID) -> RecoveryEnergySnapshotStoreResult {
            calls += 1
            return result
        }
    }
    func app(store: Store?, writeKey: String? = Self.writeKey) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer secret-secret-secret-secret"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey, appWriteAPIKey: writeKey,
            energySnapshots: store, now: { Self.now }))
    }
    func body() throws -> ByteBuffer {
        ByteBuffer(data: try APIJSONCoding.encode(RecoveryEnergySnapshotUploadPayload(snapshotID: Self.id,
            storeInstanceID: "private-ledger", ledgerRevision: 1, balance: 40, asOf: Self.now,
            workoutCursor: 0, passiveAnchor: Self.now.addingTimeInterval(-86400))))
    }
    @Test(arguments: [RecoveryEnergySnapshotReceiptPayload.Disposition.stored, .duplicate])
    func writeKeyAcceptedAndRFC3339Dates(disposition: RecoveryEnergySnapshotReceiptPayload.Disposition) async throws {
        let receipt = RecoveryEnergySnapshotReceiptPayload(snapshotID: Self.id, disposition: disposition, receivedAt: Self.now)
        let store = Store(disposition == .stored ? .stored(receipt) : .duplicate(receipt))
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put,
                headers: [.authorization: Self.writeKey], body: body()) { response in
                #expect(response.status == .ok)
                let data = Data(buffer: response.body)
                #expect(try APIJSONCoding.decode(RecoveryEnergySnapshotReceiptPayload.self, from: data) == receipt)
                let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect((json["receivedAt"] as? String)?.hasSuffix(".123Z") == true)
            }
        }
        #expect(await store.calls == 1)
    }
    @Test func readKeyCannotWrite() async throws {
        let store = Store(.conflict)
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.readKey], body: body()) { #expect($0.status == .unauthorized) }
        }
        #expect(await store.calls == 0)
    }
    @Test func missingWriteKeyOrStoreIsUnavailable() async throws {
        for app in [app(store: Store(.conflict), writeKey: nil), app(store: nil)] {
            try await app.test(.router) { client in
                try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey], body: body()) { #expect($0.status == .serviceUnavailable) }
            }
        }
    }
    @Test func pathMismatchInvalidJSONAndExtraFieldsNeverWrite() async throws {
        let store = Store(.conflict)
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/other", method: .put, headers: [.authorization: Self.writeKey], body: body()) { #expect($0.status == .badRequest) }
            for invalid in [Data("{}".utf8), Data("null".utf8), Data("invalid".utf8), try Data(buffer: body()).dropLast() + Data(",\"sleep\":42}".utf8)] {
                try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey], body: ByteBuffer(data: invalid)) { #expect($0.status == .badRequest) }
            }
        }
        #expect(await store.calls == 0)
    }
    /// Rules v3 phones add three optional fields. Older phones omit them and
    /// the receipt is unchanged, so both generations stay valid.
    @Test func v3FieldsAreAcceptedButNothingElseIs() async throws {
        let receipt = RecoveryEnergySnapshotReceiptPayload(snapshotID: Self.id, disposition: .stored, receivedAt: Self.now)
        let store = Store(.stored(receipt))
        let v3 = ByteBuffer(data: try APIJSONCoding.encode(RecoveryEnergySnapshotUploadPayload(snapshotID: Self.id,
            storeInstanceID: "private-ledger", ledgerRevision: 1, balance: 40, asOf: Self.now,
            workoutCursor: 0, passiveAnchor: Self.now.addingTimeInterval(-86400),
            sleepSource: .assumed, timeZoneIdentifier: "Europe/London", costRevisionCursor: 0)))
        let base = try Data(buffer: body()).dropLast()
        let invalid = [
            base + Data(",\"sleepSource\":\"guessed\",\"timeZoneIdentifier\":\"Europe/London\"}".utf8),
            base + Data(",\"sleepSource\":\"assumed\"}".utf8),
            base + Data(",\"timeZoneIdentifier\":\"Europe London\"}".utf8),
            base + Data(",\"costRevisionCursor\":-1}".utf8),
            base + Data(",\"sleepSource\":\"measured\",\"heartRate\":60}".utf8)
        ]
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put,
                headers: [.authorization: Self.writeKey], body: v3) { response in
                #expect(response.status == .ok)
                let decoded = try APIJSONCoding.decode(RecoveryEnergySnapshotReceiptPayload.self, from: Data(buffer: response.body))
                #expect(decoded == receipt)
            }
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put,
                headers: [.authorization: Self.writeKey], body: body()) { #expect($0.status == .ok) }
            for body in invalid {
                try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put,
                    headers: [.authorization: Self.writeKey], body: ByteBuffer(data: body)) { #expect($0.status == .badRequest) }
            }
        }
        #expect(await store.calls == 2)
    }
    @Test func oversizedBodyNeverWrites() async throws {
        let store = Store(.conflict)
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey], body: ByteBuffer(bytes: Array(repeating: 32, count: 4097))) { #expect($0.status == .contentTooLarge) }
        }
        #expect(await store.calls == 0)
    }
    @Test(arguments: [RecoveryEnergySnapshotStoreResult.conflict, .invalid("clock skew")])
    func conflictsAndInvalidInputsMapToHTTP(result: RecoveryEnergySnapshotStoreResult) async throws {
        try await app(store: Store(result)).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey], body: body()) { #expect($0.status == (result == .conflict ? .conflict : .badRequest)) }
        }
    }
    /// A device kept out by another is told which of the two conflicts it met.
    @Test(arguments: [RecoveryEnergySnapshotStoreResult.keptElsewhere, .conflict])
    func aConflictSaysWhichKindItIs(result: RecoveryEnergySnapshotStoreResult) async throws {
        try await app(store: Store(result)).test(.router) { client in
            try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey], body: body()) { response in
                #expect(response.status == .conflict)
                #expect(String(buffer: response.body).contains("energy_kept_elsewhere") == (result == .keptElsewhere))
            }
        }
    }
    @Test func takingOverNamesTheReadingItCarriesOnFrom() async throws {
        let store = Store(.stored(.init(snapshotID: Self.id, disposition: .stored, receivedAt: Self.now)))
        let base = try Data(buffer: body()).dropLast()
        try await app(store: store).test(.router) { client in
            for (continues, status) in [(Self.id, HTTPResponse.Status.ok), (Self.id.uppercased(), .badRequest), ("last", .badRequest)] {
                try await client.execute(uri: "/energy/snapshots/\(Self.id)", method: .put, headers: [.authorization: Self.writeKey],
                    body: ByteBuffer(data: base + Data(",\"continuesSnapshotID\":\"\(continues)\"}".utf8))) { #expect($0.status == status) }
            }
        }
        #expect(await store.calls == 1)
    }
    @Test func aDeviceCanReadWhereTheEnergyStands() async throws {
        let held = RecoveryEnergyReadingPayload(
            keeper: .init(storeInstanceID: "phone", sleepSource: .measured, heardFromAt: Self.now),
            reading: .init(snapshotID: Self.id, storeInstanceID: "phone", energyRulesVersion: 3, balance: 41, asOf: Self.now,
                           workoutCursor: 0, passiveAnchor: Self.now.addingTimeInterval(-60), sleepSource: .measured,
                           timeZoneIdentifier: "Europe/London", costRevisionCursor: nil, receivedAt: Self.now))
        for answer in [held, .init(keeper: nil, reading: nil)] {
            try await app(store: Store(.conflict, held: answer)).test(.router) { client in
                try await client.execute(uri: "/energy/reading", method: .get, headers: [.authorization: Self.readKey]) { response in
                    #expect(response.status == .ok && response.headers[.cacheControl] == "no-store")
                    let told = try APIJSONCoding.decode(RecoveryEnergyReadingPayload.self, from: Data(buffer: response.body))
                    #expect(told == answer)
                }
                try await client.execute(uri: "/energy/reading", method: .get) { #expect($0.status == .unauthorized) }
                try await client.execute(uri: "/energy/reading?limit=1", method: .get, headers: [.authorization: Self.readKey]) { #expect($0.status == .badRequest) }
            }
        }
        try await app(store: nil).test(.router) { client in
            try await client.execute(uri: "/energy/reading", method: .get, headers: [.authorization: Self.readKey]) { #expect($0.status == .serviceUnavailable) }
        }
    }
}
