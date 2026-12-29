import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

@Suite("Notification installation")
struct NotificationInstallationTests {
    @Test("Each device keeps one stable and independent installation identity")
    func stableDeviceSpecificIdentity() async throws {
        let storage = MemoryInstallationStorage()
        let phoneID = UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF")!
        let watchID = UUID(uuidString: "FEDCBA98-7654-3210-FEDC-BA9876543210")!
        let firstPhone = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: { phoneID }
        )
        let secondPhone = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: { UUID() }
        )
        let watch = NotificationInstallation(
            platform: .watchos,
            storage: storage,
            makeUUID: { watchID }
        )

        let first = try await firstPhone.snapshot()
        let reopened = try await secondPhone.snapshot()
        let independent = try await watch.snapshot()

        #expect(first.installationID == phoneID.uuidString.lowercased())
        #expect(reopened.installationID == first.installationID)
        #expect(independent.installationID == watchID.uuidString.lowercased())
        #expect(independent.installationID != first.installationID)
        #expect(Set(await storage.accounts()) == [
            "ironroad.notificationInstallation.ios.v1",
            "ironroad.notificationInstallation.watchos.v1"
        ])
    }

    @Test("A failed token upload remains pending after relaunch")
    func pendingTokenSurvivesRelaunch() async throws {
        let storage = MemoryInstallationStorage()
        let id = UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF")!
        let first = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: { id }
        )
        _ = try await first.setNotificationsDesired(true)
        let pending = try await first.recordAPNSToken(Data([0xab, 0xcd]))
        #expect(pending.pendingAction == .register(
            token: Data([0xab, 0xcd]),
            expectedRevision: nil
        ))

        let reopened = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: { UUID() }
        )
        #expect(try await reopened.snapshot().pendingAction == pending.pendingAction)

        let persisted = try #require(await storage.onlyValue())
        let object = try #require(
            JSONSerialization.jsonObject(with: persisted) as? [String: Any]
        )
        #expect(object["currentToken"] as? String == "q80=")
        #expect(object["token"] == nil)
    }

    @Test("Registration revisions drive rotation and conditional disable")
    func tokenRotationAndDisableStateMachine() async throws {
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: fixedUUID
        )
        let firstToken = Data([1, 2])
        let nextToken = Data([3, 4])

        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(firstToken)
        #expect(try await installation.markRegistered(token: firstToken, revision: 3)
            .pendingAction == .none)
        #expect(try await installation.recordAPNSToken(nextToken).pendingAction
            == .register(token: nextToken, expectedRevision: 3))
        #expect(try await installation.markRegistered(token: nextToken, revision: 4)
            .pendingAction == .none)
        #expect(try await installation.setNotificationsDesired(false).pendingAction
            == .disable(token: nextToken, expectedRevision: 4))
        #expect(try await installation.markDisabled(token: nextToken, expectedRevision: 4)
            .pendingAction == .none)
    }

    @Test("For a different player the device takes a new name, and registers the token it has")
    func renews() async throws {
        let storage = MemoryInstallationStorage()
        let token = Data([1, 2])
        let installation = NotificationInstallation(platform: .ios, storage: storage)
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(token)
        let before = try await installation.markRegistered(token: token, revision: 3)
        let after = try await installation.renew()
        #expect(after.installationID != before.installationID)
        #expect(after.registeredRevision == nil && after.lastReportedTimeZoneIdentifier == nil)
        #expect(after.pendingAction == .register(token: token, expectedRevision: nil))
        #expect(try await NotificationInstallation(platform: .ios, storage: storage).snapshot() == after)
    }

    @Test("markRegistered and markDisabled always reset the last-reported time zone")
    func registrationChangesResetLastReportedTimeZone() async throws {
        // A new server-side row (created by `markRegistered`) always starts
        // on the Europe/London default, and a disabled row is gone
        // server-side, regardless of what this client last told a previous
        // row. Both must forget `lastReportedTimeZoneIdentifier`, or
        // `reportTimeZoneIfNeeded` would wrongly skip reporting to a row
        // that has never actually heard the real zone.
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: fixedUUID
        )
        let token = Data([1, 2])
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(token)
        _ = try await installation.markRegistered(token: token, revision: 1)
        #expect(try await installation.recordReportedTimeZone("America/New_York")
            .lastReportedTimeZoneIdentifier == "America/New_York")

        // Re-registering the same token against a new revision (a 409
        // conflict resolved, a restore, a different server) forgets it.
        let reRegistered = try await installation.markRegistered(token: token, revision: 2)
        #expect(reRegistered.lastReportedTimeZoneIdentifier == nil)

        _ = try await installation.recordReportedTimeZone("Europe/Paris")
        #expect(try await installation.setNotificationsDesired(false).pendingAction
            == .disable(token: token, expectedRevision: 2))
        let disabled = try await installation.markDisabled(token: token, expectedRevision: 2)
        #expect(disabled.lastReportedTimeZoneIdentifier == nil)
    }

    @Test("A stale callback cannot clear a newer pending token")
    func staleUploadCannotClearRotatedToken() async throws {
        let installation = NotificationInstallation(
            platform: .ios,
            storage: MemoryInstallationStorage(),
            makeUUID: fixedUUID
        )
        let old = Data([1])
        let new = Data([2])
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(old)
        _ = try await installation.recordAPNSToken(new)

        let snapshot = try await installation.markRegistered(token: old, revision: 1)
        #expect(snapshot.currentToken == new)
        #expect(snapshot.pendingAction == .register(token: new, expectedRevision: nil))
    }

    @Test("A conflict revision is persisted for one explicit retry")
    func conflictRevisionBecomesRetryCAS() async throws {
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(
            platform: .watchos,
            storage: storage,
            makeUUID: fixedUUID
        )
        let token = Data([9, 8, 7])
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(token)
        let conflict = try await installation.adoptServerRevision(
            7,
            enabled: true,
            tokenForRetry: token
        )
        #expect(conflict.pendingAction == .register(token: token, expectedRevision: 7))

        let reopened = NotificationInstallation(platform: .watchos, storage: storage)
        #expect(try await reopened.snapshot().pendingAction == conflict.pendingAction)
    }

    @Test("A server answer that disagrees makes the current token pending again, at the server's revision", arguments: [
        (.enabled(revision: 4, environment: .production), nil),
        (.missing, .register(token: Data([1, 2]), expectedRevision: nil)),
        (.disabled(revision: 8, reason: .apnsInvalidToken), .register(token: Data([1, 2]), expectedRevision: 8)),
        (.enabled(revision: 9, environment: .production), .register(token: Data([1, 2]), expectedRevision: 9)),
        (.enabled(revision: 4, environment: .sandbox), .register(token: Data([1, 2]), expectedRevision: 4))
    ] as [(PushServerRegistration<NotificationPushEnvironment>, NotificationInstallationPendingAction?)])
    func reconcilesWithServerAnswer(
        server: PushServerRegistration<NotificationPushEnvironment>,
        pending: NotificationInstallationPendingAction?
    ) async throws {
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(platform: .ios, storage: storage, makeUUID: fixedUUID)
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(Data([1, 2]))
        let before = try await installation.markRegistered(token: Data([1, 2]), revision: 4)
        let writes = await storage.writeCount()

        #expect(try await installation.reconcile(with: server, environment: .production) == (pending != nil))

        // Persisted, so a crash before the upload still registers next time.
        let reopened = NotificationInstallation(platform: .ios, storage: storage)
        #expect(try await reopened.snapshot().pendingAction
            == pending ?? NotificationInstallationPendingAction.none)
        if pending == nil {
            #expect(try await installation.snapshot() == before)
            #expect(await storage.writeCount() == writes)
        }

        // Declining before the upload must still switch off what the server has on.
        let declined = try await reopened.setNotificationsDesired(false)
        if case .enabled(let revision, _) = server {
            #expect(declined.pendingAction == .disable(token: Data([1, 2]), expectedRevision: revision))
        } else {
            #expect(declined.pendingAction == .none)
        }
    }

    @Test("A token or permission change that arrives before the server's answer wins over it")
    func reconcileNeverOverridesNewerChanges() async throws {
        let installation = NotificationInstallation(
            platform: .ios, storage: MemoryInstallationStorage(), makeUUID: fixedUUID)
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(Data([1]))
        _ = try await installation.markRegistered(token: Data([1]), revision: 4)

        let rotated = try await installation.recordAPNSToken(Data([2]))
        #expect(try await installation.reconcile(with: .missing, environment: .production) == false)
        #expect(try await installation.snapshot() == rotated)

        _ = try await installation.markRegistered(token: Data([2]), revision: 5)
        let declined = try await installation.setNotificationsDesired(false)
        #expect(declined.pendingAction == .disable(token: Data([2]), expectedRevision: 5))
        #expect(try await installation.reconcile(
            with: .disabled(revision: 9, reason: .apnsInvalidToken), environment: .production) == false)
        #expect(try await installation.snapshot() == declined)
    }

    @Test("A revision the server does not hold is forgotten, whichever token it was registered with")
    func forgetsARevisionTheServerDoesNotHold() async throws {
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(platform: .ios, storage: storage, makeUUID: fixedUUID)
        _ = try await installation.setNotificationsDesired(true)
        _ = try await installation.recordAPNSToken(Data([1]))
        _ = try await installation.markRegistered(token: Data([1]), revision: 4)
        _ = try await installation.recordReportedTimeZone("Europe/London")
        let rotated = try await installation.recordAPNSToken(Data([2]))
        #expect(rotated.pendingAction == .register(token: Data([2]), expectedRevision: 4))

        // Only the revision that was refused.
        #expect(try await installation.forgetRevision(3) == rotated)
        #expect(try await installation.forgetRevision(nil) == rotated)
        // Switching off names a token too, and it must be the registered one.
        #expect(try await installation.markDisabled(token: Data([2]), expectedRevision: 4) == rotated)
        _ = try await installation.forgetRevision(4)

        // Persisted, so a crash before the next upload still registers as new.
        let reopened = NotificationInstallation(platform: .ios, storage: storage)
        let forgotten = try await reopened.snapshot()
        #expect(forgotten.pendingAction == .register(token: Data([2]), expectedRevision: nil))
        #expect(forgotten.lastReportedTimeZoneIdentifier == nil)
        // The server holds nothing, so there is nothing to switch off.
        #expect(try await reopened.setNotificationsDesired(false).pendingAction == .none)
    }

    @Test("A failed Keychain write does not publish half-applied state")
    func failedPersistenceIsAtomic() async throws {
        let storage = MemoryInstallationStorage()
        let installation = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: fixedUUID
        )
        let original = try await installation.snapshot()
        await storage.failNextWrite(status: errSecInteractionNotAllowed)

        do {
            _ = try await installation.setNotificationsDesired(true)
            Issue.record("Expected Keychain failure")
        } catch let error as NotificationInstallationError {
            #expect(error == .keychainUnavailable(status: errSecInteractionNotAllowed))
        }
        #expect(try await installation.snapshot() == original)
    }

    @Test("Corrupt persisted state fails closed instead of replacing identity")
    func corruptStateFailsClosed() async throws {
        let storage = MemoryInstallationStorage(initial: [
            "ironroad.notificationInstallation.ios.v1": Data("{}".utf8)
        ])
        let installation = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: fixedUUID
        )
        do {
            _ = try await installation.snapshot()
            Issue.record("Expected corrupt state")
        } catch let error as NotificationInstallationError {
            #expect(error == .corruptState)
        }
        #expect(await storage.writeCount() == 0)
    }

    @Test("Watch profile and transfer exclude app-write keys and tokens")
    func testWatchNotificationProfileExcludesAppWriteKeyAndTokens() throws {
        let profile = WatchNotificationConnectionProfile(
            serverURL: "https://example.test",
            readKey: "read-secret",
            notificationWriteKey: "notification-secret",
            connectivityGeneration: 4
        )
        let encoded = try JSONEncoder().encode(profile)
        let json = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(profile.schemaVersion == 3)
        #expect(Set(json.keys) == [
            "schemaVersion", "serverURL", "readKey", "notificationWriteKey",
            "connectivityGeneration", "connectionSource", "iPhoneConfiguration"
        ])
        #expect(json["appWriteKey"] == nil)
        #expect(json["token"] == nil)

        let context = ConnectionSettings.watchApplicationContext(
            serverURL: "https://example.test",
            readKey: "read-secret",
            notificationWriteKey: "notification-secret",
            connectivityGeneration: 4,
            recoveryEnergySnapshot: .initial()
        )
        #expect(context["readKey"] as? String == "read-secret")
        #expect(context["notificationWriteKey"] as? String == "notification-secret")
        #expect(context["appWriteKey"] == nil)
        #expect(context["token"] == nil)
        #expect(!context.keys.contains { $0.localizedCaseInsensitiveContains("token") })
    }

    @Test("Watch profiles persist ownership separately from companion freshness")
    func watchProfilePersistsConnectionOwnership() throws {
        let profile = WatchNotificationConnectionProfile(
            serverURL: "https://example.test", readKey: "read-only-fixture",
            notificationWriteKey: "notification-only-fixture", connectivityGeneration: 4
        )
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
        #expect(json["schemaVersion"] as? Int == 3)
        #expect(json["connectionSource"] as? String == "iPhone")
        let companion = json["iPhoneConfiguration"] as? [String: Any]
        #expect(companion?["connectivityGeneration"] as? Int == 4)
    }

    @Test("Keychain failures remain specific without containing secrets")
    func statusSpecificErrorsAreRedacted() {
        let locked = NotificationInstallationError.keychainUnavailable(
            status: errSecInteractionNotAllowed
        )
        let entitlement = NotificationInstallationError.keychainUnavailable(
            status: errSecMissingEntitlement
        )
        #expect(locked.localizedDescription.contains("unlocked"))
        #expect(entitlement.localizedDescription.contains("does not have access"))
        #expect(!locked.localizedDescription.contains("read-secret"))
    }

    private var fixedUUID: @Sendable () -> UUID {
        { UUID(uuidString: "01234567-89AB-CDEF-0123-456789ABCDEF")! }
    }
}

private actor MemoryInstallationStorage: NotificationInstallationStorage {
    private var values: [String: Data]
    private var nextFailure: OSStatus?
    private var writes = 0

    init(initial: [String: Data] = [:]) {
        values = initial
    }

    func load(account: String) -> Data? { values[account] }

    func store(_ data: Data, account: String) throws {
        if let status = nextFailure {
            nextFailure = nil
            throw NotificationInstallationError.keychainUnavailable(status: status)
        }
        values[account] = data
        writes += 1
    }

    func failNextWrite(status: OSStatus) {
        nextFailure = status
    }

    func accounts() -> [String] { Array(values.keys) }

    func onlyValue() -> Data? {
        guard values.count == 1 else { return nil }
        return values.values.first
    }

    func writeCount() -> Int { writes }
}
