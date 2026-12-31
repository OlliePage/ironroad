import Combine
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

    func offersRetry(authorization: WatchNotificationAuthorizationState) -> Bool {
        guard authorization.permitsDelivery else { return false }
        return self == .registered || self == .retryRequired || self == .missingConfiguration
    }

    var displayName: String {
        switch self {
        case .idle: "Not started"
        case .awaitingAppleToken: "Waiting for Apple"
        case .syncing: "Registering"
        case .registered: "Registered"
        case .disabled: "Disabled"
        case .missingConfiguration: "Add this Watch's alerts key"
        case .unavailableBuild: "Unavailable in this build"
        case .retryRequired: "Needs retry"
        }
    }
}

enum WatchOutcomeHaptic: Sendable, Equatable {
    case none
    case success
    case levelUp
    /// A diary tier completing (DESIGN.md §2, §4: "a tier gets a success tap").
    case diaryTier
    /// A whole diary completing: ".notification then .click" — a short
    /// Core Haptics-adjacent run built from two stock Watch haptics, since
    /// there is no fireworks-scale pattern on the wrist in this first version.
    case diaryComplete
    /// Everyday items from a loot box.
    case smallReward
    /// The player asked for something, and it did not happen.
    case refused
    /// A rest between two sets is over.
    case restOver
    /// The set just logged beat a record.
    case record
    /// A new boat is on the river.
    case rivalJoined
    /// You have just gone past the ghost.
    case overtake
    /// The ghost has just gone past you: heavy, and twice.
    case overtaken
    /// The ghost has won, and stands in front of you with its arms in the air.
    case ghostWins
    /// A level lost to atrophy: the Watch's own falling blow.
    case levelLost

    /// The Watch's three taps for the three sizes of the celebrations design (3 October 2026).
    init(_ size: CelebrationSize) {
        self = switch size {
        case .small: .smallReward
        case .medium: .success
        case .large: .diaryComplete
        }
    }
}

struct WatchNotificationEnvelope: Sendable, Equatable {
    static let maximumTitleBytes = 128
    static let maximumBodyBytes = 512

    let title: String
    let body: String
    private let levelUpIcon: WorkoutOutcomeIconToken?

    var fallbackIconToken: WorkoutOutcomeIconToken {
        levelUpIcon ?? .adventureLog
    }

    init(title: String, body: String) {
        self.init(title: title, body: body, levelUpIcon: nil)
    }

    private init(title: String, body: String, levelUpIcon: WorkoutOutcomeIconToken?) {
        self.title = Self.bounded(title, bytes: Self.maximumTitleBytes)
        self.body = Self.bounded(body, bytes: Self.maximumBodyBytes)
        self.levelUpIcon = levelUpIcon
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
        guard !title.isEmpty || !body.isEmpty else { return nil }
        // Validate the original fields before bounding display copy, so an
        // oversized/malformed notice cannot become valid through truncation.
        // Only its local art hint survives; it supplies no canonical Stats.
        let preview = LevelUpNotificationPreview.parse(
            userInfo: userInfo, title: title, body: body,
            categoryIdentifier: aps["category"] as? String ?? "")
        return Self(title: title, body: body, levelUpIcon: preview?.subject.iconToken)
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

struct WatchOutcomeConnectionIdentity: Sendable, Equatable {
    let readScope: String
    let configurationVersion: Int

    static let isolated = Self(readScope: "isolated", configurationVersion: 0)

    @MainActor
    static func current(_ settings: ConnectionSettings, version: Int? = nil) -> Self {
        Self(
            readScope: settings.accountScope,
            configurationVersion: version ?? settings.configurationVersion
        )
    }
}

/// Captured when a response is accepted, then carried by the actual rendered view.
/// Event IDs alone cannot distinguish the same ID on two different servers.
struct WatchCanonicalPresentation: Identifiable, Sendable, Equatable {
    let item: ProgressionInboxItem
    let generation: Int
    let id: UUID
    let match: RookResult?

    init(item: ProgressionInboxItem, generation: Int, id: UUID, match: RookResult? = nil) {
        self.item = item
        self.generation = generation
        self.id = id
        self.match = match
    }
}

enum WatchOutcomeDestination: Hashable {
    case tab(ShellDestination), connection, results, energy, resources, recovery, journey, workout(String)
    case discovery(workoutID: String?, findID: String?)
    /// A loot box or clue casket, from the entry of History it waits on.
    case box(dropID: String, entryID: String)
    /// Opened from a just-finished workout. Done returns to Train.
    case trainBox(dropID: String)
    case whatsNew
    /// `pr-xp-forecast-nudges`: the Today card a planner nudge opens.
    case forecastToday
    #if DEBUG
    case proof(String)
    #endif
}

struct WatchAcceptedResult {
    let item: ProgressionInboxItem
    let readScope: String
}

struct WatchRecoveryIdentity: Sendable, Equatable {
    let presentation: WatchOutcomePresentation
    let generation: Int
    let presentationID: UUID
}

/// Durable retry intent contains event IDs and the hashed read scope only.
/// The production singleton uses disk; injected coordinators default to memory.
@MainActor
struct WatchSeenReceiptStorage {
    let load: (String) throws -> Set<String>
    let save: (Set<String>, String) throws -> Void

    static func disk(rootURL: URL? = nil) -> Self {
        let cache = ReadSnapshotCache<[String]>(kind: "watch-seen-pending", rootURL: rootURL) { ids in
            guard ids.count <= 1_000, Set(ids).count == ids.count,
                  ids.allSatisfy(WorkoutOutcomeIdentifiers.isValidEventID) else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
        }
        return .init(load: { Set(try cache.load(scope: $0)?.value ?? []) },
                     save: { try cache.save($0.sorted(), at: Date(), scope: $1) })
    }

    static func memory() -> Self {
        let memory = Memory()
        return .init(load: { memory.values[$0] ?? [] }, save: { memory.values[$1] = $0 })
    }

    private final class Memory { var values: [String: Set<String>] = [:] }
}

/// A foreground duplicate can keep an accepted request alive even if its
/// first caller is cancelled. Joining and cancellation are one atomic decision.
private final class WatchOutcomeRequestCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var hasJoinedCaller = false

    func join(to task: Task<Void, Never>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !task.isCancelled else { return false }
        hasJoinedCaller = true
        return true
    }

    func cancelUnlessJoined(_ task: Task<Void, Never>) {
        lock.lock()
        defer { lock.unlock() }
        if !hasJoinedCaller { task.cancel() }
    }
}

enum WatchOutcomePresentation: Identifiable, Sendable, Equatable {
    case canonical(WatchCanonicalPresentation)
    case connectionRequired(eventID: String, envelope: WatchNotificationEnvelope?)
    case unavailable(eventID: String, envelope: WatchNotificationEnvelope?)
    case routeFallback

    var id: String {
        switch self {
        case .canonical(let presentation): presentation.id.uuidString
        case .connectionRequired(let eventID, _), .unavailable(let eventID, _):
            eventID
        case .routeFallback: "route-fallback"
        }
    }

    var canonical: WatchCanonicalPresentation? {
        guard case .canonical(let value) = self else { return nil }
        return value
    }
}

protocol WatchWorkoutOutcomeAPI: Sendable {
    func inboxItem(eventID: String) async throws -> ProgressionInboxItem
    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem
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
    func updateTimeZone(
        installationID: String,
        platform: NotificationPushPlatform,
        timeZone: String
    ) async throws -> Bool
    func pushRegistration(
        installationID: String,
        platform: NotificationPushPlatform
    ) async throws -> PushServerRegistration<NotificationPushEnvironment>
}

extension WorkoutOutcomeClient: WatchWorkoutOutcomeAPI {}

@MainActor
protocol WatchNotificationCenterClient: AnyObject {
    func registerPhaseOneCategories()
    func authorizationState() async -> WatchNotificationAuthorizationState
    func requestAuthorization() async throws -> Bool
    /// Takes this app's notices off the Watch.
    func removeDelivered()
}

@MainActor
protocol WatchRemoteNotificationApplication: AnyObject {
    /// True while the app runs unseen, such as when the system starts it for
    /// work in the background.
    var isInBackground: Bool { get }
    func registerForRemoteNotifications()
    /// Has Apple stop delivering here, whatever a server still sends.
    func unregisterForRemoteNotifications()
}

@MainActor
protocol WatchHapticPlaying: AnyObject {
    func play(_ haptic: WatchOutcomeHaptic)
}

enum WatchNotificationCategories {
    struct Definition: Sendable, Equatable {
        let identifier: WorkoutOutcomeCategoryIdentifier
        let actionIdentifier: WorkoutOutcomeActionIdentifier?
        let actionTitle: String
    }

    static let phaseOne: [Definition] = [
        .init(identifier: .workoutSummary, actionIdentifier: .viewWorkout, actionTitle: "View"),
        .init(identifier: .levelUp, actionIdentifier: nil, actionTitle: ""),
        .init(identifier: .rewardReady, actionIdentifier: .openLoot, actionTitle: "View"),
        .init(identifier: .equipmentFound, actionIdentifier: .viewEquipment, actionTitle: "View item"),
        .init(identifier: .decayWarning, actionIdentifier: .viewSkill, actionTitle: "Open"),
        .init(identifier: .correction, actionIdentifier: .viewLevels, actionTitle: "View levels")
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
                    actions: definition.actionIdentifier.map { action in [
                        UNNotificationAction(
                            identifier: action.rawValue,
                            title: definition.actionTitle,
                            options: [.foreground]
                        )
                    ] } ?? [],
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

    func removeDelivered() { center.removeAllDeliveredNotifications() }
}

@MainActor
final class SystemWatchRemoteNotificationApplication:
    WatchRemoteNotificationApplication
{
    var isInBackground: Bool { WKApplication.shared().applicationState == .background }

    func registerForRemoteNotifications() {
        WKApplication.shared().registerForRemoteNotifications()
    }

    func unregisterForRemoteNotifications() {
        WKApplication.shared().unregisterForRemoteNotifications()
    }
}

@MainActor
final class SystemWatchHaptics: WatchHapticPlaying {
    func play(_ haptic: WatchOutcomeHaptic) {
        switch haptic {
        case .none: return
        case .success, .diaryTier, .record: WKInterfaceDevice.current().play(.success)
        case .levelUp: WKInterfaceDevice.current().play(.notification)
        case .smallReward: WKInterfaceDevice.current().play(.click)
        case .refused: WKInterfaceDevice.current().play(.failure)
        case .restOver: WKInterfaceDevice.current().play(.start)
        case .rivalJoined: WKInterfaceDevice.current().play(.directionUp)
        case .overtake: WKInterfaceDevice.current().play(.click)
        case .overtaken: Self.play([.directionDown, .directionDown], apart: 350)
        case .ghostWins: Self.play([.failure, .notification, .success], apart: 450)
        case .levelLost: WKInterfaceDevice.current().play(.directionDown)
        case .diaryComplete: Self.play([.notification, .click], apart: 180)
        }
    }

    /// One after another. Two that come too close are felt as one.
    private static func play(_ types: [WKHapticType], apart milliseconds: Int) {
        Task { @MainActor in
            for (index, type) in types.enumerated() {
                if index > 0 { try? await Task.sleep(for: .milliseconds(milliseconds)) }
                WKInterfaceDevice.current().play(type)
            }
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
    typealias SettingsClientFactory = @MainActor (URL, String, String?) -> any WatchWorkoutOutcomeAPI
    typealias EnvironmentProvider = @MainActor () -> NotificationPushEnvironment?

    static let shared = WatchNotificationCoordinator(
        center: SystemWatchNotificationCenter(),
        application: SystemWatchRemoteNotificationApplication(),
        haptics: SystemWatchHaptics(),
        installation: NotificationInstallation(platform: .watchos),
        environmentProvider: { WatchPushBuildEnvironment.current() },
        appVersion: Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0",
        receiptStorage: .disk()
    )

    @Published private(set) var authorizationState:
        WatchNotificationAuthorizationState = .notDetermined
    @Published private(set) var registrationState:
        WatchNotificationRegistrationState = .idle
    @Published private(set) var statusMessage: String?
    @Published var presentedOutcome: WatchOutcomePresentation? {
        didSet {
            presentationID = UUID()
            if presentedOutcome == nil { fetch?.task.cancel(); fetch = nil }
        }
    }
    @Published private(set) var receiptSyncMessage: String?
    @Published private(set) var fallbackFailure: WatchReadFailure?
    @Published private(set) var acceptedResult: WatchAcceptedResult?

    private let center: any WatchNotificationCenterClient
    private let application: any WatchRemoteNotificationApplication
    private let haptics: any WatchHapticPlaying
    private let installation: NotificationInstallation
    private let environmentProvider: EnvironmentProvider
    private let appVersion: String
    private let receiptStorage: WatchSeenReceiptStorage
    private var clientProvider: ClientProvider = { nil }
    private var configurationObservation: AnyCancellable?
    /// Nobody plays on the paired iPhone, so nothing should be delivered here.
    private var isSignedOut: @MainActor () -> Bool = { false }
    /// Says when a different person has signed in, and is told once the server
    /// may know this device by a new name.
    private weak var settings: ConnectionSettings?
    private var connection = WatchOutcomeConnectionIdentity.isolated
    private var generation = 0
    private var fetch: (id: UUID, eventID: String, task: Task<Void, Never>, cancellation: WatchOutcomeRequestCancellation)?
    private var receipts: [String: (id: UUID, task: Task<ProgressionInboxItem, any Error>)] = [:]
    private var pendingReceiptIDs: Set<String> = []
    private var receiptsLoaded = false
    private var presentationID = UUID()
    private var isConfigured = false
    private var foregroundEventIDs: Set<String> = []
    private var receiptEventIDs: Set<String> = []
    private var pendingDeliveries: [PendingDelivery] = []
    /// Lifts whose result plays on their own finish, by the server's ids (`WatchTrain`).
    private var claimedWorkoutIDs: Set<String> = []
    /// A workout is on the screen. What nobody tapped waits in Results, with no page and no tap on the wrist.
    var isWorkoutOnScreen: @MainActor () -> Bool = { false }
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
        let isTapped: Bool
    }

    init(
        center: any WatchNotificationCenterClient,
        application: any WatchRemoteNotificationApplication,
        haptics: any WatchHapticPlaying,
        installation: NotificationInstallation,
        environmentProvider: @escaping EnvironmentProvider,
        appVersion: String,
        receiptStorage: WatchSeenReceiptStorage = .memory()
    ) {
        self.center = center
        self.application = application
        self.haptics = haptics
        self.installation = installation
        self.environmentProvider = environmentProvider
        self.appVersion = appVersion
        self.receiptStorage = receiptStorage
    }

    func configure(
        settings: ConnectionSettings,
        clientFactory: @escaping SettingsClientFactory = { url, key, notificationKey in
            WorkoutOutcomeClient(baseURL: url, readKey: key, notificationWriteKey: notificationKey)
        },
        retryImmediately: Bool = true
    ) {
        configure(clientProvider: { [weak settings] in
            guard let settings,
                  let read = settings.configuration else { return nil }
            return clientFactory(read.url, read.key, settings.notificationWriteConfiguration?.key)
        }, retryImmediately: retryImmediately, connection: .current(settings))
        isSignedOut = { [weak settings] in settings?.isSignedOut ?? false }
        self.settings = settings
        configurationObservation = settings.$configurationVersion.dropFirst().sink {
            [weak self, weak settings] version in
            guard let self, let settings else { return }
            // @Published emits before storing its new value. Saved fields are
            // already coherent; use the emitted version at this boundary.
            self.retireConnection(.current(settings, version: version))
            self.followSignIn(settings)
            Task { @MainActor [weak self] in await self?.retryPendingReceipts() }
        }
    }

    func configure(
        clientProvider: @escaping ClientProvider,
        retryImmediately: Bool = true,
        connection: WatchOutcomeConnectionIdentity = .isolated
    ) {
        configurationObservation = nil
        self.clientProvider = clientProvider
        retireConnection(connection)
        isConfigured = true
        let queued = pendingDeliveries
        pendingDeliveries.removeAll(keepingCapacity: false)
        guard retryImmediately || !queued.isEmpty else { return }
        let expectedGeneration = generation
        Task { @MainActor [weak self] in
            guard let self, self.generation == expectedGeneration else { return }
            if retryImmediately {
                await self.refreshAuthorizationAndRegistration()
            }
            for delivery in queued {
                guard self.generation == expectedGeneration else { return }
                await self.receive(
                    userInfo: delivery.userInfo,
                    isTapped: delivery.isTapped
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

    private func retireConnection(_ next: WatchOutcomeConnectionIdentity) {
        generation &+= 1
        fetch?.task.cancel()
        fetch = nil
        for receipt in receipts.values { receipt.task.cancel() }
        receipts.removeAll()
        receiptSyncMessage = nil
        if next.readScope != connection.readScope || !isConfigured {
            pendingReceiptIDs.removeAll()
            receiptEventIDs.removeAll()
            claimedWorkoutIDs.removeAll()
            receiptsLoaded = false
        }
        connection = next
        if next.readScope != "unconfigured" { _ = loadPendingReceipts() }
        foregroundEventIDs.removeAll()
        presentedOutcome = nil
        acceptedResult = nil
        fallbackFailure = nil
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
            if authorizationState.permitsDelivery, !isSignedOut() {
                application.registerForRemoteNotifications()
            }
            await synchronizeInstallation()
            await retryPendingReceipts()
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
        isTapped: Bool
    ) async {
        guard !Task.isCancelled else { return }
        guard isConfigured else {
            if pendingDeliveries.count == 20 { pendingDeliveries.removeFirst() }
            pendingDeliveries.append(.init(
                userInfo: userInfo,
                isTapped: isTapped
            ))
            return
        }

        // nt-diary-celebration / nt-diary-notices: the Watch never shows a
        // page for this push, only haptics (DESIGN.md §2, "The Watch gets
        // haptics only"). Checked ahead of the workoutOutcome route token
        // since a diaryTier push carries no `event_id`/`route` of that
        // shape at all, and must never fall through to `.routeFallback`.
        if let diaryPush = DiaryTierPushPayload.from(userInfo: userInfo) {
            haptics.play(diaryPush.diaryComplete ? .diaryComplete : .diaryTier)
            return
        }

        let eventID = userInfo["event_id"] as? String
        guard userInfo["schema_version"] as? Int == 1,
              userInfo["route"] as? String
                == WorkoutOutcomePresentationRouteToken.workoutOutcome.rawValue,
              let eventID,
              WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
            fetch?.task.cancel()
            fetch = nil
            if isTapped || !isWorkoutOnScreen() { presentedOutcome = .routeFallback }
            return
        }
        await loadResult(eventID: eventID, envelope: WatchNotificationEnvelope.from(userInfo),
                         isTapped: isTapped)
    }

    /// Native Results and explicit post-setup recovery share the push fetch path.
    /// The initiating view captures its saved connection before scheduling this.
    func openResult(eventID: String, envelope: WatchNotificationEnvelope? = nil,
                    expectedConnection: WatchOutcomeConnectionIdentity? = nil) async {
        guard !Task.isCancelled, WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              expectedConnection == nil || expectedConnection == connection else { return }
        await loadResult(eventID: eventID, envelope: envelope, isTapped: true)
    }

    /// Opens a result that the Watch already holds and that nobody asked for:
    /// once, whether this or its notice comes first, and never in place of
    /// another. What is on the page behind it is for the caller to judge.
    func openArrived(_ item: ProgressionInboxItem) {
        guard !keepsQuiet(item), presentedOutcome == nil, fetch == nil, item.seenAt == nil, !foregroundEventIDs.contains(item.id),
              !pendingReceiptIDs.contains(item.id), !receiptEventIDs.contains(item.id),
              (try? Self.validate(item, eventID: item.id)) != nil else { return }
        present(item)
    }

    /// Before the workout is sent: its notice can be here before the server's answer is.
    func claimResult(workoutID: String) { claimedWorkoutIDs.insert(workoutID) }
    func releaseClaim(workoutID: String) { claimedWorkoutIDs.remove(workoutID) }

    /// A result that its workout's own finish has shown, so it opens nowhere again.
    func wasShownElsewhere(_ item: ProgressionInboxItem) async {
        foregroundEventIDs.insert(item.id)
        guard item.seenAt == nil, !receiptEventIDs.contains(item.id), (try? Self.validate(item, eventID: item.id)) != nil else { return }
        pendingReceiptIDs.insert(item.id)
        await sendReceipt(eventID: item.id)
    }

    private func keepsQuiet(_ item: ProgressionInboxItem) -> Bool {
        isWorkoutOnScreen() || item.workoutOutcome?.workoutID.map(claimedWorkoutIDs.contains) == true
    }

    /// From now on a notice for it that nobody taps leaves it alone, however it was opened: a new
    /// presentation would close its page, and an open box above it, and open it again.
    private func present(_ item: ProgressionInboxItem) {
        foregroundEventIDs.insert(item.id)
        // Read once under the identity that accepted this response. A later
        // sign-in or a different notification must not change the score.
        var match: RookResult?
        if let id = item.workoutOutcome?.workoutID, LoggedWorkouts.isLoggedHere(workoutID: id) {
            match = LiveWorkoutFiles().rookSummary(for: id, scope: connection.readScope)?.rook
        }
        presentedOutcome = .canonical(.init(item: item, generation: generation, id: UUID(), match: match))
        acceptedResult = .init(item: item, readScope: connection.readScope)
        haptics.play(WatchOutcomeFeedback.haptic(for: item))
    }

    func recoveryIdentity(for presentation: WatchOutcomePresentation) -> WatchRecoveryIdentity? {
        guard presentedOutcome == presentation else { return nil }
        return .init(presentation: presentation, generation: generation, presentationID: presentationID)
    }

    func isCurrentRecovery(_ captured: WatchRecoveryIdentity) -> Bool {
        captured.generation == generation && captured.presentationID == presentationID
            && presentedOutcome == captured.presentation
    }

    func retry(_ captured: WatchRecoveryIdentity) async {
        guard !Task.isCancelled, isCurrentRecovery(captured) else { return }
        switch captured.presentation {
        case .connectionRequired(let id, let envelope), .unavailable(let id, let envelope):
            await loadResult(eventID: id, envelope: envelope, isTapped: true)
        case .canonical, .routeFallback: return
        }
    }

    private func loadResult(eventID: String, envelope: WatchNotificationEnvelope?,
                            isTapped: Bool) async {
        if !isTapped, foregroundEventIDs.contains(eventID) { return }
        if !isTapped, let existing = fetch, existing.eventID == eventID,
           existing.cancellation.join(to: existing.task) {
            await existing.task.value
            return
        }

        fetch?.task.cancel()
        fetch = nil

        fallbackFailure = nil
        guard let client = clientProvider() else {
            showFallback(.connectionRequired(eventID: eventID, envelope: envelope), .connectionRequired, isTapped: isTapped)
            return
        }
        let requestID = UUID()
        let requestGeneration = generation
        let cancellation = WatchOutcomeRequestCancellation()
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.fetchItem(eventID: eventID, envelope: envelope, client: client,
                                 requestID: requestID, requestGeneration: requestGeneration,
                                 isTapped: isTapped)
        }
        fetch = (requestID, eventID, task, cancellation)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            cancellation.cancelUnlessJoined(task)
        }
    }

    private func fetchItem(
        eventID: String, envelope: WatchNotificationEnvelope?, client: any WatchWorkoutOutcomeAPI,
        requestID: UUID, requestGeneration: Int, isTapped: Bool
    ) async {
        defer { if fetch?.id == requestID { fetch = nil } }
        guard acceptsFetch(requestID, generation: requestGeneration) else { return }
        do {
            let item = try await client.inboxItem(eventID: eventID)
            guard acceptsFetch(requestID, generation: requestGeneration) else { return }
            try Self.validate(item, eventID: eventID)
            guard isTapped || !keepsQuiet(item) else {
                acceptedResult = .init(item: item, readScope: connection.readScope)
                return
            }
            present(item)
        } catch let error as WorkoutOutcomeClientError where error == .notFound {
            guard acceptsFetch(requestID, generation: requestGeneration) else { return }
            showFallback(.unavailable(eventID: eventID, envelope: envelope), nil, isTapped: isTapped)
        } catch {
            guard acceptsFetch(requestID, generation: requestGeneration) else { return }
            showFallback(.connectionRequired(eventID: eventID, envelope: envelope), WatchReadFailure(error), isTapped: isTapped)
        }
    }

    /// A notice that nobody tapped takes no result off the page only to say that its own cannot be read.
    private func showFallback(_ fallback: WatchOutcomePresentation, _ failure: WatchReadFailure?, isTapped: Bool) {
        guard isTapped || presentedOutcome?.canonical == nil && !isWorkoutOnScreen() else { return }
        fallbackFailure = failure
        presentedOutcome = fallback
    }

    private func acceptsFetch(_ id: UUID, generation expected: Int) -> Bool {
        !Task.isCancelled && generation == expected && fetch?.id == id
    }

    /// Render acknowledgement and stored actions carry the complete accepted
    /// content as well as its scope and UUID. Old content cannot act on an update.
    func isCurrentPresentation(_ presentation: WatchCanonicalPresentation) -> Bool {
        presentation.generation == generation && presentedOutcome?.canonical == presentation
    }

    func didRenderCanonical(_ presentation: WatchCanonicalPresentation) async {
        guard !Task.isCancelled, isCurrentPresentation(presentation),
              presentation.item.seenAt == nil,
              !receiptEventIDs.contains(presentation.item.id) else { return }
        pendingReceiptIDs.insert(presentation.item.id)
        await sendReceipt(eventID: presentation.item.id)
    }

    /// The app routes only actions from the presentation its view captured.
    /// This check is synchronous with navigation, so a retired sheet cannot
    /// send the newly configured Watch to an old result's destination.
    func storedAction(for presentation: WatchCanonicalPresentation) -> WorkoutOutcomeActionIdentifier? {
        guard isCurrentPresentation(presentation) else { return nil }
        return presentation.item.presentation.actionIdentifier
    }

    func retryPendingReceipts() async {
        guard !Task.isCancelled, loadPendingReceipts() else { return }
        let expected = generation
        for id in pendingReceiptIDs.sorted() {
            guard !Task.isCancelled, generation == expected else { return }
            await sendReceipt(eventID: id)
        }
    }

    private func sendReceipt(eventID: String) async {
        guard receipts[eventID] == nil, pendingReceiptIDs.contains(eventID) else { return }
        guard loadPendingReceipts() else { return }
        do { try receiptStorage.save(pendingReceiptIDs, connection.readScope) }
        catch {
            receiptSyncMessage = "Read status could not be saved on this Watch. Retry to sync it."
            return
        }
        guard let client = clientProvider() else {
            receiptSyncMessage = "Read status waiting for a connection."
            return
        }
        let requestID = UUID()
        let requestGeneration = generation
        let task = Task {
            try Task.checkCancellation()
            return try await client.markItemSeen(eventID: eventID)
        }
        receipts[eventID] = (requestID, task)
        defer { if receipts[eventID]?.id == requestID { receipts[eventID] = nil } }
        do {
            let item = try await task.value
            guard generation == requestGeneration, receipts[eventID]?.id == requestID,
                  !task.isCancelled else { return }
            try Self.validate(item, eventID: eventID)
            guard item.seenAt != nil else { throw WorkoutOutcomeClientError.malformedResponse }
            var remaining = pendingReceiptIDs
            remaining.remove(eventID)
            // Do not retire memory ahead of disk: if this write fails after a
            // successful POST, the same scoped ID remains safely retryable.
            try receiptStorage.save(remaining, connection.readScope)
            pendingReceiptIDs = remaining
            receiptEventIDs.insert(eventID)
            acceptedResult = .init(item: item, readScope: connection.readScope)
            if pendingReceiptIDs.isEmpty { receiptSyncMessage = nil }
        } catch {
            guard generation == requestGeneration, receipts[eventID]?.id == requestID,
                  !task.isCancelled else { return }
            receiptSyncMessage = (error as? WorkoutOutcomeClientError) == .notificationWriteNotConfigured
                ? "Add the alerts key in this Watch's Connection settings to sync your read status."
                : "Read status waiting to sync."
        }
    }

    /// A failed read leaves the old journal unknown. Merge it successfully
    /// before any save, including a newly rendered result, so retry can never
    /// replace durable A with only in-memory B.
    private func loadPendingReceipts() -> Bool {
        guard !receiptsLoaded else { return true }
        guard connection.readScope != "unconfigured" else { return false }
        do {
            pendingReceiptIDs.formUnion(try receiptStorage.load(connection.readScope))
            receiptsLoaded = true
            if pendingReceiptIDs.isEmpty { receiptSyncMessage = nil }
            return true
        } catch {
            receiptSyncMessage = "Saved read status could not be loaded. Retry to sync it."
            return false
        }
    }

    private static func validate(_ item: ProgressionInboxItem, eventID: String) throws {
        guard item.id == eventID,
              item.presentation.route == .workoutOutcome else {
            throw WorkoutOutcomeClientError.malformedResponse
        }
        switch item {
        case .outcome(let outcome): try outcome.validated()
        case .correction(let correction): try correction.validated()
        case .decayDigest(let digest): try digest.validated()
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
            await reportTimeZoneIfNeeded()
            await checkServerRegistrationIfNeeded()
        } while synchronizationRequested
        isSynchronizing = false
    }

    /// D4 (quiet hours): see `PhoneNotificationCoordinator.reportTimeZoneIfNeeded`,
    /// which this mirrors — retried by leaving
    /// `lastReportedTimeZoneIdentifier` unchanged on any failure rather than
    /// `try?`-ing the call away permanently, run after every pass inside
    /// `synchronizeInstallation`'s loop (not once after it) so a
    /// `synchronizeInstallation()` call that arrives while this report is in
    /// flight loops back instead of being dropped until the next foreground,
    /// and only sent once the post-pass snapshot is settled, registered and
    /// enabled (see the phone's doc comment for why).
    private func reportTimeZoneIfNeeded() async {
        guard let client = clientProvider() else { return }
        let expectedGeneration = generation
        let identifier = TimeZone.current.identifier
        do {
            let snapshot = try await installation.snapshot()
            guard expectedGeneration == generation,
                  snapshot.registeredRevision != nil,
                  snapshot.notificationsDesired,
                  snapshot.pendingAction == .none else { return }
            let explicitRetry = registrationRetryRequested
            guard snapshot.lastReportedTimeZoneIdentifier != identifier
                    || !hasProbedServerThisLaunch || explicitRetry else { return }
            registrationRetryRequested = false
            let enabled = try await client.updateTimeZone(
                installationID: snapshot.installationID,
                platform: .watchos,
                timeZone: identifier
            )
            guard expectedGeneration == generation else { return }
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

    /// See `PhoneNotificationCoordinator.checkServerRegistrationIfNeeded`,
    /// which this mirrors.
    private func checkServerRegistrationIfNeeded() async {
        guard let client = clientProvider(), let environment = environmentProvider() else { return }
        let expectedGeneration = generation
        do {
            let snapshot = try await installation.snapshot()
            guard expectedGeneration == generation,
                  snapshot.registeredRevision != nil,
                  snapshot.notificationsDesired,
                  snapshot.pendingAction == .none,
                  !application.isInBackground,
                  serverCheck.claim() else { return }
            let server = try await client.pushRegistration(
                installationID: snapshot.installationID,
                platform: .watchos
            )
            guard expectedGeneration == generation else { return }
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
                statusMessage = nil
            case .register(let token, let expectedRevision):
                guard let environment = environmentProvider() else {
                    registrationState = .unavailableBuild
                    statusMessage = "This unsigned or preview build cannot upload a Watch token."
                    return
                }
                guard let client = clientProvider() else {
                    registrationState = .missingConfiguration
                    statusMessage = "Add an alerts key in this Watch's Connection settings."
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
                    if !application.isInBackground { serverCheck.settle() }
                    registrationState = .registered
                    statusMessage = nil
                    // D4 (quiet hours): the zone itself is reported by
                    // `reportTimeZoneIfNeeded`, run after every pass inside
                    // `synchronizeInstallation`'s loop (see there) — an
                    // already-registered Watch never revisits this
                    // `.register` branch again, so folding the report in
                    // here would mean travel is never reported afterwards.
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
                case .notFound:
                    // No revision can match a registration the server does not
                    // hold: forget the saved one and register as new.
                    _ = try await installation.forgetRevision(expectedRevision)
                    guard conflictRetries > 0, expectedRevision != nil else {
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
                    statusMessage = "Add an alerts key in this Watch's Connection settings."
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
