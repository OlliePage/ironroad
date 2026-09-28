import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Session drops route")
struct SessionDropRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingSessionDrops: SessionDropStore {
        let payload: SessionDropsPayload
        var openResults: [String: SessionDropOpenResult]
        private(set) var listedUsers: [UserID] = []
        private(set) var openedWorkoutIDs: [String] = []
        private(set) var openedAt: [Date] = []

        init(
            payload: SessionDropsPayload = SessionDropsPayload(bundles: [], fragmentSets: []),
            openResults: [String: SessionDropOpenResult] = [:]
        ) {
            self.payload = payload
            self.openResults = openResults
        }

        func list(for user: UserID) -> SessionDropsPayload {
            listedUsers.append(user)
            return payload
        }

        func open(workoutID: String, at date: Date, for user: UserID) -> SessionDropOpenResult {
            openedWorkoutIDs.append(workoutID)
            openedAt.append(date)
            return openResults[workoutID] ?? .unknownWorkout
        }
    }

    private struct UnavailableSessionDrops: SessionDropStore {
        struct Unavailable: Error {}
        func list(for user: UserID) async throws -> SessionDropsPayload { throw Unavailable() }
        func open(workoutID: String, at date: Date, for user: UserID) async throws -> SessionDropOpenResult {
            throw Unavailable()
        }
    }

    private func makeApplication(
        sessionDrops: (any SessionDropStore)?,
        appWriteAPIKey: String? = SessionDropRouteTests.writeKey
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
            sessionDrops: sessionDrops,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private static let samplePayload = SessionDropsPayload(
        bundles: [
            SessionDropBundlePayload(
                workoutID: "w1", occurredAt: Date(timeIntervalSince1970: 1_788_000_000),
                state: .unopened, items: [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)]
            )
        ],
        fragmentSets: [
            FragmentSetProgressPayload(setID: "iron_frame", name: "Iron Frame", collected: 2, needed: 5, unlocked: false)
        ]
    )

    @Test("GET /drops serves the read key, decodes, and reads for the resolved account")
    func servesDrops() async throws {
        let store = RecordingSessionDrops(payload: Self.samplePayload)
        try await makeApplication(sessionDrops: store).test(.router) { client in
            try await client.execute(uri: "/drops", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: SessionDropsPayload.self)
                #expect(payload == Self.samplePayload)
            }
        }
        #expect(await store.listedUsers == [.owner])
    }

    @Test("Without the read key, GET /drops is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingSessionDrops(payload: Self.samplePayload)
        try await makeApplication(sessionDrops: store).test(.router) { client in
            try await client.execute(uri: "/drops", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/drops", method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.listedUsers.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503 for both routes")
    func unavailableAnswers503() async throws {
        try await makeApplication(sessionDrops: nil).test(.router) { client in
            try await client.execute(uri: "/drops", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.writeKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        try await makeApplication(sessionDrops: UnavailableSessionDrops()).test(.router) { client in
            try await client.execute(uri: "/drops", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.writeKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    @Test("POST /drops/{workoutID}/open maps every store answer to a status",
          arguments: [
            ("opened", HTTPResponse.Status.ok),
            ("pending", .conflict),
            ("unknown", .notFound)
          ])
    func openMapsStatuses(caseName: String, status: HTTPResponse.Status) async throws {
        let response: SessionDropOpenResult
        switch caseName {
        case "opened":
            response = .opened(OpenDropsResponse(
                workoutID: "w1", items: [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)],
                opened: true, duplicate: false, newItemIDs: ["lamp_lesser"]
            ))
        case "pending":
            response = .pending
        default:
            response = .unknownWorkout
        }
        let store = RecordingSessionDrops(openResults: ["w1": response])
        try await makeApplication(sessionDrops: store).test(.router) { client in
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.writeKey]
            ) { httpResponse in
                #expect(httpResponse.status == status)
                if case .opened(let opened) = response {
                    let decoded = try Self.decode(httpResponse.body, as: OpenDropsResponse.self)
                    #expect(decoded == opened)
                }
            }
        }
        #expect(await store.openedWorkoutIDs == ["w1"])
        #expect(await store.openedAt == [Self.instant])
    }

    @Test("A duplicate open still answers 200 with duplicate: true")
    func duplicateOpenIsStill200() async throws {
        let duplicateResponse = OpenDropsResponse(
            workoutID: "w1", items: [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)],
            opened: true, duplicate: true
        )
        let store = RecordingSessionDrops(openResults: ["w1": .opened(duplicateResponse)])
        try await makeApplication(sessionDrops: store).test(.router) { client in
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.writeKey]
            ) { response in
                #expect(response.status == .ok)
                let decoded = try Self.decode(response.body, as: OpenDropsResponse.self)
                #expect(decoded.duplicate == true)
            }
        }
    }

    @Test("The read key cannot open, and a router built without a write key refuses the route")
    func openRequiresAppWriteKey() async throws {
        let store = RecordingSessionDrops(openResults: [
            "w1": .opened(OpenDropsResponse(workoutID: "w1", items: [], opened: true, duplicate: false))
        ])
        try await makeApplication(sessionDrops: store).test(.router) { client in
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.openedWorkoutIDs.isEmpty)

        try await makeApplication(sessionDrops: store, appWriteAPIKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/drops/w1/open", method: .post, headers: [.authorization: Self.writeKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
