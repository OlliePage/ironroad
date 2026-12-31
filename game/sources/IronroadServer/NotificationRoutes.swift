import Foundation
import Hummingbird
import IronroadCore
import Logging

/// The Watch can edit preferences. Even reading a device registration
/// requires the separate notification permission.
struct NotificationRoutes: Sendable {
    let notificationPreferences: (any NotificationPreferenceStore)?
    let devicePushRegistrations: (any DevicePushRegistrationStore)?

    var hasWriteStores: Bool {
        notificationPreferences != nil && devicePushRegistrations != nil
    }

    func mount(on players: PlayerRoutes, now: @escaping @Sendable () -> Date, logger: Logger) {
        players.get("/notification-preferences", .read) { _, _, caller -> Response in
            guard let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            do {
                return try apiJSONResponse(
                    .ok,
                    try await notificationPreferences.current(
                        for: caller.user
                    )
                )
            } catch {
                logger.error("Could not read notification preferences")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
        }

        players.put("/notification-preferences", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let notificationPreferences else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    NotificationPreferenceUpdateRequest.self,
                    from: data,
                    keys: ["schemaVersion", "expectedRevision", "preferences"]
                )
                guard update.schemaVersion == 1,
                      update.expectedRevision >= 1 else {
                    throw StrictJSONError.invalid
                }
                switch try await notificationPreferences.replace(
                    update.preferences,
                    expectedRevision: update.expectedRevision,
                    at: now(),
                    for: caller.user
                ) {
                case .updated(let value):
                    return try apiJSONResponse(.ok, value)
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not update notification preferences")
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Notification preferences are temporarily unavailable.")
            }
        }

        // `nt-push-registration-recovery`: the server can switch a device off
        // without the device hearing of it (Apple rejects its token, or the
        // token moves to another installation), so an app that believes it is
        // registered asks here. A read: it never moves `revision`, which
        // would cancel the device's queued notifications.
        players.get("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            let query = request.uri.queryParameters
            guard query.count == 1,
                  let platform = query["platform"].flatMap({ PushPlatform(rawValue: String($0)) }) else {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            }
            do {
                let status = try await devicePushRegistrations.status(
                    installationID: installationID,
                    platform: platform,
                    for: caller.user
                )
                // An app asks each time it comes to the front, and nothing else
                // shows from here that its check works. Never the token.
                var asked: Logger.Metadata = [
                    "installationID": .string(installationID),
                    "platform": .string(platform.rawValue),
                    "held": .string(status.map { $0.enabled ? "on" : "off" } ?? "none")
                ]
                if let status { asked["revision"] = .stringConvertible(status.revision) }
                if let reason = status?.disabledReason { asked["disabledReason"] = .string(reason.rawValue) }
                logger.info("A device asked about its push registration", metadata: asked)
                guard let status else {
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                }
                return try apiJSONResponse(.ok, status)
            } catch {
                logger.error("Could not read device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        players.put("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushUpdateRequest.self,
                    from: data,
                    keys: [
                        "schemaVersion", "platform", "environment", "token",
                        "expectedRevision", "appVersion"
                    ]
                )
                guard update.schemaVersion == 1,
                      update.expectedRevision.map({ $0 >= 1 }) ?? true else {
                    throw StrictJSONError.invalid
                }
                let token = try PushToken(hexadecimal: update.token)
                let result = try await devicePushRegistrations.register(
                    installationID: installationID,
                    platform: update.platform,
                    environment: update.environment,
                    token: token,
                    expectedRevision: update.expectedRevision,
                    appVersion: update.appVersion,
                    at: now(),
                    for: caller.user,
                    signInID: caller.signInID
                )
                switch result {
                case .updated(let registration):
                    logger.info("Device push registration updated", metadata: [
                        "installationID": .string(installationID),
                        "platform": .string(registration.platform.rawValue),
                        "environment": .string(registration.environment.rawValue),
                        "revision": .stringConvertible(registration.revision),
                        "appVersion": .string(registration.appVersion)
                    ])
                    return try apiJSONResponse(.ok, registration.redacted)
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current.redacted)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidToken,
                    PushContractError.invalidRevision,
                    PushContractError.invalidAppVersion,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch PushContractError.notFound {
                return apiError(.notFound, code: "registration_not_found",
                    message: "The device registration was not found.")
            } catch {
                logger.error("Could not update device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        players.delete("/devices/:installationID/push", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushDeleteRequest.self,
                    from: data,
                    keys: ["schemaVersion", "platform", "expectedRevision", "token"]
                )
                guard update.schemaVersion == 1, update.expectedRevision >= 1 else {
                    throw StrictJSONError.invalid
                }
                let token = try PushToken(hexadecimal: update.token)
                switch try await devicePushRegistrations.disable(
                    installationID: installationID,
                    platform: update.platform,
                    token: token,
                    expectedRevision: update.expectedRevision,
                    at: now(),
                    for: caller.user
                ) {
                case .disabled:
                    return Response(status: .noContent)
                case .notFound:
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                case .conflict(let current):
                    return try apiJSONResponse(.conflict, current.redacted)
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidToken,
                    PushContractError.invalidRevision,
                    PushContractError.invalidAppVersion,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not disable device push registration", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }

        // D4 (quiet hours): a separate, small route rather than a field on
        // `/devices/:installationID/push`. That route's `register` bumps
        // `revision` on every call, and a superseded revision cancels every
        // queued notification for the device (`registration_superseded` in
        // `cancelExpiredAndStaleDeliveries`). A phone can report a time-zone
        // change — travel, or just a clock/region setting — far more often
        // than it rotates its push token, so folding it into `register`
        // would cancel in-flight decay warnings and workout results as a
        // side effect of the phone merely saying where it is.
        players.put("/devices/:installationID/timezone", .notificationWrite) { request, context, caller -> Response in
            guard let devicePushRegistrations else {
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
            guard let installationID = context.parameters.get("installationID"),
                  isCanonicalInstallationID(installationID) else {
                return apiError(.badRequest, code: "invalid_installation_id",
                    message: "The installation ID is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(
                    DevicePushTimeZoneRequest.self,
                    from: data,
                    keys: ["schemaVersion", "platform", "timeZone"]
                )
                guard update.schemaVersion == 1 else { throw StrictJSONError.invalid }
                switch try await devicePushRegistrations.updateTimeZone(
                    installationID: installationID,
                    platform: update.platform,
                    timeZoneIdentifier: update.timeZone,
                    at: now(),
                    for: caller.user
                ) {
                case .updated:
                    return Response(status: .noContent)
                case .notFound:
                    return apiError(.notFound, code: "registration_not_found",
                        message: "The device registration was not found.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid,
                    PushContractError.invalidTimeZone,
                    PushContractError.invalidDate,
                    PushContractError.invalidInstallationID {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the schema-v1 contract.")
            } catch {
                logger.error("Could not update device time zone", metadata: [
                    "installationID": .string(installationID)
                ])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "Device registration is temporarily unavailable.")
            }
        }
    }
}

private struct NotificationPreferenceUpdateRequest: Decodable {
    let schemaVersion: Int
    let expectedRevision: Int
    let preferences: NotificationPreferenceSet
}

private struct DevicePushUpdateRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let environment: PushEnvironment
    let token: String
    let expectedRevision: Int?
    let appVersion: String
}

private struct DevicePushDeleteRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let expectedRevision: Int
    let token: String
}

private struct DevicePushTimeZoneRequest: Decodable {
    let schemaVersion: Int
    let platform: PushPlatform
    let timeZone: String
}

private func isCanonicalInstallationID(_ value: String) -> Bool {
    guard let uuid = UUID(uuidString: value) else { return false }
    return uuid.uuidString.lowercased() == value
}
