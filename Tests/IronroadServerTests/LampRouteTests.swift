import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Lamp spend route")
struct LampRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400)
    private static let requestID = "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private struct Failure: Error {}

    private actor RecordingLampStore: LampStore {
        private(set) var calls: [(request: LampSpendRequest, date: Date, user: UserID)] = []
        var result: LampSpendResult = .recorded(LampRouteTests.response(duplicate: false))
        var fails = false

        func setResult(_ value: LampSpendResult) { result = value }
        func setFails() { fails = true }

        func spend(_ request: LampSpendRequest, at date: Date, for user: UserID) async throws -> LampSpendResult {
            calls.append((request, date, user))
            if fails { throw Failure() }
            return result
        }
    }

    private static func response(duplicate: Bool) -> LampSpendResponse {
        LampSpendResponse(
            requestID: requestID, itemID: "lamp_standard", skill: .chest, quantity: 2,
            xpByLamp: [41_347, 41_347], levelBefore: 94, levelAfter: 94,
            bag: BagPayload(stacks: [ItemStack(itemID: "lamp_standard", quantity: 1)], worn: [], coins: 0),
            duplicate: duplicate
        )
    }

    private func makeApplication(
        lamps: (any LampStore)?,
        appWriteAPIKey: String? = writeKey
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: appWriteAPIKey,
            lamps: lamps,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
            let reason: String?
        }
        let error: Detail
    }

    private static func body(
        requestID: String = requestID, itemID: String = "lamp_standard", skill: String = "chest", quantity: String = "2"
    ) -> String {
        #"{"requestID":"\#(requestID)","itemID":"\#(itemID)","skill":"\#(skill)","quantity":\#(quantity)}"#
    }

    private func post(
        _ store: (any LampStore)?, body: String = body(), key: String = writeKey, appWriteAPIKey: String? = writeKey,
        check: @escaping @Sendable (TestResponse) async throws -> Void
    ) async throws {
        try await makeApplication(lamps: store, appWriteAPIKey: appWriteAPIKey).test(.router) { client in
            try await client.execute(
                uri: "/bag/lamps/spend", method: .post,
                headers: [.authorization: key, .contentType: "application/json"],
                body: ByteBuffer(string: body), testCallback: check
            )
        }
    }

    @Test("A valid spend answers 200 with the store's result, for the current account, at the router's clock")
    func validSpend() async throws {
        let store = RecordingLampStore()
        try await post(store) { response in
            #expect(response.status == .ok)
            let payload = try Self.decode(response.body, as: LampSpendResponse.self)
            #expect(payload.xpByLamp == [41_347, 41_347])
            #expect(payload.xp == 82_694)
            #expect(payload.duplicate == false)
        }
        let calls = await store.calls
        #expect(calls.count == 1)
        #expect(calls.first?.request == LampSpendRequest(requestID: Self.requestID, itemID: "lamp_standard",
                                                           skill: .chest, quantity: 2))
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.date == Self.instant)
    }

    @Test("A duplicate spend answers 200 with duplicate: true")
    func duplicateSpend() async throws {
        let store = RecordingLampStore()
        await store.setResult(.duplicate(Self.response(duplicate: true)))
        try await post(store) { response in
            #expect(response.status == .ok)
            let payload = try Self.decode(response.body, as: LampSpendResponse.self)
            #expect(payload.duplicate)
        }
    }

    @Test("Each refusal and the conflict answer their own status and code", arguments: [
        (LampSpendResult.conflict, 409, "lamp_request_conflict"),
        (.refused(.insufficientHeld), 409, "lamps_not_held"),
        (.refused(.skillAtMaximumLevel), 409, "skill_at_maximum_level"),
        (.refused(.notALamp), 400, "not_a_lamp"),
        (.refused(.invalidQuantity), 400, "lamp_request_invalid")
    ])
    func refusals(scenario: (result: LampSpendResult, status: Int, code: String)) async throws {
        let store = RecordingLampStore()
        await store.setResult(scenario.result)
        try await post(store) { response in
            #expect(response.status.code == scenario.status, "\(scenario.result)")
            let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
            #expect(envelope.error.code == scenario.code)
        }
    }

    @Test("A malformed request answers 400 without reaching the store", arguments: [
        LampRouteTests.body(requestID: "lamp-not-a-uuid"),
        LampRouteTests.body(requestID: "shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"),
        LampRouteTests.body(skill: "wings"),
        LampRouteTests.body(quantity: "1.5"),
        LampRouteTests.body(quantity: "\"2\""),
        #"{"requestID":"lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2","itemID":"lamp_standard","skill":"chest"}"#,
        #"{"requestID":"lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2","itemID":"lamp_standard","skill":"chest","quantity":2,"extra":1}"#
    ])
    func malformedRequest(body: String) async throws {
        let store = RecordingLampStore()
        try await post(store, body: body) { response in
            #expect(response.status == .badRequest)
            let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
            #expect(envelope.error.code == "lamp_request_invalid")
        }
        #expect(await store.calls.isEmpty)
    }

    @Test("The read key is the wrong scope for a spend")
    func readKeyIsRefused() async throws {
        let store = RecordingLampStore()
        try await post(store, key: Self.readKey) { response in
            #expect(response.status == .unauthorized)
        }
        #expect(await store.calls.isEmpty)
    }

    @Test("Without the store, or without a configured write key, the route answers 503", arguments: [false, true])
    func unavailable(missingWriteKey: Bool) async throws {
        let store: RecordingLampStore? = missingWriteKey ? RecordingLampStore() : nil
        try await post(store, appWriteAPIKey: missingWriteKey ? nil : Self.writeKey) { response in
            #expect(response.status == .serviceUnavailable)
        }
        if let store { #expect(await store.calls.isEmpty) }
    }

    @Test("A store failure answers 503")
    func storeFailure() async throws {
        let store = RecordingLampStore()
        await store.setFails()
        try await post(store) { response in
            #expect(response.status == .serviceUnavailable)
        }
    }
}
