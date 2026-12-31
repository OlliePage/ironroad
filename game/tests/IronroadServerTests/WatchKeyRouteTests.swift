import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

/// What a Watch's own key opens, over the whole server and its own database.
///
/// A route is shut to a Watch unless its own line says otherwise, so the list
/// is written out here and every route the server has is tried against it.
/// A Watch reads 403 as "not from here", 401 as "ask the iPhone for a new key"
/// and 503 as "try later" (`docs/superpowers/specs/2026-12-26-watch-key-design.md`).
///
/// A key is only ever handed to `#expect` as a yes or no.
@Suite("What a Watch's key opens")
struct WatchKeyRouteTests {
    private typealias Route = ListedRoute
    private typealias Answer = RouteAnswer

    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let appWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let anotherWriteKey = "write-key-0c7f3e91b5d248a6903ec71f5ab8d264"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let wrongKey = "wrong-key-0d3b8f1c6a2e49758b04c9d7e1f3a562"
    private static let friend = try! UserID("friend")
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 60 * minute
    private static let day: TimeInterval = 24 * hour

    private static let openToAWatch: Set<String> = [
        "POST /auth/sign-out", "POST /drops/{workoutID}/open", "POST /bag/lamps/spend", "PUT /bag/worn/{slot}", "PUT /equipment/slots/{slot}",
        "POST /equipment-discoveries/{id}/action", "POST /bag/drink", "POST /activities/questions/{recordID}/answer",
        "POST /activities/health", "POST /events/{eventID}/complete", "POST /diaries/outings", "POST /diaries/seen",
        "POST /diaries/{diary}/{tier}/claim", "POST /body-mass", "PUT /notification-preferences",
        "PUT /rival", "POST /rival/meet", "POST /rival/wager",
        "POST /forecast/routines/refresh", "POST /train/workouts", "POST /activities/track", "POST /activities/races"
    ]

    /// The routes that are nobody's as a player.
    private static let otherRoutes: Set<String> = [
        "GET /health", "POST /webhooks/hevy", "POST /content", "GET /health/report", "GET /reconciliation",
        "GET /operator/summary", "POST /auth/apple/challenge", "POST /auth/apple/sign-in"
    ]

    // MARK: A server

    /// What outlives a server that is started again.
    private struct Home: Sendable {
        let clock = SignInClock()
        let log = SignInLog()
        let database: IronroadDatabase
        let signIns: SQLiteSignInStore

        init() async throws {
            database = try .inMemory()
            signIns = SQLiteSignInStore(database: database)
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: readKey, at: clock.now)
            try await database.writer.write { db in
                try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                               arguments: [String(repeating: "f", count: 64)])
            }
        }

        /// Signs a player in on their iPhone, and gives its app-write key.
        func signIn(_ user: UserID = .owner) async throws -> String {
            try await signIns.begin(for: user, at: clock.now).appWrite.text
        }
    }

    private struct Server: Sendable {
        let home: Home
        let client: any TestClientProtocol
        let runner: DetachedBackgroundRunner
        let routes: [Route]
        var playerRoutes: [Route] { routes.filter { !otherRoutes.contains($0.description) } }

        func send(_ route: Route, _ key: String?, _ body: ByteBuffer = ByteBuffer(string: "{}")) async throws -> Answer {
            try await send(route.method, route.uri, key, route.method == .get ? ByteBuffer() : body)
        }

        /// Every use of a key has been written down by the time this returns.
        func send(_ method: HTTPRequest.Method, _ uri: String, _ key: String?, _ body: ByteBuffer = ByteBuffer()) async throws -> Answer {
            let answer = Answer(try await client.execute(uri: uri, method: method,
                headers: key.map { [.authorization: $0] } ?? [:], body: body))
            await runner.drain()
            return answer
        }

        /// What an iPhone with this app-write key gets for its Watch.
        func watchKey(_ appWriteKey: String) async throws -> String {
            struct Made: Decodable { let schemaVersion: Int, watchKey: String }
            let answer = try await send(.post, "/watch/key", appWriteKey)
            try #require(answer.status == .ok)
            let made = try JSONDecoder().decode(Made.self, from: Data(answer.body.utf8))
            #expect(made.schemaVersion == 1)
            return made.watchKey
        }

        func opens(_ key: String) async throws -> Bool { try await send(.post, "/diaries/seen", key).status == .badRequest }
    }

    private func withServer(
        _ home: Home, _ mode: SignInMode = .owner, sharedKeys: Bool = true, appWriteKey: String? = appWriteKey,
        watchKeys: Bool = true, _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let (database, clock) = (home.database, home.clock)
        let set = SQLiteStoreSet(database: database, user: .owner, energyXPDeadlinePolicy: .default,
            now: { clock.now }, projectionBodyMassResolver: { _, _, _ in 80 }, diariesEnabled: true,
            mixingEnabled: true, refreshExerciseTemplates: { [] })
        let settings = ServerSettings(webhookSecret: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            webhookPath: "/webhooks/hevy", readAPIKey: sharedKeys ? Self.readKey : nil,
            appWriteAPIKey: sharedKeys ? appWriteKey : nil, notificationWriteAPIKey: sharedKeys ? Self.notificationKey : nil,
            contentPublishAPIKey: "publish-key-7c3a92d15e08b46f8ac1de70b95c4f21",
            operatorAPIKey: "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42", signIn: mode, watchKeysEnabled: watchKeys,
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300), energyXPDeadlinePolicy: .default,
            archiveDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("watch-key-\(UUID().uuidString)"),
            activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: set.stores, settings: settings,
            fetchWorkout: { _ in throw CancellationError() }, currentUser: SingleOwnerUserResolver(), now: { clock.now },
            xpForecast: XPForecastService(
                store: SQLiteXPForecastStore(database: database, bodyMassResolver: { _, _, _ in 80 }),
                templates: set.exerciseTemplates, fetchLibrary: { HevyRoutineLibrary(routines: [], folders: [], fetchedAt: $0) },
                connection: "test", configuredBodyMassKilograms: 80, now: { clock.now }),
            xpForecastEnabled: true, trainParts: [.lift, .watchRun], mixingEnabled: true, logger: home.log.logger)
        let (routes, runner) = (composition.router.routes.map(Route.init), composition.runner)
        try await Application(router: composition.router).test(.router) { client in
            try await body(Server(home: home, client: client, runner: runner, routes: routes))
        }
    }

    // MARK: The list

    @Test("A live Watch key opens these twenty-one routes, is told that every other player's route is not for it, and is no key at all anywhere else",
          arguments: [true, false])
    func exactlyTheList(bySignIn: Bool) async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let key = try await server.watchKey(bySignIn ? home.signIn() : Self.appWriteKey)
            var opened: Set<String> = []
            for route in server.playerRoutes {
                let answer = try await server.send(route, key)
                #expect(!answer.isStored, "\(route)")
                if answer.status == .forbidden {
                    let unsigned = try await server.send(route, nil)
                    #expect(unsigned.status == .unauthorized, "\(route) with no key")
                    let isRight = unsigned.body.isEmpty ? answer.body.isEmpty : answer.body.contains(#""code":"key_not_allowed""#)
                    #expect(isRight, "\(route) said \(answer.body)")
                } else {
                    #expect([.ok, .badRequest, .notFound, .conflict].contains(answer.status), "\(route) said \(answer.status)")
                    opened.insert(route.description)
                }
            }
            #expect(opened == Self.openToAWatch)
            #expect(opened.count == 22)

            #expect(Set(server.routes.map(\.description)).isSuperset(of: Self.otherRoutes))
            for route in server.routes where Self.otherRoutes.contains(route.description) {
                #expect(try await server.send(route, key) == server.send(route, Self.wrongKey), "\(route)")
            }
            for uri in ["/health/report", "/reconciliation", "/operator/summary"] {
                #expect(try await server.send(.get, uri, key).status == .unauthorized, "\(uri)")
            }
            let used = try await home.database.writer.read { try Double.fetchOne($0, sql: "SELECT last_used_at FROM watch_key") }
            #expect(used == home.clock.now.timeIntervalSince1970)
        }
    }

    @Test("The shared app-write key still opens the same routes, and on a server without one they say 503 to it, not 401")
    func theIPhonesKeyIsAsItWas() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            for route in server.playerRoutes where Self.openToAWatch.contains(route.description) {
                let status = try await server.send(route, Self.appWriteKey).status
                #expect([.ok, .badRequest, .notFound, .conflict].contains(status), "\(route) said \(status)")
            }
        }
        let key = try await home.signIn()
        try await withServer(home, appWriteKey: nil) { server in
            let watch = try await server.watchKey(key)
            for route in server.playerRoutes where Self.openToAWatch.contains(route.description) {
                #expect(try await server.send(route, Self.appWriteKey).status == .serviceUnavailable, "\(route)")
                let isOpen = try await ![.unauthorized, .forbidden, .serviceUnavailable].contains(server.send(route, watch).status)
                #expect(isOpen, "\(route)")
            }
        }
    }

    // MARK: A key that no longer works

    private enum Spent: CaseIterable, Sendable {
        case neverMade, half, longer, ended, replaced
        /// Made with a shared key.
        case sharedKeyChanged, sharedKeyUnset, sharedKeysOff, playerSignedIn
        /// Made by a sign-in.
        case signedOut, signedInAgain, unused, signInOff

        var isOfASignIn: Bool { [.signedOut, .signedInAgain, .unused, .signInOff].contains(self) }
    }

    /// 401 brings the Watch a new key, so it is for these and nothing else.
    @Test("A Watch key that is finished with gets 401 from every player's route, open to a Watch or not", arguments: Spent.allCases)
    private func spentKeys(spent: Spent) async throws {
        let home = try await Home()
        let given = Given()
        try await withServer(home) { server in
            let iPhone = spent.isOfASignIn ? try await home.signIn() : Self.appWriteKey
            var key = try await server.watchKey(iPhone)
            let worked = try await server.opens(key)
            #expect(worked)
            switch spent {
            case .neverMade: key = WatchKey().text
            case .half: key = String(key.prefix(24))
            case .longer: key += "A"
            case .ended: #expect(try await server.send(.delete, "/watch/key", iPhone).status == .noContent)
            case .replaced: _ = try await server.watchKey(iPhone)
            case .sharedKeyChanged, .sharedKeyUnset, .sharedKeysOff, .signInOff: break
            case .playerSignedIn, .signedInAgain: _ = try await home.signIn()
            case .signedOut:
                #expect(try await server.send(.post, "/auth/sign-out", iPhone,
                    ByteBuffer(string: #"{"schemaVersion":1,"reason":"player"}"#)).status == .noContent)
            case .unused: home.clock.advance(by: 180 * Self.day)
            }
            await given.set(key)
        }
        let writeKey: String? = switch spent {
        case .sharedKeyChanged: Self.anotherWriteKey
        case .sharedKeyUnset: nil
        default: Self.appWriteKey
        }
        try await withServer(home, spent == .signInOff ? .off : .owner, sharedKeys: spent != .sharedKeysOff, appWriteKey: writeKey) { server in
            let key = await given.key
            for route in server.playerRoutes {
                let status = try await server.send(route, key).status
                #expect(status == .unauthorized, "\(route)")
            }
        }
    }

    /// Hands a key from one server to the next.
    private actor Given {
        private(set) var key = ""
        func set(_ key: String) { self.key = key }
    }

    @Test("A Watch key that a sign-in made goes on working when the shared keys change or go", arguments: [true, false])
    func outlivesTheSharedKeys(sharedKeys: Bool) async throws {
        let home = try await Home()
        let given = Given()
        try await withServer(home) { server in await given.set(try await server.watchKey(try await home.signIn())) }
        try await withServer(home, sharedKeys: sharedKeys, appWriteKey: Self.anotherWriteKey) { server in
            let works = try await server.opens(await given.key)
            #expect(works)
        }
    }

    // MARK: When the server cannot say

    @Test("A database that cannot be read says try later to every Watch, never that its key is wrong")
    func databaseFault() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let key = try await server.watchKey(Self.appWriteKey)
            // Not by closing the database: SQLite on Linux crashes when a closed one is read.
            try await home.database.writer.write { try $0.execute(sql: "ALTER TABLE watch_key RENAME TO hidden") }
            for route in server.playerRoutes {
                #expect(try await server.send(route, key).status == .serviceUnavailable, "\(route)")
            }
            // The iPhone, asking for one or ending it.
            for method in [HTTPRequest.Method.post, .delete] {
                let answer = try await server.send(method, "/watch/key", Self.appWriteKey)
                #expect(answer.status == .serviceUnavailable)
                #expect(answer.body.contains(#""code":"service_unavailable""#))
            }
            #expect(!home.log.holds(key))
        }
    }

    @Test("Switched off, every Watch key is told to try later and none can be made, and switched on again it all works as before",
          arguments: [true, false])
    func switchedOff(bySignIn: Bool) async throws {
        let home = try await Home()
        let given = Given()
        let iPhone = bySignIn ? try await home.signIn() : Self.appWriteKey
        try await withServer(home) { server in await given.set(try await server.watchKey(iPhone)) }
        try await withServer(home, watchKeys: false) { server in
            for route in server.playerRoutes {
                let answer = try await server.send(route, await given.key)
                #expect(answer.status == .serviceUnavailable, "\(route)")
                #expect(try await server.send(route, WatchKey().text) == answer, "\(route)")
            }
            for method in [HTTPRequest.Method.post, .delete] {
                let answer = try await server.send(method, "/watch/key", iPhone)
                #expect(answer.status == .notFound)
                #expect(!answer.isStored)
            }
            #expect(server.playerRoutes.count == 138)
        }
        try await withServer(home) { server in
            let works = try await server.opens(await given.key)
            #expect(works)
        }
    }

    // MARK: Making and ending one

    @Test("An iPhone is given a key for its Watch, in place of the one before, and can end it, again if need be")
    func makingAndEnding() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            for iPhone in [Self.appWriteKey, try await home.signIn()] {
                let answer = try await server.send(.post, "/watch/key", iPhone)
                #expect(answer.status == .ok)
                #expect(!answer.isStored)
                let fields = try #require(try JSONSerialization.jsonObject(with: Data(answer.body.utf8)) as? [String: Any])
                #expect(Set(fields.keys) == ["schemaVersion", "watchKey"])
                #expect(fields["schemaVersion"] as? Int == 1)
                let first = fields["watchKey"] as? String ?? ""
                let isOne = first.hasPrefix("irw1_") && first.utf8.count == 48
                #expect(isOne)

                let second = try await server.watchKey(iPhone)
                #expect(try await [server.opens(first), server.opens(second)] == [false, true])
                for _ in 0..<2 {
                    let ended = try await server.send(.delete, "/watch/key", iPhone)
                    #expect(ended.status == .noContent && ended.body.isEmpty && !ended.isStored)
                    #expect(try await !server.opens(second))
                }
                for key in [first, second, iPhone] { #expect(!home.log.holds(key)) }
            }
        }
    }

    @Test("A Watch can neither make a Watch key nor end one, and neither can the keys that only read or receive")
    func onlyTheIPhone() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let key = try await server.watchKey(Self.appWriteKey)
            for method in [HTTPRequest.Method.post, .delete] {
                #expect(try await server.send(method, "/watch/key", key).status == .forbidden)
                for other in [Self.readKey, Self.notificationKey, Self.wrongKey] {
                    #expect(try await server.send(method, "/watch/key", other).status == .unauthorized)
                }
                #expect(try await server.send(method, "/watch/key", nil).status == .unauthorized)
            }
            #expect(try await server.opens(key))
        }
    }

    @Test("One player's iPhone gives and takes only their own Watch's key")
    func playersApart() async throws {
        let home = try await Home()
        try await withServer(home, .friends) { server in
            let owners = try await home.signIn(), friends = try await home.signIn(Self.friend)
            let ownersWatch = try await server.watchKey(owners), friendsWatch = try await server.watchKey(friends)
            #expect(try await [server.opens(ownersWatch), server.opens(friendsWatch)] == [true, true])
            #expect(try await server.send(.delete, "/watch/key", friends).status == .noContent)
            #expect(try await [server.opens(ownersWatch), server.opens(friendsWatch)] == [true, false])
        }
    }

    /// The caller was looked up while their sign-in was open, and another has
    /// taken its place by the time the key is to be made.
    @Test("A request that lands after its sign-in was replaced gets 401, and the new sign-in's Watch goes on")
    func lateRequest() async throws {
        let home = try await Home()
        let store = SQLiteWatchKeyStore(database: home.database)
        let earlier = try await home.signIn()
        let late = try #require(try await home.signIns.signIn(
            fingerprint: PersonalKey.fingerprint(of: earlier), scope: .appWrite, at: home.clock.now))
        try await withServer(home) { server in
            let key = try await server.watchKey(try await home.signIn())
            let router = Router()
            WatchKeyRoutes(store: store, now: { home.clock.now }, logger: home.log.logger).mount(on: PlayerRoutes(
                router: router, callers: Late(caller: Caller(user: .owner, signInID: late.id))))
            try await Application(router: router).test(.router) { client in
                let answer = Answer(try await client.execute(uri: "/watch/key", method: .post, headers: [.authorization: earlier]))
                #expect(answer.status == .unauthorized)
                #expect(answer.body.contains(#""code":"unauthorized""#))
            }
            #expect(try await server.opens(key))
        }
    }

    private struct Late: CallerIdentifying {
        let caller: Caller
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck { .caller(caller) }
    }

    // MARK: What a Watch may send

    private struct Outing: Sendable, CustomStringConvertible {
        let description: String
        var ended: TimeInterval = 10 * minute
        var lasted: TimeInterval = 20 * minute
        var method = ActivityScoreMethod.performanceDistance
        var activity = ActivityType.running
        var metres: Double? = 4_000
        var watts: Double?
        /// Why a Watch may not send it, or nil if it may.
        let refusal: String?

        func submission(_ now: Date) -> HealthActivitySubmission {
            let uuid = UUID().uuidString.lowercased(), end = now.addingTimeInterval(-ended)
            return HealthActivitySubmission(submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: activity,
                startedAt: end.addingTimeInterval(-lasted), endedAt: end, activeSeconds: 20 * minute, distanceMetres: metres,
                averageWatts: watts, method: method, heartRateBaseXP: method == .heartRateFallback ? 200 : nil, formulaVersion: 6)
        }
    }

    private static func reason(_ answer: Answer) -> String? {
        struct Envelope: Decodable {
            struct Detail: Decodable { let code: String, reason: String? }
            let error: Detail
        }
        return (try? JSONDecoder().decode(Envelope.self, from: Data(answer.body.utf8))).map { "\($0.error.code) \($0.error.reason ?? "")" }
    }

    /// An outing pays XP and boxes, so a copied key could invent years of them.
    /// The method is only a label, so one that the server itself would not
    /// score by its distance is refused whatever the label says.
    @Test("A Watch may send a recent outing of a believable length that was measured by its distance. An iPhone is held to none of that", arguments: [
        Outing(description: "today's", refusal: nil),
        Outing(description: "on a treadmill, 5 km typed at the end", metres: 5_000, refusal: nil),
        Outing(description: "30 days old", ended: 30 * day, refusal: nil),
        Outing(description: "over 30 days old", ended: 30 * day + 1, refusal: "ended_too_long_ago"),
        Outing(description: "48 hours long", lasted: 48 * hour, refusal: nil),
        Outing(description: "over 48 hours long", lasted: 48 * hour + 1, refusal: "lasted_too_long"),
        Outing(description: "by heart rate", method: .heartRateFallback, refusal: "method_not_allowed"),
        Outing(description: "by power", method: .performancePower, refusal: "method_not_allowed"),
        Outing(description: "by its length", method: .durationEstimate, refusal: "method_not_allowed"),
        Outing(description: "by minutes of flexibility", method: .flexibilityMinutes, refusal: "method_not_allowed"),
        Outing(description: "a ride with its distance and its watts", activity: .cycling, metres: 8_000, watts: 150, refusal: nil),
        Outing(description: "a ride labelled by distance, with only its watts", activity: .cycling, metres: nil, watts: 150, refusal: "method_not_allowed"),
        Outing(description: "yoga labelled by distance, with none", activity: .yoga, metres: nil, refusal: "method_not_allowed"),
        Outing(description: "yoga with a distance", activity: .yoga, refusal: "method_not_allowed"),
        Outing(description: "a run labelled by distance, with none", metres: nil, refusal: "method_not_allowed"),
        Outing(description: "a run labelled by distance, of no metres", metres: 0, refusal: "method_not_allowed"),
        Outing(description: "tennis, which has only a time", activity: .tennis, metres: nil, refusal: "method_not_allowed"),
        Outing(description: "golf with a distance", activity: .golf, refusal: "method_not_allowed"),
        Outing(description: "a run at an impossible pace", metres: 400_000, refusal: "method_not_allowed")
    ])
    private func outings(outing: Outing) async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let watch = try await server.watchKey(Self.appWriteKey)
            let body = ByteBuffer(data: try APIJSONCoding.encode(outing.submission(home.clock.now)))
            let answer = try await server.send(.post, "/activities/health", watch, body)
            #expect(answer.status == (outing.refusal == nil ? .ok : .badRequest))
            #expect(Self.reason(answer) == outing.refusal.map { "health_activity_invalid \($0)" })
            let iPhone = try await server.send(.post, "/activities/health", Self.appWriteKey, body)
            #expect(iPhone.status == .ok)
            #expect(iPhone.body.contains(#""duplicate":true"#) == (outing.refusal == nil), "a refused outing was not kept")
        }
    }

    /// The track pays nothing, but it is what is raced against ever after.
    @Test("A Watch may send how its own run went, once, and nothing of anybody else's run")
    func tracks() async throws {
        let home = try await Home()
        try await withServer(home, .friends) { server in
            let watch = try await server.watchKey(home.signIn()), friend = try await home.signIn(Self.friend)
            func track(_ outing: HealthActivitySubmission, metres: Double = 4_000) throws -> ByteBuffer {
                ByteBuffer(data: try APIJSONCoding.encode(ActivityTrackSubmission(
                    recordID: outing.submissionID, runID: outing.workoutUUID, activity: .running, startedAt: outing.startedAt, endedAt: outing.endedAt,
                    activeSeconds: outing.activeSeconds ?? 0, distanceMetres: metres, isIndoor: false, distanceSource: .watch,
                    metres: (1...120).map { Double($0) * metres / 120 })))
            }
            let run = Outing(description: "", refusal: nil).submission(home.clock.now)
            #expect(try await server.send(.post, "/activities/track", watch, track(run)).status == .notFound)
            #expect(try await server.send(.post, "/activities/health", watch, ByteBuffer(data: APIJSONCoding.encode(run))).status == .ok)
            #expect(try await server.send(.post, "/activities/track", watch, track(run)).status == .created)
            #expect(try await server.send(.post, "/activities/track", watch, track(run)).status == .ok)
            #expect(try await server.send(.post, "/activities/track", watch, track(run, metres: 3_990)).status == .conflict)
            let kept = try await home.database.writer.read { try String.fetchAll($0, sql: "SELECT distance_source FROM activity_track") }
            #expect(kept == ["watch"])

            let theirs = Outing(description: "", ended: 3 * Self.hour, refusal: nil).submission(home.clock.now)
            #expect(try await server.send(.post, "/activities/health", friend, ByteBuffer(data: APIJSONCoding.encode(theirs))).status == .ok)
            let refused = try await server.send(.post, "/activities/track", watch, track(theirs))
            #expect(refused.status == .notFound && Self.reason(refused) == "record_not_found ")
        }
    }

    /// One over 48 hours is refused to an iPhone too, by the diary's own rules.
    @Test("An achievement's outing is held to the same age and length from a Watch, and one bad one refuses the lot")
    func diaryOutings() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let watch = try await server.watchKey(Self.appWriteKey)
            func body(_ outings: (ended: TimeInterval, lasted: TimeInterval)...) throws -> ByteBuffer {
                ByteBuffer(data: try APIJSONCoding.encode(DiaryOutingSubmission(outings: outings.map { outing in
                    let end = home.clock.now.addingTimeInterval(-outing.ended)
                    return DiaryOutingPayload(id: UUID().uuidString.lowercased(), kind: .hiking, startedAt: end.addingTimeInterval(-outing.lasted),
                        endedAt: end, durationSeconds: 20 * Self.minute, distanceMetres: 4_000, ascentMetres: 300)
                })))
            }
            for good in [try body((Self.hour, Self.hour), (30 * Self.day, Self.hour)), try body((Self.hour, 48 * Self.hour))] {
                #expect(try await server.send(.post, "/diaries/outings", watch, good).status == .ok)
            }
            let old = try body((Self.hour, Self.hour), (30 * Self.day + 1, Self.hour))
            let refused = try await server.send(.post, "/diaries/outings", watch, old)
            #expect(refused.status == .badRequest)
            #expect(Self.reason(refused) == "diary_outing_invalid ended_too_long_ago")
            let taken = try await server.send(.post, "/diaries/outings", Self.appWriteKey, old)
            #expect(taken.status == .ok)
            #expect(taken.body.contains(#""recorded":2"#), "the Watch's was not kept, not even the good one")

            let long = try body((Self.hour, 48 * Self.hour + 1))
            #expect(Self.reason(try await server.send(.post, "/diaries/outings", watch, long)) == "diary_outing_invalid lasted_too_long")
            #expect(Self.reason(try await server.send(.post, "/diaries/outings", Self.appWriteKey, long)) == "diary_outing_invalid invalid_dates")
        }
    }

    /// Every stored one is judged again on each that follows, and none can be
    /// taken back, so a copied key may add only a few at a time.
    @Test("A Watch may send five achievement outings at once, and an iPhone fifty")
    func diaryOutingsAtOnce() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let watch = try await server.watchKey(Self.appWriteKey)
            func body(_ count: Int) throws -> ByteBuffer {
                ByteBuffer(data: try APIJSONCoding.encode(DiaryOutingSubmission(outings: (0..<count).map { index in
                    let end = home.clock.now.addingTimeInterval(-Double(index + 1) * Self.hour)
                    return DiaryOutingPayload(id: UUID().uuidString.lowercased(), kind: .hiking, startedAt: end.addingTimeInterval(-20 * Self.minute),
                        endedAt: end, durationSeconds: 20 * Self.minute, distanceMetres: 1_000, ascentMetres: 30)
                })))
            }
            #expect(try await server.send(.post, "/diaries/outings", watch, try body(5)).status == .ok)
            let six = try body(6)
            let refused = try await server.send(.post, "/diaries/outings", watch, six)
            #expect(refused.status == .badRequest)
            #expect(Self.reason(refused) == "diary_outing_invalid too_many_outings")
            let taken = try await server.send(.post, "/diaries/outings", Self.appWriteKey, six)
            #expect(taken.status == .ok)
            #expect(taken.body.contains(#""recorded":6"#), "none of the Watch's six was kept")
            #expect(try await server.send(.post, "/diaries/outings", Self.appWriteKey, try body(50)).status == .ok)
            #expect(Self.reason(try await server.send(.post, "/diaries/outings", Self.appWriteKey, try body(51)))
                == "diary_outing_invalid too_many_outings")
        }
    }

    /// A weight cannot be deleted, and every lift with the body in it follows it.
    @Test("A Watch may send a weight from the last 24 hours, and an iPhone an older one",
          arguments: [(0.0, true), (86_400.0, true), (86_401.0, false)])
    func weights(secondsAgo: TimeInterval, isTaken: Bool) async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let watch = try await server.watchKey(Self.appWriteKey)
            let body = ByteBuffer(data: try APIJSONCoding.encode(BodyMassReadingRequest(
                readingID: "mass-\(UUID().uuidString.lowercased())", kilograms: 80,
                measuredAt: home.clock.now.addingTimeInterval(-secondsAgo), source: .manual)))
            let answer = try await server.send(.post, "/body-mass", watch, body)
            #expect(answer.status == (isTaken ? .ok : .badRequest))
            #expect(Self.reason(answer) == (isTaken ? nil : "body_mass_invalid measured_too_long_ago"))
            let iPhone = try await server.send(.post, "/body-mass", Self.appWriteKey, body)
            #expect(iPhone.status == .ok)
            #expect(iPhone.body.contains(#""duplicate":true"#) == isTaken)
        }
    }

    // MARK: Limits

    @Test("A Watch over its limit is told when to come back, and the iPhone beside it is not held up")
    func overTheLimit() async throws {
        let home = try await Home()
        try await withServer(home) { server in
            let watch = try await server.watchKey(Self.appWriteKey)
            for (method, uri, limit) in [(HTTPRequest.Method.post, "/activities/health", 10), (.post, "/forecast/routines/refresh", 2)] {
                var answers: [HTTPResponse.Status: Int] = [:]
                for _ in 0..<(limit + 5) { answers[try await server.send(method, uri, watch, ByteBuffer(string: "{}")).status, default: 0] += 1 }
                #expect(answers[.tooManyRequests] == 5, "\(uri)")
                #expect(try await server.send(method, uri, watch).headers.contains("Retry-After: 60"))
                #expect(try await server.send(method, uri, Self.appWriteKey).status != .tooManyRequests)
            }
            for _ in 0..<48 { #expect(try await server.opens(watch)) }
            #expect(try await server.send(.post, "/diaries/seen", watch).status == .tooManyRequests)
            home.clock.advance(by: 60)
            #expect(try await server.opens(watch))
        }
    }
}

private extension SignInLog {
    /// Whether this key, or its fingerprint, is in a line.
    func holds(_ key: String) -> Bool {
        let fingerprint = PersonalKey.fingerprint(of: key)
        let hidden = [String(key.dropFirst(5)), fingerprint.map { String(format: "%02x", $0) }.joined(),
                      fingerprint.base64EncodedString(), Base64URL.encode(fingerprint)]
        return lines.contains { line in hidden.contains { line.localizedCaseInsensitiveContains($0) } }
    }
}
