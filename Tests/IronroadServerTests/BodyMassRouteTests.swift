import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Body mass routes")
struct BodyMassRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)
    private static let user = try! UserID("body-route-user")
    private static let request = BodyMassReadingRequest(
        readingID: "mass-00000000-0000-0000-0000-000000000001", kilograms: 80.4,
        measuredAt: date, source: .manual)

    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    private struct Resolver: CurrentUserResolving {
        func user(origin: CurrentUserOrigin) throws -> UserID { SelfUser.value }
        private enum SelfUser { static let value = BodyMassRouteTests.user }
    }
    private actor Store: BodyMassStore {
        private(set) var calls: [(BodyMassReadingRequest, Date, UserID)] = []
        private(set) var reads: [(Date, UserID)] = []
        var conflict = false
        var duplicate = false
        func setConflict() { conflict = true }
        func setDuplicate() { duplicate = true }

        func state(at date: Date, for user: UserID) -> BodyMassStatePayload {
            reads.append((date, user))
            return .init(asOf: date, averageKilograms: 80, latest: nil, source: .configured)
        }
        func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) -> BodyMassRecordResult {
            calls.append((request, receivedAt, user))
            if conflict { return .conflict }
            let payload = BodyMassReceiptPayload(readingID: request.readingID, kilograms: request.kilograms,
                measuredAt: request.measuredAt, source: request.source, duplicate: duplicate, replayed: !duplicate,
                projectionRunID: 17, state: .init(asOf: receivedAt, averageKilograms: 82,
                    latest: .init(readingID: request.readingID, kilograms: request.kilograms,
                                  measuredAt: request.measuredAt, source: request.source), source: .measured))
            return duplicate ? .duplicate(payload) : .recorded(payload)
        }
    }

    private func app(store: (any BodyMassStore)?, writeKey: String? = Self.writeKey) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: .init(expectedHeader: "test-hook"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey, appWriteAPIKey: writeKey,
            bodyMass: store, currentUser: Resolver(), now: { Self.date }))
    }
    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable { let code: String; let reason: String? }
        let error: Detail
    }
    private func decode<T: Decodable>(_ type: T.Type, _ body: ByteBuffer) throws -> T {
        try APIJSONCoding.decode(type, from: Data(body.readableBytesView))
    }

    @Test("POST returns the store's atomic receipt and passes one scoped server time")
    func canonicalReceipt() async throws {
        let store = Store()
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .post,
                headers: [.authorization: Self.writeKey], body: ByteBuffer(bytes: APIJSONCoding.encode(Self.request))) { response in
                #expect(response.status == .ok)
                let payload = try decode(BodyMassReceiptPayload.self, response.body)
                #expect(payload.schemaVersion == 1)
                #expect(payload.projectionRunID == 17)
                #expect(payload.replayed && !payload.duplicate)
                #expect(payload.measuredAt == Self.date)
                #expect(payload.state.averageKilograms == 82)
                #expect(payload.state.asOf == Self.date)
            }
        }
        let calls = await store.calls
        #expect(calls.count == 1)
        #expect(calls.first?.0 == Self.request)
        #expect(calls.first?.1 == Self.date)
        #expect(calls.first?.2 == Self.user)
    }

    @Test("GET authenticates independently and resolves state as of the server clock")
    func getState() async throws {
        let store = Store()
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let state = try decode(BodyMassStatePayload.self, response.body)
                #expect(state.source == .configured && state.latest == nil)
                #expect(state.asOf == Self.date)
                #expect(state.windowDays == 7)
            }
        }
        #expect(await store.reads.first?.1 == Self.user)
        #expect(await store.calls.isEmpty)
    }

    @Test("A duplicate retains the original receipt and a changed body returns conflict")
    func duplicateAndConflict() async throws {
        let store = Store()
        await store.setDuplicate()
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .post,
                headers: [.authorization: Self.writeKey], body: ByteBuffer(bytes: APIJSONCoding.encode(Self.request))) { response in
                #expect(response.status == .ok)
                let payload = try decode(BodyMassReceiptPayload.self, response.body)
                #expect(payload.duplicate && !payload.replayed)
                #expect(payload.projectionRunID == 17)
            }
            await store.setConflict()
            try await client.execute(uri: "/body-mass", method: .post,
                headers: [.authorization: Self.writeKey], body: ByteBuffer(bytes: APIJSONCoding.encode(Self.request))) { response in
                #expect(response.status == .conflict)
                let error = try decode(ErrorEnvelope.self, response.body)
                #expect(error.error.code == "body_mass_conflict")
            }
        }
    }

    @Test("POST only accepts the raw app-write credential", arguments: [readKey, "Bearer " + writeKey, ""])
    func scopedWriteAuthentication(_ key: String) async throws {
        let store = Store()
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .post, headers: [.authorization: key], body: ByteBuffer()) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.calls.isEmpty)
    }

    @Test("GET rejects the write credential")
    func scopedReadAuthentication() async throws {
        try await app(store: Store()).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .get, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("Missing write configuration is unavailable before body decoding", arguments: [true, false])
    func unconfigured(_ missingStore: Bool) async throws {
        try await app(store: missingStore ? nil : Store(), writeKey: missingStore ? Self.writeKey : nil).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .post, headers: [.authorization: Self.writeKey], body: ByteBuffer()) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    @Test("Strict mutation shape refuses malformed JSON, duplicate or unknown keys, source and dates")
    func invalidWire() async throws {
        let valid = String(decoding: try APIJSONCoding.encode(Self.request), as: UTF8.self)
        let bodies = ["{}", "[]", valid.dropLast() + ",\"extra\":0}",
                      valid.dropLast() + ",\"kilograms\":80.4}",
                      valid.replacingOccurrences(of: "manual", with: "unknown"),
                      valid.replacingOccurrences(of: "80.4", with: "250.1"),
                      valid.replacingOccurrences(of: "mass-", with: "wrong-"),
                      valid.replacingOccurrences(of: "2027-01-15T08:00:00.000Z", with: "not-a-date")]
        let store = Store()
        try await app(store: store).test(.router) { client in
            for body in bodies {
                try await client.execute(uri: "/body-mass", method: .post,
                    headers: [.authorization: Self.writeKey], body: ByteBuffer(string: body)) { response in
                    #expect(response.status == .badRequest)
                    let error = try decode(ErrorEnvelope.self, response.body)
                #expect(error.error.code == "body_mass_invalid")
                }
            }
        }
        #expect(await store.calls.isEmpty)
    }

    @Test("Body size is bounded before decoding and the store is never called")
    func bodyLimit() async throws {
        let store = Store()
        try await app(store: store).test(.router) { client in
            try await client.execute(uri: "/body-mass", method: .post, headers: [.authorization: Self.writeKey],
                body: ByteBuffer(string: String(repeating: " ", count: BodyMass.maximumBodyBytes + 1))) { response in
                #expect(response.status == .contentTooLarge)
                let error = try decode(ErrorEnvelope.self, response.body)
                #expect(error.error.code == "payload_too_large")
            }
        }
        #expect(await store.calls.isEmpty)
    }
}
