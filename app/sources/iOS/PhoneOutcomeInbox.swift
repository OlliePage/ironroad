import Foundation
import IronroadCore

protocol PhoneWorkoutOutcomeAPI: Sendable {
    func unseenOutcomes(limit: Int) async throws -> WorkoutOutcomeListPayload
    func outcome(eventID: String) async throws -> WorkoutOutcomePayload
    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload
    func inboxItem(eventID: String) async throws -> ProgressionInboxItem
    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem
    func notificationPreferences() async throws -> NotificationPreferencesPayload
    func replaceNotificationPreferences(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int
    ) async throws -> NotificationPreferenceReplacementResult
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

extension PhoneWorkoutOutcomeAPI {
    func inboxItem(eventID: String) async throws -> ProgressionInboxItem {
        .outcome(try await outcome(eventID: eventID))
    }

    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem {
        .outcome(try await markSeen(eventID: eventID))
    }
}

extension WorkoutOutcomeClient: PhoneWorkoutOutcomeAPI {}

enum PhoneOutcomeLaunchRule: Sendable, Equatable {
    case none
    case presentOnlyOutcome
    case waiting(count: Int)
    case openInbox(count: Int)
}

enum PhoneOutcomeDetail: Identifiable, Sendable, Equatable {
    case canonical(WorkoutOutcomePayload)
    /// Only a past workout's forge, played again from its page in the Log. It
    /// is no news: it pays nothing, and is never marked as seen.
    case forgeAgain(WorkoutOutcomePayload)
    case correction(CorrectionOutcomePayload)
    case decayDigest(DecayDigestOutcomePayload)
    case connectionRequired(eventID: String, envelope: CachedNotificationEnvelope?)
    case unavailable(eventID: String, envelope: CachedNotificationEnvelope?)

    var id: String {
        switch self {
        case .canonical(let outcome): outcome.id
        case .forgeAgain(let outcome): "forge-again:\(outcome.id)"
        case .correction(let correction): correction.id
        case .decayDigest(let digest): digest.id
        case .connectionRequired(let eventID, _), .unavailable(let eventID, _):
            eventID
        }
    }

    var item: ProgressionInboxItem? {
        switch self {
        case .canonical(let outcome): .outcome(outcome)
        case .correction(let correction): .correction(correction)
        case .decayDigest(let digest): .decayDigest(digest)
        case .forgeAgain, .connectionRequired, .unavailable: nil
        }
    }

    init(item: ProgressionInboxItem) {
        switch item {
        case .outcome(let outcome): self = .canonical(outcome)
        case .correction(let correction): self = .correction(correction)
        case .decayDigest(let digest): self = .decayDigest(digest)
        }
    }
}

enum PhoneOutcomeBannerContent: Identifiable, Sendable, Equatable {
    case canonical(WorkoutOutcomePayload)
    case correction(CorrectionOutcomePayload)
    case decayDigest(DecayDigestOutcomePayload)
    case connectionRequired(eventID: String, envelope: CachedNotificationEnvelope)

    var id: String {
        switch self {
        case .canonical(let outcome): outcome.id
        case .correction(let correction): correction.id
        case .decayDigest(let digest): digest.id
        case .connectionRequired(let eventID, _): eventID
        }
    }

    var item: ProgressionInboxItem? {
        switch self {
        case .canonical(let outcome): .outcome(outcome)
        case .correction(let correction): .correction(correction)
        case .decayDigest(let digest): .decayDigest(digest)
        case .connectionRequired: nil
        }
    }

    init(item: ProgressionInboxItem) {
        switch item {
        case .outcome(let outcome): self = .canonical(outcome)
        case .correction(let correction): self = .correction(correction)
        case .decayDigest(let digest): self = .decayDigest(digest)
        }
    }
}

enum PhoneOutcomeDeliveryOrigin: Sendable, Equatable {
    case foreground
    case response
}

struct PhoneOutcomeConnectionIdentity: Sendable, Equatable {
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

/// Raw, in-memory context only. Unsaved credential drafts can precede the
/// canonical connection observer; they must never authorize stale decoration.
struct PhoneOutcomeSmallXPCredentials: Sendable, Equatable {
    private let serverURLString: String
    private let readKey: String
    private let appWriteKey: String
    private let notificationWriteKey: String

    @MainActor
    static func current(_ settings: ConnectionSettings) -> Self {
        .init(serverURLString: settings.serverURLString, readKey: settings.readKey,
              appWriteKey: settings.appWriteKey, notificationWriteKey: settings.notificationWriteKey)
    }
}

struct PhoneOutcomePresentationIdentity: Sendable, Equatable, Hashable {
    let readScope: String
    let configurationVersion: Int
    let generation: Int
}

struct PhoneRenderedOutcome: Sendable {
    let item: ProgressionInboxItem
    let identity: PhoneOutcomePresentationIdentity

    init(item: ProgressionInboxItem, identity: PhoneOutcomePresentationIdentity) {
        self.item = item
        self.identity = identity
    }

    init(outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) {
        self.init(item: .outcome(outcome), identity: identity)
    }
}

/// The result of the workout whose finish is on screen, for that page alone.
struct PhoneClaimedResult: Equatable {
    let outcome: WorkoutOutcomePayload
    /// False when another device had already opened it. Decided once, on arrival.
    let pours: Bool
}

/// Cancellation can arrive off the main actor. Joining a later live request and
/// cancelling its original caller's operation must be one locked decision.
private final class PhoneOutcomeRequestCancellation: @unchecked Sendable {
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

@MainActor
final class PhoneOutcomeInbox: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any PhoneWorkoutOutcomeAPI)?
    typealias IdentityProvider = @MainActor () -> PhoneOutcomeConnectionIdentity

    @Published private(set) var notificationHistory = PhoneNotificationArchive.Document()
    @Published private(set) var notificationHistoryError: String?
    @Published private(set) var canUndoClear = false
    private var notificationHistoryLoaded = false
    private let notificationArchive: PhoneNotificationArchive
    private var clearedSnapshot: PhoneNotificationArchive.Document?
    /// Deleted in the Log since launch. A page read just before can still list
    /// the result, and undoing a clear would bring it back.
    private var deletedWorkoutIDs: Set<String> = []
    var notifications: [ProgressionInboxItem] { notificationHistory.entries }
    var unreadNotificationCount: Int {
        notifications.filter { !notificationHistory.readIDs.contains($0.id) }.count
    }

    @Published private(set) var items: [ProgressionInboxItem] = []
    var outcomes: [WorkoutOutcomePayload] { items.compactMap(\.workoutOutcome) }
    @Published private(set) var unseenCount = 0
    @Published private(set) var hasMore = false
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var receiptSyncMessage: String?
    @Published private(set) var canonicalRevision = 0
    @Published private(set) var pendingForgeIDs: Set<String> = []
    /// Results whose won pet nobody has felt here yet. In memory only: one still
    /// unseen after a relaunch is read again as a new one.
    private var owedPetIDs: Set<String> = []
    @Published private(set) var launchRule: PhoneOutcomeLaunchRule = .none
    @Published var presentedDetail: PhoneOutcomeDetail? {
        didSet {
            guard !isResetting else { return }
            if presentedDetail != nil { suspendBanner() } else { advanceBanner() }
        }
    }
    @Published private(set) var banner: PhoneOutcomeBannerContent?
    @Published var isShowingInbox = false {
        didSet {
            guard !isResetting else { return }
            if isShowingInbox {
                smallXPAdmissions.removeAll()
                suspendBanner()
            } else { advanceBanner() }
        }
    }

    /// A workout is on screen, and is left alone. What would come up by itself
    /// is kept, and comes up when the player leaves the workout.
    var isHeldByWorkout = false {
        didSet {
            guard isHeldByWorkout != oldValue, !isResetting else { return }
            if isHeldByWorkout { suspendBanner() } else { advanceBanner() }
        }
    }

    /// What the finish shows. Its workout is claimed before it is sent, so
    /// nothing else here ever shows this result while the finish is up.
    @Published private(set) var claimedResult: PhoneClaimedResult?
    /// By the workout, because its result has no name until the server answers,
    /// and a push can beat that answer. In memory only: after a relaunch the
    /// pour still owed is in `pendingForgeIDs`.
    private var claim: (workoutID: String, resultID: String?, matchID: String?)?

    var presentationIdentity: PhoneOutcomePresentationIdentity {
        .init(readScope: activeIdentity.readScope,
              configurationVersion: activeIdentity.configurationVersion,
              generation: operationGeneration)
    }

    private struct SmallXPContext: Equatable {
        let identity: PhoneOutcomePresentationIdentity
        let credentials: PhoneOutcomeSmallXPCredentials?
        let credentialsGeneration: Int
        let sceneGeneration: Int
    }
    private struct SmallXPAdmission {
        let outcome: WorkoutOutcomePayload
        let notice: SmallCelebrationNotice
        let context: SmallXPContext
        var began = false
    }
    private var smallXPCredentialsProvider: @MainActor () -> PhoneOutcomeSmallXPCredentials? = { nil }
    private var smallXPCredentialsSnapshot: PhoneOutcomeSmallXPCredentials?
    private var smallXPCredentialsGeneration = 0
    private var smallXPSceneGeneration = 0
    private var smallXPActive = false
    @Published private var smallXPAdmissions: [String: SmallXPAdmission] = [:]

    private struct Fetch {
        let token: Int
        var opensDetail: Bool
        /// Read for `openResult`, which tells its caller when it fails instead of the player.
        var isQuiet = false
        let task: Task<Void, Never>
        let cancellation: PhoneOutcomeRequestCancellation
    }
    private struct Refresh {
        let token: Int
        let task: Task<Void, Never>
        let cancellation: PhoneOutcomeRequestCancellation
    }
    private var clientProvider: ClientProvider
    private var identityProvider: IdentityProvider
    /// The workout IDs of the runs made here, which look like any other of Apple Health's.
    private let recordedRuns: () -> Set<String>
    private var activeIdentity: PhoneOutcomeConnectionIdentity
    private var operationGeneration = 0
    private var nextRequestID = 0
    private var activeRefresh: Refresh?
    private var refreshQueued = false
    private var launchEvaluationRequested = false
    private var discoveryFollowsConnectionChange = false
    private var launchBacklog = false
    private var isResetting = false
    private let envelopeStore: CachedNotificationEnvelopeStore
    private let receiptPersistence: any PhoneOutcomeReceiptPersisting
    private var receiptsLoaded = false
    private var pendingReceiptIDs: Set<String> = []
    private var pendingByScope: [String: Set<String>] = [:]
    private var renderedEventIDs: Set<String> = []
    /// Results asked about once since launch, in case another device opened them.
    private var checkedElsewhereIDs: Set<String> = []
    private static let elsewhereWindow: TimeInterval = 14 * 86_400
    /// A view made in the background has shown the player nothing.
    var isOnScreen: @MainActor () -> Bool = { true }
    private var receiptRequests: [String: Int] = [:]
    private var fetches: [String: Fetch] = [:]
    private var canonicalByID: [String: ProgressionInboxItem] = [:]
    private var queuedBanners: [PhoneOutcomeBannerContent] = []
    private var lastPage: WorkoutOutcomeListPayload?

    init(
        clientProvider: @escaping ClientProvider = { nil },
        identityProvider: @escaping IdentityProvider = { .isolated },
        envelopeStore: CachedNotificationEnvelopeStore = .init(),
        receiptPersistence: any PhoneOutcomeReceiptPersisting = MemoryPhoneOutcomeReceiptPersistence(),
        notificationArchive: PhoneNotificationArchive = .init(),
        recordedRuns: @escaping () -> Set<String> = { [] }
    ) {
        self.clientProvider = clientProvider
        self.identityProvider = identityProvider
        activeIdentity = identityProvider()
        self.envelopeStore = envelopeStore
        self.receiptPersistence = receiptPersistence
        self.notificationArchive = notificationArchive
        self.recordedRuns = recordedRuns
        loadNotificationHistory()
        resumeFromHistory()
        _ = loadReceipts()
    }

    func configure(
        clientProvider: @escaping ClientProvider,
        identityProvider: @escaping IdentityProvider = { .isolated }
    ) {
        self.clientProvider = clientProvider
        self.identityProvider = identityProvider
        invalidate(connection: identityProvider())
    }

    func configureSmallXP(credentialsProvider: @escaping @MainActor () -> PhoneOutcomeSmallXPCredentials?) {
        smallXPCredentialsProvider = credentialsProvider
        updateSmallXPCredentials()
    }

    func setSmallXPActive(_ active: Bool) {
        guard smallXPActive != active else { return }
        smallXPActive = active
        smallXPSceneGeneration &+= 1
        smallXPAdmissions.removeAll()
    }

    private func updateSmallXPCredentials() {
        let current = smallXPCredentialsProvider()
        guard current != smallXPCredentialsSnapshot else { return }
        smallXPCredentialsSnapshot = current
        smallXPCredentialsGeneration &+= 1
        smallXPAdmissions.removeAll()
    }

    private func captureSmallXPContext() -> SmallXPContext? {
        updateSmallXPCredentials()
        guard smallXPActive else { return nil }
        return .init(identity: presentationIdentity, credentials: smallXPCredentialsSnapshot,
                     credentialsGeneration: smallXPCredentialsGeneration, sceneGeneration: smallXPSceneGeneration)
    }

    private func isCurrentSmallXP(_ context: SmallXPContext) -> Bool {
        smallXPActive && isCurrent(context.identity)
            && context.sceneGeneration == smallXPSceneGeneration
            && context.credentialsGeneration == smallXPCredentialsGeneration
            && context.credentials == smallXPCredentialsProvider()
    }

    func smallXPNotice(for content: PhoneOutcomeBannerContent,
                       identity: PhoneOutcomePresentationIdentity) -> SmallCelebrationNotice? {
        guard isCurrent(identity), banner == content, presentedDetail == nil, !isShowingInbox,
              case .canonical(let outcome) = content,
              let admission = smallXPAdmissions[outcome.id], admission.outcome == outcome,
              admission.context.identity == identity, isCurrentSmallXP(admission.context),
              admission.began || !renderedEventIDs.contains(outcome.id),
              let saved = canonicalByID[outcome.id]?.workoutOutcome,
              Self.sameSmallXPFacts(admission.outcome, saved) else { return nil }
        // A seen reply updates the cache but retains the mounted frozen banner.
        return admission.notice
    }

    func beginSmallXPRender(eventID: String, identity: PhoneOutcomePresentationIdentity) -> Bool {
        guard let content = banner, content.id == eventID,
              smallXPNotice(for: content, identity: identity) != nil,
              var admission = smallXPAdmissions[eventID], !admission.began else { return false }
        admission.began = true
        smallXPAdmissions[eventID] = admission
        return true
    }

    func expireSmallXP(eventID: String, identity: PhoneOutcomePresentationIdentity) {
        guard smallXPAdmissions[eventID]?.began == true,
              let content = banner, content.id == eventID,
              smallXPNotice(for: content, identity: identity) != nil else { return }
        dismissBanner(eventID: eventID)
    }

    /// All frozen facts except acknowledgement time. No changed body, award or
    /// schema may inherit a previous admission, including an upgraded receipt.
    private static func sameSmallXPFacts(_ lhs: WorkoutOutcomePayload, _ rhs: WorkoutOutcomePayload) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion && lhs.id == rhs.id && lhs.source == rhs.source
            && lhs.sourceWorkoutID == rhs.sourceWorkoutID && lhs.workoutID == rhs.workoutID
            && lhs.workoutTitle == rhs.workoutTitle && lhs.occurredAt == rhs.occurredAt
            && lhs.finalizedAt == rhs.finalizedAt && lhs.energyXP == rhs.energyXP
            && lhs.bonusWeekend == rhs.bonusWeekend && lhs.comeback == rhs.comeback && lhs.totalXP == rhs.totalXP
            && lhs.totalLevelBefore == rhs.totalLevelBefore && lhs.totalLevelAfter == rhs.totalLevelAfter
            && lhs.skillAwards == rhs.skillAwards && lhs.progression == rhs.progression
            && lhs.reward == rhs.reward && lhs.presentation == rhs.presentation
            && lhs.kinetics == rhs.kinetics && lhs.petWins == rhs.petWins
            && lhs.brokenGear == rhs.brokenGear
    }

    func connectionDidChange(_ identity: PhoneOutcomeConnectionIdentity) {
        guard identity != activeIdentity else { return }
        invalidate(connection: identity)
        discoveryFollowsConnectionChange = true
    }

    private func invalidate(connection: PhoneOutcomeConnectionIdentity) {
        isResetting = true
        defer { isResetting = false }
        pendingByScope[activeIdentity.readScope] = pendingReceiptIDs
        let scopeChanged = connection.readScope != activeIdentity.readScope
        operationGeneration &+= 1
        smallXPAdmissions.removeAll()
        activeIdentity = connection
        loadNotificationHistory()
        pendingReceiptIDs = pendingByScope[connection.readScope] ?? []
        if scopeChanged {
            renderedEventIDs = pendingReceiptIDs
            canonicalByID = [:]
            owedPetIDs = []
            checkedElsewhereIDs = []
            resumeFromHistory()
        }
        receiptsLoaded = false
        receiptSyncMessage = nil
        _ = loadReceipts()
        items = []
        lastPage = nil
        unseenCount = 0
        hasMore = false
        isLoading = false
        errorMessage = nil
        launchRule = .none
        launchEvaluationRequested = true
        discoveryFollowsConnectionChange = false
        launchBacklog = false
        claim = nil
        claimedResult = nil
        presentedDetail = nil
        banner = nil
        isShowingInbox = false
        queuedBanners = []
        activeRefresh?.task.cancel()
        activeRefresh = nil
        refreshQueued = false
        for fetch in fetches.values { fetch.task.cancel() }
        fetches = [:]
        receiptRequests = [:]
        envelopeStore.removeAll()
    }

    private func operationIdentity() -> PhoneOutcomePresentationIdentity {
        connectionDidChange(identityProvider())
        return presentationIdentity
    }

    /// A receipt belongs to the connection that opened it, even across a retry.
    func isCurrent(_ identity: PhoneOutcomePresentationIdentity) -> Bool {
        !Task.isCancelled && identity == presentationIdentity
            && activeIdentity == identityProvider()
    }

    private func requestID() -> Int {
        nextRequestID &+= 1
        return nextRequestID
    }

    static func launchRule(for unseenCount: Int) -> PhoneOutcomeLaunchRule {
        switch unseenCount {
        case ...0: .none
        case 1: .presentOnlyOutcome
        case 2...3: .waiting(count: unseenCount)
        default: .openInbox(count: unseenCount)
        }
    }

    func refresh(evaluateLaunchRule: Bool = false) async {
        guard !Task.isCancelled else { return }
        let identity = operationIdentity()
        if !notificationHistoryLoaded { loadNotificationHistory() }
        launchEvaluationRequested = launchEvaluationRequested || evaluateLaunchRule
        if let activeRefresh, activeRefresh.cancellation.join(to: activeRefresh.task) {
            refreshQueued = true
            return
        }
        let request = requestID()
        let cancellation = PhoneOutcomeRequestCancellation()
        let smallXPContext = captureSmallXPContext()
        let operation = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.performRefresh(identity: identity, request: request, smallXPContext: smallXPContext)
        }
        activeRefresh = .init(token: request, task: operation, cancellation: cancellation)
        isLoading = true
        await withTaskCancellationHandler {
            await operation.value
        } onCancel: {
            cancellation.cancelUnlessJoined(operation)
        }
    }

    private func performRefresh(identity: PhoneOutcomePresentationIdentity, request: Int,
                                smallXPContext: SmallXPContext?) async {
        defer {
            if activeRefresh?.token == request {
                activeRefresh = nil
                isLoading = false
            }
        }
        // One requested pass plus one coalesced follow-up. A moving feed or
        // persistently failing receipt cannot hold a foreground refresh forever.
        for pass in 0..<2 {
            guard isCurrent(identity), activeRefresh?.token == request else { return }
            let arrivalContext = pass == 0 ? smallXPContext : captureSmallXPContext()
            refreshQueued = false
            pendingReceiptIDs.formUnion(notificationHistory.pendingAcknowledgementIDs)
            renderedEventIDs.formUnion(notificationHistory.readIDs)
            renderedEventIDs.formUnion(notificationHistory.clearedIDs)
            await retryReceipts(identity: identity)
            guard isCurrent(identity), activeRefresh?.token == request else { return }
            guard let client = clientProvider() else {
                errorMessage = WorkoutOutcomeClientError.readNotConfigured.localizedDescription
                return
            }
            do {
                let held = heldAsNew()
                let page = try await client.unseenOutcomes(limit: 20)
                guard isCurrent(identity), activeRefresh?.token == request else { return }
                let evaluatesLaunch = launchEvaluationRequested
                lastPage = page
                for outcome in page.items {
                    accept(outcome, automaticallyPresent: !evaluatesLaunch && !launchBacklog,
                           smallXPContext: arrivalContext)
                }
                // Nobody has seen these yet, so from now on an answer about one means something.
                if notificationHistory.unaskedIDs?.isDisjoint(with: page.items.map(\.id)) == false {
                    var next = notificationHistory
                    next.unaskedIDs?.subtract(page.items.map(\.id))
                    saveNotificationHistory(next)
                }
                publishPage()
                errorMessage = nil
                if evaluatesLaunch { evaluateLaunch() }
                if unseenCount == 0 { launchBacklog = false }
                // With more to come, a missing result proves nothing. Nor does
                // one shown here while the list was on its way.
                if !page.hasMore {
                    let missing = held.intersection(heldAsNew()).subtracting(page.items.map(\.id))
                    await settleSeenElsewhere(missing, client: client, identity: identity, request: request)
                }
            } catch {
                guard isCurrent(identity), activeRefresh?.token == request else { return }
                errorMessage = Self.message(for: error)
            }
            guard refreshQueued else { break }
        }
    }

    private func publishPage() {
        guard let page = lastPage else { return }
        items = page.items
            .map { canonicalByID[$0.id] ?? $0 }
            .filter { !renderedEventIDs.contains($0.id) && !isClaimed($0) }
            .sorted { $0.finishedBefore($1) }
        let suppressedInPage = page.items.count - items.count
        unseenCount = max(items.count, page.unseenCount - suppressedInPage)
        hasMore = page.hasMore
        if case .waiting = launchRule {
            launchRule = unseenCount > 0 ? .waiting(count: unseenCount) : .none
        }
    }

    private func evaluateLaunch() {
        guard banner == nil, presentedDetail == nil, !isShowingInbox, !isHeldByWorkout else { return }
        launchEvaluationRequested = false
        // Old results belong behind the waiting banner when a code changes
        // connection. Only a genuine launch may open its existing backlog.
        launchRule = discoveryFollowsConnectionChange && unseenCount > 0
            ? .waiting(count: unseenCount) : Self.launchRule(for: unseenCount)
        discoveryFollowsConnectionChange = false
        switch launchRule {
        case .presentOnlyOutcome:
            if let only = items.first { open(only) }
        case .openInbox:
            // Old news raises no banners of its own, so waiting for it to be
            // read would only silence today's results.
            launchBacklog = items.contains { $0.workoutOutcome?.isTooLateToAnnounce != true }
            isShowingInbox = true
        case .none, .waiting: break
        }
    }

    private func accept(_ outcome: ProgressionInboxItem, automaticallyPresent: Bool,
                        smallXPContext: SmallXPContext? = nil) {
        // Old news waits unread in the inbox, without a banner of its own.
        let automaticallyPresent = automaticallyPresent && outcome.workoutOutcome?.isTooLateToAnnounce != true && !isClaimed(outcome)
        let previous = canonicalByID[outcome.id]
        // An earlier request can finish after the server upgrades this stable
        // event ID. Its valid legacy receipt must not replace the newer facts.
        if let previous {
            guard Self.sameKind(previous, outcome) else { return }
            if case .outcome(let old) = previous, case .outcome(let new) = outcome,
               new.schemaVersion < old.schemaVersion { return }
            // Nor may a list made before the result was seen make it new again.
            if previous.seenAt != nil, outcome.seenAt == nil { return }
        }
        let isNew = previous == nil
        let recoversFallback = (banner?.id == outcome.id && banner?.item == nil)
            || queuedBanners.contains { $0.id == outcome.id && $0.item == nil }
            || (presentedDetail?.id == outcome.id && presentedDetail?.item == nil)
        if let admission = smallXPAdmissions[outcome.id] {
            if let saved = outcome.workoutOutcome, Self.sameSmallXPFacts(admission.outcome, saved) {
                if saved.seenAt != nil && !admission.began { smallXPAdmissions.removeValue(forKey: outcome.id) }
            } else { smallXPAdmissions.removeValue(forKey: outcome.id) }
        }
        if isNew, automaticallyPresent, !recoversFallback, !renderedEventIDs.contains(outcome.id),
           !notificationHistory.readIDs.contains(outcome.id), !notificationHistory.clearedIDs.contains(outcome.id),
           let context = smallXPContext, isCurrentSmallXP(context),
           let workout = outcome.workoutOutcome,
           let notice = SmallCelebrationNotice.workoutXP(outcome: workout,
               configurationVersion: context.identity.configurationVersion) {
            smallXPAdmissions[outcome.id] = .init(outcome: workout, notice: notice, context: context)
        }
        let updatesProgression = previous.map { Self.changedFacts($0, outcome) } ?? false
        canonicalByID[outcome.id] = outcome
        retainNotification(outcome)
        if isNew || updatesProgression { canonicalRevision &+= 1 }
        // One this device has shown already is owed only what was kept as owed.
        if outcome.seenAt == nil, forges(outcome), previous.map({ !forges($0) }) ?? !renderedEventIDs.contains(outcome.id) {
            setForge(outcome.id, waits: true)
        }
        if outcome.seenAt == nil, !Self.petWins(outcome).isEmpty,
           previous.map({ Self.petWins($0).isEmpty }) ?? !renderedEventIDs.contains(outcome.id) {
            owedPetIDs.insert(outcome.id)
        }
        envelopeStore.discard(eventID: outcome.id)
        // Seen, and not by this device: nothing here may celebrate it again. When
        // this device showed it, the id is here already and its forge plays on,
        // as a pour does that has begun.
        if outcome.seenAt != nil, renderedEventIDs.insert(outcome.id).inserted {
            if claimedResult?.outcome.id != outcome.id { owesNothing(outcome.id) }
            queuedBanners.removeAll { $0.id == outcome.id }
        }
        if let index = queuedBanners.firstIndex(where: { $0.id == outcome.id }) {
            if case .connectionRequired = queuedBanners[index] {
                queuedBanners[index] = .init(item: outcome)
            } else if updatesProgression {
                queuedBanners[index] = .init(item: outcome)
            }
        }
        if case .connectionRequired = banner, banner?.id == outcome.id {
            banner = .init(item: outcome)
        } else if updatesProgression, banner?.id == outcome.id {
            banner = .init(item: outcome)
        }
        if case .connectionRequired = presentedDetail, presentedDetail?.id == outcome.id {
            presentedDetail = .init(item: outcome)
        } else if updatesProgression, presentedDetail?.id == outcome.id {
            presentedDetail = .init(item: outcome)
        }
        if isNew && automaticallyPresent && !notificationHistory.readIDs.contains(outcome.id)
            && !notificationHistory.clearedIDs.contains(outcome.id) {
            enqueue(.init(item: outcome))
        }
        giveToClaim(outcome)
    }

    // MARK: - The finish's own result

    /// Before Save sends anything. One claim at a time.
    func claimResult(workoutID: String) {
        connectionDidChange(identityProvider())
        guard claim?.workoutID != workoutID else { return }
        if let claim { releaseClaim(workoutID: claim.workoutID) }
        claim = (workoutID, nil, nil)
        for item in canonicalByID.values where isClaimed(item) { giveToClaim(item) }
        publishPage()
    }

    /// The server named the claimed workout's result. False, with nothing
    /// shown, if it could not be read: the next refresh brings it.
    func fetchClaimedResult(eventID: String) async -> Bool {
        guard !Task.isCancelled else { return false }
        let identity = operationIdentity()
        guard claim != nil else { return false }
        claim?.resultID = eventID
        clearTheWay(for: eventID)
        if canonicalByID[eventID] == nil { await fetchQuietly(eventID, identity: identity) }
        return isCurrent(identity) && claimedResult?.outcome.id == eventID
    }

    /// The server can acknowledge the XP page before the forge and the match
    /// have played. Keep that local obligation separate from the seen receipt.
    func didRenderFinish(_ rendered: PhoneRenderedOutcome, hasMatch: Bool, funded: Bool = false) async {
        if hasMatch, isCurrent(rendered.identity), claimedResult?.outcome.id == rendered.item.id {
            // Another device can have marked XP seen without this device
            // getting the wager receipt. Keep Later available in the bell.
            if funded, claim?.matchID != rendered.item.id { setForge(rendered.item.id, waits: true) }
            if pendingForgeIDs.contains(rendered.item.id) { claim?.matchID = rendered.item.id }
        }
        await didRenderCanonical(rendered)
    }

    /// The finish has closed. A result it never showed comes as any new one does.
    func releaseClaim(workoutID: String) {
        guard claim?.workoutID == workoutID else { return }
        let held = claimedResult.flatMap { canonicalByID[$0.outcome.id] }
        let matchID = claim?.matchID
        claim = nil
        claimedResult = nil
        publishPage()
        guard let held else { return }
        // Only reaching the local match result can discharge its pour.
        if held.seenAt != nil && held.id != matchID { owesNothing(held.id) }
        // Its whole page was the finish, so the bell does not count it as news.
        if renderedEventIDs.contains(held.id) { markRead(held.id) }
        // One already shown raises none.
        if held.workoutOutcome?.isTooLateToAnnounce != true { enqueue(.init(item: held)) }
    }

    private func isClaimed(_ item: ProgressionInboxItem) -> Bool {
        guard let claim, let workoutID = item.workoutOutcome?.workoutID else { return false }
        return workoutID == claim.workoutID
    }

    private func giveToClaim(_ item: ProgressionInboxItem) {
        guard isClaimed(item), let outcome = item.workoutOutcome else { return }
        clearTheWay(for: outcome.id)
        guard let given = claimedResult else {
            claimedResult = .init(outcome: outcome, pours: pendingForgeIDs.contains(outcome.id))
            return
        }
        // Once it is drawn, or opened anywhere, its figures stand still.
        guard !renderedEventIDs.contains(outcome.id), given.outcome != outcome else { return }
        claimedResult = .init(outcome: outcome, pours: given.pours)
    }

    /// A notice that came before its result could be read, whose workout nobody could tell.
    private func clearTheWay(for eventID: String) {
        queuedBanners.removeAll { $0.id == eventID }
        dismissBanner(eventID: eventID)
        if presentedDetail?.id == eventID { presentedDetail = nil }
    }

    private static func sameKind(_ lhs: ProgressionInboxItem, _ rhs: ProgressionInboxItem) -> Bool {
        switch (lhs, rhs) {
        case (.outcome, .outcome), (.correction, .correction), (.decayDigest, .decayDigest): true
        default: false
        }
    }

    private static func changedFacts(_ lhs: ProgressionInboxItem, _ rhs: ProgressionInboxItem) -> Bool {
        switch (lhs, rhs) {
        case (.outcome(let old), .outcome(let new)):
            old.schemaVersion != new.schemaVersion || old.progression != new.progression || old.kinetics != new.kinetics
                || old.petWins != new.petWins
        case (.correction(let old), .correction(let new)):
            old.cause != new.cause || old.sourceWorkoutID != new.sourceWorkoutID
                || old.occurredAt != new.occurredAt || old.finalizedAt != new.finalizedAt
                || old.skills != new.skills || old.presentation != new.presentation
        case (.decayDigest(let old), .decayDigest(let new)):
            old.schemaVersion != new.schemaVersion || old.occurredAt != new.occurredAt
                || old.finalizedAt != new.finalizedAt || old.forecastAt != new.forecastAt
                || old.skills != new.skills || old.presentation != new.presentation
        default: true
        }
    }

    func finishForge(_ eventID: String, identity: PhoneOutcomePresentationIdentity) {
        guard isCurrent(identity) else { return }
        setForge(eventID, waits: false)
    }

    /// The pour is over, and it names the pets as well. A forge names none: the
    /// result that comes after it does.
    func finishPour(_ eventID: String, identity: PhoneOutcomePresentationIdentity) {
        guard isCurrent(identity) else { return }
        owesNothing(eventID)
    }

    /// True once for a result that won a pet: whatever shows the pet first asks,
    /// and gives the feel of it.
    func celebratesPets(of eventID: String) -> Bool { owedPetIDs.remove(eventID) != nil }

    private static func petWins(_ item: ProgressionInboxItem) -> [Skill] { item.workoutOutcome?.petWins ?? [] }

    /// Played here to its end, or opened on another device.
    private func owesNothing(_ eventID: String) {
        setForge(eventID, waits: false)
        owedPetIDs.remove(eventID)
    }

    /// Whether it has something of its own to play the first time it is shown:
    /// a forge, or the pour of a workout recorded here.
    private func forges(_ item: ProgressionInboxItem) -> Bool {
        guard let outcome = item.workoutOutcome else { return false }
        return (outcome.kinetics?.eligibleUnits ?? 0) > 0 || isRecordedHere(outcome)
    }

    /// Asked here and not of the ID alone, because a run made here has the same
    /// shape of ID as every other in Apple Health. The source cannot tell
    /// either: a lift logged here is stored as Hevy's.
    func isRecordedHere(_ outcome: WorkoutOutcomePayload) -> Bool {
        guard let workoutID = outcome.workoutID else { return false }
        return LoggedWorkouts.isLoggedHere(workoutID: workoutID) || recordedRuns().contains(workoutID)
    }

    /// Recorded here, and its XP has not poured on this device yet. `finishForge`
    /// ends it, as it ends a forge.
    func owesPour(_ outcome: WorkoutOutcomePayload) -> Bool {
        pendingForgeIDs.contains(outcome.id) && isRecordedHere(outcome)
    }

    /// Kept with the bell, so closing the app does not lose a forge.
    private func setForge(_ eventID: String, waits: Bool) {
        guard pendingForgeIDs.contains(eventID) != waits else { return }
        if waits { pendingForgeIDs.insert(eventID) } else { pendingForgeIDs.remove(eventID) }
        saveNotificationHistory(notificationHistory)
    }

    /// What this device still owed, and had shown, when it last stopped.
    private func resumeFromHistory() {
        pendingForgeIDs = notificationHistory.waitingForgeIDs ?? []
        renderedEventIDs.formUnion(notificationHistory.entries.filter { $0.seenAt != nil }.map(\.id))
    }

    func openOldest() {
        guard let oldest = items.first else { openInbox(); return }
        open(oldest)
    }

    func open(_ outcome: WorkoutOutcomePayload) {
        open(.outcome(outcome))
    }

    /// Seen receipts remain in this canonical store after leaving the unseen
    /// page. Refuse ambiguous or retired matches instead of guessing an ID.
    func canonicalWorkout(
        for workoutID: String,
        connection: PhoneOutcomeConnectionIdentity
    ) -> WorkoutOutcomePayload? {
        guard connection == activeIdentity, activeIdentity == identityProvider() else { return nil }
        let matches = canonicalByID.values.compactMap(\.workoutOutcome)
            .filter { $0.workoutID == workoutID }
        return matches.count == 1 ? matches[0] : nil
    }

    func open(_ outcome: WorkoutOutcomePayload, identity: PhoneOutcomePresentationIdentity) {
        guard isCurrent(identity) else { return }
        open(outcome)
    }

    func open(_ outcome: ProgressionInboxItem) {
        // A tapped notice finds the finish on screen already.
        guard canonicalByID[outcome.id] == outcome, !isClaimed(outcome) else { return }
        smallXPAdmissions.removeValue(forKey: outcome.id)
        launchRule = .none
        queuedBanners.removeAll { $0.id == outcome.id }
        presentedDetail = .init(item: outcome)
    }

    private func loadNotificationHistory() {
        notificationHistory = .init()
        clearedSnapshot = nil
        canUndoClear = false
        notificationHistoryLoaded = false
        notificationHistoryError = nil
        do {
            var history = try notificationArchive.load(scope: activeIdentity.readScope)
            // The tray keeps its own copy of a seen result and never fetches it
            // again, so the server's restored figures would not reach it.
            history.entries = history.entries.map { $0.restoringProgressionBeforeAward() }.withoutDeletedWorkouts()
            if history.waitingForgeIDs == nil {
                let new = history.entries.filter { $0.seenAt == nil && !history.readIDs.contains($0.id) }
                history.waitingForgeIDs = Set(new.filter(forges).map(\.id))
                history.unaskedIDs = Set(new.map(\.id))
            }
            notificationHistory = history
            notificationHistoryLoaded = true
        }
        catch { notificationHistoryError = "Notifications couldn't be loaded. Try again shortly." }
    }

    @discardableResult
    private func saveNotificationHistory(_ next: PhoneNotificationArchive.Document) -> Bool {
        guard notificationHistoryLoaded, activeIdentity == identityProvider() else { return false }
        var next = next
        next.entries = next.entries.withoutDeletedWorkouts(and: deletedWorkoutIDs)
        let kept = Set(next.entries.map(\.id))
        next.waitingForgeIDs = pendingForgeIDs.intersection(kept)
        next.unaskedIDs?.formIntersection(kept)
        do {
            try notificationArchive.save(next, scope: activeIdentity.readScope)
            notificationHistory = next
            notificationHistoryError = nil
            return true
        } catch {
            notificationHistoryError = "Notifications couldn't be saved. Try again shortly."
            return false
        }
    }

    private func retainNotification(_ item: ProgressionInboxItem) {
        guard !notificationHistory.clearedIDs.contains(item.id) else { return }
        var next = notificationHistory
        if let index = next.entries.firstIndex(where: { $0.id == item.id }) {
            next.entries[index] = item
        } else { next.entries.append(item) }
        next.entries.sort { $1.finishedBefore($0) }
        if next != notificationHistory { saveNotificationHistory(next) }
    }

    /// A workout deleted here is off the Log, so its result leaves the bell.
    /// The server reports a deletion only when it changed a level.
    func workoutWasDeleted(_ workoutID: String) {
        deletedWorkoutIDs.insert(workoutID)
        let gone = Set(notifications.filter { $0.workoutOutcome?.workoutID == workoutID }.map(\.id))
        guard !gone.isEmpty else { return }
        var next = notificationHistory
        next.clearedIDs.formUnion(gone)
        guard saveNotificationHistory(next) else { return }
        renderedEventIDs.formUnion(gone)
        queuedBanners.removeAll { gone.contains($0.id) }
        for id in gone { dismissBanner(eventID: id) }
        publishPage()
    }

    func markAllNotificationsRead() {
        var next = notificationHistory
        next.readIDs.formUnion(next.entries.map(\.id))
        next.pendingAcknowledgementIDs.formUnion(next.entries.filter { $0.seenAt == nil }.map(\.id))
        if saveNotificationHistory(next) { acknowledgeTrayActions() }
    }

    func clearNotifications() {
        let previous = notificationHistory
        var next = previous
        next.clearedIDs.formUnion(next.entries.map(\.id))
        next.pendingAcknowledgementIDs.formUnion(next.entries.filter { $0.seenAt == nil }.map(\.id))
        next.entries = []
        if saveNotificationHistory(next) {
            clearedSnapshot = previous
            canUndoClear = !previous.entries.isEmpty
            acknowledgeTrayActions()
        }
    }

    private func acknowledgeTrayActions() {
        let ids = notificationHistory.readIDs.union(notificationHistory.clearedIDs)
        for id in ids { smallXPAdmissions.removeValue(forKey: id) }
        queuedBanners.removeAll { ids.contains($0.id) }
        if let banner, ids.contains(banner.id) { self.banner = nil }
        renderedEventIDs.formUnion(ids)
        launchRule = .none
        publishPage()
        // Explicit tray actions acknowledge delivery; the durable archive remains separate.
        Task { await refresh() }
    }

    func undoClearNotifications() {
        guard let previous = clearedSnapshot else { return }
        var next = notificationHistory
        let restoredIDs = Set(previous.entries.map(\.id))
        next.clearedIDs.subtract(restoredIDs)
        next.readIDs.formUnion(previous.readIDs)
        // Clearing marked these seen, and the server's answers did not reach the
        // cleared copies. Put back unmarked, they would look like results
        // another device has opened.
        next.entries.append(contentsOf: previous.entries.filter { old in
            !next.entries.contains(where: { $0.id == old.id })
        }.map { canonicalByID[$0.id] ?? $0 })
        next.entries.sort { $1.finishedBefore($0) }
        if saveNotificationHistory(next) { clearedSnapshot = nil; canUndoClear = false }
    }

    func openNotification(_ item: ProgressionInboxItem) {
        guard activeIdentity == identityProvider(), notifications.contains(where: { $0.id == item.id }), !isClaimed(item) else { return }
        var next = notificationHistory
        next.readIDs.insert(item.id)
        guard saveNotificationHistory(next) else { return }
        // The tray retains a canonical receipt even after the delivery queue has drained.
        canonicalByID[item.id] = canonicalByID[item.id] ?? item
        open(canonicalByID[item.id] ?? item)
    }

    func openInbox() {
        launchRule = .none
        isShowingInbox = true
    }

    func handle(
        userInfo: [AnyHashable: Any],
        origin: PhoneOutcomeDeliveryOrigin,
        receivedAt: Date = Date()
    ) async {
        guard !Task.isCancelled else { return }
        let identity = operationIdentity()
        let metadata = PhoneNotificationMetadata.parse(userInfo)
        if let envelope = PhoneNotificationMetadata.alertEnvelope(from: userInfo, receivedAt: receivedAt) {
            envelopeStore.capture(envelope)
        }
        guard metadata.hasValidWorkoutOutcomeRoute, let eventID = metadata.eventID else {
            // One that came by itself, such as an achievement, never leaves a workout.
            if origin == .response || !isHeldByWorkout { openInbox() }
            return
        }
        if origin == .response { smallXPAdmissions.removeValue(forKey: eventID) }
        if var existing = fetches[eventID], !existing.task.isCancelled {
            if origin == .foreground { return }
            if existing.cancellation.join(to: existing.task) {
                existing.opensDetail = true
                existing.isQuiet = false
                fetches[eventID] = existing
                return
            }
        }
        if origin == .foreground, canonicalByID[eventID] != nil { return }
        guard let client = clientProvider() else {
            presentFailure(eventID: eventID, origin: origin, notFound: false)
            return
        }
        let request = requestID()
        let cancellation = PhoneOutcomeRequestCancellation()
        let smallXPContext = origin == .foreground ? captureSmallXPContext() : nil
        let operation = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.performFetch(eventID: eventID, client: client, identity: identity, request: request,
                                    smallXPContext: smallXPContext)
        }
        fetches[eventID] = .init(token: request, opensDetail: origin == .response,
                                 task: operation, cancellation: cancellation)
        await withTaskCancellationHandler {
            await operation.value
        } onCancel: {
            cancellation.cancelUnlessJoined(operation)
        }
    }

    /// Opens one result by its name, for a screen that is waiting for it. True
    /// once it is open; false, with nothing shown, if it could not be read.
    func openResult(id: String) async -> Bool {
        guard !Task.isCancelled else { return false }
        let identity = operationIdentity()
        if canonicalByID[id] == nil { await fetchQuietly(id, identity: identity) }
        guard isCurrent(identity), let item = canonicalByID[id], !isClaimed(item) else { return false }
        open(item)
        return true
    }

    private func fetchQuietly(_ eventID: String, identity: PhoneOutcomePresentationIdentity) async {
        if var existing = fetches[eventID], !existing.task.isCancelled, existing.cancellation.join(to: existing.task) {
            // A read the player asked for by a tap still answers them.
            existing.isQuiet = !existing.opensDetail
            fetches[eventID] = existing
            await existing.task.value
            return
        }
        guard let client = clientProvider() else { return }
        let request = requestID()
        let cancellation = PhoneOutcomeRequestCancellation()
        let operation = Task<Void, Never> { @MainActor [weak self] in
            await self?.performFetch(eventID: eventID, client: client, identity: identity, request: request,
                                     smallXPContext: nil)
        }
        fetches[eventID] = .init(token: request, opensDetail: false, isQuiet: true, task: operation, cancellation: cancellation)
        await withTaskCancellationHandler {
            await operation.value
        } onCancel: {
            cancellation.cancelUnlessJoined(operation)
        }
    }

    private func performFetch(
        eventID: String, client: any PhoneWorkoutOutcomeAPI,
        identity: PhoneOutcomePresentationIdentity, request: Int, smallXPContext: SmallXPContext?
    ) async {
        defer {
            if fetches[eventID]?.token == request { fetches.removeValue(forKey: eventID) }
        }
        do {
            let outcome = try await client.inboxItem(eventID: eventID)
            guard isCurrent(identity), fetches[eventID]?.token == request else { return }
            let opensDetail = fetches[eventID]?.opensDetail == true
            let isAskedFor = opensDetail || fetches[eventID]?.isQuiet == true
            accept(outcome, automaticallyPresent: !isAskedFor,
                   smallXPContext: isAskedFor ? nil : smallXPContext)
            if opensDetail, let canonical = canonicalByID[eventID] { open(canonical) }
        } catch {
            guard isCurrent(identity), let fetch = fetches[eventID], fetch.token == request, !fetch.isQuiet else { return }
            presentFailure(eventID: eventID,
                           origin: fetches[eventID]?.opensDetail == true ? .response : .foreground,
                           notFound: (error as? WorkoutOutcomeClientError) == .notFound)
        }
    }

    func didRenderCanonical(_ rendered: PhoneRenderedOutcome) async {
        let outcome = rendered.item
        guard isOnScreen(), isCurrent(rendered.identity), outcome.seenAt == nil,
              canonicalByID[outcome.id] == outcome,
              (banner?.item == outcome || presentedDetail?.item == outcome || claimedItem == outcome),
              !renderedEventIDs.contains(outcome.id) else { return }
        // Ordinary factual rendering wins even when persistence needs a retry.
        // A begun decoration stays consumed independently of that retry owner.
        if smallXPAdmissions[outcome.id]?.began != true { smallXPAdmissions.removeValue(forKey: outcome.id) }
        retainNotification(outcome)
        guard notificationHistory.clearedIDs.contains(outcome.id)
                || notificationHistory.entries.contains(where: { $0.id == outcome.id }) else {
            receiptSyncMessage = "Notifications need sync. Their history couldn't be saved yet."
            return
        }
        renderedEventIDs.insert(outcome.id)
        pendingReceiptIDs.insert(outcome.id)
        pendingByScope[activeIdentity.readScope] = pendingReceiptIDs
        publishPage()
        guard persistReceipts() else { return }
        let succeeded = await sendReceipt(outcome.id, identity: rendered.identity)
        if succeeded, isCurrent(rendered.identity), hasMore { await refresh() }
    }

    private var claimedItem: ProgressionInboxItem? { claimedResult.map { .outcome($0.outcome) } }

    /// Coming back to a banner or a page that was made in the background.
    func acknowledgeShown() async {
        guard let item = claimedItem ?? presentedDetail?.item ?? banner?.item else { return }
        await didRenderCanonical(.init(item: item, identity: presentationIdentity))
    }

    /// Results this device holds as new. The list names only what nobody has
    /// seen, so one that has left it was opened on another device, or deleted.
    private func heldAsNew(now: Date = Date()) -> Set<String> {
        let held = Array(canonicalByID.values) + notificationHistory.entries
        return Set(held.filter {
            $0.seenAt == nil && now.timeIntervalSince($0.finalizedAt) < Self.elsewhereWindow
        }.map(\.id)).subtracting(pendingReceiptIDs).subtracting(checkedElsewhereIDs)
            .subtracting(notificationHistory.unaskedIDs ?? [])
    }

    private func settleSeenElsewhere(_ ids: Set<String>, client: any PhoneWorkoutOutcomeAPI,
                                     identity: PhoneOutcomePresentationIdentity, request: Int) async {
        for id in ids.sorted().prefix(20) {
            let item: ProgressionInboxItem
            do { item = try await client.inboxItem(eventID: id) }
            catch WorkoutOutcomeClientError.notFound { checkedElsewhereIDs.insert(id); continue }
            catch { return } // Offline: the next refresh asks again.
            guard isCurrent(identity), activeRefresh?.token == request else { return }
            checkedElsewhereIDs.insert(id)
            guard item.seenAt != nil else { continue } // Deleted, not opened: leave it.
            accept(item, automaticallyPresent: false)
            // A page already open here is left to finish, and so is a pour.
            if presentedDetail?.id != id, claimedResult?.outcome.id != id { owesNothing(id) }
            markRead(id)
        }
    }

    /// It stays in the bell, and is no longer counted there.
    private func markRead(_ eventID: String) {
        var next = notificationHistory
        guard next.entries.contains(where: { $0.id == eventID }), next.readIDs.insert(eventID).inserted else { return }
        saveNotificationHistory(next)
    }

    private func loadReceipts() -> Bool {
        guard !receiptsLoaded else { return true }
        do {
            pendingReceiptIDs.formUnion(try receiptPersistence.load(scope: activeIdentity.readScope))
            renderedEventIDs.formUnion(pendingReceiptIDs)
            pendingByScope[activeIdentity.readScope] = pendingReceiptIDs
            receiptsLoaded = true
            return true
        } catch {
            receiptSyncMessage = "Workout receipts need sync. " + Self.message(for: error)
            return false
        }
    }

    private func persistReceipts() -> Bool {
        guard loadReceipts() else { return false }
        do {
            try receiptPersistence.save(pendingReceiptIDs, scope: activeIdentity.readScope)
            return true
        } catch {
            receiptSyncMessage = "Workout receipts need sync. " + Self.message(for: error)
            return false
        }
    }

    private func retryReceipts(identity: PhoneOutcomePresentationIdentity) async {
        guard isCurrent(identity), loadReceipts() else { return }
        guard !pendingReceiptIDs.isEmpty else {
            receiptSyncMessage = nil
            return
        }
        guard persistReceipts() else { return }
        for eventID in pendingReceiptIDs.sorted() {
            guard isCurrent(identity) else { return }
            _ = await sendReceipt(eventID, identity: identity)
        }
    }

    @discardableResult
    private func sendReceipt(_ eventID: String, identity: PhoneOutcomePresentationIdentity) async -> Bool {
        guard isCurrent(identity), pendingReceiptIDs.contains(eventID),
              receiptRequests[eventID] == nil else { return false }
        guard let client = clientProvider() else {
            receiptSyncMessage = "Workout receipts need sync. "
                + WorkoutOutcomeClientError.readNotConfigured.localizedDescription
            return false
        }
        let request = requestID()
        receiptRequests[eventID] = request
        defer {
            if receiptRequests[eventID] == request { receiptRequests.removeValue(forKey: eventID) }
        }
        do {
            let seen = try await client.markItemSeen(eventID: eventID)
            guard isCurrent(identity) else { return false }
            guard seen.id == eventID, seen.seenAt != nil else {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            // A retry after migration can be the first read of the upgraded
            // receipt. Its Stats facts are valid even if local retry cleanup
            // later fails; the stable event ID remains the write identity.
            let previous = canonicalByID[eventID]
            if let previous, !Self.sameKind(previous, seen) {
                throw WorkoutOutcomeClientError.malformedResponse
            }
            if previous.map({ Self.changedFacts($0, seen) }) ?? true {
                accept(seen, automaticallyPresent: false)
            } else {
                // Keep the current presentation stable, but reopening the
                // cached receipt must know it has already been acknowledged.
                canonicalByID[eventID] = seen
                retainNotification(seen)
            }
            let remaining = pendingReceiptIDs.subtracting([eventID])
            try receiptPersistence.save(remaining, scope: activeIdentity.readScope)
            pendingReceiptIDs = remaining
            pendingByScope[activeIdentity.readScope] = remaining
            if notificationHistory.pendingAcknowledgementIDs.contains(eventID) {
                var next = notificationHistory
                next.pendingAcknowledgementIDs.remove(eventID)
                saveNotificationHistory(next)
            }
            if remaining.isEmpty { receiptSyncMessage = nil }
            return true
        } catch {
            guard isCurrent(identity) else { return false }
            receiptSyncMessage = "Workout receipts need sync. " + Self.message(for: error)
            return false
        }
    }

    private func enqueue(_ content: PhoneOutcomeBannerContent) {
        guard !renderedEventIDs.contains(content.id) else { return }
        if banner?.id == content.id { banner = content; return }
        if presentedDetail?.id == content.id { return }
        queuedBanners.removeAll { $0.id == content.id }
        queuedBanners.append(content)
        advanceBanner()
    }

    /// As `ProgressionInboxItem.finishedBefore` has them.
    private static func dates(for content: PhoneOutcomeBannerContent) -> (finished: Date, happened: Date) {
        switch content {
        case .canonical(let outcome): (outcome.finalizedAt, outcome.occurredAt)
        case .correction(let correction): (correction.finalizedAt, correction.occurredAt)
        case .decayDigest(let digest): (digest.finalizedAt, digest.occurredAt)
        case .connectionRequired(_, let envelope): (envelope.receivedAt, envelope.receivedAt)
        }
    }

    private func suspendBanner() {
        guard let current = banner else { return }
        smallXPAdmissions.removeValue(forKey: current.id)
        banner = nil
        if presentedDetail?.id != current.id, !renderedEventIDs.contains(current.id) {
            queuedBanners.insert(current, at: 0)
        }
    }

    private func advanceBanner() {
        guard !isResetting, banner == nil, presentedDetail == nil, !isShowingInbox, !isHeldByWorkout else { return }
        queuedBanners.removeAll { renderedEventIDs.contains($0.id) }
        guard !queuedBanners.isEmpty else {
            if launchEvaluationRequested, lastPage != nil { evaluateLaunch() }
            return
        }
        // Recovery can replace an envelope's arrival date with an older
        // canonical finalization date. Order at consumption after every edit.
        queuedBanners.sort {
            let one = Self.dates(for: $0), other = Self.dates(for: $1)
            return (one.finished, one.happened, $0.id) < (other.finished, other.happened, $1.id)
        }
        banner = queuedBanners.removeFirst()
    }

    func dismissBanner(eventID: String) {
        guard banner?.id == eventID else { return }
        smallXPAdmissions.removeValue(forKey: eventID)
        banner = nil
        advanceBanner()
    }

    func selectBanner() {
        guard let current = banner else { return }
        // Acknowledging a rendered banner keeps its visible content stable.
        // Opening it must use the saved seen receipt, so the forge cannot replay.
        if let item = current.item, let saved = canonicalByID[current.id],
           !Self.changedFacts(item, saved) {
            open(saved)
            return
        }
        switch current {
        case .canonical(let outcome): open(outcome)
        case .correction(let correction): open(.correction(correction))
        case .decayDigest(let digest): open(.decayDigest(digest))
        case .connectionRequired(let eventID, let envelope):
            presentedDetail = .connectionRequired(eventID: eventID, envelope: envelope)
        }
    }

    private func presentFailure(eventID: String, origin: PhoneOutcomeDeliveryOrigin, notFound: Bool) {
        // The finish is up for this one, and says itself that it is on its way.
        guard claim?.resultID != eventID else { return }
        let envelope = envelopeStore.envelope(for: eventID)
        if origin == .foreground, let envelope {
            enqueue(.connectionRequired(eventID: eventID, envelope: envelope))
        } else if origin == .response || (envelope != nil && presentedDetail == nil) {
            presentedDetail = notFound
                ? .unavailable(eventID: eventID, envelope: envelope)
                : .connectionRequired(eventID: eventID, envelope: envelope)
        }
        // A `.foreground`-origin failure with no captured envelope falls
        // through here silently (nit, review 25 Sep): a `.silentBackground`
        // delivery has no `aps.alert`, so it never has one to capture, and a
        // full-screen "connection required" detail the user never asked to
        // open is worse than nothing to show for a push nothing was ever
        // shown for in the first place. `.response` (an actual tap) is
        // unaffected and always gets feedback.
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return "Couldn't load workout outcomes."
    }
}
