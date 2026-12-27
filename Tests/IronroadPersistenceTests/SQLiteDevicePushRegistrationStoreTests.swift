import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite device push registration store")
struct SQLiteDevicePushRegistrationStoreTests {
    private let firstID = "11111111-1111-1111-1111-111111111111"
    private let secondID = "22222222-2222-2222-2222-222222222222"

    @Test("Registration uses derived topics, revision CAS, redaction, and reopen")
    func revisionedRegistrationAndRedaction() async throws {
        let path = NSTemporaryDirectory() + "push-registration-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let firstToken = try PushToken(hexadecimal: "0123456789abcdef")
        let secondToken = try PushToken(hexadecimal: "fedcba9876543210")

        guard case .updated(let created) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: firstToken,
            expectedRevision: nil,
            appVersion: "1.0.0",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else {
            Issue.record("Registration was not created")
            return
        }
        #expect(created.topic == "uk.co.ollie.ironroad")
        #expect(created.revision == 1)
        #expect(created.enabled)
        #expect(!created.description.contains(firstToken.hexadecimal))
        #expect(!String(describing: created.redacted).contains(firstToken.hexadecimal))

        guard case .conflict(let createConflict) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: firstToken,
            expectedRevision: nil,
            appVersion: "1.0.0",
            at: Date(timeIntervalSince1970: 101),
            for: .owner
        ) else {
            Issue.record("Repeated create-only registration did not conflict")
            return
        }
        #expect(createConflict.revision == 1)

        guard case .updated(let rotated) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .production,
            token: secondToken,
            expectedRevision: 1,
            appVersion: "1.1.0",
            at: Date(timeIntervalSince1970: 102),
            for: .owner
        ) else {
            Issue.record("Token rotation was not applied")
            return
        }
        #expect(rotated.revision == 2)
        #expect(rotated.environment == .production)
        #expect(rotated.token == secondToken)

        guard case .conflict(let stale) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: firstToken,
            expectedRevision: 1,
            appVersion: "old",
            at: Date(timeIntervalSince1970: 103),
            for: .owner
        ) else {
            Issue.record("Stale rotation did not conflict")
            return
        }
        #expect(stale.revision == 2)

        let reopened = try IronroadDatabase(path: path)
        let stored = try await reopened.writer.read { db in
            try readPushRegistration(
                installationID: firstID,
                platform: .ios,
                for: .owner,
                from: db
            )
        }
        #expect(stored == rotated)
    }

    @Test("An active token reassignment disables and revisions its old owner")
    func uniqueTokenReassignment() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let token = try PushToken(hexadecimal: "aabbccdd")
        _ = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        )
        guard case .updated(let replacement) = try await store.register(
            installationID: secondID,
            platform: .ios,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 101),
            for: .owner
        ) else {
            Issue.record("Replacement owner was not registered")
            return
        }
        let old = try await database.writer.read { db in
            try readPushRegistration(
                installationID: firstID,
                platform: .ios,
                for: .owner,
                from: db
            )
        }
        #expect(old?.enabled == false)
        #expect(old?.revision == 2)
        #expect(replacement.enabled)
        #expect(replacement.revision == 1)
    }

    /// One app on one device has one token, whoever is signed in on it.
    @Test("The newest registration of a token wins, even over another player's")
    func tokenPassesToAnotherPlayer() async throws {
        let friend = try UserID("friend")
        let token = try PushToken(hexadecimal: "aabbccdd")
        let database = try IronroadDatabase.inMemory()
        for store in [SQLiteDevicePushRegistrationStore(database: database), InMemoryDevicePushRegistrationStore()]
            as [any DevicePushRegistrationStore] {
            func register(_ id: String, for user: UserID) async throws {
                _ = try await store.register(installationID: id, platform: .ios, environment: .production, token: token,
                    expectedRevision: nil, appVersion: "1", at: Date(timeIntervalSince1970: 100), for: user)
            }
            try await register(firstID, for: .owner)
            try await register(secondID, for: friend)
            #expect(try await store.status(installationID: firstID, platform: .ios, for: .owner) == DevicePushStatusPayload(
                enabled: false, revision: 2, environment: .production, disabledReason: .tokenReassigned))
            #expect(try await store.status(installationID: secondID, platform: .ios, for: friend)?.enabled == true)
        }
    }

    /// The installation id outlives a change of player, and a level-up alert
    /// once tied the row to the first of them for good.
    @Test("A phone that changes hands stops getting the first player's notices and starts getting the next one's")
    func phoneChangesHands() async throws {
        try await AccountDataFixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await AccountDataFixture.copy(in: folder))
            let store = SQLiteDevicePushRegistrationStore(database: database)
            let friend = try UserID("friend"), at = AccountDataFixture.at
            func phones(of user: UserID) async throws -> [(id: String, revision: Int)] {
                try await database.writer.read { db in
                    try Row.fetchAll(db, sql: """
                        SELECT installation_id, revision FROM device_push_registration WHERE user_id = ? AND platform = 'ios'
                        """, arguments: [user.rawValue]).map { ($0["installation_id"], $0["revision"]) }
                }
            }
            let phone = try #require(try await phones(of: .owner).first)
            let before = try AccountDataFixture.rows(of: .owner, in: database)
            #expect(before["level_up_push_delivery"]?.contains { $0.contains(phone.id) } == true, "the fixture had no level-up alert")

            guard case .updated(let taken) = try await store.register(installationID: phone.id, platform: .ios,
                environment: .sandbox, token: PushToken(hexadecimal: "0a0b"), expectedRevision: nil, appVersion: "1",
                at: at, for: friend) else { Issue.record("the next player could not register"); return }
            #expect(taken.enabled && taken.revision == phone.revision + 1)
            #expect(try await store.status(installationID: phone.id, platform: .ios, for: .owner) == nil)

            // Nothing else of the first player's has gone.
            let after = try AccountDataFixture.rows(of: .owner, in: database)
            #expect(AccountDataFixture.differences(before, after) == ["device_push_registration", "level_up_push_delivery"])
            #expect(after["level_up_push_delivery"]?.contains { $0.contains(phone.id) } == false)
            #expect(try await database.writer.read { try Row.fetchAll($0, sql: "PRAGMA foreign_key_check").isEmpty })

            // And back again, to the first player, on a revision never used before.
            guard case .updated(let returned) = try await store.register(installationID: phone.id, platform: .ios,
                environment: .sandbox, token: PushToken(hexadecimal: "0a0b"), expectedRevision: nil, appVersion: "1",
                at: at, for: .owner) else { Issue.record("the first player could not come back"); return }
            #expect(returned.revision == phone.revision + 2)
        }
    }

    @Test("Disable requires the exact token and revision and supports reinstall")
    func disableAndReinstall() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let token = try PushToken(hexadecimal: "0102")
        let wrong = try PushToken(hexadecimal: "0304")
        guard case .updated(let watch) = try await store.register(
            installationID: firstID,
            platform: .watchos,
            environment: .sandbox,
            token: token,
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else {
            Issue.record("Watch registration failed")
            return
        }
        #expect(watch.topic == "uk.co.ollie.ironroad.watch")

        guard case .conflict(let current) = try await store.disable(
            installationID: firstID,
            platform: .watchos,
            token: wrong,
            expectedRevision: 1,
            at: Date(timeIntervalSince1970: 101),
            for: .owner
        ) else {
            Issue.record("Wrong token did not conflict")
            return
        }
        #expect(current.enabled)
        #expect(try await store.disable(
            installationID: firstID,
            platform: .watchos,
            token: token,
            expectedRevision: 1,
            at: Date(timeIntervalSince1970: 102),
            for: .owner
        ) == .disabled)

        let disabled = try await database.writer.read { db in
            try readPushRegistration(
                installationID: firstID,
                platform: .watchos,
                for: .owner,
                from: db
            )
        }
        #expect(disabled?.revision == 2)
        #expect(disabled?.enabled == false)
        guard case .updated(let reinstalled) = try await store.register(
            installationID: firstID,
            platform: .watchos,
            environment: .production,
            token: wrong,
            expectedRevision: 2,
            appVersion: "2",
            at: Date(timeIntervalSince1970: 103),
            for: .owner
        ) else {
            Issue.record("Reinstall did not re-enable registration")
            return
        }
        #expect(reinstalled.revision == 3)
        #expect(reinstalled.enabled)
    }

    @Test("A disabled row answers the zone probe 404, then re-registers with the same token and delivers again")
    func disabledRowIsRevivedByReRegistration() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let token = try PushToken(hexadecimal: "0a0b0c0d")
        guard case .updated = try await store.register(
            installationID: firstID, platform: .ios, environment: .production,
            token: token, expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 100), for: .owner
        ) else { Issue.record("not created"); return }
        // The state Apple's invalid-token answer leaves behind.
        #expect(try await store.disable(
            installationID: firstID, platform: .ios, token: token,
            expectedRevision: 1, at: Date(timeIntervalSince1970: 101), for: .owner
        ) == .disabled)
        #expect(try await store.updateTimeZone(
            installationID: firstID, platform: .ios, timeZoneIdentifier: "Europe/London",
            at: Date(timeIntervalSince1970: 102), for: .owner
        ) == .notFound)

        // The phone forgets its revision and registers create-only: the
        // server must hand back the current revision rather than refuse.
        guard case .conflict(let current) = try await store.register(
            installationID: firstID, platform: .ios, environment: .production,
            token: token, expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 103), for: .owner
        ) else { Issue.record("expected conflict"); return }
        #expect(!current.enabled)

        guard case .updated(let revived) = try await store.register(
            installationID: firstID, platform: .ios, environment: .production,
            token: token, expectedRevision: current.revision, appVersion: "1",
            at: Date(timeIntervalSince1970: 104), for: .owner
        ) else { Issue.record("not revived"); return }
        #expect(revived.enabled)
        #expect(try await store.updateTimeZone(
            installationID: firstID, platform: .ios, timeZoneIdentifier: "Europe/London",
            at: Date(timeIntervalSince1970: 105), for: .owner
        ) == .updated)
    }

    @Test("Each switch-off records its own reason, and registering again clears it")
    func disabledReasonIsRecordedAndCleared() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let shared = try PushToken(hexadecimal: "a1b2")
        let own = try PushToken(hexadecimal: "c3d4")
        func register(_ id: String, _ token: PushToken, revision: Int?) async throws -> DevicePushRegistration? {
            guard case .updated(let stored) = try await store.register(
                installationID: id, platform: .ios, environment: .production,
                token: token, expectedRevision: revision, appVersion: "1",
                at: Date(timeIntervalSince1970: 100), for: .owner
            ) else { return nil }
            return stored
        }

        #expect(try await register(firstID, shared, revision: nil)?.enabled == true)
        #expect(try await storedReason(firstID, in: database) == nil)

        // Apple hands the same token to a second installation.
        #expect(try await register(secondID, shared, revision: nil)?.enabled == true)
        #expect(try await storedReason(firstID, in: database) == "token_reassigned")
        #expect(try await storedReason(secondID, in: database) == nil)

        // The first installation comes back under a token of its own.
        let returned = try await register(firstID, own, revision: 2)
        #expect(returned?.enabled == true && returned?.disabledReason == nil)
        #expect(try await storedReason(firstID, in: database) == nil)

        // The app asks for this device to be switched off, then on again.
        #expect(try await store.disable(
            installationID: firstID, platform: .ios, token: own,
            expectedRevision: 3, at: Date(timeIntervalSince1970: 101), for: .owner
        ) == .disabled)
        #expect(try await storedReason(firstID, in: database) == "app_request")
        #expect(try await register(firstID, own, revision: 4)?.revision == 5)
        #expect(try await storedReason(firstID, in: database) == nil)
    }

    @Test("A device reads back what is held for it, and nothing about anyone else's")
    func statusIsScopedAndReadOnly() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let token = try PushToken(hexadecimal: "0a0b0c0d")
        #expect(try await store.status(installationID: firstID, platform: .ios, for: .owner) == nil)
        guard case .updated = try await store.register(
            installationID: firstID, platform: .ios, environment: .production,
            token: token, expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 100), for: .owner
        ) else { Issue.record("not created"); return }

        // Twice: reading must not move the revision it reports.
        for _ in 0..<2 {
            #expect(try await store.status(installationID: firstID, platform: .ios, for: .owner)
                == DevicePushStatusPayload(
                    enabled: true, revision: 1, environment: .production, disabledReason: nil))
        }
        #expect(try await store.status(installationID: firstID, platform: .watchos, for: .owner) == nil)
        #expect(try await store.status(installationID: secondID, platform: .ios, for: .owner) == nil)
        #expect(try await store.status(installationID: firstID, platform: .ios, for: UserID("second")) == nil)

        #expect(try await store.disable(
            installationID: firstID, platform: .ios, token: token,
            expectedRevision: 1, at: Date(timeIntervalSince1970: 101), for: .owner
        ) == .disabled)
        #expect(try await store.status(installationID: firstID, platform: .ios, for: .owner)
            == DevicePushStatusPayload(
                enabled: false, revision: 2, environment: .production, disabledReason: .appRequest))
    }

    /// A row switched off before v80 holds NULL, and a rolled-back server can
    /// meet a reason written by a later one. Neither may stop the device from
    /// reading its status or, above all, from registering again.
    @Test("A switched-off row with no reason, or one this server does not know, still reads and registers",
          arguments: [nil, "written_by_a_later_server"] as [String?])
    func unreadableReasonIsNotAnError(stored: String?) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        let token = try PushToken(hexadecimal: "0a0b0c0d")
        guard case .updated = try await store.register(
            installationID: firstID, platform: .ios, environment: .sandbox,
            token: token, expectedRevision: nil, appVersion: "1",
            at: Date(timeIntervalSince1970: 100), for: .owner
        ) else { Issue.record("not created"); return }
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE device_push_registration SET enabled = 0, revision = 2, disabled_reason = ?
                """, arguments: [stored])
        }
        #expect(try await store.status(installationID: firstID, platform: .ios, for: .owner)
            == DevicePushStatusPayload(
                enabled: false, revision: 2, environment: .sandbox, disabledReason: nil))
        guard case .updated(let revived) = try await store.register(
            installationID: firstID, platform: .ios, environment: .sandbox,
            token: token, expectedRevision: 2, appVersion: "1",
            at: Date(timeIntervalSince1970: 101), for: .owner
        ) else { Issue.record("not revived"); return }
        #expect(revived.enabled && revived.revision == 3)
        #expect(try await storedReason(firstID, in: database) == nil)
    }

    private func storedReason(_ installationID: String, in database: IronroadDatabase) async throws -> String? {
        try await database.writer.read { db in
            try String.fetchOne(db, sql: """
                SELECT disabled_reason FROM device_push_registration
                WHERE user_id = 'owner' AND installation_id = ? AND platform = 'ios'
                """, arguments: [installationID])
        }
    }

    @Test("Token and registration input validation is closed")
    func validation() async throws {
        #expect(throws: PushContractError.invalidToken) {
            try PushToken(hexadecimal: "ABCDEF")
        }
        #expect(throws: PushContractError.invalidToken) {
            try PushToken(hexadecimal: "abc")
        }
        let store = SQLiteDevicePushRegistrationStore(
            database: try IronroadDatabase.inMemory()
        )
        await #expect(throws: PushContractError.invalidInstallationID) {
            try await store.register(
                installationID: "not-a-uuid",
                platform: .ios,
                environment: .sandbox,
                token: try PushToken(hexadecimal: "0102"),
                expectedRevision: nil,
                appVersion: "1",
                at: Date(timeIntervalSince1970: 100),
                for: .owner
            )
        }
        await #expect(throws: PushContractError.notFound) {
            try await store.register(
                installationID: firstID,
                platform: .ios,
                environment: .sandbox,
                token: try PushToken(hexadecimal: "0102"),
                expectedRevision: 1,
                appVersion: "1",
                at: Date(timeIntervalSince1970: 100),
                for: .owner
            )
        }
    }

    @Test("A fresh registration falls back to Europe/London until the phone reports a real zone")
    func timeZoneFallback() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        guard case .updated(let created) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "0102"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else {
            Issue.record("Registration was not created")
            return
        }
        #expect(created.timeZoneIdentifier == "Europe/London")
    }

    @Test("updateTimeZone sets the zone in place without touching revision, and never for a stranger's device")
    func updateTimeZoneInPlace() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteDevicePushRegistrationStore(database: database)
        guard case .updated(let created) = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "0102"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else {
            Issue.record("Registration was not created")
            return
        }
        #expect(try await store.updateTimeZone(
            installationID: firstID,
            platform: .ios,
            timeZoneIdentifier: "America/New_York",
            at: Date(timeIntervalSince1970: 200),
            for: .owner
        ) == .updated)

        let stored = try await database.writer.read { db in
            try readPushRegistration(installationID: firstID, platform: .ios, for: .owner, from: db)
        }
        #expect(stored?.timeZoneIdentifier == "America/New_York")
        // Nothing else moved: same revision, same token, same enablement.
        #expect(stored?.revision == created.revision)
        #expect(stored?.token == created.token)
        #expect(stored?.enabled == true)

        // A device that was never registered, or belongs to someone else,
        // reports .notFound rather than creating or reaching across users.
        #expect(try await store.updateTimeZone(
            installationID: secondID,
            platform: .ios,
            timeZoneIdentifier: "America/New_York",
            at: Date(timeIntervalSince1970: 201),
            for: .owner
        ) == .notFound)

        _ = try await store.register(
            installationID: secondID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "0304"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 202),
            for: try UserID("second")
        )
        #expect(try await store.updateTimeZone(
            installationID: secondID,
            platform: .ios,
            timeZoneIdentifier: "America/New_York",
            at: Date(timeIntervalSince1970: 203),
            for: .owner
        ) == .notFound)
    }

    @Test("An unresolvable or oversized time zone identifier is rejected")
    func invalidTimeZone() async throws {
        let store = SQLiteDevicePushRegistrationStore(database: try IronroadDatabase.inMemory())
        _ = try await store.register(
            installationID: firstID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "0102"),
            expectedRevision: nil,
            appVersion: "1",
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        )
        for identifier in ["", "Not/A/Zone", String(repeating: "A", count: 65)] {
            await #expect(throws: PushContractError.invalidTimeZone) {
                try await store.updateTimeZone(
                    installationID: firstID,
                    platform: .ios,
                    timeZoneIdentifier: identifier,
                    at: Date(timeIntervalSince1970: 200),
                    for: .owner
                )
            }
        }
    }
}
