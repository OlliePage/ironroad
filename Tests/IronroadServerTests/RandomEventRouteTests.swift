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
        private(set) var completions = 0
        func events(at date: Date, for user: UserID) -> RandomEventsPayload {
            RandomEventsPayload(enabled: false, active: nil, completed: [], serverNow: date)
        }
        func setCapability(_ request: RandomEventCapabilityRequest, at date: Date, for user: UserID) {}
        func complete(eventID: Int64, request: RandomEventCompletionRequest, at date: Date,
                      for user: UserID) -> RandomEventCompletionReceipt {
            completions += 1
            return .init(eventID: eventID, duplicate: false, rewardWorkoutID: request.awardID)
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

}
