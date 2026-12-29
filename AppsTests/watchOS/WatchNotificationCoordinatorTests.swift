import Darwin
import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch notification coordinator", .serialized)
struct WatchNotificationCoordinatorTests {
    @Test("Settings offers manual registration repair only for settled or retryable allowed alerts")
    func settingsRegistrationRetryAvailability() {
        let registrations: [(WatchNotificationRegistrationState, Bool)] = [
            (.idle, false), (.awaitingAppleToken, false), (.syncing, false),
            (.registered, true), (.disabled, false), (.unavailableBuild, false),
            (.retryRequired, true), (.missingConfiguration, true)
        ]
        let permissions: [(WatchNotificationAuthorizationState, Bool)] = [
            (.notDetermined, false), (.denied, false), (.authorized, true),
            (.provisional, true), (.ephemeral, true)
        ]
        for (registration, eligible) in registrations {
            for (authorization, allowed) in permissions {
                #expect(registration.offersRetry(authorization: authorization) == (eligible && allowed))
            }
        }
    }

    @Test("The signed Watch host bundle exposes its configured APNs environment")
    func signedHostBundleExposesPushEnvironment() {
        #if DEBUG
        let apsEnvironment = "development"
        let expectedEnvironment: NotificationPushEnvironment = .sandbox
        #else
        let apsEnvironment = "production"
        let expectedEnvironment: NotificationPushEnvironment = .production
        #endif

        // Exercise the actual bundled metadata and production availability gate.
        #expect(Bundle.main.bundleIdentifier == "uk.co.ollie.ironroad.watch")
        #expect(Bundle.main.object(forInfoDictionaryKey: "IronroadAPSEnvironment") as? String
            == apsEnvironment)
        #expect(WatchPushBuildEnvironment.current() == expectedEnvironment)
        // D4 follow-up (review, 25 Sep should-fix): the silent quiet-hours
        // wake-up only reaches `didReceiveRemoteNotification(_:)` while
        // backgrounded if the built Watch app actually declares this
        // background mode — project.yml and Info.plist can drift from each
        // other, so this reads the built host, not either source file.
        let backgroundModes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(backgroundModes?.contains("remote-notification") == true)
    }

    @Test("Watch launch registers every category and never prompts")
    func launchAndPermissionStates() async {
        let states: [WatchNotificationAuthorizationState] = [
            .notDetermined, .denied, .authorized, .provisional, .ephemeral
        ]
        for state in states {
            let center = WatchNotificationCenterFake(state: state)
            let application = WatchRemoteApplicationFake()
            let coordinator = makeCoordinator(
                center: center,
                application: application,
                api: WatchOutcomeAPIFake()
            )
            coordinator.prepareForLaunch()
            await coordinator.refreshAuthorizationAndRegistration()

            #expect(center.categoryRegistrationCount == 1)
            #expect(center.permissionRequestCount == 0)
            #expect(application.registrationCount == (state.permitsDelivery ? 1 : 0))
            #expect(coordinator.authorizationState == state)
        }
        #expect(WatchNotificationCategories.phaseOne.map(\.identifier) == [
            .workoutSummary, .levelUp, .rewardReady, .equipmentFound, .decayWarning, .correction
        ])
    }

    @Test("Level-up notifications use native dismissal and their default open action")
    func levelUpsHaveNoCustomAction() throws {
        let definition = try #require(WatchNotificationCategories.phaseOne.first { $0.identifier == .levelUp })
        #expect(definition.actionIdentifier == nil)
        #expect(definition.actionTitle.isEmpty)
    }

    @Test("Only a Watch user action requests its own permission")
    func promptIsWatchLocalAndUserInitiated() async {
        let center = WatchNotificationCenterFake(
            state: .notDetermined,
            stateAfterRequest: .authorized,
            unrelatedPhoneState: .authorized
        )
        let app = WatchRemoteApplicationFake()
        let coordinator = makeCoordinator(
            center: center,
            application: app,
            api: WatchOutcomeAPIFake()
        )

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.authorizationState == .notDetermined)
        #expect(center.permissionRequestCount == 0)
        await coordinator.requestPermissionFromUser()
        #expect(center.permissionRequestCount == 1)
        #expect(coordinator.authorizationState == .authorized)
        #expect(app.registrationCount == 1)
    }

    @Test("Phone authorisation never changes a denied Watch state")
    func phoneAuthorizationIsNotWatchAuthorization() async {
        let center = WatchNotificationCenterFake(
            state: .denied,
            unrelatedPhoneState: .authorized
        )
        let coordinator = makeCoordinator(
            center: center,
            application: WatchRemoteApplicationFake(),
            api: WatchOutcomeAPIFake()
        )
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.authorizationState == .denied)
        #expect(center.permissionRequestCount == 0)
    }

    @Test("Watch registration has its own identity and never reuses the phone token")
    func independentInstallationAndToken() async throws {
        let storage = WatchMemoryInstallationStorage()
        let phone = NotificationInstallation(
            platform: .ios,
            storage: storage,
            makeUUID: { UUID(uuidString: "11111111-1111-1111-1111-111111111111")! }
        )
        let phoneToken = Data([0x11, 0x11])
        _ = try await phone.setNotificationsDesired(true)
        _ = try await phone.recordAPNSToken(phoneToken)

        let api = WatchOutcomeAPIFake()
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos,
                storage: storage,
                makeUUID: { UUID(uuidString: "22222222-2222-2222-2222-222222222222")! }
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        let watchToken = Data([0x22, 0x22])
        await coordinator.didRegisterForRemoteNotifications(deviceToken: watchToken)

        let call = try #require(await api.registrationCalls().first)
        #expect(call.installationID == "22222222-2222-2222-2222-222222222222")
        #expect(call.platform == .watchos)
        #expect(call.token == watchToken)
        #expect(call.token != phoneToken)
        #expect(Set(await storage.accounts()) == [
            "ironroad.notificationInstallation.ios.v1",
            "ironroad.notificationInstallation.watchos.v1"
        ])
    }

    @Test("An already-registered Watch reports its time zone on refresh, with no fresh `.register` involved")
    func alreadyRegisteredWatchReportsTimeZone() async throws {
        let storage = WatchMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x02, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)
        let before = try await setup.snapshot()
        #expect(before.pendingAction == .none)
        #expect(before.lastReportedTimeZoneIdentifier == nil)

        let api = WatchOutcomeAPIFake()
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()

        #expect(coordinator.registrationState == .registered)
        let calls = await api.timeZoneCalls()
        #expect(calls.map(\.installationID) == [before.installationID])
        #expect(calls.map(\.platform) == [.watchos])
        #expect(calls.map(\.timeZone) == [TimeZone.current.identifier])

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().count == 1)
    }


    private func registeredRetryFixture(
        application: WatchRemoteApplicationFake = WatchRemoteApplicationFake()
    ) async throws -> (WatchNotificationCoordinator, WatchOutcomeAPIFake, NotificationInstallation) {
        let installation = NotificationInstallation(platform: .watchos, storage: WatchMemoryInstallationStorage(), makeUUID: fixedWatchUUID)
        _ = try await installation.setNotificationsDesired(true)
        let token = Data([0x11, 0x22])
        _ = try await installation.recordAPNSToken(token)
        _ = try await installation.markRegistered(token: token, revision: 4)
        _ = try await installation.recordReportedTimeZone(TimeZone.current.identifier)
        let api = WatchOutcomeAPIFake()
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .authorized),
            application: application, haptics: WatchHapticFake(), installation: installation,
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
        coordinator.configure(clientProvider: { oldAPI }, retryImmediately: false, connection: .init(readScope: "old-account", configurationVersion: 1))
        await oldAPI.setTimeZoneNotFound(1)
        await oldAPI.holdNextTimeZone()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await oldAPI.waitUntilTimeZoneHeld()
        let newAPI = WatchOutcomeAPIFake()
        coordinator.configure(clientProvider: { newAPI }, retryImmediately: false, connection: .init(readScope: "new-account", configurationVersion: 2))
        await coordinator.retryRegistration()
        await oldAPI.releaseTimeZone()
        await refresh.value
        #expect(await oldAPI.registrationCalls().isEmpty)
        #expect(await newAPI.registrationCalls().isEmpty)
        #expect(await newAPI.timeZoneCalls().count == 1)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("A Watch whose probe answers 404 registers its current token again")
    func watchNotFoundProbeReRegistersCurrentToken() async throws {
        let storage = WatchMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x02, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 4)

        let api = WatchOutcomeAPIFake()
        await api.setTimeZoneNotFound(1)
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .production },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()

        #expect(coordinator.registrationState == .registered)
        #expect(await api.timeZoneCalls().count == 2)
        let reread = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        #expect(try await reread.snapshot().pendingAction == .none)
    }

    @Test("A Watch registration the server lost or changed after launch is registered again on the next foreground", arguments: [
        (.missing, nil),
        (.disabled(revision: 8, reason: .apnsInvalidToken), 8),
        (.enabled(revision: 9, environment: .production), 9),
        (.enabled(revision: 4, environment: .sandbox), 4)
    ] as [(PushServerRegistration<NotificationPushEnvironment>, Int?)])
    func watchServerDisagreementRegistersAgain(
        server: PushServerRegistration<NotificationPushEnvironment>, expectedRevision: Int?
    ) async throws {
        let (coordinator, api, installation) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().isEmpty)

        await api.setServerRegistration(server)
        coordinator.didEnterBackground()
        await coordinator.refreshAuthorizationAndRegistration()

        let calls = await api.registrationCalls()
        #expect(calls.map(\.token) == [Data([0x11, 0x22])])
        #expect(calls.map(\.platform) == [.watchos])
        #expect(calls.map(\.expectedRevision) == [expectedRevision])
        #expect(coordinator.registrationState == .registered)
        #expect(try await installation.snapshot().pendingAction == .none)
    }

    @Test("The Watch asks once per foreground, and recovers at most once in it", arguments: [false, true])
    func watchAsksOncePerForeground(serverTurnsOff: Bool) async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        await coordinator.refreshAuthorizationAndRegistration()
        if serverTurnsOff {
            // A server that has switched this Watch off says so to both requests.
            await api.setServerRegistration(.disabled(revision: 8, reason: .apnsInvalidToken))
            await api.setTimeZoneNotFound(100)
        }
        for foreground in 1...2 {
            coordinator.didEnterBackground()
            await coordinator.refreshAuthorizationAndRegistration()
            await coordinator.refreshAuthorizationAndRegistration()
            #expect(await api.registrationReadCount() == foreground + 1)
            #expect(await api.registrationCalls().count == (serverTurnsOff ? foreground : 0))
        }
    }

    @Test("Retry on the Watch asks the server again without waiting for the next foreground")
    func watchRetryForcesTheRegistrationRead() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        await coordinator.refreshAuthorizationAndRegistration()
        await api.setServerRegistration(.disabled(revision: 5, reason: .tokenReassigned))
        await coordinator.retryRegistration()
        #expect(await api.registrationReadCount() == 2)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [5])
    }

    @Test("A Watch registration the server has just accepted is not asked about as well")
    func watchAcceptedRegistrationNeedsNoRead() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await api.setServerRegistration(.disabled(revision: 8, reason: .apnsInvalidToken))
        await api.setTimeZoneNotFound(1)
        await coordinator.refreshAuthorizationAndRegistration()
        // The time-zone report's own recovery, and nothing on top of it.
        #expect(await api.registrationCalls().map(\.expectedRevision) == [nil])
        #expect(await api.registrationReadCount() == 0)
    }

    @Test("An answer from the old account cannot register the Watch with the new one")
    func watchOldAccountRegistrationAnswerIsDropped() async throws {
        let (coordinator, oldAPI, installation) = try await registeredRetryFixture()
        coordinator.configure(clientProvider: { oldAPI }, retryImmediately: false, connection: .init(readScope: "old-account", configurationVersion: 1))
        await oldAPI.setServerRegistration(.missing)
        await oldAPI.holdNextRegistrationRead()
        let refresh = Task { await coordinator.refreshAuthorizationAndRegistration() }
        await oldAPI.waitUntilRegistrationReadHeld()
        let newAPI = WatchOutcomeAPIFake()
        coordinator.configure(clientProvider: { newAPI }, retryImmediately: false, connection: .init(readScope: "new-account", configurationVersion: 2))
        await oldAPI.releaseRegistrationRead()
        await refresh.value
        #expect(await oldAPI.registrationCalls().isEmpty)
        #expect(await newAPI.registrationCalls().isEmpty)
        #expect(try await installation.snapshot().registeredRevision == 4)
    }

    @Test("The first opening of the Watch app after a background start notices a registration switched off since")
    func watchOpeningAfterABackgroundStart() async throws {
        let application = WatchRemoteApplicationFake()
        application.isInBackground = true
        let (coordinator, api, _) = try await registeredRetryFixture(application: application)
        await api.setServerRegistration(.enabled(revision: 4, environment: .production))
        // The system starts the app in the background: only the app delegate
        // refreshes.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 0)

        await api.setServerRegistration(.disabled(revision: 5, reason: .apnsInvalidToken))
        // The player opens it. The Watch app goes straight to active, so
        // `didEnterBackground()` has not been called.
        application.isInBackground = false
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 1)
        #expect(await api.registrationCalls().map(\.expectedRevision) == [5])
    }

    @Test("An upload accepted in the background does not answer for the Watch app's next opening")
    func watchUploadAcceptedInTheBackground() async throws {
        let application = WatchRemoteApplicationFake()
        application.isInBackground = true
        let (coordinator, api, _) = try await registeredRetryFixture(application: application)
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([0x33]))
        #expect(await api.registrationCalls().map(\.expectedRevision) == [4])

        await api.setServerRegistration(.disabled(revision: 6, reason: .apnsInvalidToken))
        application.isInBackground = false
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationCalls().map(\.expectedRevision) == [4, 6])
    }

    @Test("A change of server after a lost upload still ends with the Watch registered")
    func watchChangeOfServerAfterALostUpload() async throws {
        let (coordinator, first, installation) = try await registeredRetryFixture()
        await first.setServerRegistration(.disabled(revision: 5, reason: .apnsInvalidToken))
        await first.setRegisterFailures(1)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await first.registrationCalls().map(\.expectedRevision) == [5])

        // The second server holds nothing for this Watch, so it refuses an
        // upload that names a revision.
        let second = WatchOutcomeAPIFake()
        await second.setRegisterNotFound(1)
        coordinator.configure(clientProvider: { second }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await second.registrationCalls().map(\.expectedRevision) == [5, nil])
        #expect(coordinator.registrationState == .registered)
        #expect(try await installation.snapshot().pendingAction == .none)
    }

    /// Counted, because a refused upload, a 404 to the time-zone report and
    /// the question can each start another attempt.
    @Test("A server that always answers the Watch not found is never asked in a loop", arguments: [false, true])
    func watchAlwaysNotFoundIsBounded(newToken: Bool) async throws {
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

    @Test("A question from the Watch whose reply was lost is asked again by the next refresh")
    func watchLostRegistrationReply() async throws {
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

    @Test("A server without the registration route is asked by the Watch once per foreground")
    func watchServerWithoutRegistrationRoute() async throws {
        let (coordinator, api, _) = try await registeredRetryFixture()
        await coordinator.refreshAuthorizationAndRegistration()
        // It did answer, so unlike a lost reply it is not asked again yet.
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.registrationReadCount() == 1)
        #expect(await api.registrationCalls().isEmpty)
    }

    @Test("A server that never answers the Watch is asked once per refresh, never in a loop")
    func watchNeverAnsweringIsBounded() async throws {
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

    @Test("A failed Watch time zone report is retried on the next refresh, never silently dropped")
    func watchTimeZoneReportRetriesAfterFailure() async throws {
        // Already registered, exactly like `alreadyRegisteredWatchReportsTimeZone`:
        // this isolates the report's own retry behaviour from a `.register`
        // pass, which would add a report attempt of its own and make the
        // call count ambiguous.
        let storage = WatchMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x02, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)

        let api = WatchOutcomeAPIFake()
        await api.setTimeZoneFailures(1)
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(coordinator.registrationState == .registered)
        #expect(await api.timeZoneCalls().count == 1)
        let reread = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        #expect(try await reread.snapshot().lastReportedTimeZoneIdentifier == nil)

        await coordinator.refreshAuthorizationAndRegistration()
        let calls = await api.timeZoneCalls()
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { $0.timeZone == TimeZone.current.identifier })
    }

    @Test("Declined Watch notifications never send a time-zone report, which would only 404")
    func declinedWatchNotificationsNeverReportTimeZone() async throws {
        let api = WatchOutcomeAPIFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(),
            api: api
        )
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().isEmpty)

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().isEmpty)
    }

    @Test("A Watch row re-registered under a new revision always reports its zone once more, even if unchanged")
    func watchReRegistrationAlwaysReReportsTimeZone() async throws {
        // Mirrors `alreadyRegisteredWatchReportsTimeZone`; see
        // `PhoneNotificationCoordinatorTests.reRegistrationAlwaysReReportsTimeZone`
        // and `NotificationInstallationTests.registrationChangesResetLastReportedTimeZone`
        // for the same should-fix pinned on the phone and at the actor level.
        let storage = WatchMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let token = Data([0x02, 0x02])
        _ = try await setup.recordAPNSToken(token)
        _ = try await setup.markRegistered(token: token, revision: 1)
        _ = try await setup.recordReportedTimeZone(TimeZone.current.identifier)
        _ = try await setup.markRegistered(token: token, revision: 9)
        let before = try await setup.snapshot()
        #expect(before.lastReportedTimeZoneIdentifier == nil)

        let api = WatchOutcomeAPIFake()
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)

        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.timeZoneCalls().count == 1)
    }

    @Test("A Watch token that finishes registering while the time-zone report is in flight is not dropped")
    func watchTokenRotationDuringTimeZoneReportIsNotDropped() async throws {
        // Start already registered, as in `alreadyRegisteredWatchReportsTimeZone`,
        // so the refresh's first pass is a fast `.none` and moves straight
        // into `reportTimeZoneIfNeeded` — the call this test suspends.
        let storage = WatchMemoryInstallationStorage()
        let setup = NotificationInstallation(
            platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
        )
        _ = try await setup.setNotificationsDesired(true)
        let firstToken = Data([0x02, 0x02])
        _ = try await setup.recordAPNSToken(firstToken)
        _ = try await setup.markRegistered(token: firstToken, revision: 1)

        let api = WatchOutcomeAPIFake()
        await api.holdNextTimeZone()
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos, storage: storage, makeUUID: fixedWatchUUID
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
        let rotatedToken = Data([0x03, 0x03])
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

    @Test("A token waits safely when Watch configuration has not arrived")
    func missingConfiguration() async {
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(),
            installation: NotificationInstallation(
                platform: .watchos,
                storage: WatchMemoryInstallationStorage(),
                makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { nil }, retryImmediately: false)
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.didRegisterForRemoteNotifications(deviceToken: Data([1]))
        #expect(coordinator.registrationState == .missingConfiguration)
    }

    @Test("Foreground delivery is suppressed to one exact reveal and one receipt")
    func foregroundDedupAndAcknowledgement() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api,
            haptics: haptics
        )
        let payload = watchPushPayload(eventID: outcome.id)

        await coordinator.receive(userInfo: payload, isTapped: false)
        await coordinator.receive(userInfo: payload, isTapped: false)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(haptics.played == [.levelUp])
        #expect(await api.markedEventIDs().isEmpty)

        let rendered = try #require(coordinator.presentedOutcome?.canonical)
        await coordinator.didRenderCanonical(rendered)
        await coordinator.didRenderCanonical(rendered)
        #expect(await api.markedEventIDs() == [outcome.id])
    }

    @Test("D4 follow-up: a silent, content-available push triggers the same result sheet and haptic as an alert, while the app is open")
    func silentQuietHoursPushTriggersSameReactionAsAlert() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api,
            haptics: haptics
        )
        // Ollie, 25 Sep: "things inside the app ignore quiet hours." During
        // quiet hours the visible alert is held, so this push carries no
        // `aps.alert` at all (content-available only) — exactly what the
        // silent quiet-hours wake-up sends. Nobody taps one
        // (`isTapped: false`, as the delegate says for every silent push), so
        // it takes the same path as an alert that arrives with the app open.
        let silentPayload = watchSilentPushPayload(eventID: outcome.id)
        await coordinator.receive(userInfo: silentPayload, isTapped: false)

        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(haptics.played == [.levelUp])
    }

    @Test("Malformed routes fall back without fetch, haptic, or receipt")
    func malformedRouteFallback() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api,
            haptics: haptics
        )
        var payload = watchPushPayload(eventID: outcome.id)
        payload["route"] = "unsafe"
        await coordinator.receive(userInfo: payload, isTapped: true)

        #expect(coordinator.presentedOutcome == .routeFallback)
        #expect(await api.outcomeRequestCount() == 0)
        #expect(await api.markedEventIDs().isEmpty)
        #expect(haptics.played.isEmpty)
    }

    /// nt-diary-celebration, DESIGN.md §2: "The Watch gets haptics only" for
    /// a diary tier/diary push — no fetch, no presented outcome, and never
    /// the route-fallback path even though the payload carries no
    /// `event_id`/`route` of the workout-outcome shape at all.
    @Test("A diaryTier push plays a success tap and never touches the outcome route")
    func diaryTierPushPlaysHapticOnly() async throws {
        let api = WatchOutcomeAPIFake(outcomes: [:])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api,
            haptics: haptics
        )
        let payload: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Barbell Diary", "body": "Medium tier complete"]],
            "ironroad": ["kind": "diaryTier", "diary": "barbell", "tier": "medium", "diaryComplete": false]
        ]
        await coordinator.receive(userInfo: payload, isTapped: true)

        #expect(haptics.played == [.diaryTier])
        #expect(coordinator.presentedOutcome == nil)
        #expect(await api.outcomeRequestCount() == 0)
    }

    @Test("A whole-diary push plays the diaryComplete pattern, distinct from a single tier")
    func diaryCompletePushPlaysDistinctHaptic() async throws {
        let api = WatchOutcomeAPIFake(outcomes: [:])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api,
            haptics: haptics
        )
        let payload: [AnyHashable: Any] = [
            "ironroad": ["kind": "diaryTier", "diary": "hills", "tier": "elite", "diaryComplete": true]
        ]
        await coordinator.receive(userInfo: payload, isTapped: true)

        #expect(haptics.played == [.diaryComplete])
    }

    @Test("Connection failure keeps bounded alert text but no outcome authority")
    func connectionFailure() async {
        let id = watchEventID(9)
        let api = WatchOutcomeAPIFake(outcomeErrors: [id: .transport])
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(),
            api: api
        )
        await coordinator.receive(
            userInfo: watchPushPayload(
                eventID: id,
                title: String(repeating: "T", count: 200),
                body: String(repeating: "B", count: 700)
            ),
            isTapped: true
        )
        guard case .connectionRequired(let routedID, let envelope)? =
                coordinator.presentedOutcome else {
            Issue.record("Expected connection fallback")
            return
        }
        #expect(routedID == id)
        #expect(envelope?.title.utf8.count == 128)
        #expect(envelope?.body.utf8.count == 512)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Connection, offline and not-found fallbacks retain validated skill art without receipt authority")
    func fallbackSkillArtDoesNotAcceptCanonicalFacts() async throws {
        let payload = try watchPerSkillPushPayload()
        let eventID = watchEventID(81)
        for mode in 0..<3 {
            let api = WatchOutcomeAPIFake(outcomeErrors: [eventID: mode == 1 ? .transport : .notFound])
            let haptics = WatchHapticFake()
            let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                              api: api, haptics: haptics)
            if mode == 0 { coordinator.configure(clientProvider: { nil }, retryImmediately: false) }
            await coordinator.receive(userInfo: payload, isTapped: true)
            let envelope: WatchNotificationEnvelope?
            switch coordinator.presentedOutcome {
            case .connectionRequired(let id, let value)?:
                #expect(mode != 2)
                #expect(id == eventID)
                envelope = value
            case .unavailable(let id, let value)?:
                #expect(mode == 2)
                #expect(id == eventID)
                envelope = value
            default:
                Issue.record("Expected noncanonical fallback")
                continue
            }
            #expect(envelope?.fallbackIconToken == .skill(.chest))
            #expect(coordinator.presentedOutcome?.canonical == nil)
            #expect(await api.outcomeRequestCount() == (mode == 0 ? 0 : 1))
            #expect(await api.markedEventIDs().isEmpty)
            #expect(haptics.played.isEmpty)
        }
    }

    @Test("A held response from a retired connection cannot replace its successor")
    func oldConnectionCannotPublish() async throws {
        let old = try watchLevelOutcome()
        let new = try watchOrdinaryOutcome()
        let oldAPI = WatchOutcomeAPIFake(outcomes: [old.id: old], holdOutcome: true)
        let newAPI = WatchOutcomeAPIFake(outcomes: [new.id: new])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(
            center: WatchNotificationCenterFake(state: .authorized),
            application: WatchRemoteApplicationFake(), api: oldAPI, haptics: haptics
        )
        let held = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: old.id), isTapped: true) }
        await oldAPI.waitUntilOutcomeHeld()
        coordinator.configure(clientProvider: { newAPI }, retryImmediately: false)
        await coordinator.receive(userInfo: watchPushPayload(eventID: new.id), isTapped: true)
        await oldAPI.releaseOutcome()
        await held.value
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(new))
        #expect(haptics.played == [.success])
        #expect(await oldAPI.markedEventIDs().isEmpty)
    }

    @Test("A digest opens future facts and acknowledges only its rendered receipt")
    func decayDigestIsNeutralAndSeenAfterRender() async throws {
        let digest = try watchDecayDigest()
        let api = WatchOutcomeAPIFake(digests: [digest.id: digest])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        await coordinator.receive(userInfo: watchPushPayload(eventID: digest.id), isTapped: false)
        let rendered = try #require(coordinator.presentedOutcome?.canonical)
        #expect(rendered.item == .decayDigest(digest))
        #expect(coordinator.storedAction(for: rendered) == .viewSkill)
        #expect(haptics.played.isEmpty)
        #expect(await api.markedEventIDs().isEmpty)
        await coordinator.didRenderCanonical(rendered)
        await coordinator.didRenderCanonical(rendered)
        #expect(await api.markedEventIDs() == [digest.id])
    }

    @Test("A correction opens canonical neutral facts and is seen only after rendering")
    func correctionIsNeutral() async throws {
        let correction = try watchCorrection()
        let api = WatchOutcomeAPIFake(corrections: [correction.id: correction])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        await coordinator.receive(userInfo: watchPushPayload(eventID: correction.id), isTapped: false)
        let rendered = try #require(coordinator.presentedOutcome?.canonical)
        #expect(rendered.item == .correction(correction))
        #expect(haptics.played.isEmpty)
        #expect(await api.markedEventIDs().isEmpty)
        await coordinator.didRenderCanonical(rendered)
        await coordinator.didRenderCanonical(rendered)
        #expect(await api.markedEventIDs() == [correction.id])
    }

    @Test("Same event ID on another read scope requires its own captured render")
    func sameIDAcrossScopes() async throws {
        let outcome = try watchLevelOutcome()
        let correction = try watchCorrection(id: outcome.id)
        let old = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let current = WatchOutcomeAPIFake(corrections: [correction.id: correction])
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: old)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        let oldRender = try #require(coordinator.presentedOutcome?.canonical)
        #expect(coordinator.storedAction(for: oldRender) == .viewLevels)
        await coordinator.didRenderCanonical(oldRender)
        coordinator.configure(clientProvider: { current }, retryImmediately: false,
                              connection: .init(readScope: "other", configurationVersion: 1))
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        let newRender = try #require(coordinator.presentedOutcome?.canonical)
        #expect(newRender.id != oldRender.id)
        #expect(coordinator.storedAction(for: oldRender) == nil)
        #expect(coordinator.storedAction(for: newRender) == .viewLevels)
        await coordinator.didRenderCanonical(oldRender)
        #expect(await current.markedEventIDs().isEmpty)
        await coordinator.didRenderCanonical(newRender)
        #expect(await old.markedEventIDs() == [outcome.id])
        #expect(await current.markedEventIDs() == [outcome.id])
    }

    @Test("The real Watch app sheet renders its captured correction before acknowledging it")
    func actualWatchSheetAcknowledgesRenderedCorrection() async throws {
        let correction = try watchCorrection(id: watchEventID(71))
        let api = WatchOutcomeAPIFake(corrections: [correction.id: correction])
        let coordinator = WatchNotificationCoordinator.shared
        coordinator.configure(clientProvider: { api }, retryImmediately: false,
                              connection: .init(readScope: "watch-hosted-render", configurationVersion: 0))
        defer { coordinator.configure(clientProvider: { nil }, retryImmediately: false) }
        #expect(await api.markedEventIDs().isEmpty)
        await coordinator.receive(userInfo: watchPushPayload(eventID: correction.id), isTapped: true)
        // No direct didRenderCanonical call: only the real App's sheet task
        // can acknowledge this canonical result.
        for _ in 0..<400 {
            if await api.markedEventIDs() == [correction.id] { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(await api.markedEventIDs() == [correction.id])
        let captured = try #require(coordinator.presentedOutcome?.canonical)
        #expect(coordinator.storedAction(for: captured) == .viewLevels)
        // A bounded capture window lets the host export the actual Simulator
        // screen, which ImageRenderer cannot do for Watch ScrollViews.
        print("WATCH_CORRECTION_VISUAL_READY")
        fflush(nil)
        try await Task.sleep(for: .seconds(3))
    }

    @Test("Captured Watch renders are retired by changed content and connection scope")
    func renderOwnershipIncludesCanonicalContent() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: api)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
        let original = try #require(coordinator.presentedOutcome?.canonical)
        #expect(coordinator.isCurrentPresentation(original))
        let changed = WatchCanonicalPresentation(
            item: .outcome(try watchCurrentStatsOutcome(id: outcome.id)),
            generation: original.generation, id: original.id)
        coordinator.presentedOutcome = .canonical(changed)
        #expect(!coordinator.isCurrentPresentation(original))
        #expect(coordinator.isCurrentPresentation(changed))
        #expect(coordinator.storedAction(for: original) == nil)
        #expect(coordinator.storedAction(for: changed) == .viewWorkout)
        await coordinator.didRenderCanonical(original)
        #expect(await api.markedEventIDs().isEmpty)
        coordinator.configure(clientProvider: { api }, retryImmediately: false,
                              connection: .init(readScope: "replacement-message-scope", configurationVersion: 1))
        #expect(!coordinator.isCurrentPresentation(changed))
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("A native Watch notification preview cannot fetch, celebrate or acknowledge canonical state")
    func notificationPreviewDoesNotAcceptCanonicalState() async throws {
        let api = WatchOutcomeAPIFake(outcomes: [watchEventID(81): try watchMaximumLevelOutcome(id: watchEventID(81))])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        let notification = WatchLevelUpNotificationState()
        notification.receive(try watchLevelUpNotificationContent())
        #expect(notification.preview?.eventID == watchEventID(81))
        #expect(coordinator.presentedOutcome == nil)
        #expect(await api.outcomeRequestCount() == 0)
        #expect(await api.markedEventIDs().isEmpty)
        #expect(haptics.played.isEmpty)
        // The existing native action still uses the normal canonical route.
        await coordinator.receive(userInfo: try watchLevelUpNotificationContent().userInfo, isTapped: true)
        #expect(await api.outcomeRequestCount() == 1)
        #expect(coordinator.presentedOutcome?.canonical?.item.id == watchEventID(81))
        #expect(await api.markedEventIDs().isEmpty)
        #expect(haptics.played == [.levelUp])
    }

    @Test("The real Watch app mounts the parchment with its captured render receipt")
    func actualWatchSheetShowsLevelUp() async throws {
        let outcome = try watchMaximumLevelOutcome(id: watchEventID(83))
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = WatchNotificationCoordinator.shared
        coordinator.configure(clientProvider: { api }, retryImmediately: false,
                              connection: .init(readScope: "watch-hosted-parchment", configurationVersion: 0))
        defer { coordinator.configure(clientProvider: { nil }, retryImmediately: false) }
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
        for _ in 0..<400 {
            if await api.markedEventIDs() == [outcome.id] { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(await api.markedEventIDs() == [outcome.id])
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        print("WATCH_PARCHMENT_VISUAL_READY")
        fflush(nil)
        // The external Simulator driver captures the actual message-only
        // scroll view and can use the normal native close control.
        try await Task.sleep(for: .seconds(12))
    }

    @Test("Missing-client foreground fallback recovers without poisoning deduplication")
    func missingClientRecovers() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: api)
        var connected = false
        coordinator.configure(clientProvider: { connected ? api : nil }, retryImmediately: false)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        #expect(coordinator.presentedOutcome?.canonical == nil)
        connected = true
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(await api.outcomeRequestCount() == 1)
    }

    @Test("A notice for a result opened by hand leaves its page as it is")
    func noticeForAResultOpenedByHand() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome]), haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: api, haptics: haptics)
        await coordinator.openResult(eventID: outcome.id)
        let shown = try #require(coordinator.presentedOutcome?.id)
        // One for each level gained, and the page may have the player's chest open on top of it.
        for _ in 0..<2 {
            await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        }
        #expect(coordinator.presentedOutcome?.id == shown, "Another ID closes the page and opens it again.")
        #expect(await api.outcomeRequestCount() == 1)
        #expect(haptics.played == [.levelUp])
        // A notice the player taps opens it, whatever was opened before.
        coordinator.presentedOutcome = nil
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
    }

    @Test("A notice nobody tapped, for a result that cannot be read, takes away no result on show",
          arguments: [WorkoutOutcomeClientError.transport, .notFound])
    func failedNoticeLeavesTheResultOnShow(error: WorkoutOutcomeClientError) async throws {
        let outcome = try watchLevelOutcome(), other = watchEventID(98)
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], outcomeErrors: [other: error])
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: api)
        await coordinator.openResult(eventID: outcome.id)
        let shown = try #require(coordinator.presentedOutcome?.id)
        await coordinator.receive(userInfo: watchPushPayload(eventID: other), isTapped: false)
        #expect(coordinator.presentedOutcome?.id == shown)
        // Tapped, it is what the player asked for, and they are told.
        await coordinator.receive(userInfo: watchPushPayload(eventID: other), isTapped: true)
        #expect(coordinator.presentedOutcome != nil && coordinator.presentedOutcome?.canonical == nil)
    }

    @Test("The Watch foreground refresh retries a rendered receipt without its view")
    func foregroundRefreshRetriesReceipt() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        await api.setReceiptError(.transport)
        let coordinator = makeCoordinator(center: .init(state: .denied), application: .init(), api: api)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
        await coordinator.didRenderCanonical(try #require(coordinator.presentedOutcome?.canonical))
        #expect(coordinator.receiptSyncMessage != nil)
        coordinator.presentedOutcome = nil
        await api.setReceiptError(nil)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(await api.markedEventIDs() == [outcome.id, outcome.id])
        #expect(coordinator.receiptSyncMessage == nil)
        #expect(coordinator.presentedOutcome == nil)
    }

    @Test("A wrong canonical event ID has no authority or haptic")
    func mismatchedCanonicalID() async throws {
        let outcome = try watchLevelOutcome()
        let requested = watchEventID(99)
        let api = WatchOutcomeAPIFake(outcomes: [requested: outcome])
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        await coordinator.receive(userInfo: watchPushPayload(eventID: requested), isTapped: true)
        #expect(coordinator.presentedOutcome?.canonical == nil)
        #expect(haptics.played.isEmpty)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("A cancelled caller cannot publish a response from a cancellation-ignoring client")
    func cancelledFetchCannotPublish() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true)
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        let task = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false) }
        await api.waitUntilOutcomeHeld()
        task.cancel()
        await api.releaseOutcome()
        await task.value
        #expect(coordinator.presentedOutcome == nil)
        #expect(haptics.played.isEmpty)
    }

    @Test("A new foreground request replaces a cancelled same-ID read before its late completion")
    func cancelledSameIDCanRetryImmediately() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true)
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        let old = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false) }
        await api.waitUntilOutcomeHeld()
        old.cancel()
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        #expect(await api.outcomeRequestCount() == 2)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        let acceptedID = coordinator.presentedOutcome?.id
        await api.releaseOutcome()
        await old.value
        #expect(coordinator.presentedOutcome?.id == acceptedID)
        #expect(haptics.played == [.levelUp])
    }

    @Test("A live duplicate joined before the original caller cancels still receives its result")
    func joinedBeforeOriginalCancellation() async throws {
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true)
        let haptics = WatchHapticFake()
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(),
                                          api: api, haptics: haptics)
        let old = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false) }
        await api.waitUntilOutcomeHeld()
        var joining = false
        let current = Task { @MainActor in
            joining = true
            await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        }
        while !joining { await Task.yield() }
        old.cancel()
        await api.releaseOutcome()
        await old.value
        await current.value
        #expect(await api.outcomeRequestCount() == 1)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(haptics.played == [.levelUp])
    }

    @Test("Old receipt completion cannot erase a current retry after key or scope rotation", arguments: [false, true])
    func receiptOwnership(changesReadScope: Bool) async throws {
        let outcome = try watchLevelOutcome()
        let old = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdReceipt: true)
        let current = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        await current.setReceiptError(.transport)
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: old)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
        let captured = try #require(coordinator.presentedOutcome?.canonical)
        let oldReceipt = Task { await coordinator.didRenderCanonical(captured) }
        await old.waitUntilReceiptHeld()
        coordinator.configure(clientProvider: { current }, retryImmediately: false,
                              connection: .init(readScope: changesReadScope ? "other" : "isolated", configurationVersion: 1))
        if changesReadScope {
            await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: true)
            await coordinator.didRenderCanonical(try #require(coordinator.presentedOutcome?.canonical))
        } else {
            await coordinator.retryPendingReceipts()
        }
        let message = try #require(coordinator.receiptSyncMessage)
        await old.releaseReceipt()
        await oldReceipt.value
        #expect(coordinator.receiptSyncMessage == message)
        await current.setReceiptError(nil)
        await coordinator.retryPendingReceipts()
        #expect(await current.markedEventIDs() == [outcome.id, outcome.id])
        #expect(coordinator.receiptSyncMessage == nil)
    }

    @Test("The actual Settings observer retires a held read on saved credential changes")
    func savedSettingsRetiresRead() async throws {
        let outcome = try watchLevelOutcome()
        let old = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true)
        let current = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let suite = "watch-receipt-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
                                          loadsStoredValues: false, bundledCredentials: { _ in nil })
        #expect(applyWatchPhoneFixture(settings, serverURLString: "https://watch-fixture.invalid", readKey: "old-fixture-read",
                              notificationWriteKey: "fixture-notification"))
        let coordinator = makeCoordinator(center: .init(state: .authorized), application: .init(), api: old)
        coordinator.configure(settings: settings, clientFactory: { _, key, _ in
            key == "old-fixture-read" ? old : current
        }, retryImmediately: false)
        let task = Task { await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false) }
        await old.waitUntilOutcomeHeld()
        #expect(applyWatchPhoneFixture(settings, serverURLString: "https://watch-fixture.invalid", readKey: "new-fixture-read",
                              notificationWriteKey: "fixture-notification"))
        await old.releaseOutcome()
        await task.value
        #expect(coordinator.presentedOutcome == nil)
        await coordinator.receive(userInfo: watchPushPayload(eventID: outcome.id), isTapped: false)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        #expect(await current.outcomeRequestCount() == 1)
    }

    @Test("When the player signs out on the iPhone, the Watch clears its notices and stops asking for more")
    func followsSignOut() async throws {
        let suite = "watch-sign-out-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
                                          loadsStoredValues: false, bundledCredentials: { _ in nil })
        let center = WatchNotificationCenterFake(state: .authorized), application = WatchRemoteApplicationFake()
        let api = WatchOutcomeAPIFake()
        let coordinator = makeCoordinator(center: center, application: application, api: api)
        coordinator.configure(settings: settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        #expect(!settings.isSignedOut)
        #expect(applyWatchPhoneFixture(settings, serverURLString: "https://watch-fixture.invalid", readKey: "fixture-read",
                                       notificationWriteKey: "fixture-notification"))
        #expect(!settings.isSignedOut)
        await coordinator.refreshAuthorizationAndRegistration()
        #expect(application.registrationCount == 1 && center.removalCount == 0)

        #expect(applyWatchPhoneFixture(settings, serverURLString: "", readKey: "", notificationWriteKey: ""))
        #expect(settings.isSignedOut)
        #expect(settings.configuration == nil)
        #expect(application.unregistrationCount == 1)
        #expect(center.removalCount == 1)
        await coordinator.refreshAuthorizationAndRegistration()
        await coordinator.retryRegistration()
        #expect(application.registrationCount == 1)
    }

    private func makeCoordinator(
        center: WatchNotificationCenterFake,
        application: WatchRemoteApplicationFake,
        api: WatchOutcomeAPIFake,
        haptics: WatchHapticFake = WatchHapticFake()
    ) -> WatchNotificationCoordinator {
        let coordinator = WatchNotificationCoordinator(
            center: center,
            application: application,
            haptics: haptics,
            installation: NotificationInstallation(
                platform: .watchos,
                storage: WatchMemoryInstallationStorage(),
                makeUUID: fixedWatchUUID
            ),
            environmentProvider: { .sandbox },
            appVersion: "1.0"
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        return coordinator
    }
}

actor WatchOutcomeAPIFake: WatchWorkoutOutcomeAPI {
    struct RegistrationCall: Sendable, Equatable {
        let installationID: String
        let platform: NotificationPushPlatform
        let token: Data
        let expectedRevision: Int?
    }

    struct TimeZoneCall: Sendable, Equatable {
        let installationID: String
        let platform: NotificationPushPlatform
        let timeZone: String
    }

    private let items: [String: ProgressionInboxItem]
    private let outcomeErrors: [String: WorkoutOutcomeClientError]
    private var outcomeRequests = 0
    private var marked: [String] = []
    private var registrations: [RegistrationCall] = []
    private var timeZoneRequests: [TimeZoneCall] = []
    private var timeZoneFailuresRemaining = 0
    private var timeZoneNotFoundRemaining = 0
    private var holdTimeZone = false
    private var heldTimeZone: CheckedContinuation<Void, Never>?
    private var timeZoneWaiters: [CheckedContinuation<Void, Never>] = []
    private var serverRegistration: PushServerRegistration<NotificationPushEnvironment>?
    private var registrationReads = 0
    private var registrationReadFailuresRemaining = 0
    private var registerFailuresRemaining = 0
    private var registerNotFoundRemaining = 0
    private var holdRegistrationRead = false
    private var heldRegistrationRead: CheckedContinuation<Void, Never>?
    private var registrationReadWaiters: [CheckedContinuation<Void, Never>] = []
    private var holdOutcome: Bool
    private var heldOutcome: CheckedContinuation<Void, Never>?
    private var outcomeWaiters: [CheckedContinuation<Void, Never>] = []
    private let holdReceipt: Bool
    private var heldReceipt: CheckedContinuation<Void, Never>?
    private var receiptWaiters: [CheckedContinuation<Void, Never>] = []
    private var receiptError: WorkoutOutcomeClientError?

    init(
        outcomes: [String: WorkoutOutcomePayload] = [:],
        corrections: [String: CorrectionOutcomePayload] = [:],
        digests: [String: DecayDigestOutcomePayload] = [:],
        outcomeErrors: [String: WorkoutOutcomeClientError] = [:],
        holdOutcome: Bool = false,
        holdReceipt: Bool = false
    ) {
        self.items = outcomes.mapValues(ProgressionInboxItem.outcome)
            .merging(corrections.mapValues(ProgressionInboxItem.correction)) { _, correction in correction }
            .merging(digests.mapValues(ProgressionInboxItem.decayDigest)) { _, digest in digest }
        self.outcomeErrors = outcomeErrors
        self.holdOutcome = holdOutcome
        self.holdReceipt = holdReceipt
    }

    func inboxItem(eventID: String) async throws -> ProgressionInboxItem {
        outcomeRequests += 1
        if holdOutcome {
            holdOutcome = false
            await withCheckedContinuation { continuation in
                heldOutcome = continuation
                outcomeWaiters.forEach { $0.resume() }
                outcomeWaiters.removeAll()
            }
        }
        if let error = outcomeErrors[eventID] { throw error }
        guard let item = items[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        return item
    }

    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem {
        marked.append(eventID)
        if holdReceipt {
            await withCheckedContinuation { continuation in
                heldReceipt = continuation
                receiptWaiters.forEach { $0.resume() }
                receiptWaiters.removeAll()
            }
        }
        if let receiptError { throw receiptError }
        guard let item = items[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        switch item {
        case .outcome(let outcome): return .outcome(watchOutcomeCopy(outcome, seenAt: Date(timeIntervalSince1970: 2_000)))
        case .correction(let correction):
            return .correction(CorrectionOutcomePayload(
                id: correction.id, cause: correction.cause, sourceWorkoutID: correction.sourceWorkoutID,
                occurredAt: correction.occurredAt, finalizedAt: correction.finalizedAt,
                skills: correction.skills, presentation: correction.presentation,
                seenAt: Date(timeIntervalSince1970: 2_000)))
        case .decayDigest(let digest):
            return .decayDigest(DecayDigestOutcomePayload(id: digest.id,
                occurredAt: digest.occurredAt, finalizedAt: digest.finalizedAt, forecastAt: digest.forecastAt,
                skills: digest.skills, presentation: digest.presentation,
                seenAt: digest.finalizedAt.addingTimeInterval(10)))
        }
    }

    func registerPush(
        installationID: String,
        platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment,
        token: Data,
        expectedRevision: Int?,
        appVersion: String
    ) throws -> DevicePushRegistrationResult {
        registrations.append(.init(
            installationID: installationID,
            platform: platform,
            token: token,
            expectedRevision: expectedRevision
        ))
        if registerFailuresRemaining > 0 {
            registerFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        if registerNotFoundRemaining > 0 {
            registerNotFoundRemaining -= 1
            return .notFound
        }
        return .updated(try watchRegistrationPayload(
            installationID: installationID,
            platform: platform,
            environment: environment,
            revision: (expectedRevision ?? 0) + 1,
            appVersion: appVersion
        ))
    }

    func disablePush(
        installationID: String,
        platform: NotificationPushPlatform,
        token: Data,
        expectedRevision: Int
    ) -> DevicePushDisableResult {
        .disabled
    }

    func updateTimeZone(
        installationID: String,
        platform: NotificationPushPlatform,
        timeZone: String
    ) async throws -> Bool {
        timeZoneRequests.append(.init(
            installationID: installationID,
            platform: platform,
            timeZone: timeZone
        ))
        if holdTimeZone {
            holdTimeZone = false
            await withCheckedContinuation { continuation in
                heldTimeZone = continuation
                timeZoneWaiters.forEach { $0.resume() }
                timeZoneWaiters.removeAll()
            }
        }
        if timeZoneFailuresRemaining > 0 {
            timeZoneFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        if timeZoneNotFoundRemaining > 0 {
            timeZoneNotFoundRemaining -= 1
            return false
        }
        return true
    }

    /// Until a test says what it holds, this is a server without the route.
    func pushRegistration(
        installationID: String,
        platform: NotificationPushPlatform
    ) async throws -> PushServerRegistration<NotificationPushEnvironment> {
        registrationReads += 1
        let held = serverRegistration
        if holdRegistrationRead {
            holdRegistrationRead = false
            await withCheckedContinuation { continuation in
                heldRegistrationRead = continuation
                registrationReadWaiters.forEach { $0.resume() }
                registrationReadWaiters.removeAll()
            }
        }
        if registrationReadFailuresRemaining > 0 {
            registrationReadFailuresRemaining -= 1
            throw WorkoutOutcomeClientError.transport
        }
        guard let held else { throw WorkoutOutcomeClientError.notFound }
        return held
    }

    func setServerRegistration(_ registration: PushServerRegistration<NotificationPushEnvironment>) {
        serverRegistration = registration
    }
    func registrationReadCount() -> Int { registrationReads }
    func setRegistrationReadFailures(_ count: Int) { registrationReadFailuresRemaining = count }
    func holdNextRegistrationRead() { holdRegistrationRead = true }
    func waitUntilRegistrationReadHeld() async {
        if heldRegistrationRead != nil { return }
        await withCheckedContinuation { registrationReadWaiters.append($0) }
    }
    func releaseRegistrationRead() {
        heldRegistrationRead?.resume()
        heldRegistrationRead = nil
    }

    func setTimeZoneNotFound(_ count: Int) {
        timeZoneNotFoundRemaining = count
    }

    func setTimeZoneFailures(_ count: Int) {
        timeZoneFailuresRemaining = count
    }

    func setRegisterFailures(_ count: Int) {
        registerFailuresRemaining = count
    }

    /// The server's own "no registration" to the next `count` uploads.
    func setRegisterNotFound(_ count: Int) {
        registerNotFoundRemaining = count
    }

    // Mirrors `holdOutcome`/`waitUntilOutcomeHeld`/`releaseOutcome` above:
    // suspends the in-flight `updateTimeZone` call so a test can drive a
    // concurrent event (such as a token finishing registration) while the
    // report is still awaiting its response, then let it complete.
    func holdNextTimeZone() { holdTimeZone = true }
    func waitUntilTimeZoneHeld() async {
        if heldTimeZone != nil { return }
        await withCheckedContinuation { timeZoneWaiters.append($0) }
    }
    func releaseTimeZone() {
        heldTimeZone?.resume()
        heldTimeZone = nil
    }

    func outcomeRequestCount() -> Int { outcomeRequests }
    func markedEventIDs() -> [String] { marked }
    func registrationCalls() -> [RegistrationCall] { registrations }
    func timeZoneCalls() -> [TimeZoneCall] { timeZoneRequests }
    func waitUntilOutcomeHeld() async {
        if heldOutcome != nil { return }
        await withCheckedContinuation { outcomeWaiters.append($0) }
    }
    func releaseOutcome() {
        heldOutcome?.resume()
        heldOutcome = nil
    }
    func setReceiptError(_ error: WorkoutOutcomeClientError?) { receiptError = error }
    func waitUntilReceiptHeld() async {
        if heldReceipt != nil { return }
        await withCheckedContinuation { receiptWaiters.append($0) }
    }
    func releaseReceipt() { heldReceipt?.resume(); heldReceipt = nil }
}

@MainActor
final class WatchNotificationCenterFake: WatchNotificationCenterClient {
    var state: WatchNotificationAuthorizationState
    let stateAfterRequest: WatchNotificationAuthorizationState
    let unrelatedPhoneState: WatchNotificationAuthorizationState?
    private(set) var categoryRegistrationCount = 0
    private(set) var permissionRequestCount = 0

    init(
        state: WatchNotificationAuthorizationState,
        stateAfterRequest: WatchNotificationAuthorizationState? = nil,
        unrelatedPhoneState: WatchNotificationAuthorizationState? = nil
    ) {
        self.state = state
        self.stateAfterRequest = stateAfterRequest ?? state
        self.unrelatedPhoneState = unrelatedPhoneState
    }

    func registerPhaseOneCategories() { categoryRegistrationCount += 1 }
    func authorizationState() async -> WatchNotificationAuthorizationState { state }
    func requestAuthorization() async throws -> Bool {
        permissionRequestCount += 1
        state = stateAfterRequest
        return state.permitsDelivery
    }
    private(set) var removalCount = 0
    func removeDelivered() { removalCount += 1 }
}

@MainActor
final class WatchRemoteApplicationFake: WatchRemoteNotificationApplication {
    var isInBackground = false
    private(set) var registrationCount = 0
    func registerForRemoteNotifications() { registrationCount += 1 }
    private(set) var unregistrationCount = 0
    func unregisterForRemoteNotifications() { unregistrationCount += 1 }
}

@MainActor
final class WatchHapticFake: WatchHapticPlaying {
    private(set) var played: [WatchOutcomeHaptic] = []
    func play(_ haptic: WatchOutcomeHaptic) {
        if haptic != .none { played.append(haptic) }
    }
}

actor WatchMemoryInstallationStorage: NotificationInstallationStorage {
    private var values: [String: Data] = [:]
    func load(account: String) -> Data? { values[account] }
    func store(_ data: Data, account: String) { values[account] = data }
    func accounts() -> [String] { Array(values.keys) }
}

private let fixedWatchUUID: @Sendable () -> UUID = {
    UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
}

func watchPushPayload(
    eventID: String,
    title: String = "Level up!",
    body: String = "Chest reached level 4."
) -> [AnyHashable: Any] {
    [
        "schema_version": 1,
        "event_id": eventID,
        "route": "workout_outcome",
        "aps": ["alert": ["title": title, "body": body]]
    ]
}

/// D4 follow-up (Ollie, 25 Sep): the silent quiet-hours wake-up — exactly
/// what `APNsPushProvider` sends for a `.silentBackground` claim. No
/// `alert`/`sound`/`badge`, only `content-available`; `route`/`event_id`/
/// `schema_version` are what `receive` actually needs to fetch and react.
private func watchSilentPushPayload(eventID: String) -> [AnyHashable: Any] {
    [
        "schema_version": 1,
        "event_id": eventID,
        "route": "workout_outcome",
        "aps": ["category": "IRONROAD_LEVEL_UP_V1", "content-available": 1]
    ]
}

private func watchRegistrationPayload(
    installationID: String,
    platform: NotificationPushPlatform,
    environment: NotificationPushEnvironment,
    revision: Int,
    appVersion: String
) throws -> DevicePushRegistrationPayload {
    let object: [String: Any] = [
        "schemaVersion": 1,
        "installationID": installationID,
        "platform": platform.rawValue,
        "environment": environment.rawValue,
        "topic": platform.topic,
        "revision": revision,
        "enabled": true,
        "appVersion": appVersion
    ]
    return try APIJSONCoding.decode(
        DevicePushRegistrationPayload.self,
        from: JSONSerialization.data(withJSONObject: object)
    )
}
