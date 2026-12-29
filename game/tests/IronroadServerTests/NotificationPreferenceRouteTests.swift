import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Notification preference routes")
struct NotificationPreferenceRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let appWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    @Test("Read and replacement routes use distinct scopes and exact documents")
    func readReplaceAndAuthentication() async throws {
        let store = InMemoryNotificationPreferenceStore()
        try await makeApplication(preferences: store).test(.router) { client in
            try await client.execute(
                uri: "/notification-preferences",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let expected = try APIJSONCoding.encode(
                    NotificationPreferencesPayload(
                        revision: 1,
                        preferences: .defaults
                    )
                )
                #expect(Data(buffer: response.body) == expected)
            }

            let replacement = NotificationPreferenceSet(
                workoutSummaries: false,
                levelUps: true,
                lootReady: false,
                zeroXPDiagnostics: true,
                decayWarnings: false,
                bonusEvents: true
            )
            let body = try APIJSONCoding.encode(PreferenceUpdate(
                schemaVersion: 1,
                expectedRevision: 1,
                preferences: replacement
            ))
            for key in [Self.readKey, Self.notificationKey, Self.webhookSecret] {
                try await client.execute(
                    uri: "/notification-preferences",
                    method: .put,
                    headers: [
                        .authorization: key,
                        .contentType: "application/json"
                    ],
                    body: ByteBuffer(data: body)
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            try await client.execute(
                uri: "/notification-preferences",
                method: .put,
                headers: [
                    .authorization: Self.appWriteKey,
                    .contentType: "application/json"
                ],
                body: ByteBuffer(data: body)
            ) { response in
                #expect(response.status == .ok)
                let decoded = try APIJSONCoding.decode(
                    NotificationPreferencesPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(decoded.revision == 2)
                #expect(decoded.preferences == replacement)
            }

            // The stale revision returns the current document and cannot
            // apply the different draft.
            let staleBody = try APIJSONCoding.encode(PreferenceUpdate(
                schemaVersion: 1,
                expectedRevision: 1,
                preferences: .defaults
            ))
            try await client.execute(
                uri: "/notification-preferences",
                method: .put,
                headers: [
                    .authorization: Self.appWriteKey,
                    .contentType: "application/json"
                ],
                body: ByteBuffer(data: staleBody)
            ) { response in
                #expect(response.status == .conflict)
                let current = try APIJSONCoding.decode(
                    NotificationPreferencesPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(current.revision == 2)
                #expect(current.preferences == replacement)
            }
        }
    }

    @Test("Preference mutations reject unknown, duplicate, partial, and oversized JSON")
    func strictMutationContract() async throws {
        let store = InMemoryNotificationPreferenceStore()
        try await makeApplication(preferences: store).test(.router) { client in
            let headers: HTTPFields = [
                .authorization: Self.appWriteKey,
                .contentType: "application/json"
            ]
            let invalid = [
                #"{"schemaVersion":1,"expectedRevision":1}"#,
                #"{"schemaVersion":1,"expectedRevision":1,"preferences":{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true,"bonusEvents":true},"unknown":1}"#,
                #"{"schemaVersion":1,"expectedRevision":1,"expectedRevision":2,"preferences":{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true,"bonusEvents":true}}"#
            ]
            for body in invalid {
                try await client.execute(
                    uri: "/notification-preferences",
                    method: .put,
                    headers: headers,
                    body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
            try await client.execute(
                uri: "/notification-preferences",
                method: .put,
                headers: headers,
                body: ByteBuffer(data: Data(repeating: 0x20, count: 8 * 1_024 + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
            #expect(await store.current(for: .owner).revision == 1)
        }
    }

    @Test("Missing preference storage is a 503 after authentication")
    func unavailable() async throws {
        try await makeApplication(preferences: nil).test(.router) { client in
            try await client.execute(
                uri: "/notification-preferences",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    private func makeApplication(
        preferences: (any NotificationPreferenceStore)?
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: PreferenceNoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: Self.appWriteKey,
            notificationWriteAPIKey: Self.notificationKey,
            notificationPreferences: preferences,
            now: { Date(timeIntervalSince1970: 100) }
        ))
    }
}

private struct PreferenceUpdate: Codable {
    let schemaVersion: Int
    let expectedRevision: Int
    let preferences: NotificationPreferenceSet
}

private struct PreferenceNoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}
