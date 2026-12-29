import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Decay pause routes")
struct DecayPauseRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)

    private static let idleState = DecayPauseStatePayload(
        active: nil, year: 2027, asOf: instant,
        allowanceSeconds: 28 * 86_400, remainingSeconds: 28 * 86_400, pausesThisYear: []
    )
    private static let activeState = DecayPauseStatePayload(
        active: .init(pauseID: "pause_1", startedAt: instant, endsByAllowanceAt: nil),
        year: 2027, asOf: instant,
        allowanceSeconds: 28 * 86_400, remainingSeconds: 27 * 86_400, pausesThisYear: []
    )

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingDecayPauseStore: DecayPauseStore {
        private(set) var stateCalls: [(now: Date, user: UserID)] = []
        private(set) var startCalls: [(now: Date, user: UserID)] = []
        private(set) var endCalls: [(now: Date, user: UserID)] = []
        var stateResult: DecayPauseStatePayload = DecayPauseRouteTests.idleState
        var startResult: Result<DecayPauseStatePayload, Error> = .success(DecayPauseRouteTests.activeState)
        var endResult: DecayPauseStatePayload = DecayPauseRouteTests.idleState

        func setStateResult(_ value: DecayPauseStatePayload) { stateResult = value }
        func setStartResult(_ value: DecayPauseStatePayload) { startResult = .success(value) }
        func setStartFailure(_ error: DecayPauseError) { startResult = .failure(error) }
        func setEndResult(_ value: DecayPauseStatePayload) { endResult = value }

        func state(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
            stateCalls.append((now, user))
            return stateResult
        }

        func start(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
            startCalls.append((now, user))
            switch startResult {
            case .success(let value): return value
            case .failure(let error): throw error
            }
        }

        func end(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload {
            endCalls.append((now, user))
            return endResult
        }
    }

    private func makeApplication(
        decayPause: (any DecayPauseStore)?,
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
            decayPause: decayPause,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
        }
        let error: Detail
    }

    // MARK: - GET /decay/pause

    @Test("GET with the read key answers 200 with the store's state")
    func getReadsState() async throws {
        let store = RecordingDecayPauseStore()
        await store.setStateResult(Self.activeState)
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: DecayPauseStatePayload.self)
                #expect(state.active?.pauseID == "pause_1")
                #expect(state.remainingSeconds == Self.activeState.remainingSeconds)
            }
        }
        let calls = await store.stateCalls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.now == Self.instant)
    }

    @Test("GET with the write key answers 401: it is the wrong scope for a read route")
    func getWithWriteKeyIsWrongScope() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .get, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.stateCalls.isEmpty)
    }

    @Test("GET with no credential answers 401")
    func getWithNoCredentialAnswers401() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("A router built without the decay pause store answers 503 on every route")
    func routerWithoutStoreServes503() async throws {
        try await makeApplication(decayPause: nil).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(uri: "/decay/pause", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(uri: "/decay/pause/end", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    // MARK: - POST /decay/pause

    @Test("POST with the app-write key starts a pause and answers 200 with the new state")
    func postStartsAPause() async throws {
        let store = RecordingDecayPauseStore()
        await store.setStartResult(Self.activeState)
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: DecayPauseStatePayload.self)
                #expect(state.active?.pauseID == "pause_1")
            }
        }
        let calls = await store.startCalls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.now == Self.instant)
    }

    @Test("Calling start twice answers 200 both times with whatever the store (idempotently) returns")
    func startTwiceIsIdempotentAtTheRoute() async throws {
        let store = RecordingDecayPauseStore()
        await store.setStartResult(Self.activeState)
        try await makeApplication(decayPause: store).test(.router) { client in
            for _ in 0..<2 {
                try await client.execute(uri: "/decay/pause", method: .post, headers: [.authorization: Self.writeKey]) { response in
                    #expect(response.status == .ok)
                    let state = try Self.decode(response.body, as: DecayPauseStatePayload.self)
                    #expect(state == Self.activeState)
                }
            }
        }
        #expect(await store.startCalls.count == 2)
    }

    @Test("Starting with no allowance left answers 409 allowance_exhausted")
    func postExhaustedAllowanceAnswers409() async throws {
        let store = RecordingDecayPauseStore()
        await store.setStartFailure(.allowanceExhausted)
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "allowance_exhausted")
            }
        }
    }

    @Test("POST with the read key answers 401: it is the wrong scope for a write route")
    func postWithReadKeyIsWrongScope() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .post, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.startCalls.isEmpty)
    }

    @Test("POST with no credential answers 401")
    func postWithNoCredentialAnswers401() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .post) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("An unconfigured write key answers 503 before authentication, never 401")
    func postUnconfiguredWriteKeyIs503() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store, appWriteAPIKey: nil).test(.router) { client in
            try await client.execute(uri: "/decay/pause", method: .post) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        #expect(await store.startCalls.isEmpty)
    }

    // MARK: - POST /decay/pause/end

    @Test("POST /decay/pause/end with the app-write key ends the pause and answers 200")
    func postEndsAPause() async throws {
        let store = RecordingDecayPauseStore()
        await store.setEndResult(Self.idleState)
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause/end", method: .post, headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: DecayPauseStatePayload.self)
                #expect(state.active == nil)
            }
        }
        let calls = await store.endCalls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
    }

    @Test("Ending twice with nothing open answers 200 both times, unchanged")
    func endTwiceIsANoOpAtTheRoute() async throws {
        let store = RecordingDecayPauseStore()
        await store.setEndResult(Self.idleState)
        try await makeApplication(decayPause: store).test(.router) { client in
            for _ in 0..<2 {
                try await client.execute(uri: "/decay/pause/end", method: .post, headers: [.authorization: Self.writeKey]) { response in
                    #expect(response.status == .ok)
                    let state = try Self.decode(response.body, as: DecayPauseStatePayload.self)
                    #expect(state == Self.idleState)
                }
            }
        }
        #expect(await store.endCalls.count == 2)
    }

    @Test("POST /decay/pause/end with the read key answers 401")
    func postEndWithReadKeyIsWrongScope() async throws {
        let store = RecordingDecayPauseStore()
        try await makeApplication(decayPause: store).test(.router) { client in
            try await client.execute(uri: "/decay/pause/end", method: .post, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.endCalls.isEmpty)
    }
}
