import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Journey routes")
struct JourneyRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingJourneyStore: JourneyStore {
        private(set) var stateCalls: [UserID] = []
        private(set) var spendCalls: [(regionID: String, toLeg: Int, ordinal: Int64, user: UserID)] = []
        var stateResult = JourneyStatePayload(balance: 10, position: 2, regionID: "lowlands", spendable: 10)
        var spendResult: JourneySpendResult = .spent(
            JourneySpendResponsePayload(
                balance: 5, position: 5, regionID: "lowlands", spendable: 5,
                respawnLeg: nil, nodeKind: "waypoint", arrivals: []
            )
        )

        func setStateResult(_ value: JourneyStatePayload) { stateResult = value }
        func setSpendResult(_ value: JourneySpendResult) { spendResult = value }

        func state(for user: UserID) async throws -> JourneyStatePayload {
            stateCalls.append(user)
            return stateResult
        }

        func spend(
            regionID: String, toLeg: Int, ordinal: Int64, at date: Date, for user: UserID
        ) async throws -> JourneySpendResult {
            spendCalls.append((regionID, toLeg, ordinal, user))
            return spendResult
        }
    }

    private func makeApplication(
        journey: (any JourneyStore)?,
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
            journey: journey,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    @Test("GET /journey reads the balance, position, region and spendable legs")
    func readsJourneyState() async throws {
        let store = RecordingJourneyStore()
        await store.setStateResult(
            JourneyStatePayload(balance: 42, position: 7, regionID: "lowlands", spendable: 42)
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey", method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: JourneyStatePayload.self)
                #expect(state.balance == 42)
                #expect(state.position == 7)
                #expect(state.regionID == "lowlands")
                #expect(state.spendable == 42)
            }
        }
        let calls = await store.stateCalls
        #expect(calls == [.owner])
    }

    @Test("A spend that succeeds advances the journey and returns the new state")
    func spendSucceedsAndAdvances() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(
            .spent(JourneySpendResponsePayload(
                balance: 5, position: 3, regionID: "lowlands", spendable: 5,
                respawnLeg: nil, nodeKind: "merchant", arrivals: []
            ))
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: JourneyStatePayload.self)
                #expect(state.balance == 5)
                #expect(state.position == 3)
                #expect(state.nodeKind == "merchant")
            }
        }
        let calls = await store.spendCalls
        #expect(calls.count == 1)
        #expect(calls.first?.regionID == "lowlands")
        #expect(calls.first?.toLeg == 3)
        #expect(calls.first?.ordinal == 1)
        #expect(calls.first?.user == .owner)
    }

    @Test("A spend's response carries the arrivals walked through, in order")
    func spendReturnsArrivals() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(
            .spent(JourneySpendResponsePayload(
                balance: 5, position: 6, regionID: "lowlands", spendable: 5,
                respawnLeg: 2, nodeKind: "event",
                arrivals: [
                    JourneyArrivalPayload(leg: 5, kind: "treasure", outcome: .item(
                        JourneyArrivalItemPayload(itemID: "lamp_standard", quantity: 1)
                    )),
                    JourneyArrivalPayload(leg: 6, kind: "event", outcome: .clueScroll("scroll-1"))
                ]
            ))
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":6,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: JourneySpendResponsePayload.self)
                #expect(payload.respawnLeg == 2)
                #expect(payload.arrivals.map(\.leg) == [5, 6])
                #expect(payload.arrivals[0].outcome?.item?.itemID == "lamp_standard")
                #expect(payload.arrivals[1].outcome?.clueScroll == "scroll-1")
            }
        }
    }

    @Test("Insufficient Move Points answers 409")
    func insufficientBalanceIs409() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(.insufficientMovePoints)
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .conflict)
            }
        }
    }

    @Test("A wrong or repeated ordinal answers 409")
    func wrongOrdinalIs409() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(.wrongOrdinal)
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .conflict)
            }
        }
    }

    @Test("An unknown region answers 400")
    func unknownRegionIs400() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(.unknownRegion)
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"nowhere","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
    }

    @Test("Both routes reject an unauthorised credential")
    func unauthorisedIs401() async throws {
        let store = RecordingJourneyStore()
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey", method: .get
            ) { response in
                #expect(response.status == .unauthorized)
            }
            // The read key never authorises a write-scoped route.
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        let stateCalls = await store.stateCalls
        let spendCalls = await store.spendCalls
        #expect(stateCalls.isEmpty)
        #expect(spendCalls.isEmpty)
    }

    @Test("An unconfigured write key answers 503 before authentication, never 401")
    func unconfiguredWriteKeyIs503() async throws {
        let store = RecordingJourneyStore()
        try await makeApplication(journey: store, appWriteAPIKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        let spendCalls = await store.spendCalls
        #expect(spendCalls.isEmpty)
    }

    @Test("A router built without the journey store serves 503 on both routes")
    func routerWithoutStoreServes503OnBoth() async throws {
        try await makeApplication(journey: nil).test(.router) { client in
            try await client.execute(
                uri: "/journey", method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
