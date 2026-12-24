import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Logging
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

    @Test("A device reads back what the server holds for it, with the reason it was switched off and never its token")
    func statusRoute() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        try await makeApplication(registrations: store).test(.router) { client in
            func expectStatus(
                _ expected: HTTPResponse.Status, _ body: String,
                of installationID: String = Self.installationID, platform: String = "ios"
            ) async throws {
                try await client.execute(
                    uri: "/devices/\(installationID)/push?platform=\(platform)",
                    method: .get,
                    headers: [.authorization: Self.notificationKey]
                ) { response in
                    #expect(response.status == expected)
                    #expect(response.headers[.contentType] == "application/json")
                    // The whole document, so nothing can be added to it
                    // unnoticed: no token, topic or installation ID.
                    #expect(String(buffer: response.body) == body)
                }
            }
            func mutate(
                _ method: HTTPRequest.Method, _ body: String, _ expected: HTTPResponse.Status,
                of installationID: String = Self.installationID
            ) async throws {
                try await client.execute(
                    uri: "/devices/\(installationID)/push",
                    method: method,
                    headers: [.authorization: Self.notificationKey, .contentType: "application/json"],
                    body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == expected)
                }
            }
            let notFound = #"{"error":{"code":"registration_not_found","message":"The device registration was not found."}}"#
            try await expectStatus(.notFound, notFound)

            try await mutate(.put, #"{"schemaVersion":1,"platform":"ios","environment":"production","token":"01020304","expectedRevision":null,"appVersion":"1.0"}"#, .ok)
            // Twice: a read never moves the revision it reports.
            for _ in 0..<2 {
                try await expectStatus(.ok, #"{"enabled":true,"environment":"production","revision":1,"schemaVersion":1}"#)
            }
            // This installation's Watch app has a registration of its own.
            try await expectStatus(.notFound, notFound, platform: "watchos")

            // Another installation arrives with the same token.
            let other = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
            try await mutate(.put, #"{"schemaVersion":1,"platform":"ios","environment":"production","token":"01020304","expectedRevision":null,"appVersion":"1.0"}"#, .ok, of: other)
            try await expectStatus(.ok, #"{"disabledReason":"token_reassigned","enabled":false,"environment":"production","revision":2,"schemaVersion":1}"#)
            try await expectStatus(.ok, #"{"enabled":true,"environment":"production","revision":1,"schemaVersion":1}"#, of: other)

            // The revision it read is the one that registers it again.
            try await mutate(.put, #"{"schemaVersion":1,"platform":"ios","environment":"sandbox","token":"aabbccdd","expectedRevision":2,"appVersion":"1.0"}"#, .ok)
            try await expectStatus(.ok, #"{"enabled":true,"environment":"sandbox","revision":3,"schemaVersion":1}"#)

            try await mutate(.delete, #"{"schemaVersion":1,"platform":"ios","expectedRevision":3,"token":"aabbccdd"}"#, .noContent)
            try await expectStatus(.ok, #"{"disabledReason":"app_request","enabled":false,"environment":"sandbox","revision":4,"schemaVersion":1}"#)
        }
    }

    /// Without these lines nobody can tell from the server whether a phone's
    /// or a Watch's check has worked since an update.
    @Test("The log says when a device asks about its registration and when it changes it, never with its token")
    func registrationsAreLogged() async throws {
        let log = SignInLog()
        try await makeApplication(registrations: InMemoryDevicePushRegistrationStore(), logger: log.logger).test(.router) { client in
            func ask(_ platform: String) async throws {
                try await client.execute(uri: "/devices/\(Self.installationID)/push?platform=\(platform)", method: .get,
                                         headers: [.authorization: Self.notificationKey]) { _ in }
            }
            func send(_ method: HTTPRequest.Method, _ body: String) async throws {
                try await client.execute(uri: "/devices/\(Self.installationID)/push", method: method,
                                         headers: [.authorization: Self.notificationKey, .contentType: "application/json"],
                                         body: ByteBuffer(string: body)) { _ in }
            }
            try await ask("ios")
            try await send(.put, #"{"schemaVersion":1,"platform":"ios","environment":"production","token":"01020304","expectedRevision":null,"appVersion":"1.0"}"#)
            try await ask("ios")
            try await send(.delete, #"{"schemaVersion":1,"platform":"ios","expectedRevision":1,"token":"01020304"}"#)
            try await ask("ios")
            try await ask("watchos")
        }
        func has(_ line: String, _ facts: [String: String]) -> Bool {
            line.hasPrefix("info") && facts.allSatisfy { line.contains("\"\($0.key)\": \($0.value)") }
        }
        let asked = log.lines.filter { $0.contains("A device asked about its push registration") }
        let answers: [[String: String]] = [
            ["platform": "ios", "held": "none"],
            ["platform": "ios", "held": "on", "revision": "1"],
            ["platform": "ios", "held": "off", "revision": "2", "disabledReason": "app_request"],
            ["platform": "watchos", "held": "none"]
        ]
        #expect(asked.count == answers.count)
        for (line, facts) in zip(asked, answers) {
            #expect(has(line, facts.merging(["installationID": Self.installationID]) { fact, _ in fact }), "\(line)")
        }
        let changed = log.lines.filter { $0.contains("Device push registration updated") }
        #expect(changed.count == 1)
        #expect(has(changed.first ?? "", ["installationID": Self.installationID, "platform": "ios", "environment": "production",
                                          "revision": "1", "appVersion": "1.0"]), "\(changed)")
        #expect(!log.lines.contains { $0.contains("01020304") })
    }

    /// Over the real store. The apps take this exact reply to mean that the
    /// server holds nothing for them: they forget the revision they had saved
    /// and register as new.
    @Test("An upload that names a revision is told when the server holds no registration")
    func uploadForARegistrationTheServerDoesNotHold() async throws {
        let store = SQLiteDevicePushRegistrationStore(database: try IronroadDatabase.inMemory())
        try await makeApplication(registrations: store).test(.router) { client in
            func upload(expectedRevision: String) async throws -> (status: HTTPResponse.Status, body: String) {
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/push",
                    method: .put,
                    headers: [.authorization: Self.notificationKey, .contentType: "application/json"],
                    body: ByteBuffer(string: #"{"schemaVersion":1,"platform":"ios","environment":"production","token":"01020304","expectedRevision":\#(expectedRevision),"appVersion":"1.0"}"#)
                ) { ($0.status, String(buffer: $0.body)) }
            }
            let refused = try await upload(expectedRevision: "5")
            #expect(refused.status == .notFound)
            #expect(refused.body
                == #"{"error":{"code":"registration_not_found","message":"The device registration was not found."}}"#)
            #expect(try await upload(expectedRevision: "null").status == .ok)
        }
    }

    @Test("Another account's registration reads as not found")
    func statusRouteIsScopedByUser() async throws {
        let store = InMemoryDevicePushRegistrationStore()
        guard case .updated = try await store.register(
            installationID: Self.installationID, platform: .ios, environment: .production,
            token: PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "1.0",
            at: Date(timeIntervalSince1970: 100), for: .owner
        ) else { Issue.record("not registered"); return }
        for (user, expected) in [(UserID.owner, HTTPResponse.Status.ok), (try UserID("second"), .notFound)] {
            try await makeApplication(registrations: store, user: user).test(.router) { client in
                try await client.execute(
                    uri: "/devices/\(Self.installationID)/push?platform=ios",
                    method: .get,
                    headers: [.authorization: Self.notificationKey]
                ) { response in
                    #expect(response.status == expected, "\(user.rawValue)")
                }
            }
        }
    }

    @Test("The status route accepts only the notification-write key")
    func statusRouteAuthenticationMatrix() async throws {
        let path = "/devices/\(Self.installationID)/push?platform=ios"
        try await makeApplication(
            registrations: InMemoryDevicePushRegistrationStore()
        ).test(.router) { client in
            for key in [nil, Self.readKey, Self.appWriteKey, Self.webhookSecret] {
                var headers: HTTPFields = [:]
                if let key { headers[.authorization] = key }
                try await client.execute(uri: path, method: .get, headers: headers) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
        try await makeApplication(registrations: nil).test(.router) { client in
            try await client.execute(
                uri: path, method: .get, headers: [.authorization: Self.notificationKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    @Test("The status route refuses a bad installation ID, and a platform that is missing, unknown or repeated")
    func statusRouteValidation() async throws {
        try await makeApplication(
            registrations: InMemoryDevicePushRegistrationStore()
        ).test(.router) { client in
            for (path, code) in [
                ("/devices/not-a-uuid/push?platform=ios", "invalid_installation_id"),
                ("/devices/\(Self.installationID.uppercased())/push?platform=ios", "invalid_installation_id"),
                ("/devices/\(Self.installationID)/push", "invalid_request"),
                ("/devices/\(Self.installationID)/push?platform=", "invalid_request"),
                ("/devices/\(Self.installationID)/push?platform=android", "invalid_request"),
                ("/devices/\(Self.installationID)/push?platform=iOS", "invalid_request"),
                ("/devices/\(Self.installationID)/push?platform=ios&platform=watchos", "invalid_request"),
                ("/devices/\(Self.installationID)/push?platform=ios&token=01020304", "invalid_request")
            ] {
                try await client.execute(
                    uri: path, method: .get, headers: [.authorization: Self.notificationKey]
                ) { response in
                    #expect(response.status == .badRequest, "\(path)")
                    #expect(String(buffer: response.body).contains(#""code":"\#(code)""#), "\(path)")
                }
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
        registrations: (any DevicePushRegistrationStore)?, user: UserID = .owner, logger: Logger = Logger(label: "test")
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
            callers: SharedKeyCallers(authenticator: AppAuthenticator(
                readAPIKey: Self.readKey, appWriteAPIKey: Self.appWriteKey,
                notificationWriteAPIKey: Self.notificationKey), user: user),
            devicePushRegistrations: registrations,
            now: { Date(timeIntervalSince1970: 100) },
            logger: logger
        ))
    }
}

private struct DeviceNoProcessor: WorkoutProcessor {
    func process(workoutID: String) async throws {}
}
