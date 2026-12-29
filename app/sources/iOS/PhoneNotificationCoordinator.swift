import Combine
import Foundation
import IronroadCore
import UIKit
@preconcurrency import UserNotifications

enum PhoneNotificationAuthorizationState: Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral

    var displayName: String {
        switch self {
        case .notDetermined: "Not enabled"
        case .denied: "Denied"
        case .authorized: "Allowed"
        case .provisional: "Delivered quietly"
        case .ephemeral: "Temporarily allowed"
        }
    }

    var permitsDelivery: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        case .notDetermined, .denied: false
        }
    }

    var needsSystemSettings: Bool {
        switch self {
        case .denied, .provisional, .ephemeral: true
        case .notDetermined, .authorized: false
        }
    }
}

enum PhoneNotificationRegistrationState: Sendable, Equatable {
    case idle
    case awaitingAppleToken
    case syncing
    case registered
    case disabled
    case unavailableBuild
    case retryRequired

    func offersRetry(authorization: PhoneNotificationAuthorizationState) -> Bool {
        guard authorization.permitsDelivery else { return false }
        return self == .registered || self == .retryRequired
    }

    var displayName: String {
        switch self {
        case .idle: "Not started"
        case .awaitingAppleToken: "Waiting for Apple"
        case .syncing: "Registering"
        case .registered: "Registered"
        case .disabled: "Disabled"
        case .unavailableBuild: "Unavailable in this build"
        case .retryRequired: "Registration needs retry"
        }
    }
}

struct PhoneNotificationCategoryDefinition: Sendable, Equatable {
    let identifier: WorkoutOutcomeCategoryIdentifier
    let actionIdentifier: WorkoutOutcomeActionIdentifier
    let actionTitle: String
}

enum PhoneNotificationCategories {
    static let phaseOne: [PhoneNotificationCategoryDefinition] = [
        .init(
            identifier: .workoutSummary,
            actionIdentifier: .viewWorkout,
            actionTitle: "Open"
        ),
        .init(
            identifier: .levelUp,
            actionIdentifier: .viewLevels,
            actionTitle: "Open"
        ),
        .init(
            identifier: .rewardReady,
            actionIdentifier: .openLoot,
            actionTitle: "Open"
        ),
        .init(
            identifier: .equipmentFound,
            actionIdentifier: .viewEquipment,
            actionTitle: "View item"
        ),
        .init(
            identifier: .decayWarning,
            actionIdentifier: .viewSkill,
            actionTitle: "Open"
        ),
        .init(
            identifier: .correction,
            actionIdentifier: .viewLevels,
            actionTitle: "Open"
        )
    ]
}

enum PhonePushBuildEnvironment {
    static func current(
        bundle: Bundle = .main,
        fileManager: FileManager = .default,
        processInfo: ProcessInfo = .processInfo
    ) -> NotificationPushEnvironment? {
        guard processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              fileManager.fileExists(
                  atPath: bundle.bundleURL
                      .appendingPathComponent("_CodeSignature/CodeResources")
                      .path
              ) else { return nil }
        return NotificationPushEnvironment(
            apsEnvironment: bundle.object(
                forInfoDictionaryKey: "IronroadAPSEnvironment"
            ) as? String
        )
    }
}

@MainActor
protocol PhoneNotificationCenterClient: AnyObject {
    func registerPhaseOneCategories()
    func authorizationState() async -> PhoneNotificationAuthorizationState
    func requestAuthorization() async throws -> Bool
    /// Takes this app's notices off the lock screen and Notification Centre.
    func removeDelivered()
}

@MainActor
protocol PhoneRemoteNotificationApplication: AnyObject {
    /// True while the app runs unseen, such as when the system starts it for
    /// work in the background.
    var isInBackground: Bool { get }
    func registerForRemoteNotifications()
    /// Has Apple stop delivering here, whatever a server still sends.
    func unregisterForRemoteNotifications()
}

@MainActor
final class SystemPhoneNotificationCenter: PhoneNotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func registerPhaseOneCategories() {
        center.setNotificationCategories(Self.categories())
    }

    static func categories() -> Set<UNNotificationCategory> {
        Set(PhoneNotificationCategories.phaseOne.map {
            let action = UNNotificationAction(
                identifier: $0.actionIdentifier.rawValue,
                title: $0.actionTitle,
                options: [.foreground]
            )
            return UNNotificationCategory(
                identifier: $0.identifier.rawValue,
                actions: $0.identifier == .levelUp ? [] : [action],
                intentIdentifiers: [],
                options: []
            )
        })
    }

    func authorizationState() async -> PhoneNotificationAuthorizationState {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func removeDelivered() { center.removeAllDeliveredNotifications() }
}

@MainActor
final class SystemPhoneRemoteNotificationApplication:
    PhoneRemoteNotificationApplication
{
    var isInBackground: Bool { UIApplication.shared.applicationState == .background }

    func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    func unregisterForRemoteNotifications() {
        UIApplication.shared.unregisterForRemoteNotifications()
    }
}

@MainActor
final class PhoneNotificationCoordinator: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any PhoneWorkoutOutcomeAPI)?
    typealias EnvironmentProvider = @MainActor () -> NotificationPushEnvironment?

    static let shared = PhoneNotificationCoordinator(
        center: SystemPhoneNotificationCenter(),
        application: SystemPhoneRemoteNotificationApplication(),
        installation: NotificationInstallation(platform: .ios),
        environmentProvider: { PhonePushBuildEnvironment.current() },
        appVersion: Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0",
        inbox: PhoneOutcomeInbox(receiptPersistence: PhoneOutcomeReceiptPersistence(),
            notificationArchive: .persistent(), recordedRuns: { RecordedRuns.shared.ids })
    )

    @Published private(set) var authorizationState:
        PhoneNotificationAuthorizationState = .notDetermined
    @Published private(set) var registrationState:
        PhoneNotificationRegistrationState = .idle
    @Published private(set) var registrationMessage: String?
    @Published private(set) var preferences: NotificationPreferenceSet = .defaults
    @Published private(set) var preferenceRevision: Int?
    /// The switches as the server last gave them.
    private var savedPreferences: NotificationPreferenceSet = .defaults
    var hasUnsavedPreferences: Bool { preferenceRevision != nil && preferences != savedPreferences }
    @Published private(set) var preferenceMessage: String?
    @Published private(set) var hasPreferenceConflict = false
    @Published private(set) var isLoadingPreferences = false

    let inbox: PhoneOutcomeInbox

    private let center: any PhoneNotificationCenterClient
    private let application: any PhoneRemoteNotificationApplication
    private let installation: NotificationInstallation
    private let environmentProvider: EnvironmentProvider
    private let appVersion: String
    private var clientProvider: ClientProvider = { nil }
    private var registrationIdentityProvider: PhoneOutcomeInbox.IdentityProvider = { .isolated }
    private var isConfigured = false
    private var configurationObservation: AnyCancellable?
    /// Nobody plays on this iPhone, so nothing should be delivered to it.
    private var isSignedOut: @MainActor () -> Bool = { false }
    /// Says when a different person has signed in, and is told once the server
    /// may know this device by a new name.
    private weak var settings: ConnectionSettings?
    private var pendingDeliveries: [PendingDelivery] = []
    private var isSynchronizing = false
    private var synchronizationRequested = false
    /// Consumed before awaiting the probe so a later explicit Retry remains
    /// pending even when an older request is still in flight.
    private var registrationRetryRequested = false
    /// Once per launch the report goes out even when the zone is unchanged:
    /// a 404 tells this device that the server no longer holds an enabled
    /// registration for it (the server disables one silently when Apple
    /// rejects its token). `serverCheck` covers the rest.
    private var hasProbedServerThisLaunch = false
    private var hasRecoveredRegistrationThisLaunch = false
    private var serverCheck = PushRegistrationCheck()

    private struct PendingDelivery {
        let userInfo: [AnyHashable: Any]
        let origin: PhoneOutcomeDeliveryOrigin
        let receivedAt: Date
    }

    init(
        center: any PhoneNotificationCenterClient,
        application: any PhoneRemoteNotificationApplication,
        installation: NotificationInstallation,
        environmentProvider: @escaping EnvironmentProvider,
        appVersion: String,
        inbox: PhoneOutcomeInbox? = nil
    ) {
        self.center = center
        self.application = application
        self.installation = installation
        self.environmentProvider = environmentProvider
        self.appVersion = appVersion
        self.inbox = inbox ?? PhoneOutcomeInbox()
        self.inbox.isOnScreen = { !application.isInBackground }
    }

    func configure(settings: ConnectionSettings) {
        let provider: ClientProvider = { [weak settings] in
            guard let settings,
                  let read = settings.configuration else { return nil }
            return WorkoutOutcomeClient(
                baseURL: read.url,
                readKey: read.key,
                notificationWriteKey: settings.notificationWriteConfiguration?.key,
                appWriteKey: settings.writeConfiguration?.key
            )
        }
        configure(
            clientProvider: provider,
            identityProvider: { [weak settings] in
                settings.map { .current($0) } ?? .isolated
            }
        )
        isSignedOut = { [weak settings] in settings?.isSignedOut ?? false }
        self.settings = settings
        configurationObservation = settings.$configurationVersion.dropFirst().sink {
            [weak self, weak settings] version in
            guard let self, let settings else { return }
            // @Published emits before assigning its stored value. The fields
            // are already saved, so use the emitted version synchronously.
            self.connectionDidChange(.current(settings, version: version))
            self.followSignIn(settings)
        }
    }

    /// The switches are the last account's, and nothing to save, until this
    /// one's have been read.
    func connectionDidChange(_ identity: PhoneOutcomeConnectionIdentity) {
        inbox.connectionDidChange(identity)
        preferences = .defaults
        savedPreferences = .defaults
        preferenceRevision = nil
        preferenceMessage = nil
        hasPreferenceConflict = false
    }

    func configure(
        clientProvider: @escaping ClientProvider,
        retryImmediately: Bool = true,
        identityProvider: @escaping PhoneOutcomeInbox.IdentityProvider = { .isolated }
    ) {
        configurationObservation = nil
        self.clientProvider = clientProvider
        registrationIdentityProvider = identityProvider
        inbox.configure(clientProvider: clientProvider, identityProvider: identityProvider)
        isConfigured = true

        let queued = pendingDeliveries
        pendingDeliveries.removeAll(keepingCapacity: false)
        guard retryImmediately || !queued.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if retryImmediately {
                await self.refreshAuthorizationAndRegistration()
            }
            for delivery in queued {
                await self.inbox.handle(
                    userInfo: delivery.userInfo,
                    origin: delivery.origin,
                    receivedAt: delivery.receivedAt
                )
            }
        }
    }

    /// The server switches a player's old registrations off when they sign in,
    /// and all of them when they sign out.
    private func followSignIn(_ settings: ConnectionSettings) {
        if settings.isSignedOut { application.unregisterForRemoteNotifications() }
        if settings.isSignedOut || settings.signInHasEnded || settings.newPlayerNeedsInstallation { center.removeDelivered() }
        if settings.isSignedIn, !settings.signInHasEnded { Task { await retryRegistration() } }
    }

    func prepareForLaunch() {
        center.registerPhaseOneCategories()
    }

    /// Reads existing authorization and retries persisted registration. This
    /// method never prompts; only the Settings button calls the request API.
    func refreshAuthorizationAndRegistration() async {
        authorizationState = await center.authorizationState()
        do {
            _ = try await installation.setNotificationsDesired(
                authorizationState.permitsDelivery
            )
            if authorizationState.permitsDelivery, !isSignedOut() {
                application.registerForRemoteNotifications()
            }
            await synchronizeInstallation()
        } catch {
            registrationState = .retryRequired
            registrationMessage = Self.message(for: error)
        }
    }

    func requestPermissionFromUser() async {
        guard authorizationState == .notDetermined else { return }
        do {
            _ = try await center.requestAuthorization()
            await refreshAuthorizationAndRegistration()
        } catch {
            authorizationState = await center.authorizationState()
            registrationMessage = "Notification permission wasn't changed."
        }
    }

    func didRegisterForRemoteNotifications(deviceToken: Data) async {
        do {
            _ = try await installation.recordAPNSToken(deviceToken)
            await synchronizeInstallation()
        } catch {
            registrationState = .retryRequired
            registrationMessage = Self.message(for: error)
        }
    }

    func didFailToRegisterForRemoteNotifications() {
        registrationState = .retryRequired
        registrationMessage = "Apple notification registration needs another try."
    }

    /// The next foreground may ask the server again what it holds.
    func didEnterBackground() {
        serverCheck.renew()
    }

    func retryRegistration() async {
        guard authorizationState.permitsDelivery, !isSignedOut() else {
            await refreshAuthorizationAndRegistration()
            return
        }
        registrationRetryRequested = true
        serverCheck.renew()
        application.registerForRemoteNotifications()
        await synchronizeInstallation()
    }

    func receive(
        userInfo: [AnyHashable: Any],
        origin: PhoneOutcomeDeliveryOrigin,
        receivedAt: Date = Date()
    ) async {
        // Nothing is made ready to celebrate while nobody can see it: another
        // device may open the result first. The next opening reads what is new.
        if origin == .foreground, application.isInBackground { return }
        guard isConfigured else {
            if pendingDeliveries.count == CachedNotificationEnvelopeStore.capacity {
                pendingDeliveries.removeFirst()
            }
            pendingDeliveries.append(.init(
                userInfo: userInfo,
                origin: origin,
                receivedAt: receivedAt
            ))
            return
        }
        await inbox.handle(
            userInfo: userInfo,
            origin: origin,
            receivedAt: receivedAt
        )
    }

    func loadPreferences() async {
        guard let client = clientProvider() else {
            preferenceMessage = WorkoutOutcomeClientError.readNotConfigured.localizedDescription
            return
        }
        let connection = registrationIdentityProvider(), before = preferences
        isLoadingPreferences = true
        defer { isLoadingPreferences = false }
        do {
            let payload = try await client.notificationPreferences()
            guard connection == registrationIdentityProvider() else { return }
            // A switch changed while they were being read is not changed back.
            guard preferenceRevision == nil || preferences == before else { return }
            show(payload)
            preferenceMessage = nil
            hasPreferenceConflict = false
        } catch {
            if connection == registrationIdentityProvider() { preferenceMessage = Self.message(for: error) }
        }
    }

    private func show(_ payload: NotificationPreferencesPayload) {
        preferences = payload.preferences
        savedPreferences = payload.preferences
        preferenceRevision = payload.revision
    }

    func isEnabled(_ preference: NotificationPreference) -> Bool {
        switch preference {
        case .workoutSummaries: preferences.workoutSummaries
        case .levelUps: preferences.levelUps
        case .lootReady: preferences.lootReady
        case .zeroXPDiagnostics: preferences.zeroXPDiagnostics
        case .decayWarnings: preferences.decayWarnings
        case .bonusEvents: preferences.bonusEvents
        }
    }

    func set(_ preference: NotificationPreference, enabled: Bool) {
        preferences = NotificationPreferenceSet(
            workoutSummaries: preference == .workoutSummaries
                ? enabled : preferences.workoutSummaries,
            levelUps: preference == .levelUps ? enabled : preferences.levelUps,
            lootReady: preference == .lootReady ? enabled : preferences.lootReady,
            zeroXPDiagnostics: preference == .zeroXPDiagnostics
                ? enabled : preferences.zeroXPDiagnostics,
            decayWarnings: preference == .decayWarnings
                ? enabled : preferences.decayWarnings,
            bonusEvents: preference == .bonusEvents ? enabled : preferences.bonusEvents
        )
    }

    func savePreferences() async {
        guard let client = clientProvider(), let preferenceRevision else {
            preferenceMessage = "Load notification preferences before saving."
            return
        }
        let connection = registrationIdentityProvider()
        isLoadingPreferences = true
        defer { isLoadingPreferences = false }
        do {
            let answer = try await client.replaceNotificationPreferences(
                preferences,
                expectedRevision: preferenceRevision
            )
            guard connection == registrationIdentityProvider() else { return }
            switch answer {
            case .updated(let payload):
                show(payload)
                preferenceMessage = "Notification preferences saved."
                hasPreferenceConflict = false
            case .conflict(let current):
                show(current)
                preferenceMessage =
                    "Preferences changed on another device. Current server values were reloaded; review and save again."
                hasPreferenceConflict = true
            }
        } catch {
            if connection == registrationIdentityProvider() { preferenceMessage = Self.message(for: error) }
        }
    }

    private func synchronizeInstallation(conflictRetries: Int = 1) async {
        guard !isSynchronizing else {
            synchronizationRequested = true
            return
        }
        isSynchronizing = true
        repeat {
            synchronizationRequested = false
            await synchronizeInstallationPass(conflictRetries: conflictRetries)
            await reportTimeZoneIfNeeded()
            await checkServerRegistrationIfNeeded()
        } while synchronizationRequested
        isSynchronizing = false
    }

    /// D4 (quiet hours): reports `TimeZone.current` whenever it differs from
    /// what the installation last successfully reported — independent of
    /// registration, so an already-registered device (the common case: most
    /// launches and foregrounds touch no `.register`/`.disable` pending
    /// action at all) still reports travel or a manual region change.
    ///
    /// Runs at the end of every pass inside `synchronizeInstallation`'s
    /// `repeat`/`while` loop, not once after it finishes: a
    /// `synchronizeInstallation()` call that arrives while this report is
    /// still awaiting its actor hop or its HTTP PUT sets
    /// `synchronizationRequested`, which the loop's `while` condition
    /// observes once this report returns, so `synchronizeInstallationPass`
    /// — and this report — run again before `isSynchronizing` resets. That
    /// is what stops a token that finishes registering mid-report from
    /// being dropped until the next foreground; see the coordinator tests
    /// for the reproduction this closes.
    ///
    /// Never `try?`: on any failure — network, a 404 because the server
    /// registration is not there yet, or anything else — the installation's
    /// `lastReportedTimeZoneIdentifier` is simply left unchanged, so the
    /// very next call (the next loop pass just described, or the next
    /// foreground if nothing else) compares against the same stale value
    /// and retries.
    ///
    /// Only sends when the snapshot taken *after* this pass shows a settled,
    /// registered, enabled installation (`registeredRevision != nil`,
    /// `notificationsDesired`, `pendingAction == .none`): notifications
    /// declined or disabled, or a registration still in flight, have no
    /// server row (or an about-to-change one) for the PUT to land against,
    /// so sending then would just be a 404 on every foreground.
    private func reportTimeZoneIfNeeded() async {
        guard let client = clientProvider() else { return }
        let expectedConnection = registrationIdentityProvider()
        let identifier = TimeZone.current.identifier
        do {
            let snapshot = try await installation.snapshot()
            guard expectedConnection == registrationIdentityProvider(),
                  snapshot.registeredRevision != nil,
                  snapshot.notificationsDesired,
                  snapshot.pendingAction == .none else { return }
            let explicitRetry = registrationRetryRequested
            guard snapshot.lastReportedTimeZoneIdentifier != identifier
                    || !hasProbedServerThisLaunch || explicitRetry else { return }
            registrationRetryRequested = false
            let enabled = try await client.updateTimeZone(
                installationID: snapshot.installationID,
                platform: .ios,
                timeZone: identifier
            )
            guard expectedConnection == registrationIdentityProvider() else { return }
            guard enabled else {
                // 404: the server has no enabled registration for this
                // installation. Forget the registration locally so the next
                // pass registers the current token again. An explicit Retry
                // gets one recovery too; repeated 404 replies cannot loop.
                hasProbedServerThisLaunch = true
                if explicitRetry || !hasRecoveredRegistrationThisLaunch,
                   let token = snapshot.currentToken,
                   let revision = snapshot.registeredRevision {
                    hasRecoveredRegistrationThisLaunch = true
                    _ = try await installation.markDisabled(
                        token: token, expectedRevision: revision
                    )
                    synchronizationRequested = true
                }
                return
            }
            hasProbedServerThisLaunch = true
            try await installation.recordReportedTimeZone(identifier)
        } catch {
            // Best-effort and silent by design; see the doc comment above.
        }
    }

    /// Asks the server once per foreground what it holds for this device, and
    /// registers again if that is not what the device believes. The time-zone
    /// report above already notices a missing or disabled registration at
    /// launch; this also notices one lost later in the same launch, and one
    /// at another revision or in another environment.
    ///
    /// Never asks in the background, where Health data can start the app hours
    /// before the player opens it: the first opening after that start would
    /// find its question already used.
    ///
    /// Runs last in the same loop, only when nothing is pending, and hands any
    /// recovery to the next pass's ordinary `.register`. A failure is silent:
    /// the next foreground, or Retry in Settings, asks again. A reply that was
    /// lost on the way does not wait that long: the next refresh asks again.
    private func checkServerRegistrationIfNeeded() async {
        guard let client = clientProvider(), let environment = environmentProvider() else { return }
        let expectedConnection = registrationIdentityProvider()
        do {
            let snapshot = try await installation.snapshot()
            guard expectedConnection == registrationIdentityProvider(),
                  snapshot.registeredRevision != nil,
                  snapshot.notificationsDesired,
                  snapshot.pendingAction == .none,
                  !application.isInBackground,
                  serverCheck.claim() else { return }
            let server = try await client.pushRegistration(
                installationID: snapshot.installationID,
                platform: .ios
            )
            guard expectedConnection == registrationIdentityProvider() else { return }
            if try await installation.reconcile(with: server, environment: environment) {
                // One recovery is enough: if the server still says no, the
                // report's own 404 must not register a second time.
                hasRecoveredRegistrationThisLaunch = true
                synchronizationRequested = true
            }
        } catch WorkoutOutcomeClientError.transport {
            // No answer came back, so the next refresh asks again. This one
            // does not: a failure never asks for another pass.
            serverCheck.renew()
        } catch {
            // Silent by design; see the doc comment above.
        }
    }

    private func synchronizeInstallationPass(conflictRetries: Int) async {
        do {
            if let settings, settings.newPlayerNeedsInstallation {
                _ = try await installation.renew()
                settings.newPlayerNeedsInstallation = false
            }
            let snapshot = try await installation.snapshot()
            switch snapshot.pendingAction {
            case .none:
                if !snapshot.notificationsDesired {
                    registrationState = .disabled
                } else if snapshot.currentToken == nil {
                    registrationState = .awaitingAppleToken
                } else {
                    registrationState = .registered
                }
                registrationMessage = nil
            case .register(let token, let expectedRevision):
                guard let environment = environmentProvider() else {
                    registrationState = .unavailableBuild
                    registrationMessage =
                        "This unsigned or preview build cannot upload an Apple notification token."
                    return
                }
                guard let client = clientProvider() else {
                    registrationState = .retryRequired
                    registrationMessage =
                        WorkoutOutcomeClientError.notificationWriteNotConfigured.localizedDescription
                    return
                }
                registrationState = .syncing
                switch try await client.registerPush(
                    installationID: snapshot.installationID,
                    platform: .ios,
                    environment: environment,
                    token: token,
                    expectedRevision: expectedRevision,
                    appVersion: appVersion
                ) {
                case .updated(let registration):
                    _ = try await installation.markRegistered(
                        token: token,
                        revision: registration.revision
                    )
                    if !application.isInBackground { serverCheck.settle() }
                    registrationState = .registered
                    registrationMessage = nil
                    // D4 (quiet hours): the zone itself is reported by
                    // `reportTimeZoneIfNeeded`, run after every pass inside
                    // `synchronizeInstallation`'s loop (see there) — not
                    // here, and not with `try?`. An already-registered
                    // device never revisits this `.register` branch again,
                    // so folding the report into it would mean travel or a
                    // region change is never reported for the rest of the
                    // device's life; a dedicated, retried call is what
                    // makes it keep being reported.
                case .conflict(let current):
                    _ = try await installation.adoptServerRevision(
                        current.revision,
                        enabled: current.enabled,
                        tokenForRetry: token
                    )
                    guard conflictRetries > 0 else {
                        registrationState = .retryRequired
                        registrationMessage = "Registration changed elsewhere; retry to reconcile it."
                        return
                    }
                    await synchronizeInstallationPass(
                        conflictRetries: conflictRetries - 1
                    )
                case .notFound:
                    // No revision can match a registration the server does not
                    // hold: forget the saved one and register as new.
                    _ = try await installation.forgetRevision(expectedRevision)
                    guard conflictRetries > 0, expectedRevision != nil else {
                        registrationState = .retryRequired
                        registrationMessage = "Registration changed elsewhere; retry to reconcile it."
                        return
                    }
                    await synchronizeInstallationPass(
                        conflictRetries: conflictRetries - 1
                    )
                }
            case .disable(let token, let expectedRevision):
                guard let client = clientProvider() else {
                    registrationState = .retryRequired
                    registrationMessage =
                        WorkoutOutcomeClientError.notificationWriteNotConfigured.localizedDescription
                    return
                }
                registrationState = .syncing
                switch try await client.disablePush(
                    installationID: snapshot.installationID,
                    platform: .ios,
                    token: token,
                    expectedRevision: expectedRevision
                ) {
                case .disabled, .notFound:
                    _ = try await installation.markDisabled(
                        token: token,
                        expectedRevision: expectedRevision
                    )
                    registrationState = .disabled
                    registrationMessage = nil
                case .conflict(let current):
                    _ = try await installation.adoptServerRevision(
                        current.revision,
                        enabled: current.enabled,
                        tokenForRetry: token
                    )
                    guard conflictRetries > 0 else {
                        registrationState = .retryRequired
                        registrationMessage = "Registration changed elsewhere; retry to reconcile it."
                        return
                    }
                    await synchronizeInstallationPass(
                        conflictRetries: conflictRetries - 1
                    )
                }
            }
        } catch {
            registrationState = .retryRequired
            registrationMessage = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription {
            return description
        }
        return "Notification sync needs another try."
    }
}
