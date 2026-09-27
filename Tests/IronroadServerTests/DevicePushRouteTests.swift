import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Device push routes")
struct DevicePushRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let appWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let installationID = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"

    @Test("Registration, rotation, conflict, and disable never expose a token")
    func registrationLifecycle() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            let headers: HTTPFields = [
                .authorization: Self.notificationKey,
                .contentType: "application/json"
            ]
            let create = #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"01020304","expectedRevision":null,"appVersion":"1.0"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: create)
            ) { response in
                #expect(response.status == .ok)
                let registration = try APIJSONCoding.decode(
                    RedactedDevicePushRegistration.self,
                    from: Data(buffer: response.body)
                )
                #expect(registration.revision == 1)
                #expect(registration.topic == "uk.co.ollie.ironroad")
                #expect(registration.environment == .sandbox)
                #expect(!String(decoding: Data(buffer: response.body), as: UTF8.self)
                    .contains("01020304"))
            }

            let rotate = #"{"schemaVersion":1,"platform":"ios","environment":"production","token":"aabbccdd","expectedRevision":1,"appVersion":"2.0"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: rotate)
            ) { response in
                #expect(response.status == .ok)
                let registration = try APIJSONCoding.decode(
                    RedactedDevicePushRegistration.self,
                    from: Data(buffer: response.body)
                )
                #expect(registration.revision == 2)
                #expect(registration.environment == .production)
            }

            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: create)
            ) { response in
                #expect(response.status == .conflict)
                let current = try APIJSONCoding.decode(
                    RedactedDevicePushRegistration.self,
                    from: Data(buffer: response.body)
                )
                #expect(current.revision == 2)
                #expect(!String(decoding: Data(buffer: response.body), as: UTF8.self)
                    .contains("aabbccdd"))
            }

            let wrongDelete = #"{"schemaVersion":1,"platform":"ios","expectedRevision":2,"token":"01020304"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .delete,
                headers: headers,
                body: ByteBuffer(string: wrongDelete)
            ) { response in
                #expect(response.status == .conflict)
            }
            let exactDelete = #"{"schemaVersion":1,"platform":"ios","expectedRevision":2,"token":"aabbccdd"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .delete,
                headers: headers,
                body: ByteBuffer(string: exactDelete)
            ) { response in
                #expect(response.status == .noContent)
                #expect(response.body.readableBytes == 0)
            }
        }
    }

    @Test("Notification routes accept only the notification-write key")
    func authenticationMatrix() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            let body = ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"0102","expectedRevision":null,"appVersion":"1"}"#)
            for key in [nil, Self.readKey, Self.appWriteKey, Self.webhookSecret] {
                var headers: HTTPFields = [.contentType: "application/json"]
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/push",
                    method: .put,
                    headers: headers,
                    body: body
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
    }

    @Test("Device mutations enforce exact IDs, keys, bounds, and token syntax")
    func validationAndBodyCap() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            let headers: HTTPFields = [
                .authorization: Self.notificationKey,
                .contentType: "application/json"
            ]
            let invalid = [
                #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"ABCD","expectedRevision":null,"appVersion":"1"}"#,
                #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"abc","expectedRevision":null,"appVersion":"1"}"#,
                #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"0102","expectedRevision":null,"appVersion":"1","topic":"evil"}"#,
                #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"0102","appVersion":"1"}"#,
                #"{"schemaVersion":1,"schemaVersion":2,"platform":"ios","environment":"sandbox","token":"0102","expectedRevision":null,"appVersion":"1"}"#
            ]
            for body in invalid {
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/push",
                    method: .put,
                    headers: headers,
                    body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
            try await client.execute(
                uri: "/devices/not-a-uuid/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: invalid[0])
            ) { response in
                #expect(response.status == .badRequest)
            }
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(data: Data(repeating: 0x20, count: 8 * 1_024 + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
    }

    @Test("Unknown registration and unavailable storage map to 404 and 503")
    func notFoundAndUnavailable() async throws {
        let delete = #"{"schemaVersion":1,"platform":"ios","expectedRevision":1,"token":"0102"}"#
        try await makeApplication(
            registrations: InMemoryDevicePushRegistrationStore()
        ).test(.router) { client in
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .delete,
                headers: [
                    .authorization: Self.notificationKey,
                    .contentType: "application/json"
                ],
                body: ByteBuffer(string: delete)
            ) { response in
                #expect(response.status == .notFound)
            }
        }
        try await makeApplication(registrations: nil).test(.router) { client in
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .delete,
                headers: [
                    .authorization: Self.notificationKey,
                    .contentType: "application/json"
                ],
                body: ByteBuffer(string: delete)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    @Test("Time zone updates set the zone without a token, revision, or an unregistered device")
    func timeZoneRoute() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            let headers: HTTPFields = [
                .authorization: Self.notificationKey,
                .contentType: "application/json"
            ]
            // No registration yet: 404, not a silent create.
            try await client.execute(
                uri: "/devices/\(Self.installationID)/timezone",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","timeZone":"Europe/London"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }

            let create = #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"01020304","expectedRevision":null,"appVersion":"1.0"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: create)
            ) { response in
                #expect(response.status == .ok)
            }

            try await client.execute(
                uri: "/devices/\(Self.installationID)/timezone",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","timeZone":"America/New_York"}"#)
            ) { response in
                #expect(response.status == .noContent)
                #expect(response.body.readableBytes == 0)
            }

            // The zone update never bumps revision: a second registration
            // call still expects revision 1, exactly as if the time zone
            // route had never been called.
            let rotate = #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"aabbccdd","expectedRevision":1,"appVersion":"1.0"}"#
            try await client.execute(
                uri: "/devices/\(Self.installationID)/push",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: rotate)
            ) { response in
                #expect(response.status == .ok)
                let registration = try APIJSONCoding.decode(
                    RedactedDevicePushRegistration.self,
                    from: Data(buffer: response.body)
                )
                #expect(registration.revision == 2)
            }

            for body in [
                #"{"schemaVersion":1,"platform":"ios","timeZone":""}"#,
                #"{"schemaVersion":1,"platform":"ios","timeZone":"Not/A/Zone"}"#,
                #"{"schemaVersion":2,"platform":"ios","timeZone":"Europe/London"}"#,
                #"{"schemaVersion":1,"platform":"ios","timeZone":"Europe/London","extra":1}"#
            ] {
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/timezone",
                    method: .put,
                    headers: headers,
                    body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }

            // An installation ID that was never registered (same
            // notification key throughout this test — this is not a
            // cross-user check, which lives in
            // SQLiteDevicePushRegistrationStoreTests) is reported .notFound,
            // never silently created.
            try await client.execute(
                uri: "/devices/bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/timezone",
                method: .put,
                headers: headers,
                body: ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","timeZone":"Europe/London"}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
        }
    }

    @Test("The time zone route accepts only the notification-write key")
    func timeZoneRouteAuthenticationMatrix() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            let body = ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","timeZone":"Europe/London"}"#)
            for key in [nil, Self.readKey, Self.appWriteKey, Self.webhookSecret] {
                var headers: HTTPFields = [.contentType: "application/json"]
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/timezone",
                    method: .put,
                    headers: headers,
                    body: body
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
        try await makeApplication(registrations: nil).test(.router) { client in
            try await client.execute(
                uri: "/devices/\(Self.installationID)/timezone",
                method: .put,
                headers: [
                    .authorization: Self.notificationKey,
                    .contentType: "application/json"
                ],
                body: ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","timeZone":"Europe/London"}"#)
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    private func makeApplication(
        registrations: (any DevicePushRegistrationStore)?
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: DeviceNoProcessor(),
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
            devicePushRegistrations: registrations,
            now: { Date(timeIntervalSince1970: 100) }
        ))
    }
}

private struct DeviceNoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}
