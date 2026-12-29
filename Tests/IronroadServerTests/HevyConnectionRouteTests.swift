import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import IronroadCore
import NIOCore
import Testing

@testable import IronroadServer

/// Giving, seeing and taking back a player's own Hevy key. Hevy here is made up:
/// it says of each key whether it takes it.
@Suite("Hevy connection routes")
struct HevyConnectionRouteTests {
    private static let key = "2f6a4c1e-77b0-4d19-8e35-a1b2c3d4e5f6"
    private static let ownersKey = "9c0d1e2f-1234-4a5b-9c8d-0f1e2d3c4b5a"
    private static let instant = Date(timeIntervalSince1970: 1_798_000_000)

    private actor Store: HevyConnectionStore {
        private(set) var kept: [UserID: HevyConnection] = [:]

        func connection(for user: UserID) -> HevyConnection? { kept[user] }
        func connections() -> [HevyConnection] { Array(kept.values) }
        func save(sealedKey: Data, fingerprint: String, newestWorkoutIDs: [String], at date: Date, for user: UserID) throws
            -> HevyConnection {
            guard !kept.values.contains(where: { $0.user != user && $0.fingerprint == fingerprint }) else { throw HevyConnectionInUse() }
            let saved = HevyConnection(user: user, sealedKey: sealedKey, fingerprint: fingerprint, state: .connected,
                                       connectedAt: date, checkedAt: date)
            kept[user] = saved
            return saved
        }
        func delete(for user: UserID) { kept[user] = nil }
        func note(_ state: HevyConnection.State, fingerprint: String, at date: Date, for user: UserID) {
            guard let now = kept[user], now.fingerprint == fingerprint else { return }
            kept[user] = HevyConnection(user: user, sealedKey: now.sealedKey, fingerprint: fingerprint, state: state,
                                        connectedAt: now.connectedAt, checkedAt: date)
        }
    }

    enum Mood: Sendable { case takesIt, refuses, isDown, talksNonsense }

    /// Its errors repeat the key, as a careless service's might.
    private actor Hevy {
        private(set) var calls = 0
        private let mood: Mood
        init(_ mood: Mood) { self.mood = mood }

        func newestWorkout(_ key: HevyKey) throws -> HevyWorkout? {
            calls += 1
            switch mood {
            case .takesIt: return HevyWorkout(id: "w1", title: "Leg day", endTime: "2026-12-22T09:00:00Z")
            case .refuses: throw HevyError.unauthorised(status: 401)
            case .isDown: throw HevyError.serverError(status: 502, body: "no answer for \(key.text)")
            case .talksNonsense: throw HevyError.decodingFailed(underlying: "no id", body: "<html>\(key.text)</html>")
            }
        }
    }

    private struct NoTemplates: ExerciseTemplateProviding {
        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { [:] }
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    /// Whoever the header names.
    private struct Named: CallerIdentifying {
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck {
            guard let user = try? UserID(header ?? "") else { return .missing }
            return .caller(Caller(user: user, signInID: "test"))
        }
    }

    private struct Answer {
        let status: HTTPResponse.Status
        let body: String
        let retryAfter: String?

        func payload() throws -> HevyConnectionPayload { try APIJSONCoding.decode(HevyConnectionPayload.self, from: Data(body.utf8)) }
        func says(_ refusal: HevyConnectionRefusal) -> Bool { body.contains(#""code":"\#(refusal.rawValue)""#) }
    }

    private struct World {
        let store = Store(), clock = SignInClock(), log = SignInLog()
        let hevy: Hevy
        let router: Router<BasicRequestContext>

        init(_ mood: Mood = .takesIt, takesKeys: Bool = true) throws {
            let hevy = Hevy(mood)
            self.hevy = hevy
            let vault = try #require(HevyKeyVault(secret: Data(0..<32)))
            let hub = HevyConnections(
                store: store, vault: vault, ownersKey: HevyConnectionRouteTests.ownersKey,
                makeCalls: { key in
                    HevyCalls(newestWorkout: { try await hevy.newestWorkout(key) }, workout: { throw HevyError.workoutNotFound(id: $0) },
                              workouts: { page, _ in HevyPage(page: page, pageCount: 0, items: []) },
                              workoutEvents: { _, page, _ in HevyPage(page: page, pageCount: 0, items: []) },
                              exerciseTemplates: { [] },
                              routineLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) })
                },
                makeTemplates: { _, _ in NoTemplates() }, now: { [clock] in clock.now }, logger: log.logger)
            let ingest = WebhookIngestService(
                authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
                ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
                runner: ImmediateBackgroundRunner())
            router = WebhookRouter.build(
                ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(), readAPIKey: nil, appWriteAPIKey: nil,
                callers: Named(), hevyConnections: takesKeys ? hub : nil, logger: log.logger)
        }

        func send(_ method: HTTPRequest.Method, as user: String = "friend", _ body: String? = nil) async throws -> Answer {
            try await Application(router: router).test(.router) { client in
                try await client.execute(uri: "/hevy/connection", method: method, headers: [.authorization: user],
                                         body: body.map(ByteBuffer.init(string:))) {
                    Answer(status: $0.status, body: String(buffer: $0.body), retryAfter: $0.headers[.retryAfter])
                }
            }
        }

        func give(_ key: String = HevyConnectionRouteTests.key, as user: String = "friend") async throws -> Answer {
            try await send(.put, as: user, #"{"schemaVersion":1,"key":"\#(key)"}"#)
        }
    }

    @Test("A key Hevy takes is kept, its last workout is shown once, and taking it back leaves nothing")
    func givenAndTakenBack() async throws {
        let world = try World()
        #expect(try await world.send(.get).payload().known == .notConnected)
        let given = try await world.give()
        let answer = try given.payload()
        #expect(given.status == .ok && answer.known == .connected && answer.newest?.title == "Leg day")
        let later = try await world.send(.get).payload()
        #expect(later.known == .connected && later.newest == nil && later.connectedAt == answer.connectedAt)
        // Nobody else sees any of it.
        #expect(try await world.send(.get, as: "another").payload().known == .notConnected)

        #expect(try await world.send(.delete, as: "another").status == .ok)
        #expect(await world.store.kept.count == 1)
        #expect(try await world.send(.delete).payload().known == .notConnected)
        #expect(await world.store.kept.isEmpty)
        #expect(try await world.send(.delete).status == .ok)
    }

    private static let turnedAway: [(mood: Mood, body: String, status: Int, refusal: HevyConnectionRefusal)] = [
        (.refuses, #"{"schemaVersion":1,"key":"2f6a4c1e-77b0-4d19"}"#, 422, .refusedByHevy),
        (.isDown, #"{"schemaVersion":1,"key":"2f6a4c1e-77b0-4d19"}"#, 503, .hevyNotAnswering),
        (.talksNonsense, #"{"schemaVersion":1,"key":"2f6a4c1e-77b0-4d19"}"#, 503, .hevyNotAnswering),
        (.takesIt, #"{"schemaVersion":1,"key":"not a key"}"#, 400, .notAKey),
        (.takesIt, #"{"schemaVersion":2,"key":"2f6a4c1e-77b0-4d19"}"#, 400, .notAKey),
        (.takesIt, #"{"schemaVersion":1,"key":"2f6a4c1e-77b0-4d19","player":"owner"}"#, 400, .notAKey),
        (.takesIt, "", 400, .notAKey),
        (.takesIt, String(repeating: "a", count: 9_000), 400, .notAKey)
    ]

    @Test("A key that is not taken has a reason of its own, which is never that the player is signed out, and nothing is kept",
          arguments: turnedAway)
    func refusals(mood: Mood, body: String, status: Int, refusal: HevyConnectionRefusal) async throws {
        let world = try World(mood)
        let answer = try await world.send(.put, body)
        #expect(answer.status.code == status && answer.says(refusal), "\(answer.body)")
        #expect(await world.store.kept.isEmpty)
    }

    @Test("One key is one player's, and the server's own is nobody else's. Neither answer says whose")
    func inUse() async throws {
        let world = try World()
        #expect(try await world.give(as: "first").status == .ok)
        for (key, user) in [(Self.key, "second"), (Self.ownersKey, "third")] {
            let answer = try await world.give(key, as: user)
            #expect(answer.status == .conflict && answer.says(.inUse))
            #expect(!answer.body.contains("first") && !answer.body.contains("owner"))
        }
        #expect(await world.store.kept.count == 1)
    }

    @Test("The owner's Hevy is the server's own: it is shown as that, and no key is taken or removed for it")
    func owner() async throws {
        let world = try World()
        #expect(try await world.send(.get, as: "owner").payload() == HevyConnectionPayload(state: .server))
        for answer in [try await world.give(as: "owner"), try await world.send(.delete, as: "owner")] {
            #expect(answer.status == .forbidden && answer.says(.ownersIsASetting))
        }
        #expect(await world.hevy.calls == 0)
        #expect(await world.store.kept.isEmpty)
    }

    @Test("A server with nothing to seal a key with says that it takes none, to everybody")
    func takesNone() async throws {
        let world = try World(takesKeys: false)
        for user in ["owner", "friend"] {
            for answer in [try await world.send(.get, as: user), try await world.give(as: user), try await world.send(.delete, as: user)] {
                #expect(answer.status == .serviceUnavailable && answer.says(.notTaken))
            }
        }
    }

    @Test("Five tries in ten minutes, for each player by themselves, and the sixth never reaches Hevy")
    func fiveTries() async throws {
        let world = try World(.refuses)
        for _ in 0..<5 { #expect(try await world.give().says(.refusedByHevy)) }
        let sixth = try await world.give()
        #expect(sixth.status == .tooManyRequests && sixth.says(.tooMany) && sixth.retryAfter == "600")
        #expect(await world.hevy.calls == 5)
        #expect(try await world.give(as: "another").says(.refusedByHevy))
        world.clock.advance(by: 601)
        #expect(try await world.give().says(.refusedByHevy))
    }

    /// Hevy's own errors hold the key here, and so might a body that is not one.
    @Test("No answer and no line of the log has any part of a key, whatever comes of it",
          arguments: [Mood.takesIt, .refuses, .isDown, .talksNonsense])
    func neverRepeated(mood: Mood) async throws {
        let world = try World(mood)
        var said: [String] = []
        said.append(try await world.give().body)
        said.append(try await world.give(as: "another").body)
        said.append(try await world.give(as: "owner").body)
        said.append(try await world.send(.put, "{\"key\":\"\(Self.key)").body)
        said.append(try await world.send(.get).body)
        said.append(try await world.send(.delete).body)
        #expect(!world.log.lines.isEmpty)
        for part in Self.key.split(separator: "-").map(String.init) where part.count >= 8 {
            #expect(!said.contains { $0.contains(part) })
            #expect(!world.log.lines.contains { $0.contains(part) })
        }
    }
}
