import Foundation
import GRDB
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
        at: Date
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
            // installation identity. Disable the prior owner first so the
            // partial unique index and old delivery revisions remain safe.
            try db.execute(
                sql: """
                    UPDATE device_push_registration
                    SET enabled = 0, revision = revision + 1, updated_at = ?
                    WHERE environment = ? AND topic = ? AND token = ?
                      AND enabled = 1
                      AND NOT (installation_id = ? AND platform = ?)
                    """,
                arguments: [
                    at.timeIntervalSince1970,
                    environment.rawValue,
                    platform.topic,
                    token.bytes,
                    installationID,
                    platform.rawValue
                ]
            )

            let nextRevision = (current?.revision ?? 0) + 1
            try db.execute(
                sql: """
                    INSERT INTO device_push_registration (
                        installation_id, platform, environment, topic, token,
                        revision, app_version, enabled, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?)
                    ON CONFLICT(installation_id, platform) DO UPDATE SET
                        environment = excluded.environment,
                        topic = excluded.topic,
                        token = excluded.token,
                        revision = excluded.revision,
                        app_version = excluded.app_version,
                        enabled = 1,
                        updated_at = excluded.updated_at
                    """,
                arguments: [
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
        at: Date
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
                from: db
            ) else { return .notFound }
            guard current.revision == expectedRevision,
                  current.token == token else {
                return .conflict(current: current)
            }
            try db.execute(
                sql: """
                    UPDATE device_push_registration
                    SET enabled = 0, revision = revision + 1, updated_at = ?
                    WHERE installation_id = ? AND platform = ?
                      AND revision = ? AND token = ?
                    """,
                arguments: [
                    at.timeIntervalSince1970,
                    installationID,
                    platform.rawValue,
                    expectedRevision,
                    token.bytes
                ]
            )
            guard db.changesCount == 1 else {
                guard let latest = try readPushRegistration(
                    installationID: installationID,
                    platform: platform,
                    from: db
                ) else { return .notFound }
                return .conflict(current: latest)
            }
            return .disabled
        }
    }
}

func readPushRegistration(
    installationID: String,
    platform: PushPlatform,
    from db: Database
) throws -> DevicePushRegistration? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT installation_id, platform, environment, topic, token,
                   revision, app_version, enabled, updated_at
            FROM device_push_registration
            WHERE installation_id = ? AND platform = ?
            """,
        arguments: [installationID, platform.rawValue]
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
        updatedAt: updatedAt
    )
}
