import Foundation
import IronroadCore

enum WorkoutOutcomeClientError: Error, LocalizedError, Equatable {
    case readNotConfigured
    case notificationWriteNotConfigured
    case appWriteNotConfigured
    case invalidConfiguration
    case invalidRequest
    case unauthorised
    case notFound
    case payloadTooLarge
    case server(status: Int)
    case transport
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .readNotConfigured:
            ConnectionCopy.notConnected
        case .notificationWriteNotConfigured:
            ConnectionCopy.needsFullAccess(to: "sync notifications")
        case .appWriteNotConfigured:
            ConnectionCopy.needsFullAccess(to: "update notification preferences")
        case .invalidConfiguration:
            "The saved server configuration is invalid."
        case .invalidRequest:
            "The notification request is invalid."
        case .unauthorised:
            "The server rejected the credential for this action."
        case .notFound:
            "The workout outcome was not found."
        case .payloadTooLarge:
            "The notification request is too large."
        case .server(let status):
            "The server returned an error (HTTP \(status))."
        case .transport:
            "Couldn't reach the server."
        case .malformedResponse:
            "The server returned an invalid notification response."
        }
    }
}

enum NotificationPushPlatform: String, Codable, Sendable, Equatable {
    case ios
    case watchos

    var topic: String {
        switch self {
        case .ios: "uk.co.ollie.ironroad"
        case .watchos: "uk.co.ollie.ironroad.watch"
        }
    }
}

enum NotificationPushEnvironment: String, Codable, Sendable, Equatable {
    case sandbox
    case production

    /// Unsigned and preview builds deliberately return nil and never upload a
    /// token. The value is injected from the signed build's aps-environment.
    init?(apsEnvironment: String?) {
        switch apsEnvironment {
        case "development": self = .sandbox
        case "production": self = .production
        default: return nil
        }
    }
}

struct WorkoutOutcomeListPayload: Decodable, Sendable, Equatable {
    let schemaVersion: Int
    let items: [ProgressionInboxItem]
    var outcomes: [WorkoutOutcomePayload] { items.compactMap(\.workoutOutcome) }
    let unseenCount: Int
    let hasMore: Bool

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion
        case outcomes
        case items
        case unseenCount
        case hasMore
    }

    init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: OutcomeClientCodingKey.self)
        let receivedKeys = Set(dynamic.allKeys.map(\.stringValue))
        let legacyKeys: Set<String> = ["schemaVersion", "outcomes", "unseenCount", "hasMore"]
        guard receivedKeys == legacyKeys || receivedKeys == legacyKeys.union(["items"]) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unexpected outcome-list keys.")
            )
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let legacyOutcomes = try container.decode([StrictWorkoutOutcome].self, forKey: .outcomes).map(\.value)
        if container.contains(.items) {
            items = try container.decode([StrictProgressionInboxItem].self, forKey: .items).map(\.value)
            guard legacyOutcomes == items.compactMap(\.workoutOutcome) else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
        } else {
            items = legacyOutcomes.map(ProgressionInboxItem.outcome)
        }
        unseenCount = try container.decode(Int.self, forKey: .unseenCount)
        hasMore = try container.decode(Bool.self, forKey: .hasMore)

        guard schemaVersion == 1,
              unseenCount >= items.count,
              unseenCount >= 0,
              Set(items.map(\.id)).count == items.count,
              items.allSatisfy({ $0.seenAt == nil }),
              zip(items, items.dropFirst()).allSatisfy({ first, second in
                  first.finalizedAt < second.finalizedAt
                      || (first.finalizedAt == second.finalizedAt && first.id < second.id)
              }),
              hasMore == (unseenCount > items.count) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid outcome-list contract.")
            )
        }
    }
}

struct DevicePushRegistrationPayload: Decodable, Sendable, Equatable {
    let schemaVersion: Int
    let installationID: String
    let platform: NotificationPushPlatform
    let environment: NotificationPushEnvironment
    let topic: String
    let revision: Int
    let enabled: Bool
    let appVersion: String

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion
        case installationID
        case platform
        case environment
        case topic
        case revision
        case enabled
        case appVersion
    }

    init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: OutcomeClientCodingKey.self)
        guard Set(dynamic.allKeys.map(\.stringValue))
                == Set(CodingKeys.allCases.map(\.stringValue)) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unexpected registration keys.")
            )
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        installationID = try container.decode(String.self, forKey: .installationID)
        platform = try container.decode(NotificationPushPlatform.self, forKey: .platform)
        environment = try container.decode(NotificationPushEnvironment.self, forKey: .environment)
        topic = try container.decode(String.self, forKey: .topic)
        revision = try container.decode(Int.self, forKey: .revision)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        appVersion = try container.decode(String.self, forKey: .appVersion)

        guard schemaVersion == 1,
              Self.isCanonicalInstallationID(installationID),
              topic == platform.topic,
              revision >= 1,
              Self.isValidAppVersion(appVersion) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid registration contract.")
            )
        }
    }

    static func isCanonicalInstallationID(_ value: String) -> Bool {
        value.utf8.count == 36
            && value == value.lowercased()
            && UUID(uuidString: value)?.uuidString.lowercased() == value
    }

    static func isValidAppVersion(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { (0x20...0x7e).contains($0.value) }
    }
}

enum DevicePushRegistrationResult: Sendable, Equatable {
    case updated(DevicePushRegistrationPayload)
    /// The upload named a revision, and the server holds no registration.
    case notFound
    case conflict(current: DevicePushRegistrationPayload)
}

enum DevicePushDisableResult: Sendable, Equatable {
    case disabled
    case notFound
    case conflict(current: DevicePushRegistrationPayload)
}

enum NotificationPreferenceReplacementResult: Sendable, Equatable {
    case updated(NotificationPreferencesPayload)
    case conflict(current: NotificationPreferencesPayload)
}

struct WorkoutOutcomeHTTPTransport: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let sendRequest: Send

    init(send: @escaping Send) {
        sendRequest = send
    }

    init(session: URLSession = .shared) {
        sendRequest = { request in try await session.serverData(for: request) }
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await sendRequest(request)
    }
}

struct WorkoutOutcomeClient: Sendable {
    static let timeout: TimeInterval = 15
    static let maximumMutationBodyBytes = 8 * 1_024
    static let maximumResponseBodyBytes = 2 * 1_024 * 1_024

    private let baseURL: URL
    private let readKey: String
    private let notificationWriteKey: String?
    private let appWriteKey: String?
    private let transport: WorkoutOutcomeHTTPTransport

    init(
        baseURL: URL,
        readKey: String,
        notificationWriteKey: String? = nil,
        appWriteKey: String? = nil,
        transport: WorkoutOutcomeHTTPTransport = .init()
    ) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.notificationWriteKey = notificationWriteKey
        self.appWriteKey = appWriteKey
        self.transport = transport
    }

    func unseenOutcomes(limit: Int = 20) async throws -> WorkoutOutcomeListPayload {
        guard (1...50).contains(limit) else { throw WorkoutOutcomeClientError.invalidRequest }
        let request = try readRequest(
            path: "outcomes",
            queryItems: [
                URLQueryItem(name: "state", value: "unseen"),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
        return try await decoded(request, status: 200, as: WorkoutOutcomeListPayload.self)
    }

    func outcome(eventID: String) async throws -> WorkoutOutcomePayload {
        guard case .outcome(let outcome) = try await inboxItem(eventID: eventID) else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        return outcome
    }

    /// `GET /outcomes/:eventID/saved`: what a workout did about fading.
    func saved(eventID: String) async throws -> WorkoutSavedPayload {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { throw WorkoutOutcomeClientError.invalidRequest }
        return try await decoded(try readRequest(path: "outcomes/\(eventID)/saved"), status: 200, as: WorkoutSavedPayload.self)
    }

    func inboxItem(eventID: String) async throws -> ProgressionInboxItem {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            throw WorkoutOutcomeClientError.invalidRequest
        }
        let request = try readRequest(path: "outcomes/\(eventID)")
        let document = try await decoded(
            request,
            status: 200,
            as: StrictRawInboxItem.self
        )
        let value = document.value
        guard value.id == eventID else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        return value
    }

    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload {
        guard case .outcome(let outcome) = try await markItemSeen(eventID: eventID) else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        return outcome
    }

    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            throw WorkoutOutcomeClientError.invalidRequest
        }
        let request = try mutationRequest(
            method: "POST",
            path: "outcomes/\(eventID)/seen",
            key: try requiredNotificationWriteKey(),
            body: SeenRequest(schemaVersion: 1)
        )
        let document = try await decoded(
            request,
            status: 200,
            as: StrictRawInboxItem.self
        )
        let value = document.value
        guard value.id == eventID, value.seenAt != nil else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        return value
    }

    func notificationPreferences() async throws -> NotificationPreferencesPayload {
        let request = try readRequest(path: "notification-preferences")
        let value = try await decoded(
            request,
            status: 200,
            exactKeys: Self.preferenceKeys,
            as: NotificationPreferencesPayload.self
        )
        do {
            return try value.validated()
        } catch {
            throw WorkoutOutcomeClientError.malformedResponse
        }
    }

    func replaceNotificationPreferences(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int
    ) async throws -> NotificationPreferenceReplacementResult {
        guard expectedRevision >= 1 else { throw WorkoutOutcomeClientError.invalidRequest }
        let request = try mutationRequest(
            method: "PUT",
            path: "notification-preferences",
            key: try requiredAppWriteKey(),
            body: PreferenceRequest(
                schemaVersion: 1,
                expectedRevision: expectedRevision,
                preferences: preferences
            )
        )
        let (data, response) = try await response(for: request)
        switch response.statusCode {
        case 200:
            let updated = try decodeExact(
                NotificationPreferencesPayload.self,
                from: data,
                keys: Self.preferenceKeys
            )
            guard updated.revision == expectedRevision + 1 else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return .updated(updated)
        case 409:
            return .conflict(current: try decodeExact(
                NotificationPreferencesPayload.self,
                from: data,
                keys: Self.preferenceKeys
            ))
        default:
            throw map(response.statusCode)
        }
    }

    func registerPush(
        installationID: String,
        platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment,
        token: Data,
        expectedRevision: Int?,
        appVersion: String
    ) async throws -> DevicePushRegistrationResult {
        try validateRegistrationInput(
            installationID: installationID,
            token: token,
            expectedRevision: expectedRevision,
            appVersion: appVersion
        )
        let request = try mutationRequest(
            method: "PUT",
            path: "devices/\(installationID)/push",
            key: try requiredNotificationWriteKey(),
            body: RegisterRequest(
                schemaVersion: 1,
                platform: platform,
                environment: environment,
                token: token.lowercaseHexadecimal,
                expectedRevision: expectedRevision,
                appVersion: appVersion
            )
        )
        let (data, response) = try await response(for: request)
        switch response.statusCode {
        case 200:
            let updated = try decodeExact(
                DevicePushRegistrationPayload.self,
                from: data,
                keys: Self.registrationKeys
            )
            guard updated.installationID == installationID,
                  updated.platform == platform,
                  updated.environment == environment,
                  updated.enabled,
                  updated.appVersion == appVersion else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return .updated(updated)
        case 409:
            let current = try decodeExact(
                DevicePushRegistrationPayload.self,
                from: data,
                keys: Self.registrationKeys
            )
            guard current.installationID == installationID,
                  current.platform == platform else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return .conflict(current: current)
        case 404 where isRegistrationNotFound(data):
            return .notFound
        default:
            throw map(response.statusCode)
        }
    }

    func disablePush(
        installationID: String,
        platform: NotificationPushPlatform,
        token: Data,
        expectedRevision: Int
    ) async throws -> DevicePushDisableResult {
        try validateRegistrationInput(
            installationID: installationID,
            token: token,
            expectedRevision: expectedRevision,
            appVersion: "disable"
        )
        let request = try mutationRequest(
            method: "DELETE",
            path: "devices/\(installationID)/push",
            key: try requiredNotificationWriteKey(),
            body: DisableRequest(
                schemaVersion: 1,
                platform: platform,
                expectedRevision: expectedRevision,
                token: token.lowercaseHexadecimal
            )
        )
        let (data, response) = try await response(for: request)
        switch response.statusCode {
        case 204:
            guard data.isEmpty else { throw WorkoutOutcomeClientError.malformedResponse }
            return .disabled
        case 404:
            return .notFound
        case 409:
            let current = try decodeExact(
                DevicePushRegistrationPayload.self,
                from: data,
                keys: Self.registrationKeys
            )
            guard current.installationID == installationID,
                  current.platform == platform else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return .conflict(current: current)
        default:
            throw map(response.statusCode)
        }
    }

    /// D4 (quiet hours): reports the phone's current IANA time zone. Never
    /// folded into `registerPush`: that route's `expectedRevision` bumps on
    /// every call, and a superseded revision cancels every notification
    /// still queued for the device server-side. A zone can change (travel, a
    /// region setting) far more often than a token rotates, so this is a
    /// dedicated route that never touches revision. Returns `false` rather
    /// than throwing when there is no registration yet to attach it to
    /// (`registerPush` has not completed) — callers are expected to call
    /// this best-effort on every synchronization pass (launch, foreground,
    /// and after registration or a manual retry), not only right after a
    /// successful registration, so an already-registered device keeps
    /// reporting travel or a region change for the rest of its life; see
    /// `PhoneNotificationCoordinator.reportTimeZoneIfNeeded`.
    func updateTimeZone(
        installationID: String,
        platform: NotificationPushPlatform,
        timeZone: String
    ) async throws -> Bool {
        guard DevicePushRegistrationPayload.isCanonicalInstallationID(installationID),
              Self.isValidTimeZoneIdentifier(timeZone) else {
            throw WorkoutOutcomeClientError.invalidRequest
        }
        let request = try mutationRequest(
            method: "PUT",
            path: "devices/\(installationID)/timezone",
            key: try requiredNotificationWriteKey(),
            body: TimeZoneRequest(schemaVersion: 1, platform: platform, timeZone: timeZone)
        )
        let (data, response) = try await self.response(for: request)
        switch response.statusCode {
        case 204:
            guard data.isEmpty else { throw WorkoutOutcomeClientError.malformedResponse }
            return true
        case 404:
            return false
        default:
            throw map(response.statusCode)
        }
    }

    /// What the server holds for this device, so that a registration it has
    /// switched off can be put right. Only the server's own "no registration"
    /// is `.missing`: a server without this route answers 404 as well, and
    /// taking that for missing would make every healthy device register again.
    func pushRegistration(
        installationID: String,
        platform: NotificationPushPlatform
    ) async throws -> PushServerRegistration<NotificationPushEnvironment> {
        guard DevicePushRegistrationPayload.isCanonicalInstallationID(installationID) else {
            throw WorkoutOutcomeClientError.invalidRequest
        }
        var request = try readRequest(
            path: "devices/\(installationID)/push",
            queryItems: [URLQueryItem(name: "platform", value: platform.rawValue)]
        )
        request.setValue(try requiredNotificationWriteKey(), forHTTPHeaderField: "Authorization")
        let (data, response) = try await self.response(for: request)
        switch response.statusCode {
        case 200:
            let status = try decode(PushStatusPayload.self, from: data)
            guard status.schemaVersion == 1, status.revision >= 1 else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return status.enabled
                ? .enabled(revision: status.revision, environment: status.environment)
                : .disabled(
                    revision: status.revision,
                    reason: status.disabledReason.flatMap(PushDisabledReason.init(rawValue:))
                )
        case 404 where isRegistrationNotFound(data):
            return .missing
        default:
            throw map(response.statusCode)
        }
    }

    /// The server's own "no registration", as opposed to the 404 of a server
    /// that does not have the route.
    private func isRegistrationNotFound(_ data: Data) -> Bool {
        (try? decode(PushErrorEnvelope.self, from: data))?.error.code == "registration_not_found"
    }

    static func isValidTimeZoneIdentifier(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { (0x20...0x7e).contains($0.value) }
    }

    func redactedDescription(for request: URLRequest) -> String {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path.isEmpty == false ? request.url!.path : "/"
        let query = request.url?.query.map { "?\($0)" } ?? ""
        return "\(method) \(path)\(query) [credential: <redacted>, body: \(request.httpBody?.count ?? 0) bytes]"
    }

    private func readRequest(
        path: String,
        queryItems: [URLQueryItem] = []
    ) throws -> URLRequest {
        let url = try endpoint(path: path, queryItems: queryItems)
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key == readKey else {
            throw WorkoutOutcomeClientError.readNotConfigured
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = Self.timeout
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Kinetics")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Outcome-Extras")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Broken-Gear")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Outcome-Bests")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Decay-Digest")
        return request
    }

    private func mutationRequest<Body: Encodable>(
        method: String,
        path: String,
        key: String,
        body: Body
    ) throws -> URLRequest {
        let data: Data
        do {
            data = try APIJSONCoding.encode(body)
        } catch {
            throw WorkoutOutcomeClientError.invalidRequest
        }
        guard data.count <= Self.maximumMutationBodyBytes else {
            throw WorkoutOutcomeClientError.payloadTooLarge
        }
        var request = URLRequest(url: try endpoint(path: path))
        request.httpMethod = method
        request.timeoutInterval = Self.timeout
        request.setValue(key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Kinetics")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Outcome-Extras")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Broken-Gear")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Outcome-Bests")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Decay-Digest")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return request
    }

    private func decoded<Value: Decodable>(
        _ request: URLRequest,
        status expectedStatus: Int,
        exactKeys: Set<String>? = nil,
        as type: Value.Type
    ) async throws -> Value {
        let (data, response) = try await response(for: request)
        guard response.statusCode == expectedStatus else {
            throw map(response.statusCode)
        }
        if let exactKeys {
            return try decodeExact(type, from: data, keys: exactKeys)
        }
        return try decode(type, from: data)
    }

    private func response(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch {
            throw WorkoutOutcomeClientError.transport
        }
        guard data.count <= Self.maximumResponseBodyBytes else {
            throw WorkoutOutcomeClientError.payloadTooLarge
        }
        guard let http = response as? HTTPURLResponse,
              http.url?.scheme?.lowercased() == "https",
              http.url?.host?.lowercased() == baseURL.host?.lowercased(),
              Self.effectiveHTTPSPort(http.url) == Self.effectiveHTTPSPort(baseURL) else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        return (data, http)
    }

    private func decode<Value: Decodable>(
        _ type: Value.Type,
        from data: Data
    ) throws -> Value {
        do {
            return try APIJSONCoding.decode(type, from: data)
        } catch {
            throw WorkoutOutcomeClientError.malformedResponse
        }
    }

    private func decodeExact<Value: Decodable>(
        _ type: Value.Type,
        from data: Data,
        keys: Set<String>
    ) throws -> Value {
        do {
            guard let object = try JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                  Set(object.keys) == keys else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            return try APIJSONCoding.decode(type, from: data)
        } catch let error as WorkoutOutcomeClientError {
            throw error
        } catch {
            throw WorkoutOutcomeClientError.malformedResponse
        }
    }

    private func endpoint(
        path: String,
        queryItems: [URLQueryItem] = []
    ) throws -> URL {
        guard baseURL.scheme?.lowercased() == "https",
              baseURL.host?.isEmpty == false,
              baseURL.user == nil,
              baseURL.password == nil,
              baseURL.query == nil,
              baseURL.fragment == nil else {
            throw WorkoutOutcomeClientError.invalidConfiguration
        }
        var url = baseURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        guard queryItems.isEmpty == false else { return url }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw WorkoutOutcomeClientError.invalidConfiguration
        }
        components.queryItems = queryItems
        guard let result = components.url else {
            throw WorkoutOutcomeClientError.invalidConfiguration
        }
        return result
    }

    private func requiredNotificationWriteKey() throws -> String {
        let key = notificationWriteKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, key == notificationWriteKey else {
            throw WorkoutOutcomeClientError.notificationWriteNotConfigured
        }
        return key
    }

    private func requiredAppWriteKey() throws -> String {
        let key = appWriteKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty, key == appWriteKey else {
            throw WorkoutOutcomeClientError.appWriteNotConfigured
        }
        return key
    }

    private func validateRegistrationInput(
        installationID: String,
        token: Data,
        expectedRevision: Int?,
        appVersion: String
    ) throws {
        guard DevicePushRegistrationPayload.isCanonicalInstallationID(installationID),
              (1...256).contains(token.count),
              expectedRevision.map({ $0 >= 1 }) ?? true,
              DevicePushRegistrationPayload.isValidAppVersion(appVersion) else {
            throw WorkoutOutcomeClientError.invalidRequest
        }
    }

    private func map(_ status: Int) -> WorkoutOutcomeClientError {
        switch status {
        case 400: .invalidRequest
        case 401, 403: .unauthorised
        case 404: .notFound
        case 413: .payloadTooLarge
        default: .server(status: status)
        }
    }

    private static func effectiveHTTPSPort(_ url: URL?) -> Int? {
        guard let url, url.scheme?.lowercased() == "https" else { return nil }
        return url.port ?? 443
    }

    private static let preferenceKeys: Set<String> = [
        "schemaVersion", "revision", "preferences"
    ]

    private static let registrationKeys: Set<String> = [
        "schemaVersion", "installationID", "platform", "environment", "topic",
        "revision", "enabled", "appVersion"
    ]
}

/// The Core payload validates receipt facts. This boundary also rejects fields
/// outside the supported wire versions on detail, seen and nested list reads.
/// The detail/seen routes deliberately preserve their raw document shape.
/// Typed receipts dispatch by kind; unknown kinds cannot fall through to
/// the workout decoder.
private struct StrictRawInboxItem: Decodable, Sendable {
    let value: ProgressionInboxItem

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        if container.contains(.kind) {
            switch try container.decode(ProgressionInboxKind.self, forKey: .kind) {
            case .correction: value = .correction(try StrictCorrectionOutcome(from: decoder).value)
            case .decayDigest: value = .decayDigest(try StrictDecayDigestOutcome(from: decoder).value)
            case .outcome: throw WorkoutOutcomeClientError.malformedResponse
            }
        } else {
            value = .outcome(try StrictWorkoutOutcome(from: decoder).value)
        }
    }
    private enum Keys: String, CodingKey { case kind }
}

private struct StrictProgressionInboxItem: Decodable, Sendable {
    let value: ProgressionInboxItem

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        switch try container.decode(ProgressionInboxKind.self, forKey: .kind) {
        case .outcome:
            try requireExactOutcomeKeys(decoder, keys: ["kind", "outcome"])
            value = .outcome(try container.decode(StrictWorkoutOutcome.self, forKey: .outcome).value)
        case .correction:
            try requireExactOutcomeKeys(decoder, keys: ["kind", "correction"])
            value = .correction(try container.decode(StrictCorrectionOutcome.self, forKey: .correction).value)
        case .decayDigest:
            try requireExactOutcomeKeys(decoder, keys: ["kind", "decayDigest"])
            value = .decayDigest(try container.decode(StrictDecayDigestOutcome.self, forKey: .decayDigest).value)
        }
    }
    private enum Keys: String, CodingKey { case kind, outcome, correction, decayDigest }
}

private struct StrictDecayDigestOutcome: Decodable, Sendable {
    let value: DecayDigestOutcomePayload

    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: [
            "schemaVersion", "kind", "id", "occurredAt", "finalizedAt",
            "forecastAt", "skills", "presentation", "seenAt"
        ])
        let container = try decoder.container(keyedBy: Keys.self)
        _ = try container.decode([StrictProgressionSkill].self, forKey: .skills)
        value = try DecayDigestOutcomePayload(from: decoder)
    }
    private enum Keys: String, CodingKey { case skills }
}

private struct StrictCorrectionOutcome: Decodable, Sendable {
    let value: CorrectionOutcomePayload

    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: [
            "schemaVersion", "kind", "id", "cause", "sourceWorkoutID",
            "occurredAt", "finalizedAt", "skills", "presentation", "seenAt"
        ])
        let container = try decoder.container(keyedBy: Keys.self)
        _ = try container.decode([StrictProgressionSkill].self, forKey: .skills)
        value = try CorrectionOutcomePayload(from: decoder)
    }
    private enum Keys: String, CodingKey { case skills }
}

private struct StrictWorkoutOutcome: Decodable, Sendable {
    let value: WorkoutOutcomePayload

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let version = try container.decode(Int.self, forKey: .schemaVersion)
        var keys: Set<String>
        switch version {
        case 1: keys = Self.legacyKeys
        case 2: keys = Self.legacyKeys.union(["progression"])
        default: throw WorkoutOutcomeClientError.malformedResponse
        }
        if container.contains(.kinetics) {
            keys.insert("kinetics")
            _ = try container.decode(StrictKinetics.self, forKey: .kinetics)
        }
        if container.contains(.petWins) {
            keys.insert("petWins")
            // Skills, their order and repeats are Core's to check; the server
            // leaves the key out when no pet was won.
            guard try !container.decode([Skill].self, forKey: .petWins).isEmpty else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
        }
        if container.contains(.brokenGear) {
            keys.insert("brokenGear")
            let broken = try container.decode([ItemID].self, forKey: .brokenGear)
            guard !broken.isEmpty, Set(broken).count == broken.count else { throw WorkoutOutcomeClientError.malformedResponse }
        }
        if container.contains(.bonusWeekend) {
            keys.insert("bonusWeekend")
            _ = try container.decode(StrictBonusWeekend.self, forKey: .bonusWeekend)
        }
        if container.contains(.comeback) {
            keys.insert("comeback")
            _ = try container.decode(StrictComeback.self, forKey: .comeback)
        }
        try requireExactOutcomeKeys(decoder, keys: keys)
        if version == 2 { _ = try container.decode(StrictProgression.self, forKey: .progression) }
        value = try WorkoutOutcomePayload(from: decoder)
    }

    private enum Keys: String, CodingKey { case schemaVersion, progression, kinetics, petWins, brokenGear, bonusWeekend, comeback }
    private static let legacyKeys: Set<String> = [
        "schemaVersion", "id", "source", "sourceWorkoutID", "workoutID",
        "workoutTitle", "occurredAt", "finalizedAt", "energyXP", "totalXP",
        "totalLevelBefore", "totalLevelAfter", "skillAwards", "reward",
        "presentation", "seenAt"
    ]
}

private struct StrictKinetics: Decodable {
    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: ["eligibleUnits", "forged", "remainderBefore", "remainderAfter", "balanceAfter"])
        try KineticsForgeReceipt(from: decoder).validate()
    }
}

private struct StrictBonusWeekend: Decodable {
    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: ["startsAt", "endsAt"])
        let weekend = try BonusWeekend(from: decoder)
        guard weekend.startsAt < weekend.endsAt else { throw WorkoutOutcomeClientError.malformedResponse }
    }
}

private struct StrictComeback: Decodable {
    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: ["multiplier", "gapStartedAt"])
        let multiplier = try Comeback(from: decoder).multiplier
        guard multiplier.isFinite, multiplier > 1 else { throw WorkoutOutcomeClientError.malformedResponse }
    }
}

private struct StrictProgression: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        var keys: Set<String> = ["asOf", "skills"]
        if container.contains(.bests) {
            keys.insert("bests")
            let bests = try container.decode([String: Int].self, forKey: .bests)
            guard !bests.isEmpty, bests.allSatisfy({
                LevelUpSubject(rawValue: $0.key) != nil && (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains($0.value)
            }) else { throw WorkoutOutcomeClientError.malformedResponse }
        }
        try requireExactOutcomeKeys(decoder, keys: keys)
        _ = try container.decode([StrictProgressionSkill].self, forKey: .skills)
    }
    private enum Keys: String, CodingKey { case skills, bests }
}

private struct StrictProgressionSkill: Decodable {
    init(from decoder: Decoder) throws {
        try requireExactOutcomeKeys(decoder, keys: [
            "skill", "totalXPBefore", "totalXPAfter", "levelBefore", "levelAfter"
        ])
    }
}

private func requireExactOutcomeKeys(_ decoder: Decoder, keys: Set<String>) throws {
    let container = try decoder.container(keyedBy: OutcomeClientCodingKey.self)
    guard Set(container.allKeys.map(\.stringValue)) == keys else {
        throw WorkoutOutcomeClientError.malformedResponse
    }
}

private struct SeenRequest: Encodable {
    let schemaVersion: Int
}

private struct PreferenceRequest: Encodable {
    let schemaVersion: Int
    let expectedRevision: Int
    let preferences: NotificationPreferenceSet
}

private struct RegisterRequest: Encodable {
    let schemaVersion: Int
    let platform: NotificationPushPlatform
    let environment: NotificationPushEnvironment
    let token: String
    let expectedRevision: Int?
    let appVersion: String

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case platform
        case environment
        case token
        case expectedRevision
        case appVersion
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(platform, forKey: .platform)
        try container.encode(environment, forKey: .environment)
        try container.encode(token, forKey: .token)
        if let expectedRevision {
            try container.encode(expectedRevision, forKey: .expectedRevision)
        } else {
            try container.encodeNil(forKey: .expectedRevision)
        }
        try container.encode(appVersion, forKey: .appVersion)
    }
}

private struct DisableRequest: Encodable {
    let schemaVersion: Int
    let platform: NotificationPushPlatform
    let expectedRevision: Int
    let token: String
}

private struct TimeZoneRequest: Encodable {
    let schemaVersion: Int
    let platform: NotificationPushPlatform
    let timeZone: String
}

/// Reads only what it needs, so a field or a reason the server adds later
/// cannot stop an older app from recovering.
private struct PushStatusPayload: Decodable {
    let schemaVersion: Int
    let enabled: Bool
    let revision: Int
    let environment: NotificationPushEnvironment
    let disabledReason: String?
}

private struct PushErrorEnvelope: Decodable {
    struct Detail: Decodable { let code: String }
    let error: Detail
}

private struct OutcomeClientCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

private extension Data {
    var lowercaseHexadecimal: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
