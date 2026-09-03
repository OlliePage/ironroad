import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch notification coordinator")
struct WatchNotificationCoordinatorTests {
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
            .workoutSummary, .levelUp, .rewardReady, .decayWarning
        ])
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

        await coordinator.receive(userInfo: payload, isForeground: true)
        await coordinator.receive(userInfo: payload, isForeground: true)
        #expect(coordinator.presentedOutcome == .canonical(outcome))
        #expect(await api.outcomeRequestCount() == 1)
        #expect(haptics.played == [.levelUp])
        #expect(await api.markedEventIDs().isEmpty)

        await coordinator.didRenderCanonical(outcome)
        await coordinator.didRenderCanonical(outcome)
        #expect(await api.markedEventIDs() == [outcome.id])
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
        await coordinator.receive(userInfo: payload, isForeground: false)

        #expect(coordinator.presentedOutcome == .routeFallback)
        #expect(await api.outcomeRequestCount() == 0)
        #expect(await api.markedEventIDs().isEmpty)
        #expect(haptics.played.isEmpty)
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
            isForeground: false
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

    private let outcomes: [String: WorkoutOutcomePayload]
    private let outcomeErrors: [String: WorkoutOutcomeClientError]
    private var outcomeRequests = 0
    private var marked: [String] = []
    private var registrations: [RegistrationCall] = []

    init(
        outcomes: [String: WorkoutOutcomePayload] = [:],
        outcomeErrors: [String: WorkoutOutcomeClientError] = [:]
    ) {
        self.outcomes = outcomes
        self.outcomeErrors = outcomeErrors
    }

    func outcome(eventID: String) throws -> WorkoutOutcomePayload {
        outcomeRequests += 1
        if let error = outcomeErrors[eventID] { throw error }
        guard let outcome = outcomes[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        return outcome
    }

    func markSeen(eventID: String) throws -> WorkoutOutcomePayload {
        marked.append(eventID)
        guard let outcome = outcomes[eventID] else {
            throw WorkoutOutcomeClientError.notFound
        }
        return watchOutcomeCopy(
            outcome,
            seenAt: Date(timeIntervalSince1970: 2_000)
        )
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

    func outcomeRequestCount() -> Int { outcomeRequests }
    func markedEventIDs() -> [String] { marked }
    func registrationCalls() -> [RegistrationCall] { registrations }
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
}

@MainActor
final class WatchRemoteApplicationFake: WatchRemoteNotificationApplication {
    private(set) var registrationCount = 0
    func registerForRemoteNotifications() { registrationCount += 1 }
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

private func watchPushPayload(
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
