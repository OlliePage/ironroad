import Foundation

/// One skill's share of XP within a workout, exercise or set.
///
/// The wire model carries both the stable skill identifier and its display
/// name. Clients therefore do not need to reproduce server vocabulary, while
/// still retaining a stable value for navigation and deterministic ordering.
public struct WorkoutXPAttributionPayload: Codable, Sendable, Equatable, Identifiable {
    public let skill: String
    public let displayName: String
    public let xp: Double

    public var id: String { skill }

    public init(skill: String, displayName: String, xp: Double) {
        self.skill = skill
        self.displayName = displayName
        self.xp = xp
    }

    public init(skill: Skill, xp: Double) {
        self.init(skill: skill.rawValue, displayName: skill.displayName, xp: xp)
    }
}

/// A single Hevy set as it was recorded, plus the immutable XP result produced
/// for it at ingest time. Provider credentials and raw payloads never cross
/// this boundary.
public struct WorkoutSetPayload: Codable, Sendable, Equatable, Identifiable {
    public let index: Int
    public let type: String
    public let weightKilograms: Double?
    public let repetitions: Double?
    public let distanceMetres: Double?
    public let durationSeconds: Double?
    public let rpe: Double?
    public let totalXP: Double
    public let attributions: [WorkoutXPAttributionPayload]
    public let isScored: Bool
    public let message: String?

    public var id: Int { index }

    public init(
        index: Int,
        type: String,
        weightKilograms: Double?,
        repetitions: Double?,
        distanceMetres: Double?,
        durationSeconds: Double?,
        rpe: Double?,
        attributions: [WorkoutXPAttributionPayload],
        isScored: Bool,
        message: String?
    ) {
        self.index = index
        self.type = type
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.distanceMetres = distanceMetres
        self.durationSeconds = durationSeconds
        self.rpe = rpe
        self.attributions = attributions
        self.totalXP = attributions.reduce(0) { $0 + $1.xp }
        self.isScored = isScored
        self.message = message
    }
}

/// One occurrence of an exercise in a workout. Occurrences are not collapsed:
/// repeating the same template later in a session remains a distinct row here,
/// even though the scorer correctly shares one rolling best for that template.
public struct WorkoutExercisePayload: Codable, Sendable, Equatable, Identifiable {
    public let index: Int
    public let title: String
    public let templateID: String?
    public let totalXP: Double
    public let attributions: [WorkoutXPAttributionPayload]
    public let sets: [WorkoutSetPayload]

    public var id: Int { index }

    public init(
        index: Int,
        title: String,
        templateID: String?,
        sets: [WorkoutSetPayload]
    ) {
        self.index = index
        self.title = title
        self.templateID = templateID
        self.sets = sets
        self.attributions = Self.summedAttributions(
            sets.flatMap(\.attributions)
        )
        self.totalXP = self.attributions.reduce(0) { $0 + $1.xp }
    }

    private static func summedAttributions(
        _ values: [WorkoutXPAttributionPayload]
    ) -> [WorkoutXPAttributionPayload] {
        var totals: [Skill: Double] = [:]
        for value in values {
            guard let skill = Skill(rawValue: value.skill) else { continue }
            totals[skill, default: 0] += value.xp
        }
        return Skill.allCases.compactMap { skill in
            totals[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
    }
}

/// The reverse-chronological row shown in the Adventure Log.
public struct WorkoutSummaryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let startedAt: Date?
    public let endedAt: Date
    public let totalXP: Double
    public let exerciseCount: Int
    public let attributions: [WorkoutXPAttributionPayload]
    /// False for awards written before detailed workout history was deployed.
    public let detailsAvailable: Bool
    /// Present only for workouts scored after Energy debit persistence shipped.
    /// Legacy workout payloads intentionally decode this as `nil`.
    public let recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?
    /// Server-finalized XP context. Missing on legacy workouts.
    public let recoveryEnergyXP: RecoveryEnergyXPOutcomePayload?

    public init(
        id: String,
        title: String,
        startedAt: Date?,
        endedAt: Date,
        exerciseCount: Int,
        attributions: [WorkoutXPAttributionPayload],
        detailsAvailable: Bool,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit? = nil,
        recoveryEnergyXP: RecoveryEnergyXPOutcomePayload? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.exerciseCount = exerciseCount
        self.attributions = attributions
        self.totalXP = attributions.reduce(0) { $0 + $1.xp }
        self.detailsAvailable = detailsAvailable
        self.recoveryEnergyDebit = recoveryEnergyDebit
        self.recoveryEnergyXP = recoveryEnergyXP
    }
}

public struct WorkoutListPayload: Codable, Sendable, Equatable {
    public let workouts: [WorkoutSummaryPayload]

    public init(workouts: [WorkoutSummaryPayload]) {
        self.workouts = workouts
    }
}

/// A workout drill-down. Legacy XP awards still return a useful summary with
/// `detailsAvailable == false`, empty exercises, and an explanatory message;
/// historical set XP is never fabricated or recalculated.
public struct WorkoutDetailPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let startedAt: Date?
    public let endedAt: Date
    public let totalXP: Double
    public let attributions: [WorkoutXPAttributionPayload]
    public let exercises: [WorkoutExercisePayload]
    public let detailsAvailable: Bool
    public let detailMessage: String?
    /// Present only for workouts scored after Energy debit persistence shipped.
    /// Legacy workout payloads intentionally decode this as `nil`.
    public let recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?
    /// Server-finalized XP context. Missing on legacy workouts.
    public let recoveryEnergyXP: RecoveryEnergyXPOutcomePayload?

    public init(
        id: String,
        title: String,
        startedAt: Date?,
        endedAt: Date,
        attributions: [WorkoutXPAttributionPayload],
        exercises: [WorkoutExercisePayload],
        detailsAvailable: Bool,
        detailMessage: String?,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit? = nil,
        recoveryEnergyXP: RecoveryEnergyXPOutcomePayload? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.attributions = attributions
        self.totalXP = attributions.reduce(0) { $0 + $1.xp }
        self.exercises = exercises
        self.detailsAvailable = detailsAvailable
        self.detailMessage = detailMessage
        self.recoveryEnergyDebit = recoveryEnergyDebit
        self.recoveryEnergyXP = recoveryEnergyXP
    }
}
