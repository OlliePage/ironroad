import Foundation
import IronroadCore

protocol PhoneWorkoutOutcomeAPI: Sendable {
    func unseenOutcomes(limit: Int) async throws -> WorkoutOutcomeListPayload
    func outcome(eventID: String) async throws -> WorkoutOutcomePayload
    func markSeen(eventID: String) async throws -> WorkoutOutcomePayload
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
    case connectionRequired(eventID: String, envelope: CachedNotificationEnvelope?)
    case unavailable(eventID: String, envelope: CachedNotificationEnvelope?)

    var id: String {
        switch self {
        case .canonical(let outcome): outcome.id
        case .connectionRequired(let eventID, _), .unavailable(let eventID, _):
            eventID
        }
    }
}

enum PhoneOutcomeBannerContent: Identifiable, Sendable, Equatable {
    case canonical(WorkoutOutcomePayload)
    case connectionRequired(eventID: String, envelope: CachedNotificationEnvelope)

    var id: String {
        switch self {
        case .canonical(let outcome): outcome.id
        case .connectionRequired(let eventID, _): eventID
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
            readScope: RecoveryEnergyScopeIdentity.make(
                baseURL: settings.configuration?.url,
                readKey: settings.configuration?.key ?? ""
            ),
            configurationVersion: version ?? settings.configurationVersion
        )
    }
}

@MainActor
final class PhoneOutcomeInbox: ObservableObject {
    typealias ClientProvider = @MainActor () -> (any PhoneWorkoutOutcomeAPI)?
    typealias IdentityProvider = @MainActor () -> PhoneOutcomeConnectionIdentity

    private struct OperationIdentity: Equatable {
        let connection: PhoneOutcomeConnectionIdentity
        let generation: Int
    }

    @Published private(set) var outcomes: [WorkoutOutcomePayload] = []
    @Published private(set) var unseenCount = 0
    @Published private(set) var hasMore = false
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var launchRule: PhoneOutcomeLaunchRule = .none
    @Published var presentedDetail: PhoneOutcomeDetail?
    @Published var banner: PhoneOutcomeBannerContent?
    @Published var isShowingInbox = false

    private var clientProvider: ClientProvider
    private var identityProvider: IdentityProvider
    private var activeIdentity: PhoneOutcomeConnectionIdentity
    private var operationGeneration = 0
    private var refreshGeneration = 0
    private let envelopeStore: CachedNotificationEnvelopeStore
    private var inFlightEventIDs: Set<String> = []
    private var foregroundEventIDs: Set<String> = []
    private var receiptEventIDs: Set<String> = []

    init(
        clientProvider: @escaping ClientProvider = { nil },
        identityProvider: @escaping IdentityProvider = { .isolated },
        envelopeStore: CachedNotificationEnvelopeStore = .init()
    ) {
        self.clientProvider = clientProvider
        self.identityProvider = identityProvider
        activeIdentity = identityProvider()
        self.envelopeStore = envelopeStore
    }

    func configure(
        clientProvider: @escaping ClientProvider,
        identityProvider: @escaping IdentityProvider = { .isolated }
    ) {
        self.clientProvider = clientProvider
        self.identityProvider = identityProvider
        invalidate(connection: identityProvider())
    }

    func connectionDidChange(_ identity: PhoneOutcomeConnectionIdentity) {
        guard identity != activeIdentity else { return }
        invalidate(connection: identity)
    }

    private func invalidate(connection: PhoneOutcomeConnectionIdentity) {
        operationGeneration &+= 1
        refreshGeneration &+= 1
        activeIdentity = connection
        outcomes = []
        unseenCount = 0
        hasMore = false
        isLoading = false
        errorMessage = nil
        launchRule = .none
        presentedDetail = nil
        banner = nil
        isShowingInbox = false
        inFlightEventIDs = []
        foregroundEventIDs = []
        receiptEventIDs = []
        envelopeStore.removeAll()
    }

    private func operationIdentity() -> OperationIdentity {
        connectionDidChange(identityProvider())
        return .init(connection: activeIdentity, generation: operationGeneration)
    }

    private func isCurrent(_ identity: OperationIdentity) -> Bool {
        !Task.isCancelled && identity.generation == operationGeneration
            && identity.connection == identityProvider()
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
        refreshGeneration &+= 1
        let generation = refreshGeneration
        guard let client = clientProvider() else {
            errorMessage = WorkoutOutcomeClientError.readNotConfigured.localizedDescription
            isLoading = false
            return
        }
        isLoading = true
        defer {
            if identity.generation == operationGeneration, generation == refreshGeneration {
                isLoading = false
            }
        }
        do {
            let page = try await client.unseenOutcomes(limit: 20)
            guard isCurrent(identity), generation == refreshGeneration else { return }
            outcomes = page.outcomes.sorted {
                if $0.finalizedAt == $1.finalizedAt { return $0.id < $1.id }
                return $0.finalizedAt < $1.finalizedAt
            }
            unseenCount = page.unseenCount
            hasMore = page.hasMore
            errorMessage = nil
            guard evaluateLaunchRule else { return }
            launchRule = Self.launchRule(for: page.unseenCount)
            if launchRule == .presentOnlyOutcome, let only = outcomes.first {
                presentedDetail = .canonical(only)
            } else if case .openInbox = launchRule {
                isShowingInbox = true
            }
        } catch {
            guard isCurrent(identity), generation == refreshGeneration else { return }
            errorMessage = Self.message(for: error)
        }
    }

    func openOldest() {
        guard let oldest = outcomes.first else {
            isShowingInbox = true
            return
        }
        presentedDetail = .canonical(oldest)
        launchRule = .none
    }

    func open(_ outcome: WorkoutOutcomePayload) {
        presentedDetail = .canonical(outcome)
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
        if let envelope = PhoneNotificationMetadata.alertEnvelope(
            from: userInfo,
            receivedAt: receivedAt
        ) {
            envelopeStore.capture(envelope)
        }
        guard metadata.hasValidWorkoutOutcomeRoute,
              let eventID = metadata.eventID else {
            launchRule = .none
            isShowingInbox = true
            return
        }

        if origin == .foreground,
           foregroundEventIDs.contains(eventID) || inFlightEventIDs.contains(eventID) {
            return
        }
        if origin == .foreground { foregroundEventIDs.insert(eventID) }
        inFlightEventIDs.insert(eventID)
        defer {
            if identity.generation == operationGeneration {
                inFlightEventIDs.remove(eventID)
                if Task.isCancelled { foregroundEventIDs.remove(eventID) }
            }
        }

        guard let client = clientProvider() else {
            foregroundEventIDs.remove(eventID)
            presentFailure(eventID: eventID, origin: origin, notFound: false)
            return
        }
        do {
            let outcome = try await client.outcome(eventID: eventID)
            guard isCurrent(identity) else { return }
            envelopeStore.discard(eventID: eventID)
            if origin == .foreground {
                banner = .canonical(outcome)
            } else {
                presentedDetail = .canonical(outcome)
            }
        } catch {
            guard isCurrent(identity) else { return }
            foregroundEventIDs.remove(eventID)
            presentFailure(
                eventID: eventID,
                origin: origin,
                notFound: (error as? WorkoutOutcomeClientError) == .notFound
            )
        }
    }

    /// Called by a factual banner or reveal after its stored presentation has
    /// entered the view hierarchy. Offline envelopes never call this method.
    func didRenderCanonical(_ outcome: WorkoutOutcomePayload) async {
        guard !Task.isCancelled else { return }
        let identity = operationIdentity()
        guard outcome.seenAt == nil,
              receiptEventIDs.insert(outcome.id).inserted,
              let client = clientProvider() else { return }
        do {
            _ = try await client.markSeen(eventID: outcome.id)
            guard isCurrent(identity) else { return }
            outcomes.removeAll { $0.id == outcome.id }
            unseenCount = max(0, unseenCount - 1)
            hasMore = unseenCount > outcomes.count
            errorMessage = nil
        } catch {
            guard isCurrent(identity) else { return }
            receiptEventIDs.remove(outcome.id)
            errorMessage = Self.message(for: error)
        }
    }

    func dismissBanner(eventID: String) {
        guard banner?.id == eventID else { return }
        banner = nil
    }

    func selectBanner() {
        guard let banner else { return }
        switch banner {
        case .canonical(let outcome):
            presentedDetail = .canonical(outcome)
        case .connectionRequired(let eventID, let envelope):
            presentedDetail = .connectionRequired(
                eventID: eventID,
                envelope: envelope
            )
        }
        self.banner = nil
    }

    private func presentFailure(
        eventID: String,
        origin: PhoneOutcomeDeliveryOrigin,
        notFound: Bool
    ) {
        let envelope = envelopeStore.envelope(for: eventID)
        if origin == .foreground, let envelope {
            banner = .connectionRequired(eventID: eventID, envelope: envelope)
        } else {
            presentedDetail = notFound
                ? .unavailable(eventID: eventID, envelope: envelope)
                : .connectionRequired(eventID: eventID, envelope: envelope)
        }
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription {
            return description
        }
        return "Couldn't load workout outcomes."
    }
}
