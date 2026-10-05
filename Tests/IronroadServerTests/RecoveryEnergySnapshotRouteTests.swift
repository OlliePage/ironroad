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
        var calls = 0
        init(_ result: RecoveryEnergySnapshotStoreResult) { self.result = result }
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
}
