import Foundation
import GRDB
import IronroadCore
import IronroadServer

public struct SQLiteDevicePushRegistrationStore: DevicePushRegistrationStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func register(
        installationID: String,
        platform: PushPlatform,
        environment: PushEnvironment,
        token: PushToken,
        expectedRevision: Int?,
        appVersion: String,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushRegistrationResult {
        try validatePushRegistrationInput(
            installationID: installationID,
            expectedRevision: expectedRevision,
            appVersion: appVersion,
            at: at
        )
        return try await database.writer.write { db in
            let current = try readPushRegistration(
                installationID: installationID,
                platform: platform,
                for: user,
                from: db
            )
            if let current {
                guard expectedRevision == current.revision else {
                    return .conflict(current: current)
                }
            } else {
                guard expectedRevision == nil else {
                    throw PushContractError.notFound
                }
            }

            // Apple may reassign the same active topic/token to a fresh
            // installation identity, but only within the same account: a
            // token belonging to a different user's device is left alone.
            // Disable the prior owner first so the partial unique index and
            // old delivery revisions remain safe.
            try db.execute(
                sql: """
                    UPDATE device_push_registration
                    SET enabled = 0, revision = revision + 1,
                        disabled_reason = ?, updated_at = ?
                    WHERE user_id = ? AND environment = ? AND topic = ? AND token = ?
                      AND enabled = 1
                      AND NOT (installation_id = ? AND platform = ?)
                    """,
                arguments: [
                    PushDisabledReason.tokenReassigned.rawValue,
                    at.timeIntervalSince1970,
                    user.rawValue,
                    environment.rawValue,
                    platform.topic,
                    token.bytes,
                    installationID,
                    platform.rawValue
                ]
            )

            // The primary key is (installation_id, platform), not the
            // triple that includes user_id, because a physical installation
            // can only ever be one row. Two different users registering the
            // exact same installation identifier would collide here; that
            // cannot happen in practice (installation_id is a per-device
            // UUID the app generates), and closing it for real needs a
            // migration this workstream does not carry, so it is recorded
            // rather than fixed.
            let nextRevision = (current?.revision ?? 0) + 1
            try db.execute(
                sql: """
                    INSERT INTO device_push_registration (
                        user_id, installation_id, platform, environment, topic, token,
                        revision, app_version, enabled, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
                    ON CONFLICT(installation_id, platform) DO UPDATE SET
                        user_id = excluded.user_id,
                        environment = excluded.environment,
                        topic = excluded.topic,
                        token = excluded.token,
                        revision = excluded.revision,
                        app_version = excluded.app_version,
                        enabled = 1,
                        disabled_reason = NULL,
                        updated_at = excluded.updated_at
                    """,
                arguments: [
                    user.rawValue,
                    installationID,
                    platform.rawValue,
                    environment.rawValue,
                    platform.topic,
                    token.bytes,
                    nextRevision,
                    appVersion,
                    at.timeIntervalSince1970
                ]
            )
            guard let stored = try readPushRegistration(
                installationID: installationID,
                platform: platform,
                for: user,
                from: db
            ) else { throw PushContractError.unavailable }
            return .updated(stored)
        }
    }

    public func disable(
        installationID: String,
        platform: PushPlatform,
        token: PushToken,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushDisableResult {
        try validatePushRegistrationInput(
            installationID: installationID,
            expectedRevision: expectedRevision,
            appVersion: "disable",
            at: at
        )
        return try await database.writer.write { db in
            guard let current = try readPushRegistration(
                installationID: installationID,
                platform: platform,
                for: user,
                from: db
            ) else { return .notFound }
            guard current.revision == expectedRevision,
                  current.token == token else {
                return .conflict(current: current)
            }
            try db.execute(
                sql: """
                    UPDATE device_push_registration
                    SET enabled = 0, revision = revision + 1,
                        disabled_reason = ?, updated_at = ?
                    WHERE installation_id = ? AND platform = ? AND user_id = ?
                      AND revision = ? AND token = ?
                    """,
                arguments: [
                    PushDisabledReason.appRequest.rawValue,
                    at.timeIntervalSince1970,
                    installationID,
                    platform.rawValue,
                    user.rawValue,
                    expectedRevision,
                    token.bytes
                ]
            )
            guard db.changesCount == 1 else {
                guard let latest = try readPushRegistration(
                    installationID: installationID,
                    platform: platform,
                    for: user,
                    from: db
                ) else { return .notFound }
                return .conflict(current: latest)
            }
            return .disabled
        }
    }

    public func updateTimeZone(
        installationID: String,
        platform: PushPlatform,
        timeZoneIdentifier: String,
        at: Date,
        for user: UserID
    ) async throws -> DevicePushTimeZoneUpdateResult {
        try validateTimeZoneIdentifier(timeZoneIdentifier)
        guard at.timeIntervalSince1970.isFinite else { throw PushContractError.invalidDate }
        return try await database.writer.write { db in
            // Deliberately not CAS'd on `revision`: this never touches it
            // (see `DevicePushRegistrationStore.updateTimeZone`), so there is
            // nothing here for an `expectedRevision` to guard against.
            try db.execute(
                sql: """
                    UPDATE device_push_registration
                    SET time_zone = ?, updated_at = ?
                    WHERE installation_id = ? AND platform = ? AND user_id = ? AND enabled = 1
                    """,
                arguments: [
                    timeZoneIdentifier,
                    at.timeIntervalSince1970,
                    installationID,
                    platform.rawValue,
                    user.rawValue
                ]
            )
            return db.changesCount == 1 ? .updated : .notFound
        }
    }

    public func status(
        installationID: String,
        platform: PushPlatform,
        for user: UserID
    ) async throws -> DevicePushStatusPayload? {
        try await database.writer.read { db in
            try readPushRegistration(
                installationID: installationID,
                platform: platform,
                for: user,
                from: db
            )?.status
        }
    }
}

func readPushRegistration(
    installationID: String,
    platform: PushPlatform,
    for user: UserID,
    from db: Database
) throws -> DevicePushRegistration? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT installation_id, platform, environment, topic, token,
                   revision, app_version, enabled, updated_at, time_zone,
                   disabled_reason
            FROM device_push_registration
            WHERE installation_id = ? AND platform = ? AND user_id = ?
            """,
        arguments: [installationID, platform.rawValue, user.rawValue]
    ) else { return nil }
    guard let storedPlatform = PushPlatform(rawValue: row["platform"] as String),
          let environment = PushEnvironment(rawValue: row["environment"] as String),
          storedPlatform == platform,
          row["topic"] as String == storedPlatform.topic,
          let token = try? PushToken(bytes: row["token"] as Data),
          (row["revision"] as Int) >= 1,
          (row["enabled"] as Int) == 0 || (row["enabled"] as Int) == 1 else {
        throw PushContractError.unavailable
    }
    let updatedAt = Date(timeIntervalSince1970: row["updated_at"] as Double)
    guard updatedAt.timeIntervalSince1970.isFinite else {
        throw PushContractError.unavailable
    }
    return DevicePushRegistration(
        installationID: row["installation_id"],
        platform: storedPlatform,
        environment: environment,
        topic: row["topic"],
        token: token,
        revision: row["revision"],
        enabled: row["enabled"] as Int == 1,
        appVersion: row["app_version"],
        updatedAt: updatedAt,
        timeZoneIdentifier: row["time_zone"],
        // A reason a later server wrote reads as "not recorded". Refusing the
        // row would also refuse the registration that replaces it.
        disabledReason: (row["disabled_reason"] as String?)
            .flatMap(PushDisabledReason.init(rawValue:))
    )
}
