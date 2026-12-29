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
        private(set) var spendCalls: [(regionID: String, fromLeg: Int?, toLeg: Int, shortcuts: [String], ways: [String], ordinal: Int64, user: UserID)] = []
        var stateResult = JourneyStatePayload(balance: 10, position: 2, regionID: "lowlands", spendable: 10)
        var spendResult: JourneySpendResult = .spent(
            JourneySpendResponsePayload(
                balance: 5, position: 5, regionID: "lowlands", spendable: 5,
                respawnLeg: nil, nodeKind: "waypoint", arrivals: []
            )
        )

        /// What was asked, in the order it was asked.
        private(set) var asked: [String] = []
        var openingFails = false

        func setStateResult(_ value: JourneyStatePayload) { stateResult = value }
        func failOpenings() { openingFails = true }

        func openNextRegion(for user: UserID) async throws {
            asked.append("open")
            if openingFails { throw CocoaError(.fileReadUnknown) }
        }
        func setSpendResult(_ value: JourneySpendResult) { spendResult = value }

        func state(for user: UserID) async throws -> JourneyStatePayload {
            asked.append("state")
            stateCalls.append(user)
            return stateResult
        }

        func regionDocument(for user: UserID) async throws -> String {
            asked.append("document")
            return #"{"id":"region of \#(user.rawValue)"}"#
        }

        func spend(
            regionID: String, fromLeg: Int?, toLeg: Int, by shortcuts: [String], through ways: [String], ordinal: Int64,
            at date: Date, for user: UserID
        ) async throws -> JourneySpendResult {
            asked.append("spend")
            spendCalls.append((regionID, fromLeg, toLeg, shortcuts, ways, ordinal, user))
            return spendResult
        }

        func walkedBiomes(for user: UserID) async throws -> Set<String> { [] }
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

    @Test("A road that a win has earned is made before the road is read or walked, and one that cannot be made refuses nobody",
          arguments: [false, true])
    func opensTheRoadFirst(failing: Bool) async throws {
        let store = RecordingJourneyStore()
        if failing { await store.failOpenings() }
        try await makeApplication(journey: store).test(.router) { client in
            for path in ["/journey", "/journey/region"] {
                try await client.execute(uri: path, method: .get, headers: [.authorization: Self.readKey]) {
                    #expect($0.status == .ok)
                }
            }
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { #expect($0.status == .ok) }
        }
        #expect(await store.asked == ["open", "state", "open", "document", "open", "spend"])
    }

    @Test("GET /journey/region hands on the stored document as it is, to a reader only")
    func readsTheRegion() async throws {
        try await makeApplication(journey: RecordingJourneyStore()).test(.router) { client in
            try await client.execute(
                uri: "/journey/region", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok && response.headers[.contentType] == "application/json")
                #expect(String(buffer: response.body) == #"{"id":"region of \#(UserID.owner.rawValue)"}"#)
            }
            try await client.execute(uri: "/journey/region", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
        }
        try await makeApplication(journey: nil).test(.router) { client in
            try await client.execute(
                uri: "/journey/region", method: .get, headers: [.authorization: Self.readKey]
            ) { #expect($0.status == .serviceUnavailable) }
        }
    }

    @Test("GET /journey puts lastSpendOrdinal and movePointsPerLeg on the wire, the phone's two spend inputs")
    func readsCarryTheSpendOrdinalAndLegCost() async throws {
        let store = RecordingJourneyStore()
        await store.setStateResult(JourneyStatePayload(
            balance: 9, position: 3, regionID: "lowlands", spendable: 4,
            lastSpendOrdinal: 6, movePointsPerLeg: 2
        ))
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey", method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let object = try JSONSerialization.jsonObject(
                    with: Data(response.body.readableBytesView)
                ) as? [String: Any]
                #expect((object?["lastSpendOrdinal"] as? NSNumber)?.int64Value == 6)
                #expect((object?["movePointsPerLeg"] as? NSNumber)?.intValue == 2)
            }
        }
    }

    @Test("GET /journey carries recentGathers through to the wire, newest first")
    func readsJourneyStateRecentGathers() async throws {
        let store = RecordingJourneyStore()
        let occurredAt = Date(timeIntervalSince1970: 1_788_269_000)
        await store.setStateResult(
            JourneyStatePayload(
                balance: 42, position: 7, regionID: "lowlands", spendable: 42,
                recentGathers: [
                    JourneyRecentGatherPayload(
                        leg: 10, tableID: "spring", spendOrdinal: 2,
                        items: [JourneyArrivalItemPayload(itemID: "stew", quantity: 1)],
                        occurredAt: occurredAt
                    ),
                    JourneyRecentGatherPayload(
                        leg: 4, tableID: "orchard", spendOrdinal: 1, items: [], occurredAt: occurredAt
                    )
                ]
            )
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey", method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: JourneyStatePayload.self)
                #expect(state.recentGathers?.map(\.leg) == [10, 4])
                #expect(state.recentGathers?.map(\.tableID) == ["spring", "orchard"])
                #expect(state.recentGathers?[0].items.first?.itemID == "stew")
                #expect(state.recentGathers?[1].items.isEmpty == true)
            }
        }
    }

    @Test("GET /journey omits recentGathers entirely when the store reports none")
    func readsJourneyStateWithoutRecentGathers() async throws {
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
                let body = String(decoding: response.body.readableBytesView, as: UTF8.self)
                #expect(!body.contains("recentGathers"))
            }
        }
    }

    @Test("The journey and a spend both say on the wire whether the region's boss is beaten",
          arguments: [false, true])
    func answersCarryBossDefeated(beaten: Bool) async throws {
        let store = RecordingJourneyStore()
        let state = JourneyStatePayload(
            balance: 1, position: 11, regionID: "lowlands", spendable: 1, bossDefeated: beaten)
        await store.setStateResult(state)
        await store.setSpendResult(.spent(JourneySpendResponsePayload(state: state, arrivals: [])))
        try await makeApplication(journey: store).test(.router) { client in
            for (uri, method, key, body) in [
                ("/journey", .get, Self.readKey, nil),
                ("/journey/spend", .post, Self.writeKey,
                 ByteBuffer(string: #"{"regionID":"lowlands","toLeg":11,"ordinal":1}"#))
            ] as [(String, HTTPRequest.Method, String, ByteBuffer?)] {
                try await client.execute(
                    uri: uri, method: method,
                    headers: [.authorization: key, .contentType: "application/json"], body: body
                ) { response in
                    #expect(response.status == .ok, "\(uri)")
                    let body = String(decoding: response.body.readableBytesView, as: UTF8.self)
                    #expect(body.contains(#""bossDefeated":\#(beaten)"#), "\(uri): \(body)")
                }
            }
        }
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

    @Test("A spend may name the leg it was priced from, the short cuts it takes and its way at a fork, and an older phone's body without them still works")
    func spendMayNameItsFromLegShortcutsAndWays() async throws {
        let store = RecordingJourneyStore()
        // The newer body is encoded as the phone encodes it.
        let phone = try APIJSONCoding.encode(
            JourneySpendRequest(regionID: "lowlands", fromLeg: 2, toLeg: 5, ordinal: 1, shortcuts: ["cairn_ford_short"], ways: ["mill"])
        )
        let olderPhone = Data(#"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#.utf8)
        try await makeApplication(journey: store).test(.router) { client in
            for body in [phone, olderPhone] {
                try await client.execute(
                    uri: "/journey/spend", method: .post,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(bytes: body)
                ) { response in
                    #expect(response.status == .ok)
                }
            }
        }
        let calls = await store.spendCalls
        #expect(calls.map { $0.fromLeg } == [2, nil])
        #expect(calls.map { $0.shortcuts } == [["cairn_ford_short"], []])
        #expect(calls.map { $0.ways } == [["mill"], []])
    }

    @Test("Any other key, a missing one or a malformed body is refused before the store", arguments: [
        #"{"regionID":"lowlands","fromLeg":2,"toLeg":3,"ordinal":1,"cost":1}"#,
        #"{"regionID":"lowlands","fromleg":2,"toLeg":3,"ordinal":1}"#,
        #"{"regionID":"lowlands","fromLeg":2,"toLeg":3}"#,
        #"{"regionID":"lowlands","fromLeg":2,"fromLeg":8,"toLeg":3,"ordinal":1}"#,
        #"{"regionID":"lowlands","fromLeg":"2","toLeg":3,"ordinal":1}"#,
        #"{"regionID":"lowlands","fromLeg":2,"toLeg":3,"ordinal":1} and more"#
    ])
    func otherSpendBodiesAreRefused(body: String) async throws {
        let store = RecordingJourneyStore()
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: body)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
        #expect(await store.spendCalls.isEmpty)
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

    @Test("A spend's response carries a gather arrival's items")
    func spendReturnsGatherArrival() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(
            .spent(JourneySpendResponsePayload(
                balance: 5, position: 4, regionID: "lowlands", spendable: 5,
                respawnLeg: nil, nodeKind: "gather",
                arrivals: [
                    JourneyArrivalPayload(leg: 4, kind: "gather", outcome: .gather(
                        JourneyArrivalGatherPayload(
                            tableID: "orchard", name: "Orchard",
                            items: [JourneyArrivalItemPayload(itemID: "bread", quantity: 2)]
                        )
                    ))
                ]
            ))
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":4,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: JourneySpendResponsePayload.self)
                #expect(payload.nodeKind == "gather")
                #expect(payload.arrivals.first?.outcome?.gather?.tableID == "orchard")
                #expect(payload.arrivals.first?.outcome?.gather?.name == "Orchard")
                #expect(payload.arrivals.first?.outcome?.gather?.items.first?.itemID == "bread")
                #expect(payload.arrivals.first?.outcome?.gather?.items.first?.quantity == 2)
            }
        }
    }

    @Test("A bare gather arrival still carries a gather outcome, with no items")
    func spendReturnsBareGatherArrival() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(
            .spent(JourneySpendResponsePayload(
                balance: 5, position: 4, regionID: "lowlands", spendable: 5,
                respawnLeg: nil, nodeKind: "gather",
                arrivals: [
                    JourneyArrivalPayload(leg: 4, kind: "gather", outcome: .gather(
                        JourneyArrivalGatherPayload(tableID: "orchard", name: "Orchard", items: [])
                    ))
                ]
            ))
        )
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":4,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: JourneySpendResponsePayload.self)
                #expect(payload.arrivals.first?.outcome?.gather?.tableID == "orchard")
                #expect(payload.arrivals.first?.outcome?.gather?.items.isEmpty == true)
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

    @Test("A walk past an open fight answers 409 with the code a fight's own route uses")
    func openFightIs409() async throws {
        let store = RecordingJourneyStore()
        await store.setSpendResult(.fightOpen)
        try await makeApplication(journey: store).test(.router) { client in
            try await client.execute(
                uri: "/journey/spend", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"regionID":"lowlands","toLeg":3,"ordinal":1}"#)
            ) { response in
                #expect(response.status == .conflict)
                #expect(String(buffer: response.body).contains(#""encounter_open""#))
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
