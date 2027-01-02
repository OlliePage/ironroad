import APNS
import APNSCore
import Foundation
import IronroadCore
import IronroadServer

public struct APNsTransportRequest: Sendable, Equatable,
    CustomStringConvertible, CustomDebugStringConvertible {
    public let method: String
    public let path: String
    public let headers: [String: String]
    public let body: Data

    let deviceToken: String
    let topic: String
    let expiration: Int
    /// True for a `.silentBackground` delivery (`apns-push-type: background`),
    /// false for a visible alert. `priority` below and the transport's own
    /// wire push type both derive from this one field, so they can never
    /// disagree the way a headers-dictionary lookup and a separately-set
    /// priority integer once could (blocker, Ollie review, 25 Sep: a silent
    /// push was going out at priority 10, which Apple treats as an error).
    let isSilent: Bool
    let apnsID: UUID
    let collapseID: String
    let message: APNsWireMessage

    /// The APNs wire priority for this request: Apple requires `5` for
    /// `apns-push-type: background` and calls `10` there an error.
    var priority: Int {
        isSilent ? APNsPushProvider.backgroundPushPriority : APNsPushProvider.normalAlertPriority
    }

    public var description: String {
        "APNsTransportRequest(method: POST, path: /3/device/<redacted>, body: <redacted>)"
    }
    public var debugDescription: String { description }
}

struct APNsWireMessage: APNSMessage, Equatable {
    struct APS: Encodable, Sendable, Equatable {
        struct Alert: Encodable, Sendable, Equatable {
            let title: String
            let body: String
        }

        /// Nil only for a `.silentBackground` delivery (D4 follow-up, Ollie,
        /// 25 Sep): no `alert`/`sound`/`badge` means nothing is ever shown,
        /// which is what keeps this push invisible while `content-available`
        /// still wakes the app to fetch and react.
        let alert: Alert?
        let category: String
        let mutableContent: Int?
        let contentAvailable: Int?

        enum CodingKeys: String, CodingKey {
            case alert, category
            case mutableContent = "mutable-content"
            case contentAvailable = "content-available"
        }
    }

    let aps: APS
    let schemaVersion: Int
    let eventID: String
    let route: String
    let iconToken: String?
    let levelUpVersion: Int?
    let notificationID: String?
    let finalLevel: Int?
    /// Every notice of the event, on an iPhone level-up alert only: see
    /// `LevelUpNoticeList`.
    let levelUps: [LevelUpNoticeListEntry]?
    /// `nt-diary-notices`: the phone's exact payload contract for a diary
    /// tier or whole-diary completion push. Nil for every other kind — this
    /// is the only kind whose custom data nests under its own key rather
    /// than flattening onto the envelope's top level, because the phone
    /// builder relies on exactly this shape.
    let ironroad: DiaryTierPushPayload?
    /// `pr-xp-forecast-nudges`: which forecast screen a planner nudge opens.
    let planNudge: XPForecastNudgePushPayload?

    enum CodingKeys: String, CodingKey {
        case aps
        case schemaVersion = "schema_version"
        case eventID = "event_id"
        case route
        case iconToken = "icon_token"
        case levelUpVersion = "level_up_version"
        case notificationID = "notification_id"
        case finalLevel = "final_level"
        case levelUps = "level_ups"
        case ironroad
        case planNudge = "plan_nudge"
    }
}

/// Maps immutable, persisted delivery facts to one visible APNs alert. It has
/// no content policy: title, body, category, route and identifiers are copied
/// verbatim from the frozen outcome snapshot. A level-up's or Atrophy
/// warning's stored skill token (`nt-decay-warning-ux`, D2) lets native
/// clients choose bundled art without interpreting notification copy. Only
/// the iPhone attachment path requests a service extension.
public struct APNsPushProvider: PushProvider, Sendable {
    public static let maximumPayloadBytes = 4_096
    public static let normalAlertPriority = 10
    /// Apple requires priority 5 for `apns-push-type: background`; using 10
    /// there is rejected.
    public static let backgroundPushPriority = 5
    public static let deliveryLifetime: TimeInterval = 24 * 60 * 60

    private let pool: APNsProviderPool

    public init(pool: APNsProviderPool) {
        self.pool = pool
    }

    public func send(_ delivery: ClaimedPushDelivery) async -> PushDeliveryResult {
        let request: APNsTransportRequest
        do {
            request = try Self.makeRequest(delivery)
        } catch APNsProviderRequestError.payloadTooLarge {
            return .permanentFailure(reason: "apns_payload_too_large")
        } catch {
            return .permanentFailure(reason: "apns_invalid_delivery")
        }

        do {
            let first = try await pool.send(
                request,
                environment: delivery.environment
            )
            if Self.requiresProviderRefresh(first) {
                do {
                    try await pool.refresh(environment: delivery.environment)
                    let second = try await pool.send(
                        request,
                        environment: delivery.environment
                    )
                    if Self.requiresProviderRefresh(second) {
                        return .retryable(
                            reason: "apns_provider_authentication",
                            retryAfter: nil
                        )
                    }
                    return Self.classify(second)
                } catch {
                    return .retryable(
                        reason: "apns_provider_authentication",
                        retryAfter: nil
                    )
                }
            }
            return Self.classify(first)
        } catch {
            return .retryable(reason: "apns_network", retryAfter: nil)
        }
    }

    static func makeRequest(
        _ delivery: ClaimedPushDelivery
    ) throws -> APNsTransportRequest {
        guard WorkoutOutcomeIdentifiers.isValidEventID(delivery.eventID),
              delivery.topic == delivery.platform.topic,
              (1...64).contains(delivery.collapseID.utf8.count),
              delivery.terminalAt.timeIntervalSince1970.isFinite,
              delivery.expiresAt.timeIntervalSince1970.isFinite,
              abs(delivery.expiresAt.timeIntervalSince(delivery.terminalAt)
                    - deliveryLifetime) < 0.001 else {
            throw APNsProviderRequestError.invalidDelivery
        }

        let isSilent = delivery.intent == .silentBackground
        // Categories whose client-side thumbnail attachment is reviewed safe
        // (`NotificationArtworkPreview.artworkCategories`, `nt-decay-warning-ux`
        // D2): a level-up's own congratulations, and now an Atrophy warning's
        // "which skill" icon — the push still never carries the skill's name
        // for a client to interpret, only its bundled token.
        let iconToken: String?
        if [.levelUp, .decayWarning].contains(delivery.presentation.category),
           delivery.presentation.iconToken != .adventureLog {
            iconToken = delivery.presentation.iconToken.rawValue
        } else {
            iconToken = nil
        }
        if let notice = delivery.levelUpNotification {
            guard notice.eventID == delivery.eventID,
                  notice.notificationID == delivery.collapseID,
                  delivery.presentation.category == .levelUp,
                  delivery.presentation.iconToken == notice.subject.iconToken,
                  delivery.presentation.title == notice.title,
                  delivery.presentation.body == notice.body,
                  delivery.levelUpNotices.isEmpty || delivery.levelUpNotices.contains(notice),
                  delivery.levelUpNotices.allSatisfy({ $0.eventID == delivery.eventID }) else {
                throw APNsProviderRequestError.invalidDelivery
            }
        }
        if delivery.diaryTierNotification != nil {
            guard delivery.presentation.category == .diaryTier else {
                throw APNsProviderRequestError.invalidDelivery
            }
        } else {
            guard delivery.presentation.category != .diaryTier else {
                throw APNsProviderRequestError.invalidDelivery
            }
        }
        guard (delivery.planNudge != nil) == (delivery.presentation.category == .planNudge) else {
            throw APNsProviderRequestError.invalidDelivery
        }
        // D4 follow-up (Ollie, 25 Sep): a `.silentBackground` delivery drops
        // `alert`/`mutable-content` and sets `content-available` instead, so
        // nothing is ever shown — it only wakes an open or backgrounded app
        // to fetch and react through the same path a foreground alert uses
        // today. `route`/`event_id`/`schema_version` (below) are what that
        // fetch actually needs, and stay identical either way.
        // The notice of an event that has begun is seen and also wakes the app,
        // which puts the event among the lines on its icon. A Watch has none.
        let wakesApp = isSilent || (delivery.platform == .ios
            && [.visitorArrival, .bonusWeekend].contains(delivery.presentation.category))
        // Only the iPhone has an extension that reads the list, and a silent
        // wake-up never reaches that extension.
        let levelUps = delivery.levelUpNotification != nil && delivery.levelUpNotices.count > 1
            && delivery.platform == .ios && !isSilent
            ? delivery.levelUpNotices.map(LevelUpNoticeListEntry.init) : nil
        func makeMessage(levelUps: [LevelUpNoticeListEntry]?) -> APNsWireMessage { APNsWireMessage(
            aps: .init(
                alert: isSilent ? nil : .init(
                    title: delivery.presentation.title,
                    body: delivery.presentation.body
                ),
                category: delivery.presentation.categoryIdentifier.rawValue,
                mutableContent: !isSilent && iconToken != nil && delivery.platform == .ios ? 1 : nil,
                contentAvailable: wakesApp ? 1 : nil
            ),
            schemaVersion: 1,
            eventID: delivery.eventID,
            route: delivery.presentation.route.rawValue,
            iconToken: iconToken,
            levelUpVersion: delivery.levelUpNotification == nil ? nil : 1,
            notificationID: delivery.levelUpNotification?.notificationID,
            finalLevel: delivery.levelUpNotification?.finalLevel,
            levelUps: levelUps,
            ironroad: delivery.diaryTierNotification,
            planNudge: delivery.planNudge
        ) }
        var message = makeMessage(levelUps: levelUps)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var body = try encoder.encode(message)
        if body.count > maximumPayloadBytes, levelUps != nil {
            // The push's own notice always matters more than its siblings.
            message = makeMessage(levelUps: nil)
            body = try encoder.encode(message)
        }
        guard body.count <= maximumPayloadBytes else {
            throw APNsProviderRequestError.payloadTooLarge
        }
        try delivery.presentation.validated()

        let expiration = Int(delivery.expiresAt.timeIntervalSince1970.rounded(.down))
        let token = delivery.token.hexadecimal
        let headers = [
            "apns-topic": delivery.topic,
            "apns-push-type": isSilent ? "background" : "alert",
            "apns-priority": String(isSilent ? backgroundPushPriority : normalAlertPriority),
            "apns-expiration": String(expiration),
            "apns-id": delivery.apnsID.uuidString.lowercased(),
            "apns-collapse-id": delivery.collapseID
        ]
        return APNsTransportRequest(
            method: "POST",
            path: "/3/device/\(token)",
            headers: headers,
            body: body,
            deviceToken: token,
            topic: delivery.topic,
            expiration: expiration,
            isSilent: isSilent,
            apnsID: delivery.apnsID,
            collapseID: delivery.collapseID,
            message: message
        )
    }

    private static func requiresProviderRefresh(
        _ response: APNsTransportResponse
    ) -> Bool {
        response.reason == "ExpiredProviderToken"
    }

    private static func classify(
        _ response: APNsTransportResponse
    ) -> PushDeliveryResult {
        if response.status == 200 {
            return .accepted
        }

        switch response.reason {
        case "BadDeviceToken", "DeviceTokenNotForTopic", "ExpiredToken",
             "Unregistered":
            return .invalidToken(reason: "apns_invalid_token")
        case "TooManyRequests":
            return .retryable(
                reason: "apns_rate_limited",
                retryAfter: response.retryAfter
            )
        case "IdleTimeout", "InternalServerError", "ServiceUnavailable",
             "Shutdown":
            return .retryable(reason: "apns_transient", retryAfter: nil)
        case "TooManyProviderTokenUpdates":
            return .retryable(
                reason: "apns_provider_rate_limited",
                retryAfter: response.retryAfter
            )
        case "InvalidProviderToken", "MissingProviderToken",
             "UnrelatedKeyIdInToken", "BadEnvironmentKeyInToken":
            return .permanentFailure(reason: "apns_provider_configuration")
        default:
            break
        }

        if response.status == 410 {
            return .invalidToken(reason: "apns_invalid_token")
        }
        if response.status == 408 || response.status == 429
            || (500...599).contains(response.status) {
            return .retryable(
                reason: response.status == 429
                    ? "apns_rate_limited" : "apns_transient",
                retryAfter: response.retryAfter
            )
        }
        return .permanentFailure(reason: "apns_payload_or_configuration")
    }
}

enum APNsProviderRequestError: Error, Sendable, Equatable {
    case invalidDelivery
    case payloadTooLarge
}

final class APNSwiftTransport: APNsTransport, Sendable {
    private let client: APNSClient<JSONDecoder, JSONEncoder>

    init(configuration: APNSClientConfiguration) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        client = APNSClient(
            configuration: configuration,
            eventLoopGroupProvider: .createNew,
            responseDecoder: JSONDecoder(),
            requestEncoder: encoder
        )
    }

    /// Builds the exact request handed to APNSwift, deriving `pushType` and
    /// `priority` from `request.isSilent` alone — never from the headers
    /// dictionary, which the previous version read for `pushType` while a
    /// separate, always-10 `priority` field went to Apple regardless. A pure
    /// function so a test can assert on the built `APNSRequest` directly
    /// instead of only on the headers this type happens to also carry.
    static func makeWireRequest(
        _ request: APNsTransportRequest
    ) -> APNSRequest<APNsWireMessage> {
        APNSRequest(
            message: request.message,
            deviceToken: request.deviceToken,
            pushType: request.isSilent ? .background : .alert,
            expiration: .timeIntervalSince1970InSeconds(request.expiration),
            priority: request.isSilent ? .consideringDevicePower : .immediately,
            apnsID: request.apnsID,
            topic: request.topic,
            collapseID: request.collapseID
        )
    }

    func send(_ request: APNsTransportRequest) async throws -> APNsTransportResponse {
        let wireRequest = Self.makeWireRequest(request)
        do {
            _ = try await client.send(wireRequest)
            return APNsTransportResponse(status: 200)
        } catch let error as APNSError {
            return APNsTransportResponse(
                status: error.responseStatus,
                reason: error.reason?.reason
            )
        }
    }

    func shutdown() async throws {
        try await client.shutdown()
    }
}
