import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Workout Energy cost revision route")
struct RecoveryEnergyCostRevisionRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"

    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }

    private actor Recording: WorkoutEnergyCostRevisionStore {
        let page: RecoveryEnergyWorkoutCostRevisionPagePayload
        private(set) var calls: [(after: Int64, limit: Int)] = []
        init(page: RecoveryEnergyWorkoutCostRevisionPagePayload) { self.page = page }
        func revisions(after sequence: Int64, limit: Int, for user: UserID) -> RecoveryEnergyWorkoutCostRevisionPagePayload {
            calls.append((sequence, limit))
            return page
        }
    }

    private static let page = RecoveryEnergyWorkoutCostRevisionPagePayload(revisions: [
        .init(sequence: 1, workoutID: "day-1-upper", cost: 20, formulaVersion: 1),
        .init(sequence: 2, workoutID: "day-2-lower", cost: 19, formulaVersion: 1)
    ], nextCursor: 2, hasMore: false)

    private func app(_ store: (any WorkoutEnergyCostRevisionStore)?) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer secret-secret-secret-secret"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
            workoutEnergyCostRevisions: store))
    }

    @Test func readKeyGetsThePagedContractWithDefaults() async throws {
        let store = Recording(page: Self.page)
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/energy/workout-cost-revisions", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let data = Data(buffer: response.body)
                #expect(try JSONDecoder().decode(RecoveryEnergyWorkoutCostRevisionPagePayload.self, from: data) == Self.page)
                let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(Set(json.keys) == ["revisions", "nextCursor", "hasMore"])
                let first = try #require((json["revisions"] as? [[String: Any]])?.first)
                #expect(Set(first.keys) == ["sequence", "workoutID", "cost", "formulaVersion"])
            }
            try await client.execute(uri: "/energy/workout-cost-revisions?after=0&limit=100", method: .get,
                                     headers: [.authorization: Self.readKey]) { #expect($0.status == .ok) }
        }
        let calls = await store.calls
        #expect(calls.map(\.after) == [0, 0])
        #expect(calls.map(\.limit) == [50, 100])
    }

    @Test func badQueriesUnauthenticatedCallsAndAMissingStoreAreRefused() async throws {
        let store = Recording(page: Self.page)
        try await app(store).test(.router) { client in
            for uri in ["?after=-1", "?after=x", "?limit=0", "?limit=101", "?after=1&after=2", "?cursor=1"] {
                try await client.execute(uri: "/energy/workout-cost-revisions" + uri, method: .get,
                                         headers: [.authorization: Self.readKey]) { #expect($0.status == .badRequest) }
            }
            try await client.execute(uri: "/energy/workout-cost-revisions", method: .get) { #expect($0.status == .unauthorized) }
        }
        #expect(await store.calls.isEmpty)
        try await app(nil).test(.router) { client in
            try await client.execute(uri: "/energy/workout-cost-revisions", method: .get,
                                     headers: [.authorization: Self.readKey]) { #expect($0.status == .serviceUnavailable) }
        }
    }

    @Test func aPageThatWouldMoveTheCursorBackwardsIsNeverServed() async throws {
        let store = Recording(page: Self.page)
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/energy/workout-cost-revisions?after=5", method: .get,
                                     headers: [.authorization: Self.readKey]) { #expect($0.status == .serviceUnavailable) }
        }
    }
}
