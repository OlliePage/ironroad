import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

/// The production binary contains no dev route because it does not link the
/// target that defines them. That is a structural guarantee; this is the
/// few-line check one would most regret being wrong about.
@Suite("Production router has no dev routes")
struct ProductionRouterDevRoutesTests {
    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    @Test("Every /dev route answers 404", arguments: [
        (HTTPRequest.Method.get, "/dev/clock"),
        (.post, "/dev/clock/advance"),
        (.post, "/dev/clock/set"),
        (.post, "/dev/hevy/workouts"),
        (.put, "/dev/hevy/exercise-templates"),
        (.put, "/dev/hevy/routines"),
        (.get, "/dev/ingest/x"),
        (.post, "/dev/sync"),
        (.post, "/dev/projection/replay"),
        (.post, "/dev/projection/revision"),
        (.post, "/dev/fights/replay"),
        (.post, "/dev/apple/note")
    ])
    func devRoutesAreAbsent(method: HTTPRequest.Method, path: String) async throws {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        let application = Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: "test-read-key-at-least-32-characters"
        ))
        try await application.test(.router) { client in
            try await client.execute(
                uri: path,
                method: method,
                headers: [.authorization: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"],
                body: ByteBuffer(string: "{}")
            ) { response in
                #expect(response.status == .notFound, "\(method) \(path) must not exist in production")
            }
        }
    }
}
