import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Webhook router clock")
struct WebhookRouterClockTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor StampRecordingEquipmentStore: EquipmentStore {
        private(set) var stamps: [Date] = []

        func state(for user: UserID) -> EquipmentStatePayload { .empty }

        func update(
            slot: EquipmentSlot,
            itemID: EquipmentItemID?,
            copyID: String?,
            at date: Date,
            for user: UserID
        ) -> EquipmentSlotUpdateResult {
            stamps.append(date)
            return .updated(.empty)
        }

        func discard(copyID: String, at date: Date, for user: UserID) -> EquipmentDiscardResult {
            .notFound
        }
    }

    @Test("The equipment-slot update is stamped with the injected clock")
    func slotUpdateUsesInjectedClock() async throws {
        let equipment = StampRecordingEquipmentStore()
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        let application = Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.writeKey,
            equipment: equipment,
            now: { Self.instant }
        ))

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/equipment/slots/weapon",
                method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"itemID":"ironbound_barbell"}"#)
            ) { response in
                #expect(response.status == .ok)
            }
        }

        // The wall clock is nowhere near 2026-08-31; only the injected clock
        // can produce this exact stamp.
        #expect(await equipment.stamps == [Self.instant])
    }
}
