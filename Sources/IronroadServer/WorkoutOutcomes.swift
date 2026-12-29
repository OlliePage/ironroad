import Foundation
import IronroadCore

public enum WorkoutOutcomeStoreError: Error, Sendable, Equatable {
    case validation
    case notFound
    case conflict
    case unavailable
    case corruption
}

public struct WorkoutEventShell: Sendable, Equatable {
    public let eventID: String
    public let schemaVersion: Int
    public let source: WorkoutOutcomeSource
    public let sourceWorkoutID: String
    public let workoutID: String
    public let workoutTitle: String
    public let occurredAt: Date
    public let createdAt: Date

    public init(
        eventID: String,
        schemaVersion: Int = 1,
        source: WorkoutOutcomeSource,
        sourceWorkoutID: String,
        workoutID: String,
        workoutTitle: String,
        occurredAt: Date,
        createdAt: Date
    ) {
        self.eventID = eventID
        self.schemaVersion = schemaVersion
        self.source = source
        self.sourceWorkoutID = sourceWorkoutID
        self.workoutID = workoutID
        self.workoutTitle = workoutTitle
        self.occurredAt = occurredAt
        self.createdAt = createdAt
    }
}

public struct TerminalWorkoutOutcomeFacts: Sendable, Equatable {
    public let shell: WorkoutEventShell
    public let finalizedAt: Date
    public let energyXP: WorkoutOutcomeEnergyXP
    public let totalXP: Double
    public let totalLevelBefore: Int
    public let totalLevelAfter: Int
    public let skillAwards: [WorkoutOutcomeSkillAward]
    public let reward: WorkoutOutcomeReward?

    public init(
        shell: WorkoutEventShell,
        finalizedAt: Date,
        energyXP: WorkoutOutcomeEnergyXP,
        totalXP: Double,
        totalLevelBefore: Int,
        totalLevelAfter: Int,
        skillAwards: [WorkoutOutcomeSkillAward],
        reward: WorkoutOutcomeReward?
    ) {
        self.shell = shell
        self.finalizedAt = finalizedAt
        self.energyXP = energyXP
        self.totalXP = totalXP
        self.totalLevelBefore = totalLevelBefore
        self.totalLevelAfter = totalLevelAfter
        self.skillAwards = skillAwards
        self.reward = reward
    }
}

public struct CommittedWorkoutOutcome: Sendable, Equatable {
    public let outcome: WorkoutOutcomePayload
    public let isPushEligible: Bool

    public init(outcome: WorkoutOutcomePayload, isPushEligible: Bool) {
        self.outcome = outcome
        self.isPushEligible = isPushEligible
    }
}

public struct WorkoutOutcomePage: Sendable, Equatable {
    public let items: [ProgressionInboxItem]
    public let outcomes: [WorkoutOutcomePayload]
    public let unseenCount: Int
    public let hasMore: Bool

    public init(
        outcomes: [WorkoutOutcomePayload],
        unseenCount: Int,
        hasMore: Bool
    ) {
        self.items = outcomes.map(ProgressionInboxItem.outcome)
        self.outcomes = outcomes
        self.unseenCount = unseenCount
        self.hasMore = hasMore
    }

    public init(items: [ProgressionInboxItem], unseenCount: Int, hasMore: Bool) {
        self.items = items
        self.outcomes = items.compactMap(\.workoutOutcome)
        self.unseenCount = unseenCount
        self.hasMore = hasMore
    }
}

public struct WorkoutOutcomeListPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let items: [ProgressionInboxItem]
    public let outcomes: [WorkoutOutcomePayload]
    public let unseenCount: Int
    public let hasMore: Bool

    public init(
        schemaVersion: Int = 1,
        outcomes: [WorkoutOutcomePayload],
        unseenCount: Int,
        hasMore: Bool,
        items: [ProgressionInboxItem]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.items = items ?? outcomes.map(ProgressionInboxItem.outcome)
        self.outcomes = self.items.compactMap(\.workoutOutcome)
        self.unseenCount = unseenCount
        self.hasMore = hasMore
    }

    public init(page: WorkoutOutcomePage) {
        self.init(
            outcomes: page.outcomes,
            unseenCount: page.unseenCount,
            hasMore: page.hasMore,
            items: page.items
        )
    }
}

/// Public terminal event reads and the one monotonic receipt mutation.
/// Pending shells remain an internal persistence concern.
public protocol WorkoutOutcomeStore: Sendable {
    func unseen(limit: Int, for user: UserID) async throws -> WorkoutOutcomePage
    func unseen(limit: Int, includeDecayDigests: Bool, for user: UserID) async throws -> WorkoutOutcomePage
    func outcome(eventID: String, for user: UserID) async throws -> WorkoutOutcomePayload?
    /// The ID of what a workout or activity came to, once that is settled.
    func resultID(ofWorkout workoutID: String, for user: UserID) async throws -> String?
    func markSeen(eventID: String, at: Date, for user: UserID) async throws -> WorkoutOutcomePayload?
    func correction(eventID: String, for user: UserID) async throws -> CorrectionOutcomePayload?
    func markCorrectionSeen(eventID: String, at: Date, for user: UserID) async throws -> CorrectionOutcomePayload?
    func decayDigest(eventID: String, for user: UserID) async throws -> DecayDigestOutcomePayload?
    func markDecayDigestSeen(eventID: String, at: Date, for user: UserID) async throws -> DecayDigestOutcomePayload?
}

public extension WorkoutOutcomeStore {
    func resultID(ofWorkout workoutID: String, for user: UserID) async throws -> String? { nil }
    func unseen(limit: Int, includeDecayDigests: Bool, for user: UserID) async throws -> WorkoutOutcomePage {
        try await unseen(limit: limit, for: user)
    }
    func decayDigest(eventID: String, for user: UserID) async throws -> DecayDigestOutcomePayload? { nil }
    func markDecayDigestSeen(eventID: String, at: Date, for user: UserID) async throws -> DecayDigestOutcomePayload? { nil }
    func correction(eventID: String, for user: UserID) async throws -> CorrectionOutcomePayload? { nil }
    func markCorrectionSeen(eventID: String, at: Date, for user: UserID) async throws -> CorrectionOutcomePayload? { nil }
}

public enum NotificationPreferenceReplaceResult: Sendable, Equatable {
    case updated(NotificationPreferencesPayload)
    case conflict(current: NotificationPreferencesPayload)
}

public protocol NotificationPreferenceStore: Sendable {
    func current(for user: UserID) async throws -> NotificationPreferencesPayload
    func replace(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) async throws -> NotificationPreferenceReplaceResult
}

public actor InMemoryWorkoutOutcomeStore: WorkoutOutcomeStore {
    // Every seeded outcome is the owner's: this fake serves tests written
    // before accounts existed, and `SingleOwnerUserResolver` never resolves
    // anyone else. Keyed by user rather than flattened, so a caller that
    // leaks across users fails here rather than passing by accident.
    private var outcomes: [UserID: [String: WorkoutOutcomePayload]]

    public init(outcomes: [WorkoutOutcomePayload] = []) {
        self.outcomes = [.owner: Dictionary(uniqueKeysWithValues: outcomes.map { ($0.id, $0) })]
    }

    public func unseen(limit: Int, for user: UserID) throws -> WorkoutOutcomePage {
        guard (1...50).contains(limit) else { throw WorkoutOutcomeStoreError.validation }
        let all = (outcomes[user] ?? [:]).values
            .filter { $0.seenAt == nil }
            .sorted {
                if $0.finalizedAt != $1.finalizedAt { return $0.finalizedAt < $1.finalizedAt }
                return $0.id < $1.id
            }
        return WorkoutOutcomePage(
            outcomes: Array(all.prefix(limit)),
            unseenCount: all.count,
            hasMore: all.count > limit
        )
    }

    public func outcome(eventID: String, for user: UserID) -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { return nil }
        return outcomes[user]?[eventID]
    }

    public func markSeen(eventID: String, at: Date, for user: UserID) throws -> WorkoutOutcomePayload? {
        guard at.timeIntervalSince1970.isFinite,
              var outcome = outcomes[user]?[eventID],
              at >= outcome.finalizedAt else {
            if outcomes[user]?[eventID] == nil { return nil }
            throw WorkoutOutcomeStoreError.validation
        }
        if outcome.seenAt == nil {
            outcome = WorkoutOutcomePayload(
                schemaVersion: outcome.schemaVersion,
                id: outcome.id,
                source: outcome.source,
                sourceWorkoutID: outcome.sourceWorkoutID,
                workoutID: outcome.workoutID,
                workoutTitle: outcome.workoutTitle,
                occurredAt: outcome.occurredAt,
                finalizedAt: outcome.finalizedAt,
                energyXP: outcome.energyXP,
                totalXP: outcome.totalXP,
                totalLevelBefore: outcome.totalLevelBefore,
                totalLevelAfter: outcome.totalLevelAfter,
                skillAwards: outcome.skillAwards,
                reward: outcome.reward,
                presentation: outcome.presentation,
                seenAt: at,
                progression: outcome.progression, kinetics: outcome.kinetics,
                bonusWeekend: outcome.bonusWeekend, comeback: outcome.comeback, petWins: outcome.petWins,
                brokenGear: outcome.brokenGear
            )
            try outcome.validated()
            outcomes[user, default: [:]][eventID] = outcome
        }
        return outcome
    }
}

public actor InMemoryNotificationPreferenceStore: NotificationPreferenceStore {
    // Keyed by user rather than flattened, so a caller that leaks across
    // users fails here rather than passing by accident.
    private var payloads: [UserID: NotificationPreferencesPayload]

    public init(payload: NotificationPreferencesPayload = .init(
        revision: 1,
        preferences: .defaults
    )) {
        self.payloads = [.owner: payload]
    }

    public func current(for user: UserID) -> NotificationPreferencesPayload {
        payloads[user] ?? .init(revision: 1, preferences: .defaults)
    }

    public func replace(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int,
        at: Date,
        for user: UserID
    ) throws -> NotificationPreferenceReplaceResult {
        guard at.timeIntervalSince1970.isFinite, expectedRevision >= 1 else {
            throw WorkoutOutcomeStoreError.validation
        }
        let current = payloads[user] ?? .init(revision: 1, preferences: .defaults)
        guard expectedRevision == current.revision else {
            return .conflict(current: current)
        }
        let updated = NotificationPreferencesPayload(
            revision: current.revision + 1,
            preferences: preferences
        )
        payloads[user] = updated
        return .updated(updated)
    }
}
