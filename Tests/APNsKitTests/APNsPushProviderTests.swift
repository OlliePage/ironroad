import Foundation
import IronroadCore
import IronroadServer
import Testing

@testable import APNsKit

@Suite("APNs push provider")
struct APNsPushProviderTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"
    private static let terminalAt = Date(timeIntervalSince1970: 1_780_000_000)
    private static let expiration = terminalAt.addingTimeInterval(86_400)

    @Test("A claim maps to one exact visible-alert request")
    func requestMapping() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let result = await APNsPushProvider(pool: pool).send(Self.claim())

        #expect(result == .accepted)
        let requests = await sandbox.recordedRequests()
        let request = try #require(requests.first)
        #expect(requests.count == 1)
        #expect(await production.recordedRequests().isEmpty)
        #expect(request.method == "POST")
        #expect(request.path == "/3/device/01020304")
        #expect(request.headers == [
            "apns-topic": "uk.co.ollie.ironroad",
            "apns-push-type": "alert",
            "apns-priority": "10",
            "apns-expiration": String(Int(Self.expiration.timeIntervalSince1970)),
            "apns-id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            "apns-collapse-id": Self.eventID
        ])
        #expect(request.body.count <= APNsPushProvider.maximumPayloadBytes)

        let root = try #require(
            JSONSerialization.jsonObject(with: request.body) as? [String: Any]
        )
        #expect(Set(root.keys) == ["aps", "schema_version", "event_id", "route"])
        #expect(root["schema_version"] as? Int == 1)
        #expect(root["event_id"] as? String == Self.eventID)
        #expect(root["route"] as? String == "workout_outcome")
        let aps = try #require(root["aps"] as? [String: Any])
        #expect(Set(aps.keys) == ["alert", "category"])
        #expect(aps["category"] as? String == "IRONROAD_LEVEL_UP_V1")
        let alert = try #require(aps["alert"] as? [String: Any])
        #expect(alert as NSDictionary == [
            "title": "Level up!",
            "body": "Chest reached level 12 · +497 XP."
        ] as NSDictionary)

        let description = String(describing: request)
        #expect(!description.contains("01020304"))
        #expect(!description.contains("Level up!"))
        await pool.shutdown()
    }

    @Test("Sandbox and production claims use distinct clients")
    func environmentSelection() async throws {
        let sandbox = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let production = ScriptedAPNsTransport(steps: [.response(.init(status: 200))])
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let provider = APNsPushProvider(pool: pool)

        #expect(await provider.send(Self.claim(environment: .sandbox)) == .accepted)
        #expect(await provider.send(Self.claim(environment: .production)) == .accepted)
        #expect(await sandbox.recordedRequests().count == 1)
        #expect(await production.recordedRequests().count == 1)
        await pool.shutdown()
    }

    @Test("Oversized payloads and invalid collapse IDs are rejected before transport")
    func localRejection() async {
        let sandbox = ScriptedAPNsTransport()
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: sandbox,
            production: production,
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let provider = APNsPushProvider(pool: pool)

        let hugePresentation = Self.presentation(
            body: String(repeating: "x", count: 4_500)
        )
        #expect(await provider.send(Self.claim(presentation: hugePresentation))
            == .permanentFailure(reason: "apns_payload_too_large"))
        #expect(await provider.send(Self.claim(collapseID: String(repeating: "a", count: 65)))
            == .permanentFailure(reason: "apns_invalid_delivery"))
        #expect(await sandbox.recordedRequests().isEmpty)
        #expect(await production.recordedRequests().isEmpty)
        await pool.shutdown()
    }

    @Test("Provider responses have stable redacted classifications")
    func responseClassification() async {
        let retryAt = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [(APNsTransportResponse, PushDeliveryResult)] = [
            (.init(status: 200), .accepted),
            (.init(status: 500, reason: "InternalServerError"),
             .retryable(reason: "apns_transient", retryAfter: nil)),
            (.init(status: 429, reason: "TooManyRequests", retryAfter: retryAt),
             .retryable(reason: "apns_rate_limited", retryAfter: retryAt)),
            (.init(status: 410, reason: "Unregistered"),
             .invalidToken(reason: "apns_invalid_token")),
            (.init(status: 400, reason: "DeviceTokenNotForTopic"),
             .invalidToken(reason: "apns_invalid_token")),
            (.init(status: 403, reason: "InvalidProviderToken"),
             .permanentFailure(reason: "apns_provider_configuration")),
            (.init(status: 400, reason: "PayloadTooLarge"),
             .permanentFailure(reason: "apns_payload_or_configuration")),
            (.init(status: 418, reason: "01020304 fixture-secret"),
             .permanentFailure(reason: "apns_payload_or_configuration"))
        ]

        for (response, expected) in cases {
            let sandbox = ScriptedAPNsTransport(steps: [.response(response)])
            let pool = APNsProviderPool(
                sandbox: sandbox,
                production: ScriptedAPNsTransport(),
                refreshFactory: { _ in ScriptedAPNsTransport() }
            )
            let result = await APNsPushProvider(pool: pool).send(Self.claim())
            #expect(result == expected)
            #expect(!String(describing: result).contains("01020304"))
            #expect(!String(describing: response).contains("fixture-secret"))
            await pool.shutdown()
        }

        let failed = ScriptedAPNsTransport(
            steps: [.failure("01020304 fixture-secret")]
        )
        let failedPool = APNsProviderPool(
            sandbox: failed,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in ScriptedAPNsTransport() }
        )
        let result = await APNsPushProvider(pool: failedPool).send(Self.claim())
        #expect(result == .retryable(reason: "apns_network", retryAfter: nil))
        #expect(!String(describing: result).contains("fixture-secret"))
        await failedPool.shutdown()
    }

    @Test("An expired provider token refreshes its client and retries only once")
    func providerTokenRefresh() async {
        let initial = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let replacement = ScriptedAPNsTransport(steps: [
            .response(.init(status: 200))
        ])
        let production = ScriptedAPNsTransport()
        let pool = APNsProviderPool(
            sandbox: initial,
            production: production,
            refreshFactory: { environment in
                environment == .sandbox ? replacement : ScriptedAPNsTransport()
            }
        )

        #expect(await APNsPushProvider(pool: pool).send(Self.claim()) == .accepted)
        #expect(await initial.recordedRequests().count == 1)
        #expect(await replacement.recordedRequests().count == 1)
        #expect(await initial.shutdowns() == 1)
        #expect(await production.recordedRequests().isEmpty)
        await pool.shutdown()

        let expiredAgain = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let freshInitial = ScriptedAPNsTransport(steps: [
            .response(.init(status: 403, reason: "ExpiredProviderToken"))
        ])
        let oneRetryPool = APNsProviderPool(
            sandbox: freshInitial,
            production: ScriptedAPNsTransport(),
            refreshFactory: { _ in expiredAgain }
        )
        #expect(await APNsPushProvider(pool: oneRetryPool).send(Self.claim())
            == .retryable(reason: "apns_provider_authentication", retryAfter: nil))
        #expect(await freshInitial.recordedRequests().count == 1)
        #expect(await expiredAgain.recordedRequests().count == 1)
        await oneRetryPool.shutdown()
    }

    @Test("Signing configuration parses in memory and redacts every failure")
    func configurationParsingAndRedaction() async throws {
        let encodedKey = Data(Self.testPrivateKey.utf8).base64EncodedString()
        let serverConfiguration = try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-key",
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "BODY_MASS_KG": "80",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3",
            "PUSH_ENABLED": "true",
            "APNS_TEAM_ID": "TEAM123",
            "APNS_KEY_ID": "KEY123",
            "APNS_PRIVATE_KEY_BASE64": encodedKey
        ])
        #expect(serverConfiguration.apnsPrivateKeyPEM == Self.testPrivateKey)
        let configuration = try APNsConfiguration(
            serverConfiguration: serverConfiguration
        )
        let description = String(describing: configuration)
        #expect(!description.contains("TEAM123"))
        #expect(!description.contains("KEY123"))
        #expect(!description.contains("BEGIN PRIVATE KEY"))

        let pool = try configuration.makePool()
        await pool.shutdown()

        let secret = "definitely-not-a-private-key"
        let error = #expect(throws: APNsConfigurationError.self) {
            try APNsConfiguration(
                teamIdentifier: "TEAM123",
                keyIdentifier: "KEY123",
                privateKeyPEM: secret
            )
        }
        #expect(!String(describing: error).contains(secret))
        #expect(!String(describing: error).contains("TEAM123"))
        #expect(!String(describing: error).contains("KEY123"))

        let disabledConfiguration = try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-key",
            "HEVY_WEBHOOK_SECRET": "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8",
            "BODY_MASS_KG": "80",
            "READ_API_KEY": "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2",
            "APP_WRITE_API_KEY": "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
            "NOTIFICATION_WRITE_API_KEY": "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
        ])
        #expect(throws: APNsConfigurationError.pushDisabled) {
            try APNsConfiguration(serverConfiguration: disabledConfiguration)
        }
    }

    private static func claim(
        environment: PushEnvironment = .sandbox,
        collapseID: String = eventID,
        presentation: WorkoutOutcomePresentationPayload = presentation()
    ) -> ClaimedPushDelivery {
        ClaimedPushDelivery(
            deliveryID: "delivery-1",
            eventID: eventID,
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            platform: .ios,
            environment: environment,
            topic: PushPlatform.ios.topic,
            token: try! PushToken(hexadecimal: "01020304"),
            registrationRevision: 1,
            apnsID: UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!,
            collapseID: collapseID,
            presentation: presentation,
            terminalAt: terminalAt,
            expiresAt: expiration,
            leaseID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            attempt: 1
        )
    }

    private static func presentation(
        body: String = "Chest reached level 12 · +497 XP."
    ) -> WorkoutOutcomePresentationPayload {
        WorkoutOutcomePresentationPayload(
            contentVersion: 1,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Level up!",
            body: body,
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "View levels",
            route: .workoutOutcome
        )
    }

    private static let testPrivateKey = """
    -----BEGIN PRIVATE KEY-----
    MIGTAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBHkwdwIBAQQg2sD+kukkA8GZUpmm
    jRa4fJ9Xa/JnIG4Hpi7tNO66+OGgCgYIKoZIzj0DAQehRANCAATZp0yt0btpR9kf
    ntp4oUUzTV0+eTELXxJxFvhnqmgwGAm1iVW132XLrdRG/ntlbQ1yzUuJkHtYBNve
    y+77Vzsd
    -----END PRIVATE KEY-----
    """
}

private actor ScriptedAPNsTransport: APNsTransport {
    enum Step: Sendable {
        case response(APNsTransportResponse)
        case failure(String)
    }

    private var steps: [Step]
    private var requests: [APNsTransportRequest] = []
    private var shutdownCount = 0

    init(steps: [Step] = []) {
        self.steps = steps
    }

    func send(_ request: APNsTransportRequest) throws -> APNsTransportResponse {
        requests.append(request)
        guard !steps.isEmpty else { return APNsTransportResponse(status: 200) }
        switch steps.removeFirst() {
        case .response(let response):
            return response
        case .failure(let secret):
            throw SecretTransportError(secret: secret)
        }
    }

    func shutdown() {
        shutdownCount += 1
    }

    func recordedRequests() -> [APNsTransportRequest] { requests }
    func shutdowns() -> Int { shutdownCount }
}

private struct SecretTransportError: Error, Sendable, CustomStringConvertible {
    let secret: String
    var description: String { secret }
}
