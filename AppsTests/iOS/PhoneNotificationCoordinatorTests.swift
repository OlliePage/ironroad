import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone notification coordinator")
struct PhoneNotificationCoordinatorTests {
    @Test("Settings offers manual registration repair only for settled or retryable allowed alerts")
    func settingsRegistrationRetryAvailability() {
        let registrations: [(PhoneNotificationRegistrationState, Bool)] = [
            (.idle, false), (.awaitingAppleToken, false), (.syncing, false),
            (.registered, true), (.disabled, false), (.unavailableBuild, false),
            (.retryRequired, true)
        ]
        let permissions: [(PhoneNotificationAuthorizationState, Bool)] = [
            (.notDetermined, false), (.denied, false), (.authorized, true),
            (.provisional, true), (.ephemeral, true)
        ]
        for (registration, eligible) in registrations {
            for (authorization, allowed) in permissions {
                #expect(registration.offersRetry(authorization: authorization) == (eligible && allowed))
            }
        }
    }

    @Test("The signed phone host bundle exposes its configured APNs environment")
    func signedHostBundleExposesPushEnvironment() {
        #if DEBUG
        let apsEnvironment = "development"
        let expectedEnvironment: NotificationPushEnvironment = .sandbox
        #else
        let apsEnvironment = "production"
        let expectedEnvironment: NotificationPushEnvironment = .production
        #endif

        // Read the built host, not a fixture or injected environment provider.
        // This catches a signed app whose generated Info.plist omitted the key.
        #expect(Bundle.main.bundleIdentifier == "uk.co.ollie.ironroad")
        #expect(Bundle.main.object(forInfoDictionaryKey: "IronroadAPSEnvironment") as? String
            == apsEnvironment)
        #expect(PhonePushBuildEnvironment.current() == expectedEnvironment)
        // D4 follow-up (review, 25 Sep should-fix): the silent quiet-hours
        // wake-up only reaches `application(_:didReceiveRemoteNotification:)`
        // while backgrounded if the built app actually declares this
        // background mode — project.yml and Info.plist can drift from each
        // other, so this reads the built host, not either source file.
        let backgroundModes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(backgroundModes?.contains("remote-notification") == true)
    }

    @Test("Saved connection changes synchronously invalidate old outcome presentation")
    func savedConnectionResetsInboxSynchronously() throws {
        let suiteName = "ironroad.w2.connection-test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ironroad",
            kSecAttrAccount as String: "ironroad.phoneConnectionProfile.v3"
        ]
        var previousItem: CFTypeRef?
        var readQuery = profileQuery
        readQuery[kSecReturnData as String] = true
        readQuery[kSecReturnAttributes as String] = true
        let readStatus = SecItemCopyMatching(readQuery as CFDictionary, &previousItem)
        try #require(readStatus == errSecSuccess || readStatus == errSecItemNotFound)
        let previous = previousItem as? [String: Any]
        defer {
            // save() always writes this one Keychain account. Restore precisely
            // what it can change; never delete other profiles or log their data.
            if let previous {
                let attributes = previous.filter {
                    $0.key == kSecValueData as String || $0.key == kSecAttrAccessible as String
                }
                #expect(SecItemUpdate(profileQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess)
            } else {
                let status = SecItemDelete(profileQuery as CFDictionary)
                #expect(status == errSecSuccess || status == errSecItemNotFound)
            }
            var restoredItem: CFTypeRef?
            let status = SecItemCopyMatching(readQuery as CFDictionary, &restoredItem)
            let restored = restoredItem as? [String: Any]
            let restoredPrecisely = previous == nil ? status == errSecItemNotFound
                : status == errSecSuccess
                    && (restored?[kSecValueData as String] as? Data) == (previous?[kSecValueData as String] as? Data)
                    && (restored?[kSecAttrAccessible as String] as? String) == (previous?[kSecAttrAccessible as String] as? String)
            #expect(restoredPrecisely, "The exact pre-test connection profile must be restored.")
        }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        let center = PhoneNotificationCenterFake(state: .denied)
        let coordinator = makeCoordinator(center: center, application: PhoneRemoteApplicationFake())
        coordinator.configure(settings: settings)
        coordinator.configure(settings: settings)
        let outcome = try phoneOutcomeFixture()
        coordinator.inbox.presentedDetail = .canonical(outcome)
        #expect(coordinator.inbox.presentedDetail != nil)
        #expect(settings.save(
            serverURLString: "https://w2-scope.example.test",
            readKey: "w2-read-fixture", appWriteKey: "", notificationWriteKey: "",
            accountTag: nil, appleUserID: nil
        ))
        #expect(coordinator.inbox.presentedDetail == nil)
        #expect(coordinator.inbox.outcomes.isEmpty)
    }

    @Test("Denied notification permission never gates canonical list discovery or receipts")
    func deniedPermissionStillDiscoversOutcomes() async throws {
        let outcome = try phoneOutcomeFixture()
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1))
        let coordinator = makeCoordinator(center: PhoneNotificationCenterFake(state: .denied),
                                          application: PhoneRemoteApplicationFake())
        coordinator.configure(clientProvider: { api })
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.inbox.refresh(evaluateLaunchRule: true)
        #expect(coordinator.inbox.presentedDetail == .canonical(outcome))
        await coordinator.inbox.renderCanonicalForTest(outcome)
        #expect(await api.markedEventIDs() == [outcome.id])
    }

    @Test("Stored category routing identities remain compatible")
    func phaseOneCategories() {
        #expect(PhoneNotificationCategories.phaseOne.map(\.identifier) == [
            .workoutSummary, .levelUp, .rewardReady, .equipmentFound, .decayWarning, .correction
        ])
        #expect(PhoneNotificationCategories.phaseOne.map(\.actionIdentifier) == [
            .viewWorkout, .viewLevels, .openLoot, .viewEquipment, .viewSkill, .viewLevels
        ])
        #expect(PhoneNotificationCategories.phaseOne.allSatisfy {
            !$0.actionTitle.isEmpty
        })
    }

    @Test("System level-up notifications use only default opening and native dismissal")
    func levelUpCategoryHasNoCustomAction() throws {
        let categories = SystemPhoneNotificationCenter.categories()
        let levelUp = try #require(categories.first { $0.identifier == WorkoutOutcomeCategoryIdentifier.levelUp.rawValue })
        #expect(levelUp.actions.isEmpty)
        #expect(categories.filter { $0.identifier != levelUp.identifier }.allSatisfy { $0.actions.count == 1 })
    }

    @Test("Launch registers categories but never prompts in every permission state")
    func launchNeverPrompts() async throws {
        let states: [PhoneNotificationAuthorizationState] = [
            .notDetermined, .denied, .authorized, .provisional, .ephemeral
        ]
        for state in states {
            let api = PhoneOutcomeAPIFake(
                unseen: try phoneOutcomeList([], unseenCount: 0)
            )
            let center = PhoneNotificationCenterFake(state: state)
            let application = PhoneRemoteApplicationFake()
            let coordinator = makeCoordinator(
                center: center,
                application: application
            )
            coordinator.configure(clientProvider: { api }, retryImmediately: false)

            coordinator.prepareForLaunch()
            await coordinator.refreshAuthorizationAndRegistration()

            #expect(center.categoryRegistrationCount == 1)
            #expect(center.permissionRequestCount == 0)
            #expect(application.registrationCount == (state.permitsDelivery ? 1 : 0))
            #expect(coordinator.authorizationState == state)
        }
    }

    @Test("Only the explanatory user action requests Apple permission")
    func userInitiatedPromptOnly() async throws {
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0)
        )
        let center = PhoneNotificationCenterFake(
            state: .notDetermined,
            stateAfterRequest: .authorized
        )
        let application = PhoneRemoteApplicationFake()
        let coordinator = makeCoordinator(
            center: center,
            application: application
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(center.permissionRequestCount == 0)
        #expect(application.registrationCount == 0)

        await coordinator.requestPermissionFromUser()
        #expect(center.permissionRequestCount == 1)
        #expect(coordinator.authorizationState == .authorized)
        #expect(application.registrationCount == 1)
        #expect(coordinator.registrationState == .awaitingAppleToken)

        await coordinator.requestPermissionFromUser()
        #expect(center.permissionRequestCount == 1)
    }

    @Test("Failed registration retries and token rotation uses the saved CAS revision")
    func registrationRetryAndRotation() async throws {
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0)
        )
        await api.setRegisterFailures(1)
        let center = PhoneNotificationCenterFake(state: .authorized)
        let application = PhoneRemoteApplicationFake()
        let coordinator = makeCoordinator(
            center: center,
            application: application
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()

        let firstToken = Data([0x01, 0x02])
        await coordinator.didRegisterForRemoteNotifications(deviceToken: firstToken)
        #expect(coordinator.registrationState == .retryRequired)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [nil])

        await coordinator.retryRegistration()
        #expect(coordinator.registrationState == .registered)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [nil, nil])

        let rotatedToken = Data([0x03, 0x04])
        await coordinator.didRegisterForRemoteNotifications(deviceToken: rotatedToken)
        #expect(coordinator.registrationState == .registered)
        let calls = await api.registrationCalls()
        #expect(calls.map(\.token) == [firstToken, firstToken, rotatedToken])
        #expect(calls.map(\.expectedRevision) == [nil, nil, 1])
        #expect(calls.allSatisfy { $0.environment == .sandbox })
    }

    @Test("Permission denial conditionally disables an existing server registration")
    func deniedPermissionProgression() async throws {
        let unseen = try phoneOutcomeFixture(id: phoneEventID(91))
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([unseen], unseenCount: 1)
        )
        let center = PhoneNotificationCenterFake(state: .authorized)
        let application = PhoneRemoteApplicationFake()
        let coordinator = makeCoordinator(
            center: center,
            application: application
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        let token = Data([0xaa, 0xbb])
        await coordinator.didRegisterForRemoteNotifications(deviceToken: token)
        #expect(coordinator.registrationState == .registered)

        center.state = .denied
        await coordinator.refreshAuthorizationAndRegistration()

        #expect(coordinator.authorizationState == .denied)
        #expect(coordinator.registrationState == .disabled)
        #expect(await api.disableCalls() == [
            .init(token: token, expectedRevision: 1)
        ])
        #expect(center.permissionRequestCount == 0)

        await coordinator.inbox.refresh()
        #expect(coordinator.inbox.unseenCount == 1)
        #expect(coordinator.inbox.outcomes.map(\.id) == [unseen.id])
    }

    @Test("Unsigned builds retain the token locally without uploading it")
    func unsignedBuildDoesNotUpload() async throws {
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0)
        )
        let center = PhoneNotificationCenterFake(state: .authorized)
        let coordinator = PhoneNotificationCoordinator(
            center: center,
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios,
                storage: CoordinatorMemoryInstallationStorage(),
                makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { nil },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([1]))

        #expect(coordinator.registrationState == .unavailableBuild)
        #expect(await api.registrationCalls().isEmpty)
    }

    @Test("An already-registered device reports its time zone on refresh, with no fresh `.register` involved")
    func alreadyRegisteredDeviceReportsTimeZone() async throws {
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)
        let before = try await setup.snapshot()
        #expect(before.pendingAction == .none)
        #expect(before.lastReportedTimeZoneIdentifier == nil)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        // A launch or foreground with nothing pending — no token rotation,
        // no permission change — is the common case a device sits in for
        // the rest of its life once registered.
        await coordinator.refreshAuthorizationAndRegistration()

        #expect(coordinator.registrationState == .registered)
        let calls = await api.timeZoneCalls()
        #expect(calls.map(\.installationID) == [before.installationID])
        #expect(calls.map(\.platform) == [.ios])
        #expect(calls.map(\.timeZone) == [TimeZone.current.identifier])

        // Already reported: a second refresh with nothing changed does not
        // repeat the network call every time the app opens.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().count == 1)
    }

    @Test("A failed time zone report is retried on the next refresh, never silently dropped")
    func timeZoneReportRetriesAfterFailure() async throws {
        // Already registered, exactly like `alreadyRegisteredDeviceReportsTimeZone`:
        // this isolates the report's own retry behaviour from a `.register`
        // pass, which would add a report attempt of its own and make the
        // call count ambiguous.
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await api.setTimeZoneFailures(1)
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        // First refresh: the report attempt fails and must not be recorded
        // as reported.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.registrationState == .registered)
        #expect(await api.timeZoneCalls().count == 1)
        let reread = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        #expect(try await reread.snapshot().lastReportedTimeZoneIdentifier == nil)

        // Nothing else changed, but the failure was never recorded as
        // reported, so the next refresh (the next foreground, in the real
        // app) retries it instead of assuming it already went through.
        await coordinator.refreshAuthorizationAndRegistration()
        let calls = await api.timeZoneCalls()
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { $0.timeZone == TimeZone.current.identifier })
    }

    @Test("Declined notifications never send a time-zone report, which would only 404")
    func declinedNotificationsNeverReportTimeZone() async throws {
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = makeCoordinator(center: PhoneNotificationCenterFake(state: .denied),
                                          application: PhoneRemoteApplicationFake())
        coordinator.configure(clientProvider: { api })

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.registrationState == .disabled)
        #expect(await api.timeZoneCalls().isEmpty)

        // A second refresh, still declined, still sends nothing.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().isEmpty)
    }

    @Test("A row re-registered under a new revision always reports its zone once more, even if unchanged")
    func reRegistrationAlwaysReReportsTimeZone() async throws {
        // Mirrors `alreadyRegisteredDeviceReportsTimeZone`, but the
        // installation is re-registered under a new revision (a 409 adopted,
        // an idempotent re-register) before the coordinator ever asks — the
        // should-fix this covers: `markRegistered` used to carry the old
        // `lastReportedTimeZoneIdentifier` forward, so a fresh server-side
        // row (which always starts on the Europe/London fallback) was never
        // told the real zone until it happened to change. See
        // `NotificationInstallationTests.registrationChangesResetLastReportedTimeZone`
        // for the same reset pinned at the actor level, without a
        // coordinator or a network fake.
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)
        _ = try await setup.recordReportedTimeZone(TimeZone.current.identifier)
        _ = try await setup.markRegistered(token: token, revision: 7)
        let before = try await setup.snapshot()
        #expect(before.lastReportedTimeZoneIdentifier == nil)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().count == 1)
    }

    @Test("A registered device probes the server once per launch even when its zone is unchanged")
    func probesOncePerLaunchWithUnchangedZone() async throws {
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)
        _ = try await setup.recordReportedTimeZone(TimeZone.current.identifier)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .production },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.refreshAuthorizationAndRegistration()

        #expect(await api.timeZoneCalls().count == 1)
        #expect(await api.registrationCalls().isEmpty)
    }


    private func registeredRetryFixture(
        application: PhoneRemoteApplicationFake = PhoneRemoteApplicationFake()
    ) async throws -> (PhoneNotificationCoordinator, PhoneOutcomeAPIFake, NotificationInstallation) {
        let installation = NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage(), makeUUID: fixedPhoneInstallationUUID)
        _ = try await installation.setNotificationsDesired(true)
        let token = Data([0x11, 0x22])
        _ = try await installation.recordAPNSToken(token)
        _ = try await installation.markRegistered(token: token, revision: 4)
        _ = try await installation.recordReportedTimeZone(TimeZone.current.identifier)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .authorized),
            application: application, installation: installation,
            environmentProvider: { .production }, appVersion: "1.0")
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        return (coordinator, api, installation)
    }

    @Test("Explicit Retry checks a settled registration again without duplicating a healthy device", arguments: [false, true])
    func explicitRetryAfterHealthyLaunch(serverDropped: Bool) async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.registrationState == .registered)
        #expect(coordinator.registrationState.offersRetry(authorization: coordinator.authorizationState))
        #expect(await api.timeZoneCalls().count == 1)
        if serverDropped { await api.setTimeZoneNotFound(1) }
        await coordinator.retryRegistration()
        #expect(await api.registrationCalls().count == (serverDropped ? 1 : 0))
        #expect(await api.timeZoneCalls().count == (serverDropped ? 3 : 2))
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().count == (serverDropped ? 1 : 0))
        #expect(await api.timeZoneCalls().count == (serverDropped ? 3 : 2))
        #expect(try await installation.snapshot().pendingAction == .none)
    }

    @Test("Each explicit Retry can recover once and repeated 404 replies cannot loop")
    func explicitRetryRepeatedNotFoundIsBounded() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await coordinator.refreshAuthorizationAndRegistration()
        await api.setTimeZoneNotFound(100)
        await coordinator.retryRegistration()
        #expect(await api.registrationCalls().count == 1)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().count == 1)
        await coordinator.retryRegistration()
        #expect(await api.registrationCalls().count == 2)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().count == 2)
    }

    @Test("Retry while an older probe is held still checks again after that probe finishes")
    func explicitRetryDuringHeldProbeIsNotLost() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.holdNextTimeZone()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await api.waitUntilTimeZoneHeld()
        await coordinator.retryRegistration()
        await api.releaseTimeZone()
        await refresh.value
        #expect(await api.timeZoneCalls().count == 2)
        #expect(await api.registrationCalls().isEmpty)
    }

    @Test("A held probe rejection from the old account cannot disable the current registration")
    func explicitRetryDropsOldAccountProbe() async throws {
        let (coordinator, oldAPI, installation) = try await registeredRetryFixture()
        coordinator.configure(clientProvider: { oldAPI }, retryImmediately: false, identityProvider: { .init(readScope: "old-account", configurationVersion: 1) })
        await oldAPI.setTimeZoneNotFound(1)
        await oldAPI.holdNextTimeZone()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await oldAPI.waitUntilTimeZoneHeld()
        let newAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        coordinator.configure(clientProvider: { newAPI }, retryImmediately: false, identityProvider: { .init(readScope: "new-account", configurationVersion: 2) })
        await coordinator.retryRegistration()
        await oldAPI.releaseTimeZone()
        await refresh.value
        #expect(await oldAPI.registrationCalls().isEmpty)
        #expect(await newAPI.registrationCalls().isEmpty)
        #expect(await newAPI.timeZoneCalls().count == 1)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("A 404 from the probe means the server lost the registration: the phone registers its current token again")
    func notFoundProbeReRegistersCurrentToken() async throws {
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 4)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await api.setTimeZoneNotFound(1)
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .production },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()

        let registrations = await api.registrationCalls()
        #expect(registrations.map(\.token) == [token])
        #expect(registrations.map(\.expectedRevision) == [nil])
        #expect(coordinator.registrationState == .registered)
        // The fresh registration is probed again and this time answers 204.
        #expect(await api.timeZoneCalls().count == 2)
        let reread = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        let after = try await reread.snapshot()
        #expect(after.pendingAction == .none)
        #expect(after.lastReportedTimeZoneIdentifier == TimeZone.current.identifier)
    }

    @Test("A server that keeps answering 404 is recovered once per launch, not in a loop")
    func repeatedNotFoundRecoversOnlyOnce() async throws {
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await api.setTimeZoneNotFound(100)
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .production },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.refreshAuthorizationAndRegistration()

        #expect(await api.registrationCalls().count == 1)
    }

    @Test("A registration the server lost or changed after launch is registered again on the next foreground", arguments: [
        (.missing, nil),
        (.disabled(revision: 8, reason: .apnsInvalidToken), 8),
        (.disabled(revision: 8, reason: .tokenReassigned), 8),
        (.disabled(revision: 8, reason: .appRequest), 8),
        (.disabled(revision: 8, reason: nil), 8),
        (.enabled(revision: 9, environment: .production), 9),
        (.enabled(revision: 4, environment: .sandbox), 4)
    ] as [(PushServerRegistration<NotificationPushEnvironment>, Int?)])
    func serverDisagreementRegistersAgain(
        server: PushServerRegistration<NotificationPushEnvironment>, expectedRevision: Int?
    ) async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().isEmpty)

        await api.setServerRegistration(server)
        coordinator.didEnterBackground()
        await coordinator.refreshAuthorizationAndRegistration()

        #expect(await api.registrationCalls() == [
            .init(token: Data([0x11, 0x22]), expectedRevision: expectedRevision, environment: .production)
        ])
        #expect(coordinator.registrationState == .registered)
        #expect(try await installation.snapshot().pendingAction == .none)
    }

    @Test("Another revision or environment is put right at launch, where the time-zone report sees nothing wrong", arguments: [
        .enabled(revision: 9, environment: .production), .enabled(revision: 4, environment: .sandbox)
    ] as [PushServerRegistration<NotificationPushEnvironment>])
    func serverDisagreementAtLaunch(server: PushServerRegistration<NotificationPushEnvironment>) async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(server)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().count == 1)
        #expect(await api.registrationReadCount() == 1)
        #expect(coordinator.registrationState == .registered)
    }

    @Test("A healthy device asks once per foreground and never registers again")
    func healthyDeviceAsksOncePerForeground() async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        for foreground in 1...2 {
            await coordinator.refreshAuthorizationAndRegistration()
            await coordinator.refreshAuthorizationAndRegistration()
            #expect(await api.registrationReadCount() == foreground)
            coordinator.didEnterBackground()
        }
        #expect(await api.registrationCalls().isEmpty)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("A server that keeps saying off is recovered once per foreground, not in a loop", arguments: [false, true])
    func persistentlyOffServerRecoversOncePerForeground(healthyAtLaunch: Bool) async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        if healthyAtLaunch {
            await api.setServerRegistration(.enabled(revision: 4, environment: .production))
            await coordinator.refreshAuthorizationAndRegistration()
            coordinator.didEnterBackground()
        }
        // A server that has switched this device off says so to both requests.
        await api.setServerRegistration(.disabled(revision: 8, reason: .apnsInvalidToken))
        await api.setTimeZoneNotFound(100)
        for foreground in 1...2 {
            await coordinator.refreshAuthorizationAndRegistration()
            await coordinator.refreshAuthorizationAndRegistration()
            #expect(await api.registrationCalls().count == foreground)
            coordinator.didEnterBackground()
        }
    }

    @Test("Retry asks the server again without waiting for the next foreground")
    func retryForcesTheRegistrationRead() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        await coordinator.refreshAuthorizationAndRegistration()
        await api.setServerRegistration(.disabled(revision: 5, reason: .tokenReassigned))
        await coordinator.retryRegistration()
        #expect(await api.registrationReadCount() == 2)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [5])
        #expect(coordinator.registrationState == .registered)
    }

    @Test("A registration the server has just accepted is not asked about as well")
    func acceptedRegistrationNeedsNoRead() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.disabled(revision: 8, reason: .apnsInvalidToken))
        await api.setTimeZoneNotFound(1)
        await coordinator.refreshAuthorizationAndRegistration()
        // The time-zone report's own recovery, and nothing on top of it.
        #expect(await api.registrationCalls().map(\.expectedRevision) == [nil])
        #expect(await api.registrationReadCount() == 0)
    }

    @Test("A server without the registration route changes nothing")
    func serverWithoutRegistrationRouteIsIgnored() async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await coordinator.refreshAuthorizationAndRegistration()
        // It did answer, so unlike a lost reply it is not asked again yet.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 1)
        #expect(await api.registrationCalls().isEmpty)
        #expect(coordinator.registrationState == .registered)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("Declined notifications and unsigned builds never ask", arguments: [true, false])
    func nothingToAskAbout(declined: Bool) async throws {
        let (_, api, installation) = try await registeredRetryFixture()
        await api.setServerRegistration(.missing)
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: declined ? .denied : .authorized),
            application: PhoneRemoteApplicationFake(), installation: installation,
            environmentProvider: { declined ? .production : nil }, appVersion: "1.0")
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.retryRegistration()
        #expect(await api.registrationReadCount() == 0)
        #expect(await api.registrationCalls().isEmpty)
    }

    @Test("An answer from the old account cannot register the device with the new one")
    func oldAccountRegistrationAnswerIsDropped() async throws {
        let (coordinator, oldAPI, installation) = try await registeredRetryFixture()
        coordinator.configure(clientProvider: { oldAPI }, retryImmediately: false, identityProvider: { .init(readScope: "old-account", configurationVersion: 1) })
        await oldAPI.setServerRegistration(.missing)
        await oldAPI.holdNextRegistrationRead()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await oldAPI.waitUntilRegistrationReadHeld()
        let newAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        coordinator.configure(clientProvider: { newAPI }, retryImmediately: false, identityProvider: { .init(readScope: "new-account", configurationVersion: 2) })
        await oldAPI.releaseRegistrationRead()
        await refresh.value
        #expect(await oldAPI.registrationCalls().isEmpty)
        #expect(await newAPI.registrationCalls().isEmpty)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("A token that arrives while the server is answering is registered, once")
    func tokenRotationDuringRegistrationRead() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.missing)
        await api.holdNextRegistrationRead()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await api.waitUntilRegistrationReadHeld()
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([0x33]))
        await api.releaseRegistrationRead()
        await refresh.value
        #expect(await api.registrationCalls().map(\.token) == [Data([0x33])])
        #expect(coordinator.registrationState == .registered)
    }

    @Test("The first opening after a background start notices a registration switched off since")
    func openingAfterABackgroundStart() async throws {
        let application = PhoneRemoteApplicationFake()
        application.isInBackground = true
        let (coordinator, api, _) = try await registeredRetryFixture(application: application)
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        // Health data starts the app in the background: only the app delegate
        // refreshes.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 0)

        await api.setServerRegistration(.disabled(revision: 5, reason: .apnsInvalidToken))
        // The player opens it. Its scene goes straight to active, so
        // `didEnterBackground()` has not been called.
        application.isInBackground = false
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 1)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [5])
    }

    @Test("An upload accepted in the background does not answer for the opening that follows")
    func uploadAcceptedInTheBackground() async throws {
        let application = PhoneRemoteApplicationFake()
        application.isInBackground = true
        let (coordinator, api, _) = try await registeredRetryFixture(application: application)
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([0x33]))
        #expect(await api.registrationCalls().map(\.expectedRevision) == [4])

        await api.setServerRegistration(.disabled(revision: 6, reason: .apnsInvalidToken))
        application.isInBackground = false
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().map(\.expectedRevision) == [4, 6])
    }

    @Test("A change of server after a lost upload still ends registered")
    func changeOfServerAfterALostUpload() async throws {
        let (coordinator, first, installation) = try await registeredRetryFixture()
        await first.setServerRegistration(.disabled(revision: 5, reason: .apnsInvalidToken))
        await first.setRegisterFailures(1)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await first.registrationCalls().map(\.expectedRevision) == [5])

        // The second server holds nothing for this phone, so it refuses an
        // upload that names a revision.
        let second = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await second.setRegisterNotFound(1)
        coordinator.configure(clientProvider: { second }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await second.registrationCalls().map(\.expectedRevision) == [5, nil])
        #expect(coordinator.registrationState == .registered)
        #expect(try await installation.snapshot().pendingAction == .none)
    }

    /// Counted, because a refused upload, a 404 to the time-zone report and
    /// the question can each start another attempt.
    @Test("A server that always answers not found is never asked in a loop", arguments: [false, true])
    func alwaysNotFoundIsBounded(newToken: Bool) async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await api.setServerRegistration(.missing)
        await api.setTimeZoneNotFound(100)
        await api.setRegisterNotFound(100)
        if newToken { _ = try await installation.recordAPNSToken(Data([0x33])) }

        await coordinator.refreshAuthorizationAndRegistration()
        // A saved revision is refused once, then forgotten.
        var uploads: [Int?] = newToken ? [4, nil] : [nil]
        #expect(await api.registrationCalls().map(\.expectedRevision) == uploads)
        #expect(coordinator.registrationState == .retryRequired)
        for _ in 1...2 {
            await coordinator.refreshAuthorizationAndRegistration()
            await coordinator.retryRegistration()
            uploads += [nil, nil]
            #expect(await api.registrationCalls().map(\.expectedRevision) == uploads)
        }
        #expect(await api.timeZoneCalls().count == (newToken ? 0 : 1))
        #expect(await api.registrationReadCount() == 0)

        // Once it answers properly, the next refresh ends it.
        await api.setRegisterNotFound(0)
        await api.setTimeZoneNotFound(0)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.registrationState == .registered)
        #expect(await api.registrationCalls().count == uploads.count + 1)
    }

    @Test("A question whose reply was lost is asked again by the next refresh")
    func lostRegistrationReply() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.disabled(revision: 5, reason: .apnsInvalidToken))
        await api.setRegistrationReadFailures(1)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 1)
        #expect(await api.registrationCalls().isEmpty)

        // The signal is back, in the same foreground.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 2)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [5])
        #expect(coordinator.registrationState == .registered)
    }

    @Test("A server that never answers is asked once per refresh, never in a loop")
    func neverAnsweringIsBounded() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setTimeZoneFailures(100)
        await api.setRegistrationReadFailures(100)
        await api.setRegisterFailures(100)
        for refresh in 1...3 {
            await coordinator.refreshAuthorizationAndRegistration()
            #expect(await api.registrationReadCount() == refresh)
            #expect(await api.timeZoneCalls().count == refresh)
        }
        // Retry, and Apple handing back the same token, are one attempt each.
        await coordinator.retryRegistration()
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([0x11, 0x22]))
        #expect(await api.registrationReadCount() == 5)
        #expect(await api.timeZoneCalls().count == 5)
        #expect(await api.registrationCalls().isEmpty)

        // A new token has to be uploaded, and is tried once each time.
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([0x33]))
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().map(\.expectedRevision) == [4, 4])
        #expect(await api.registrationReadCount() == 5)
        #expect(coordinator.registrationState == .retryRequired)
    }

    @Test("A token that finishes registering while the time-zone report is in flight is not dropped")
    func tokenRotationDuringTimeZoneReportIsNotDropped() async throws {
        // Start already registered, as in `alreadyRegisteredDeviceReportsTimeZone`,
        // so the refresh's first pass is a fast `.none` and moves straight
        // into `reportTimeZoneIfNeeded` — the call this test suspends.
        let storage = CoordinatorMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let firstToken = Data([0x01, 0x02])
        _ = try await setup.recordAPNSToken(firstToken)
        _ = try await setup.markRegistered(token: firstToken, revision: 1)

        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        await api.holdNextTimeZone()
        let coordinator = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(
                platform: .ios, storage: storage, makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await api.waitUntilTimeZoneHeld()

        // A rotated token finishes registering with Apple while the report
        // above is still suspended waiting on its HTTP response — the exact
        // race the regression fixed. `didRegisterForRemoteNotifications`
        // returns immediately here: `isSynchronizing` is still true, so its
        // own `synchronizeInstallation()` call only records the request.
        let rotatedToken = Data([0x03, 0x04])
        await coordinator.didRegisterForRemoteNotifications(deviceToken: rotatedToken)

        await api.releaseTimeZone()
        await refresh.value

        // Fixed: the requested pass runs before `isSynchronizing` resets,
        // so `registerPush` is called with the rotated token in this same
        // refresh — not dropped until the next foreground.
        let calls = await api.registrationCalls()
        #expect(calls.map(\.token) == [rotatedToken])
        #expect(coordinator.registrationState == .registered)
    }

    @Test("Preference conflicts reload authoritative values for review")
    func preferenceConflict() async throws {
        let api = PhoneOutcomeAPIFake(
            unseen: try phoneOutcomeList([], unseenCount: 0)
        )
        let coordinator = makeCoordinator(
            center: PhoneNotificationCenterFake(state: .authorized),
            application: PhoneRemoteApplicationFake()
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.loadPreferences()
        #expect(coordinator.preferenceRevision == 1)

        coordinator.set(.levelUps, enabled: false)
        let authoritative = NotificationPreferenceSet(
            workoutSummaries: false,
            levelUps: true,
            lootReady: false,
            zeroXPDiagnostics: true,
            decayWarnings: false,
            bonusEvents: true
        )
        await api.setPreferenceConflict(.init(
            revision: 5,
            preferences: authoritative
        ))
        await coordinator.savePreferences()

        #expect(coordinator.hasPreferenceConflict)
        #expect(coordinator.preferenceRevision == 5)
        #expect(coordinator.preferences == authoritative)

        coordinator.set(.levelUps, enabled: false)
        await coordinator.savePreferences()
        #expect(!coordinator.hasPreferenceConflict)
        #expect(coordinator.preferenceRevision == 6)
        #expect(!coordinator.preferences.levelUps)
    }

    @Test("Notices stop and are cleared when the player signs out, and start again for the next one")
    func followsSignIn() async throws {
        final class Keychain: @unchecked Sendable { var profile: Data?; var items: [String: Data] = [:] }
        let keychain = Keychain()
        let suite = "phone-sign-in-notices-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: true,
            bundledCredentials: { _ in nil },
            phoneProfileLoader: { keychain.profile.map { .found($0) } ?? .missing },
            phoneProfileWriter: { keychain.profile = $0; return errSecSuccess },
            keychainItems: .init(load: { keychain.items[$0] }, store: { keychain.items[$1] = $0; return errSecSuccess }))
        let center = PhoneNotificationCenterFake(state: .authorized), application = PhoneRemoteApplicationFake()
        let coordinator = makeCoordinator(center: center, application: application)
        coordinator.configure(settings: settings)
        await coordinator.refreshAuthorizationAndRegistration()
        func keys(_ name: String, tag: String = "ab") -> SignInKeys {
            SignInKeys(accountTag: String(repeating: tag, count: 32), readKey: "irk1_\(name)-read",
                       appWriteKey: "irk1_\(name)-app", notificationWriteKey: "irk1_\(name)-notice")
        }
        // A new sign-in switches the old registration off at the server.
        var before = application.registrationCount
        #expect(settings.signIn(keys("first"), appleUserID: "apple-user", to: .dev))
        await expectSoon { application.registrationCount > before }
        #expect(center.removalCount == 0 && application.unregistrationCount == 0)

        #expect(settings.signOut(because: .player))
        #expect(application.unregistrationCount == 1)
        #expect(center.removalCount == 1)
        before = application.registrationCount
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.retryRegistration()
        #expect(application.registrationCount == before)

        #expect(settings.signIn(keys("second"), appleUserID: "apple-user", to: .dev))
        await expectSoon { application.registrationCount > before }
        // The server ends it: what is on the lock screen may not be theirs to see.
        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_second-read")
        await expectSoon { center.removalCount == 2 }
        #expect(application.unregistrationCount == 1)

        // Somebody else: the last player's notices go, and the device takes a new name once.
        #expect(!settings.newPlayerNeedsInstallation)
        #expect(settings.signIn(keys("third", tag: "cd"), appleUserID: "another-user", to: .dev))
        #expect(center.removalCount == 3)
        await expectSoon { !settings.newPlayerNeedsInstallation }
    }

    private func expectSoon(_ isTrue: () -> Bool) async {
        for _ in 0..<500 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(isTrue())
    }

    @Test("One account's switches are never shown or saved as another's")
    func preferencesOfTheLastAccount() async throws {
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = makeCoordinator(center: PhoneNotificationCenterFake(state: .authorized),
                                          application: PhoneRemoteApplicationFake())
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.loadPreferences()
        coordinator.set(.levelUps, enabled: false)
        #expect(coordinator.hasUnsavedPreferences)
        coordinator.connectionDidChange(.init(readScope: "account-b", configurationVersion: 2))
        #expect(coordinator.preferences == .defaults)
        #expect(coordinator.preferenceRevision == nil)
        #expect(!coordinator.hasUnsavedPreferences)
        await coordinator.savePreferences()
        #expect(coordinator.preferenceMessage == "Load notification preferences before saving.")
    }

    @Test("Switches that arrive after the connection changed are not taken for the new account's")
    func preferencesThatArriveLate() async throws {
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = makeCoordinator(center: PhoneNotificationCenterFake(state: .authorized),
                                          application: PhoneRemoteApplicationFake())
        var version = 0
        // Asked once for the request and once at its answer, a change apart.
        coordinator.configure(clientProvider: { api }, retryImmediately: false, identityProvider: {
            version += 1
            return .init(readScope: "account", configurationVersion: version)
        })
        await coordinator.loadPreferences()
        #expect(coordinator.preferenceRevision == nil)
    }

    @Test("A switch changed while they are read again stays changed, and is no longer unsaved once it is saved")
    func preferencesChangedDuringARead() async throws {
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0))
        let coordinator = makeCoordinator(center: PhoneNotificationCenterFake(state: .authorized),
                                          application: PhoneRemoteApplicationFake())
        var asked = 0
        // Who is connected is asked once for each request and once at its answer.
        coordinator.configure(clientProvider: { api }, retryImmediately: false, identityProvider: { [weak coordinator] in
            asked += 1
            if asked == 4 { coordinator?.set(.levelUps, enabled: false) }
            return .init(readScope: "account", configurationVersion: 1)
        })
        asked = 0
        await coordinator.loadPreferences()
        #expect(asked == 2 && !coordinator.hasUnsavedPreferences)
        await coordinator.loadPreferences()
        #expect(!coordinator.preferences.levelUps && coordinator.hasUnsavedPreferences)
        await coordinator.savePreferences()
        #expect(!coordinator.preferences.levelUps && !coordinator.hasUnsavedPreferences)
    }

    private func makeCoordinator(
        center: PhoneNotificationCenterFake,
        application: PhoneRemoteApplicationFake
    ) -> PhoneNotificationCoordinator {
        PhoneNotificationCoordinator(
            center: center,
            application: application,
            installation: NotificationInstallation(
                platform: .ios,
                storage: CoordinatorMemoryInstallationStorage(),
                makeUUID: fixedPhoneInstallationUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
    }
}

@MainActor
final class PhoneNotificationCenterFake: PhoneNotificationCenterClient {
    var state: PhoneNotificationAuthorizationState
    var stateAfterRequest: PhoneNotificationAuthorizationState
    private(set) var categoryRegistrationCount = 0
    private(set) var permissionRequestCount = 0
    private(set) var removalCount = 0

    init(
        state: PhoneNotificationAuthorizationState,
        stateAfterRequest: PhoneNotificationAuthorizationState? = nil
    ) {
        self.state = state
        self.stateAfterRequest = stateAfterRequest ?? state
    }

    func registerPhaseOneCategories() {
        categoryRegistrationCount += 1
    }

    func authorizationState() async -> PhoneNotificationAuthorizationState {
        state
    }

    func requestAuthorization() async throws -> Bool {
        permissionRequestCount += 1
        state = stateAfterRequest
        return state.permitsDelivery
    }

    func removeDelivered() { removalCount += 1 }
}

@MainActor
final class PhoneRemoteApplicationFake: PhoneRemoteNotificationApplication {
    var isInBackground = false
    private(set) var registrationCount = 0

    func registerForRemoteNotifications() {
        registrationCount += 1
    }

    private(set) var unregistrationCount = 0
    func unregisterForRemoteNotifications() { unregistrationCount += 1 }
}

actor CoordinatorMemoryInstallationStorage: NotificationInstallationStorage {
    private var values: [String: Data] = [:]

    func load(account: String) -> Data? { values[account] }

    func store(_ data: Data, account: String) {
        values[account] = data
    }
}

private let fixedPhoneInstallationUUID: @Sendable () -> UUID = {
    UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
}
