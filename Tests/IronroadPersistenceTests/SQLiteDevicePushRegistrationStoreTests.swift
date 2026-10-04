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
