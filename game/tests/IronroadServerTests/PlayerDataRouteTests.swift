import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import IronroadCore
import NIOCore
import Testing

@testable import IronroadServer

@Suite("Routes for deleting one kind of data, or one workout")
struct PlayerDataRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let instant = Date(timeIntervalSince1970: 1_798_000_000)
    private static let friday = Date(timeIntervalSince1970: 1_797_000_000)

    private actor Store: PlayerDataStore {
        struct Broken: Error {}
        private(set) var asked: [PlayerDataTarget] = []
        private(set) var deleted: [PlayerDataTarget] = []
        private(set) var users: Set<UserID> = []
        private let error: (any Error)?
        init(failing error: (any Error)? = nil) { self.error = error }

        static func answer(_ target: PlayerDataTarget) -> PlayerDataDeletionPayload {
            PlayerDataDeletionPayload(kind: target.kind, count: 3, routines: target.kind == .hevy ? 2 : nil, firstAt: PlayerDataRouteTests.friday,
                                      lastAt: PlayerDataRouteTests.instant,
                                      xpBefore: 900, xpAfter: 600, levels: [.init(skill: "chest", before: 9, after: 7)], stamp: "seen")
        }
        func weighIns(for user: UserID) throws -> WeighInsPayload {
            users.insert(user)
            if let error { throw error }
            return WeighInsPayload(weighIns: [.init(readingID: "mass-1", kilograms: 80.5, measuredAt: PlayerDataRouteTests.friday, source: .manual)])
        }
        func preview(_ target: PlayerDataTarget, at date: Date, for user: UserID) throws -> PlayerDataDeletionPayload {
            users.insert(user)
            asked.append(target)
            if let error { throw error }
            return Self.answer(target)
        }
        func delete(_ target: PlayerDataTarget, stamp: String, at date: Date, for user: UserID) throws -> PlayerDataDeletionPayload {
            users.insert(user)
            if let error { throw error }
            guard stamp == "seen" else { throw PlayerDataRefusal.changedSinceAsked }
            deleted.append(target)
            return Self.answer(target)
        }

        static func workout(_ id: String) -> WorkoutDeletionPayload {
            WorkoutDeletionPayload(workoutID: id, title: "Push A", endedAt: PlayerDataRouteTests.friday, xpBefore: 900, xpAfter: 600,
                                   forgedThousandths: 9_000, balanceThousandths: -4_000, items: [.init(itemID: "lamp_lesser", quantity: 2)],
                                   charges: [.init(itemID: "bread", quantity: 1, thousandths: 250)], pets: ["chest"],
                                   medals: [.init(medal: .silver, kind: .running, metres: 5_000, nextAt: nil)],
                                   records: [.init(title: "Bench Press", kind: .heaviest, kilogramsBefore: 102.5, kilogramsAfter: 100)],
                                   achievements: 3, rank: .init(before: "Packbearer", after: "Dustfoot"), energySpent: 14, copies: [.hevy],
                                   stamp: "seen")
        }
        static let hidden = HiddenWorkoutsPayload(count: 3, firstAt: PlayerDataRouteTests.friday, lastAt: PlayerDataRouteTests.instant, stamp: "seen")
        private(set) var workoutsAsked: [String] = []
        private(set) var workoutsDeleted: [String] = []

        private func check(_ stamp: String) throws {
            if let error { throw error }
            guard stamp == "seen" else { throw PlayerDataRefusal.changedSinceAsked }
        }
        func previewWorkout(_ id: String, at date: Date, for user: UserID) throws -> WorkoutDeletionPayload {
            users.insert(user)
            workoutsAsked.append(id)
            if let error { throw error }
            return Self.workout(id)
        }
        func deleteWorkout(_ id: String, stamp: String, at date: Date, for user: UserID) throws -> WorkoutDeletionPayload {
            users.insert(user)
            try check(stamp)
            workoutsDeleted.append(id)
            return Self.workout(id)
        }
        func hiddenWorkouts(at date: Date, for user: UserID) throws -> HiddenWorkoutsPayload {
            users.insert(user)
            workoutsAsked.append("hidden")
            if let error { throw error }
            return Self.hidden
        }
        func deleteHiddenWorkouts(stamp: String, at date: Date, for user: UserID) throws -> HiddenWorkoutsPayload {
            users.insert(user)
            try check(stamp)
            workoutsDeleted.append("hidden")
            return Self.hidden
        }
    }

    private struct Friend: CallerIdentifying {
        let user: UserID
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck {
            .caller(Caller(user: user, signInID: "friend"))
        }
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private func send(_ method: HTTPRequest.Method, _ uri: String, _ key: String, as callers: (any CallerIdentifying)? = nil,
                      to store: Store?) async throws -> (HTTPResponse.Status, String) {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey, callers: callers, playerData: store, now: { Self.instant })
        return try await Application(router: router).test(.router) { client in
            try await client.execute(uri: uri, method: method, headers: [.authorization: key]) { ($0.status, String(buffer: $0.body)) }
        }
    }

    @Test("Asking says what would go, and only a delete with that answer's stamp deletes it", arguments: PlayerDataKind.allCases)
    func asksThenDeletes(kind: PlayerDataKind) async throws {
        let store = Store(), address = "/my-data/\(kind.rawValue)"
        let asked = try await send(.get, address, Self.readKey, to: store)
        #expect(asked.0 == .ok)
        #expect(try APIJSONCoding.decode(PlayerDataDeletionPayload.self, from: Data(asked.1.utf8)) == Store.answer(.all(kind)))
        #expect(await store.deleted.isEmpty)

        let unasked = try await send(.delete, address, Self.writeKey, to: store)
        #expect(unasked.0 == .badRequest && unasked.1.contains(#""code":"stamp_missing""#))
        let stale = try await send(.delete, address + "?stamp=older", Self.writeKey, to: store)
        #expect(stale.0 == .conflict && stale.1.contains(#""code":"changed_since_asked""#))
        #expect(try await send(.delete, address + "?stamp=seen", Self.readKey, to: store).0 == .unauthorized)
        #expect(await store.deleted.isEmpty)

        #expect(try await send(.delete, address + "?stamp=seen", Self.writeKey, to: store).0 == .ok)
        #expect(await store.deleted == [.all(kind)])
        #expect(await store.users == [.owner])
    }

    @Test("One weigh-in has an address of its own, and no other kind does")
    func oneWeighIn() async throws {
        let store = Store()
        let listed = try await send(.get, "/weigh-ins", Self.readKey, to: store)
        #expect(try APIJSONCoding.decode(WeighInsPayload.self, from: Data(listed.1.utf8)).weighIns.map(\.readingID) == ["mass-1"])
        #expect(try await send(.delete, "/my-data/weight/mass-1?stamp=seen", Self.writeKey, to: store).0 == .ok)
        #expect(await store.deleted == [.weighIn("mass-1")])
        for address in ["/my-data/hevy/w", "/my-data/everything", "/my-data/energy/1", "/my-data/workouts", "/my-data/hidden-workouts/1"] {
            let refused = try await send(.get, address, Self.readKey, to: store)
            #expect(refused.0 == .notFound && refused.1.contains(#""code":"unknown_data""#), "\(address)")
        }
        #expect(await store.asked.isEmpty)
    }

    @Test("One workout, and those the Log only hid, each say what would go and take that answer's stamp", arguments: [
        ("/my-data/workouts/activity-health-a1", "activity-health-a1"), ("/my-data/hidden-workouts", "hidden"),
    ])
    func workouts(address: String, name: String) async throws {
        let store = Store(), asked = try await send(.get, address, Self.readKey, to: store), said = Data(asked.1.utf8)
        #expect(asked.0 == .ok)
        if name == "hidden" {
            #expect(try APIJSONCoding.decode(HiddenWorkoutsPayload.self, from: said) == Store.hidden)
        } else {
            #expect(try APIJSONCoding.decode(WorkoutDeletionPayload.self, from: said) == Store.workout(name))
        }
        let unasked = try await send(.delete, address, Self.writeKey, to: store)
        #expect(unasked.0 == .badRequest && unasked.1.contains(#""code":"stamp_missing""#))
        #expect(try await send(.delete, address + "?stamp=older", Self.writeKey, to: store).0 == .conflict)
        #expect(try await send(.delete, address + "?stamp=seen", Self.readKey, to: store).0 == .unauthorized)
        #expect(await store.workoutsAsked == [name])
        #expect(await store.workoutsDeleted.isEmpty)

        let friend = try UserID("friend")
        #expect(try await send(.delete, address + "?stamp=seen", "", as: Friend(user: friend), to: store).0 == .ok)
        #expect(await store.workoutsDeleted == [name])
        #expect(await store.users == [.owner, friend])
        #expect(await store.asked.isEmpty)
        #expect(await store.deleted.isEmpty)
    }

    @Test("Whoever asks is whose data it is")
    func aFriend() async throws {
        let store = Store(), friend = try UserID("friend")
        _ = try await send(.delete, "/my-data/weight?stamp=seen", "", as: Friend(user: friend), to: store)
        #expect(await store.users == [friend])
    }

    @Test("A refusal has its own code, and a fault says nothing of what it was about")
    func refusals() async throws {
        for (refusal, status) in [(PlayerDataRefusal.nothingThere, 404), (.notSureYet, 409), (.hevyIsOn, 409), (.changedSinceAsked, 409),
                                  (.fightIsOpen, 409)] {
            let answer = try await send(.get, "/my-data/hevy", Self.readKey, to: Store(failing: refusal))
            #expect(answer.0.code == status && answer.1.contains(#""code":"\#(refusal.rawValue)""#))
        }
        for store in [Store(failing: Store.Broken()), nil] {
            #expect(try await send(.get, "/my-data/weight", Self.readKey, to: store).0 == .serviceUnavailable)
            #expect(try await send(.get, "/weigh-ins", Self.readKey, to: store).0 == .serviceUnavailable)
        }
    }
}
