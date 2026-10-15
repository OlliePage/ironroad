import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing
@testable import IronroadServer

@Suite struct BonusWeekendRouteTests {
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    private struct LiveStore: BonusWeekendStore {
        let weekend: BonusWeekend
        func live(at date: Date) async throws -> BonusWeekend? { weekend.contains(date) ? weekend : nil }
        func recordStart(at date: Date, for user: UserID) async throws {}
    }
    @Test func skillsExposeOnlyTheCurrentlyLiveWindowAndRequireReadKey() async throws {
        let weekend = BonusWeekend(startsAt: Date(timeIntervalSince1970: 1_800_057_600))
        for date in [weekend.startsAt.addingTimeInterval(-1), weekend.startsAt, weekend.endsAt] {
            let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "fixture-webhook"),
                ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
            let application = Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
                xpStore: InMemorySkillXPStore(), readAPIKey: "fixture-read", bonusWeekends: LiveStore(weekend: weekend), now: { date }))
            try await application.test(.router) { client in
                try await client.execute(uri: "/skills", method: .get, headers: [.authorization: "fixture-read"]) { response in
                    #expect(response.status == .ok)
                    let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(buffer: response.body))
                    #expect(payload.bonusWeekend == (weekend.contains(date) ? weekend : nil))
                    let raw = String(decoding: Data(buffer: response.body), as: UTF8.self)
                    #expect(!raw.contains("seed") && !raw.contains("schedule"))
                }
                try await client.execute(uri: "/skills", method: .get) { response in #expect(response.status == .unauthorized) }
            }
        }
    }
}
