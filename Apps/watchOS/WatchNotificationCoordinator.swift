import Foundation
import IronroadCore
import WatchKit
@preconcurrency import UserNotifications

enum WatchNotificationAuthorizationState: Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral

    var permitsDelivery: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        case .notDetermined, .denied: false
        }
    }

    var displayName: String {
        switch self {
        case .notDetermined: "Not enabled"
        case .denied: "Denied"
        case .authorized: "Allowed"
        case .provisional: "Quietly allowed"
        case .ephemeral: "Temporarily allowed"
        }
    }
}

enum WatchNotificationRegistrationState: Sendable, Equatable {
    case idle
    case awaitingAppleToken
    case syncing
    case registered
    case disabled
    case missingConfiguration
    case unavailableBuild
    case retryRequired

    var displayName: String {
        switch self {
        case .idle: "Not started"
        case .awaitingAppleToken: "Waiting for Apple"
        case .syncing: "Registering"
        case .registered: "Registered"
        case .disabled: "Disabled"
        case .missingConfiguration: "Waiting for iPhone settings"
        case .unavailableBuild: "Unavailable in this build"
        case .retryRequired: "Needs retry"
        }
    }
}

enum WatchOutcomeHaptic: Sendable, Equatable {
    case none
    case success
    case levelUp
}

struct WatchNotificationEnvelope: Sendable, Equatable {
    static let maximumTitleBytes = 128
    static let maximumBodyBytes = 512

    let title: String
    let body: String

    init(title: String, body: String) {
        self.title = Self.bounded(title, bytes: Self.maximumTitleBytes)
        self.body = Self.bounded(body, bytes: Self.maximumBodyBytes)
    }

    static func from(_ userInfo: [AnyHashable: Any]) -> Self? {
        guard let aps = userInfo["aps"] as? [String: Any],
              let alert = aps["alert"] else { return nil }
        if let text = alert as? String {
            return Self(title: "", body: text)
        }
        guard let fields = alert as? [String: Any] else { return nil }
        let title = fields["title"] as? String ?? ""
        let body = fields["body"] as? String ?? ""
        return title.isEmpty && body.isEmpty ? nil : Self(title: title, body: body)
    }

    private static func bounded(_ value: String, bytes: Int) -> String {
        var result = ""
        for character in value {
            let candidate = result + String(character)
            guard candidate.utf8.count <= bytes else { break }
            result = candidate
        }
        return result
    }
}

enum WatchOutcomePresentation: Identifiable, Sendable, Equatable {
    case canonical(WorkoutOutcomePayload)
    case connectionRequired(eventID: String, envelope: WatchNotificationEnvelope?)
    case unavailable(eventID: String, envelope: WatchNotificationEnvelope?)
    case routeFallback

    var id: String {
        switch self {
        case .canonical(let outcome): outcome.id
        case .connectionRequired(let eventID, _), .unavailable(let eventID, _):
            eventID
        case .routeFallback: "route-fallback"
        }
    }
}

protocol WatchWorkoutOutcomeAPI: Sendable {
    func outcome(eventID: String) async throws -> WorkoutOutcomePayload
    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload
    func registerPush(
        installationID: String,
        platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment,
        token: Data,
        expectedRevision: Int?,
        appVersion: String
    ) async throws -> DevicePushRegistrationResult
    func disablePush(
        installationID: String,
        platform: NotificationPushPlatform,
        token: Data,
        expectedRevision: Int
    ) async throws -> DevicePushDisableResult
}

extension WorkoutOutcomeClient: WatchWorkoutOutcomeAPI {}

@MainActor
protocol WatchNotificationCenterClient: AnyObject {
    func registerPhaseOneCategories()
    func authorizationState() async -> WatchNotificationAuthorizationState
    func requestAuthorization() async throws -> Bool
}

@MainActor
protocol WatchRemoteNotificationApplication: AnyObject {
    func registerForRemoteNotifications()
}

@MainActor
protocol WatchHapticPlaying: AnyObject {
    func play(_ haptic: WatchOutcomeHaptic)
}

enum WatchNotificationCategories {
    struct Definition: Sendable, Equatable {
        let identifier: WorkoutOutcomeCategoryIdentifier
        let actionIdentifier: WorkoutOutcomeActionIdentifier
        let actionTitle: String
    }

    static let phaseOne: [Definition] = [
        .init(identifier: .workoutSummary, actionIdentifier: .viewWorkout, actionTitle: "View"),
        .init(identifier: .levelUp, actionIdentifier: .viewLevels, actionTitle: "Open"),
        .init(identifier: .rewardReady, actionIdentifier: .openLoot, actionTitle: "View"),
        .init(identifier: .decayWarning, actionIdentifier: .viewSkill, actionTitle: "Open")
    ]
}

@MainActor
final class SystemWatchNotificationCenter: WatchNotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func registerPhaseOneCategories() {
        center.setNotificationCategories(Set(
            WatchNotificationCategories.phaseOne.map { definition in
                UNNotificationCategory(
                    identifier: definition.identifier.rawValue,
                    actions: [
                        UNNotificationAction(
                            identifier: definition.actionIdentifier.rawValue,
                            title: definition.actionTitle,
                            options: [.foreground]
                        )
                    ],
                    intentIdentifiers: [],
                    options: []
                )
            }
        ))
    }

    func authorizationState() async -> WatchNotificationAuthorizationState {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }
}

@MainActor
final class SystemWatchRemoteNotificationApplication:
    WatchRemoteNotificationApplication
{
    func registerForRemoteNotifications() {
        WKApplication.shared().registerForRemoteNotifications()
    }
}

@MainActor
final class SystemWatchHaptics: WatchHapticPlaying {
    func play(_ haptic: WatchOutcomeHaptic) {
        switch haptic {
        case .none: return
        case .success: WKInterfaceDevice.current().play(.success)
        case .levelUp: WKInterfaceDevice.current().play(.notification)
        }
    }
}

enum WatchPushBuildEnvironment {
    @MainActor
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
final class WatchNotificationCoordinator: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any WatchWorkoutOutcomeAPI)?
    typealias EnvironmentProvider = @MainActor () -> NotificationPushEnvironment?

    static let shared = WatchNotificationCoordinator(
        center: SystemWatchNotificationCenter(),
        application: SystemWatchRemoteNotificationApplication(),
        haptics: SystemWatchHaptics(),
        installation: NotificationInstallation(platform: .watchos),
        environmentProvider: { WatchPushBuildEnvironment.current() },
        appVersion: Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0"
    )

    @Published private(set) var authorizationState:
        WatchNotificationAuthorizationState = .notDetermined
    @Published private(set) var registrationState:
        WatchNotificationRegistrationState = .idle
    @Published private(set) var statusMessage: String?
    @Published var presentedOutcome: WatchOutcomePresentation?

    private let center: any WatchNotificationCenterClient
    private let application: any WatchRemoteNotificationApplication
    private let haptics: any WatchHapticPlaying
    private let installation: NotificationInstallation
    private let environmentProvider: EnvironmentProvider
    private let appVersion: String
    private var clientProvider: ClientProvider = { nil }
    private var isConfigured = false
    private var foregroundEventIDs: Set<String> = []
    private var receiptEventIDs: Set<String> = []
    private var pendingDeliveries: [PendingDelivery] = []
    private var isSynchronizing = false
    private var synchronizationRequested = false

    private struct PendingDelivery {
        let userInfo: [AnyHashable: Any]
        let isForeground: Bool
    }

    init(
        center: any WatchNotificationCenterClient,
        application: any WatchRemoteNotificationApplication,
        haptics: any WatchHapticPlaying,
        installation: NotificationInstallation,
        environmentProvider: @escaping EnvironmentProvider,
        appVersion: String
    ) {
        self.center = center
        self.application = application
        self.haptics = haptics
        self.installation = installation
        self.environmentProvider = environmentProvider
        self.appVersion = appVersion
    }

    func configure(settings: ConnectionSettings) {
        configure(clientProvider: { [weak settings] in
            guard let settings,
                  let read = settings.configuration else { return nil }
            return WorkoutOutcomeClient(
                baseURL: read.url,
                readKey: read.key,
                notificationWriteKey: settings.notificationWriteConfiguration?.key
            )
        })
    }

    func configure(
        clientProvider: @escaping ClientProvider,
        retryImmediately: Bool = true
    ) {
        self.clientProvider = clientProvider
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
                await self.receive(
                    userInfo: delivery.userInfo,
                    isForeground: delivery.isForeground
                )
            }
        }
    }

    func prepareForLaunch() {
        center.registerPhaseOneCategories()
    }

    func refreshAuthorizationAndRegistration() async {
        authorizationState = await center.authorizationState()
        do {
            _ = try await installation.setNotificationsDesired(
                authorizationState.permitsDelivery
            )
            if authorizationState.permitsDelivery {
                application.registerForRemoteNotifications()
            }
            await synchronizeInstallation()
        } catch {
            registrationState = .retryRequired
            statusMessage = Self.message(for: error)
        }
    }

    func requestPermissionFromUser() async {
        guard authorizationState == .notDetermined else { return }
        do {
            _ = try await center.requestAuthorization()
            await refreshAuthorizationAndRegistration()
        } catch {
            authorizationState = await center.authorizationState()
            statusMessage = "Notification permission wasn't changed."
        }
    }

    func didRegisterForRemoteNotifications(deviceToken: Data) async {
        do {
            _ = try await installation.recordAPNSToken(deviceToken)
            await synchronizeInstallation()
        } catch {
            registrationState = .retryRequired
            statusMessage = Self.message(for: error)
        }
    }

    func didFailToRegisterForRemoteNotifications() {
        registrationState = .retryRequired
        statusMessage = "Apple notification registration needs another try."
    }

    func retryRegistration() async {
        guard authorizationState.permitsDelivery else {
            await refreshAuthorizationAndRegistration()
            return
        }
        application.registerForRemoteNotifications()
        await synchronizeInstallation()
    }

    func receive(
        userInfo: [AnyHashable: Any],
        isForeground: Bool
    ) async {
        guard isConfigured else {
            if pendingDeliveries.count == 20 { pendingDeliveries.removeFirst() }
            pendingDeliveries.append(.init(
                userInfo: userInfo,
                isForeground: isForeground
            ))
            return
        }

        let eventID = userInfo["event_id"] as? String
        guard userInfo["schema_version"] as? Int == 1,
              userInfo["route"] as? String
                == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              let eventID,
              WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            presentedOutcome = .routeFallback
            return
        }
        if isForeground,
           !foregroundEventIDs.insert(eventID).inserted { return }

        let envelope = WatchNotificationEnvelope.from(userInfo)
        guard let client = clientProvider() else {
            presentedOutcome = .connectionRequired(
                eventID: eventID,
                envelope: envelope
            )
            return
        }
        do {
            let outcome = try await client.outcome(eventID: eventID)
            presentedOutcome = .canonical(outcome)
            haptics.play(WatchOutcomeReducer.haptic(for: outcome))
        } catch let error as WorkoutOutcomeClientError where error == .notFound {
            presentedOutcome = .unavailable(eventID: eventID, envelope: envelope)
        } catch {
            presentedOutcome = .connectionRequired(
                eventID: eventID,
                envelope: envelope
            )
        }
    }

    func didRenderCanonical(_ outcome: WorkoutOutcomePayload) async {
        guard outcome.seenAt == nil,
              receiptEventIDs.insert(outcome.id).inserted,
              let client = clientProvider() else { return }
        do {
            _ = try await client.markSeen(eventID: outcome.id)
        } catch {
            receiptEventIDs.remove(outcome.id)
            statusMessage = Self.message(for: error)
        }
    }

    private func synchronizeInstallation() async {
        guard !isSynchronizing else {
            synchronizationRequested = true
            return
        }
        isSynchronizing = true
        repeat {
            synchronizationRequested = false
            await synchronizeInstallationPass(conflictRetries: 1)
        } while synchronizationRequested
        isSynchronizing = false
    }

    private func synchronizeInstallationPass(conflictRetries: Int) async {
        do {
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
                statusMessage = nil
            case .register(let token, let expectedRevision):
                guard let environment = environmentProvider() else {
                    registrationState = .unavailableBuild
                    statusMessage = "This unsigned or preview build cannot upload a Watch token."
                    return
                }
                guard let client = clientProvider() else {
                    registrationState = .missingConfiguration
                    statusMessage = "Open Ironroad on iPhone and save notification settings."
                    return
                }
                registrationState = .syncing
                switch try await client.registerPush(
                    installationID: snapshot.installationID,
                    platform: .watchos,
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
                    registrationState = .registered
                    statusMessage = nil
                case .conflict(let current):
                    _ = try await installation.adoptServerRevision(
                        current.revision,
                        enabled: current.enabled,
                        tokenForRetry: token
                    )
                    guard conflictRetries > 0 else {
                        registrationState = .retryRequired
                        statusMessage = "Registration changed elsewhere; retry it."
                        return
                    }
                    await synchronizeInstallationPass(
                        conflictRetries: conflictRetries - 1
                    )
                }
            case .disable(let token, let expectedRevision):
                guard let client = clientProvider() else {
                    registrationState = .missingConfiguration
                    statusMessage = "Open Ironroad on iPhone and save notification settings."
                    return
                }
                registrationState = .syncing
                switch try await client.disablePush(
                    installationID: snapshot.installationID,
                    platform: .watchos,
                    token: token,
                    expectedRevision: expectedRevision
                ) {
                case .disabled, .notFound:
                    _ = try await installation.markDisabled(
                        token: token,
                        expectedRevision: expectedRevision
                    )
                    registrationState = .disabled
                    statusMessage = nil
                case .conflict(let current):
                    _ = try await installation.adoptServerRevision(
                        current.revision,
                        enabled: current.enabled,
                        tokenForRetry: token
                    )
                    guard conflictRetries > 0 else {
                        registrationState = .retryRequired
                        statusMessage = "Registration changed elsewhere; retry it."
                        return
                    }
                    await synchronizeInstallationPass(
                        conflictRetries: conflictRetries - 1
                    )
                }
            }
        } catch {
            registrationState = .retryRequired
            statusMessage = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription {
            return description
        }
        return "Watch notification sync needs another try."
    }
}
