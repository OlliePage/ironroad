import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing
@testable import IronroadServer

@Suite("Random event routes")
struct RandomEventRouteTests {
    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }
    @Test("An unconfigured event service fails closed")
    func unconfigured() async throws {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let app = Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: "read-key"))
        try await app.test(.router) { client in
            try await client.execute(uri: "/events", method: .get, headers: [.authorization: "read-key"]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
    private actor EventStub: RandomEventStore {
        func replyToRook(_ request: RookVisitReply, at date: Date, for user: UserID) throws -> RandomEventPayload {
            throw RandomEventStoreError.conflict
        }
        func markSmithFarewell(_ request: SmithFarewellRequest, at date: Date, for user: UserID) -> SmithFarewellRequest {
            request
        }
        private(set) var decisions: [SmithWagerDecision] = []
        func decideSmithWager(_ request: SmithWagerDecision, at date: Date, for user: UserID) throws -> SmithWager {
            decisions.append(request)
            throw RandomEventStoreError.conflict
        }
        private(set) var completions = 0
        func events(at date: Date, for user: UserID) -> RandomEventsPayload {
            RandomEventsPayload(enabled: false, active: nil, completed: [], serverNow: date, rookEnabled: answers.last?.rookVisits ?? false)
        }
        private(set) var answers: [RandomEventCapabilityRequest] = []
        func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) { answers.append(request) }
        func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                      for user: UserID) -> RandomEventCompletionReceipt {
            completions += 1
            return .init(eventID: eventID, duplicate: false, rewardWorkoutID: request.awardID)
        }
        private(set) var seen: [Bool] = []
        func markSeen(eventID: Int64, rewarded: Bool, at date: Date, for user: UserID) throws -> RandomEventSeenReceipt {
            guard eventID != 404 else { throw RandomEventStoreError.notFound }
            seen.append(rewarded)
            return .init(eventID: eventID, seenAt: rewarded ? date : nil)
        }
    }
    private func application(store: any RandomEventStore) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
            processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhook", xpStore: InMemorySkillXPStore(), readAPIKey: "read-key",
            appWriteAPIKey: "write-key", randomEvents: store))
    }

    @Test("One writer registers. Older devices on the same account still receive the old board.")
    func rookCompatibility() async throws {
        let store = EventStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/events/capability", method: .post,
                                     headers: [.authorization: "write-key", .init("X-Ironroad-Rook-Visits")!: "1"],
                                     body: ByteBuffer(string: #"{"rookVisits":true}"#)) { response in
                #expect(response.status == .ok)
                let board = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(response.body.readableBytesView))
                #expect(board.rookEnabled == true)
            }
            try await client.execute(uri: "/events", method: .get, headers: [.authorization: "read-key"]) { response in
                let board = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(response.body.readableBytesView))
                #expect(board.rookEnabled == nil)
            }
            try await client.execute(uri: "/events", method: .get,
                                     headers: [.authorization: "read-key", .init("X-Ironroad-Rook-Visits")!: "1"]) { response in
                let board = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(response.body.readableBytesView))
                #expect(board.rookEnabled == true)
            }
        }
        #expect(await store.answers == [.init([:], rookVisits: true)])
    }

    @Test("A reply cannot set its own marks or lamp")
    func rookReply() async throws {
        let valid = #"{"id":1,"stretch":true}"#
        let cases: [(String, String, HTTPResponse.Status)] = [
            ("read-key", valid, .unauthorized), ("write-key", valid, .conflict),
            ("write-key", #"{"id":1,"stretch":true,"lampGrade":3}"#, .badRequest)
        ]
        try await application(store: EventStub()).test(.router) { client in
            for (key, body, expected) in cases {
                try await client.execute(uri: "/events/rook/reply", method: .post, headers: [.authorization: key],
                                         body: ByteBuffer(string: body)) { response in
                    #expect(response.status == expected)
                }
            }
        }
    }

    @Test("Only a signed-in writer can decide, and the player cannot set the wager's terms")
    func smithDecision() async throws {
        let store = EventStub()
        let decision = #"{"id":"offer","accept":true}"#
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/events/capability", method: .post, headers: [.authorization: "write-key"],
                                     body: ByteBuffer(string: #"{"smithWager":true}"#)) { response in
                #expect(response.status == .ok)
            }
            let requests: [(String, String, HTTPResponse.Status)] = [
                ("read-key", decision, .unauthorized),
                ("write-key", #"{"id":"offer","accept":true,"required":0}"#, .badRequest),
                ("write-key", decision, .conflict)
            ]
            for (key, body, status) in requests {
                try await client.execute(uri: "/events/wager", method: .post, headers: [.authorization: key],
                                         body: ByteBuffer(string: body)) { response in
                    #expect(response.status == status)
                }
            }
        }
        #expect(await store.answers == [.init([:], smithWager: true)])
        #expect(await store.decisions == [.init(id: "offer", accept: true)])
    }

    @Test("Only a writer can acknowledge a smith farewell, with just the wager ID")
    func smithFarewell() async throws {
        let valid = #"{"id":"offer"}"#
        try await application(store: EventStub()).test(.router) { client in
            let requests: [(String, String, HTTPResponse.Status)] = [
                ("read-key", valid, .unauthorized),
                ("write-key", #"{"id":"offer","accept":true}"#, .badRequest),
                ("write-key", #"{"id":""}"#, .badRequest),
                ("write-key", valid, .ok)
            ]
            for (key, body, status) in requests {
                try await client.execute(uri: "/events/wager/seen", method: .post, headers: [.authorization: key],
                                         body: ByteBuffer(string: body)) { response in
                    #expect(response.status == status)
                    if status == .ok {
                        let receipt = try APIJSONCoding.decode(SmithFarewellRequest.self, from: Data(response.body.readableBytesView))
                        #expect(receipt.id == "offer")
                    }
                }
            }
        }
    }

    @Test("Read and write credentials retain their separate scopes")
    func credentials() async throws {
        let store = EventStub()
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/events", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/events", method: .get, headers: [.authorization: "read-key"]) { response in
                #expect(response.status == .ok)
                let result = try APIJSONCoding.decode(RandomEventsPayload.self, from: Data(response.body.readableBytesView))
                #expect(result.enabled == false)
                #expect(result.serverNow != nil)
            }
            try await client.execute(uri: "/events/1/complete", method: .post, headers: [.authorization: "read-key"]) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.completions == 0)
    }

    @Test("Proof routes reject extra raw Health fields and duplicate keys before any grant")
    func exactProofShape() async throws {
        let store = EventStub()
        let raw = #"{"awardID":"derived-00000000-0000-4000-8000-000000000001","startedAt":"2026-09-15T10:00:00Z","endedAt":"2026-09-15T11:00:00Z","formulaVersion":1,"satisfied":true,"distanceMetres":5000}"#
        let duplicate = #"{"roadwardenHealth":true,"roadwardenHealth":false}"#
        try await application(store: store).test(.router) { client in
            try await client.execute(uri: "/events/1/complete", method: .post,
                headers: [.authorization: "write-key"], body: ByteBuffer(string: raw)) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(uri: "/events/capability", method: .post,
                headers: [.authorization: "write-key"], body: ByteBuffer(string: duplicate)) { response in
                #expect(response.status == .badRequest)
            }
        }
        #expect(await store.completions == 0)
    }

    @Test("A phone answers for the visitors it knows, one or several, and for nobody else")
    func capabilityAnswers() async throws {
        let store = EventStub()
        let requests: [(String, HTTPResponse.Status)] = [
            (#"{"roadwardenHealth":true}"#, .ok), (#"{"stokerHealth":true,"willowHealth":false}"#, .ok),
            (#"{"floatingLlamaHealth":true}"#, .ok), ("{}", .badRequest), (#"{"quarrymanHealth":true}"#, .badRequest),
            (#"{"stokerHealth":true,"minutes":20}"#, .badRequest), (#"{"stokerHealth":1}"#, .badRequest)
        ]
        try await application(store: store).test(.router) { client in
            for (body, status) in requests {
                try await client.execute(uri: "/events/capability", method: .post, headers: [.authorization: "write-key"],
                                         body: ByteBuffer(string: body)) { response in
                    #expect(response.status == status, "\(body)")
                }
            }
        }
        #expect(await store.answers == [.init(roadwardenHealth: true), .init([.stoker: true, .willow: false]), .init([.floatingLlama: true])])
    }

    @Test("A reward or farewell is marked seen with the write key and the one field")
    func markingSeen() async throws {
        let store = EventStub()
        try await application(store: store).test(.router) { client in
            func post(_ path: String, _ body: String?, key: String = "write-key") async throws -> (HTTPResponse.Status, Data) {
                try await client.execute(uri: path, method: .post, headers: [.authorization: key],
                                         body: body.map(ByteBuffer.init(string:))) { response in
                    (response.status, Data(response.body.readableBytesView))
                }
            }
            #expect(try await post("/events/7/seen", #"{"rewarded":true}"#, key: "read-key").0 == .unauthorized)
            #expect(try await post("/events/7/seen", nil).0 == .badRequest)
            #expect(try await post("/events/7/seen", "{}").0 == .badRequest)
            #expect(try await post("/events/7/seen", #"{"rewarded":true,"seenAt":"2026-09-15T10:00:00Z"}"#).0 == .badRequest)
            #expect(try await post("/events/0/seen", #"{"rewarded":true}"#).0 == .badRequest)
            #expect(try await post("/events/visitor/seen", #"{"rewarded":true}"#).0 == .badRequest)
            #expect(try await post("/events/404/seen", #"{"rewarded":true}"#).0 == .notFound)
            #expect(await store.seen.isEmpty)

            let reward = try await post("/events/7/seen", #"{"rewarded":true}"#)
            #expect(reward.0 == .ok)
            let marked = try APIJSONCoding.decode(RandomEventSeenReceipt.self, from: reward.1)
            #expect(marked.eventID == 7 && marked.seenAt != nil)
            // Nothing was marked, and that is an answer too.
            let farewell = try await post("/events/8/seen", #"{"rewarded":false}"#)
            #expect(farewell.0 == .ok)
            #expect(try APIJSONCoding.decode(RandomEventSeenReceipt.self, from: farewell.1) == .init(eventID: 8, seenAt: nil))
        }
        #expect(await store.seen == [true, false])
    }

}
