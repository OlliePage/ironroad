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
    public let outcomes: [WorkoutOutcomePayload]
    public let unseenCount: Int
    public let hasMore: Bool

    public init(
        outcomes: [WorkoutOutcomePayload],
        unseenCount: Int,
        hasMore: Bool
    ) {
        self.outcomes = outcomes
        self.unseenCount = unseenCount
        self.hasMore = hasMore
    }
}

public struct WorkoutOutcomeListPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let outcomes: [WorkoutOutcomePayload]
    public let unseenCount: Int
    public let hasMore: Bool

    public init(
        schemaVersion: Int = 1,
        outcomes: [WorkoutOutcomePayload],
        unseenCount: Int,
        hasMore: Bool
    ) {
        self.schemaVersion = schemaVersion
        self.outcomes = outcomes
        self.unseenCount = unseenCount
        self.hasMore = hasMore
    }

    public init(page: WorkoutOutcomePage) {
        self.init(
            outcomes: page.outcomes,
            unseenCount: page.unseenCount,
            hasMore: page.hasMore
        )
    }
}

/// Public terminal event reads and the one monotonic receipt mutation.
/// Pending shells remain an internal persistence concern.
public protocol WorkoutOutcomeStore: Sendable {
    func unseen(limit: Int) async throws -> WorkoutOutcomePage
    func outcome(eventID: String) async throws -> WorkoutOutcomePayload?
    func markSeen(eventID: String, at: Date) async throws -> WorkoutOutcomePayload?
}

public enum NotificationPreferenceReplaceResult: Sendable, Equatable {
    case updated(NotificationPreferencesPayload)
    case conflict(current: NotificationPreferencesPayload)
}

public protocol NotificationPreferenceStore: Sendable {
    func current() async throws -> NotificationPreferencesPayload
    func replace(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int,
        at: Date
    ) async throws -> NotificationPreferenceReplaceResult
}

public actor InMemoryWorkoutOutcomeStore: WorkoutOutcomeStore {
    private var outcomes: [String: WorkoutOutcomePayload]

    public init(outcomes: [WorkoutOutcomePayload] = []) {
        self.outcomes = Dictionary(uniqueKeysWithValues: outcomes.map { ($0.id, $0) })
    }

    public func unseen(limit: Int) throws -> WorkoutOutcomePage {
        guard (1...50).contains(limit) else { throw WorkoutOutcomeStoreError.validation }
        let all = outcomes.values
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

    public func outcome(eventID: String) -> WorkoutOutcomePayload? {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else { return nil }
        return outcomes[eventID]
    }

    public func markSeen(eventID: String, at: Date) throws -> WorkoutOutcomePayload? {
        guard at.timeIntervalSince1970.isFinite,
              var outcome = outcomes[eventID],
              at >= outcome.finalizedAt else {
            if outcomes[eventID] == nil { return nil }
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
                seenAt: at
            )
            try outcome.validated()
            outcomes[eventID] = outcome
        }
        return outcome
    }
}

public actor InMemoryNotificationPreferenceStore: NotificationPreferenceStore {
    private var payload: NotificationPreferencesPayload

    public init(payload: NotificationPreferencesPayload = .init(
        revision: 1,
        preferences: .defaults
    )) {
        self.payload = payload
    }

    public func current() -> NotificationPreferencesPayload { payload }

    public func replace(
        _ preferences: NotificationPreferenceSet,
        expectedRevision: Int,
        at: Date
    ) throws -> NotificationPreferenceReplaceResult {
        guard at.timeIntervalSince1970.isFinite, expectedRevision >= 1 else {
            throw WorkoutOutcomeStoreError.validation
        }
        guard expectedRevision == payload.revision else {
            return .conflict(current: payload)
        }
        payload = NotificationPreferencesPayload(
            revision: payload.revision + 1,
            preferences: preferences
        )
        return .updated(payload)
    }
}
