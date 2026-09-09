import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import IronroadServer
import Testing
@testable import IronroadQA

@Suite("QA projection routes")
struct QAProjectionRouteTests {
    private static let secret = "qa-projection-webhook-secret-at-least-32"

    @Test("Dev projection routes authenticate before parsing or component access", arguments: [
        "/dev/projection/replay", "/dev/projection/revision"
    ])
    func unavailable(path: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-projection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"))
        let database = try IronroadDatabase.inMemory()
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, refreshExerciseTemplates: { [] })
        let router = Router()
        QADevRoutes.mount(on: router, clock: clock, stash: FixtureStash(directory: root),
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret))
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: path, method: .post,
                headers: [.authorization: "wrong"], body: ByteBuffer(string: "not json")) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: path, method: .post,
                headers: [.authorization: Self.secret], body: ByteBuffer(string: "{}")) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
