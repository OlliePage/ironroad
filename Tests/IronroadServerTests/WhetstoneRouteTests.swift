import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Whetstone routes")
struct WhetstoneRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400)
    private static let requestID = "whetstone-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
    private static let stone = WhetstoneAtWork(skill: .chest, level: 94, charge: 413_472, left: 413_472, usedAt: instant)
    private static let used = WhetstoneUseResponse(
        requestID: requestID, stone: stone, bag: BagPayload(stacks: [], worn: [], coins: 0), duplicate: false)
    private static let listed = WhetstonesPayload(
        canUse: true, atWork: [stone], payments: [WhetstonePayment(workoutID: "w1", skill: .chest, xp: 4_201.5, paidAt: instant)])

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private struct Failure: Error {}

    private actor RecordingStore: WhetstoneStore {
        private(set) var calls: [(request: WhetstoneUseRequest, date: Date, user: UserID)] = []
        private let result: WhetstoneUseResult?

        /// Nil throws.
        init(_ result: WhetstoneUseResult?) { self.result = result }

        func use(_ request: WhetstoneUseRequest, at date: Date, for user: UserID) async throws -> WhetstoneUseResult {
            calls.append((request, date, user))
            guard let result else { throw Failure() }
            return result
        }

        func whetstones(for user: UserID) async throws -> WhetstonesPayload {
            guard result != nil else { throw Failure() }
            return WhetstoneRouteTests.listed
        }
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private static func body(requestID: String = requestID, skill: String = "chest") -> String {
        #"{"requestID":"\#(requestID)","skill":"\#(skill)"}"#
    }

    private func send(_ store: (any WhetstoneStore)?, uri: String = "/bag/whetstones/use", body: String? = body(), key: String = writeKey,
                      check: @escaping @Sendable (TestResponse) async throws -> Void) async throws {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let application = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey, whetstones: store, now: { Self.instant }))
        try await application.test(.router) { client in
            try await client.execute(uri: uri, method: body == nil ? .get : .post,
                                     headers: [.authorization: key, .contentType: "application/json"],
                                     body: ByteBuffer(string: body ?? ""), testCallback: check)
        }
    }

    @Test("Using one answers with the stone at work, for the current account, at the router's clock")
    func use() async throws {
        let store = RecordingStore(.used(Self.used))
        try await send(store) { response in
            let answer = try Self.decode(response.body, as: WhetstoneUseResponse.self)
            #expect(response.status == .ok)
            #expect(answer == Self.used)
        }
        let calls = await store.calls
        #expect(calls.map(\.request) == [WhetstoneUseRequest(requestID: Self.requestID, skill: .chest)])
        #expect(calls.first?.user == .owner && calls.first?.date == Self.instant)
    }

    @Test("The list needs only the read key")
    func list() async throws {
        try await send(RecordingStore(.conflict), uri: "/bag/whetstones", body: nil, key: Self.readKey) { response in
            let answer = try Self.decode(response.body, as: WhetstonesPayload.self)
            #expect(response.status == .ok)
            #expect(answer == Self.listed)
        }
    }

    @Test("Each refusal, the conflict and a failure answer their own status and code", arguments: [
        (WhetstoneUseResult.conflict, 409, "whetstone_request_conflict"),
        (.refused(.switchedOff), 503, "whetstones_unavailable"),
        (.refused(.notHeld), 409, "whetstone_not_held"),
        (.refused(.alreadyAtWork), 409, "whetstone_already_at_work"),
        (.refused(.skillAtMaximumLevel), 409, "skill_at_maximum_level"),
        (nil, 503, "service_unavailable")
    ] as [(WhetstoneUseResult?, Int, String)])
    func refusals(result: WhetstoneUseResult?, status: Int, code: String) async throws {
        try await send(RecordingStore(result)) { response in
            let answer = try Self.decode(response.body, as: ErrorEnvelope.self)
            #expect(response.status.code == status)
            #expect(answer.error.code == code)
        }
    }

    @Test("A malformed request, and the read key, never reach the store")
    func neverReachTheStore() async throws {
        let store = RecordingStore(.used(Self.used))
        let extra = #"{"requestID":"\#(Self.requestID)","skill":"chest","quantity":2}"#
        for body in [Self.body(requestID: "whetstone-1"), Self.body(skill: "wings"), extra, "{}"] {
            try await send(store, body: body) { response in
                let answer = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(response.status == .badRequest)
                #expect(answer.error.code == "whetstone_request_invalid")
            }
        }
        try await send(store, key: Self.readKey) { response in #expect(response.status == .unauthorized) }
        #expect(await store.calls.isEmpty)
    }
}
