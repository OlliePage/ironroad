import Foundation

/// One set row feeding the records builder, scored or historical.
///
/// `IronroadCore` cannot see GRDB, so the store flattens both the scored
/// trace (`workout_log`/`workout_exercise`/`workout_set`) and the
/// counting-only history tables into this one shape before handing them to
/// `LiftRecords`. Plan 2026-09-27.
public struct LiftObservation: Sendable, Equatable {
    public let workoutID: String
    public let endedAt: Date
    public let exerciseIndex: Int
    public let setIndex: Int
    public let templateID: String?
    public let exerciseTitle: String
    /// Hevy's raw set type: "normal", "warmup", "dropset", "failure", …
    public let setType: String
    public let weightKilograms: Double?
    public let repetitions: Double?

    public init(
        workoutID: String,
        endedAt: Date,
        exerciseIndex: Int,
        setIndex: Int,
        templateID: String?,
        exerciseTitle: String,
        setType: String,
        weightKilograms: Double?,
        repetitions: Double?
    ) {
        self.workoutID = workoutID
        self.endedAt = endedAt
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.templateID = templateID
        self.exerciseTitle = exerciseTitle
        self.setType = setType
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
    }
}

/// One library template, mapped to a skill before it reaches the builder
/// (the same shape `CollectionLogTemplate` uses, for the same reason).
public struct LiftTemplate: Sendable, Equatable {
    public let id: String
    public let title: String
    public let type: String?
    public let skill: Skill?
    public let isCustom: Bool

    public init(id: String, title: String, type: String?, skill: Skill?, isCustom: Bool = false) {
        self.id = id
        self.title = title
        self.type = type
        self.skill = skill
        self.isCustom = isCustom
    }
}

/// One equipment variant of a lift, e.g. the barbell bench press.
public struct LiftVariantPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { templateID }
    public let templateID: String
    public let title: String
    public let mark: String?
    public let sessions: Int

    public init(templateID: String, title: String, mark: String?, sessions: Int) {
        self.templateID = templateID
        self.title = title
        self.mark = mark
        self.sessions = sessions
    }
}

/// A round number a lift's count crossed, and when.
public struct LiftMilestonePayload: Codable, Sendable, Equatable {
    public let unit: LiftMilestoneUnit
    public let threshold: Int
    public let reachedAt: Date
    public let workoutID: String

    public init(unit: LiftMilestoneUnit, threshold: Int, reachedAt: Date, workoutID: String) {
        self.unit = unit
        self.threshold = threshold
        self.reachedAt = reachedAt
        self.workoutID = workoutID
    }
}

/// The next round number a lift's count is heading towards.
public struct LiftNextMilestonePayload: Codable, Sendable, Equatable {
    public let unit: LiftMilestoneUnit
    public let threshold: Int
    public let remaining: Int
    public let progress: Double

    public init(unit: LiftMilestoneUnit, threshold: Int, remaining: Int, progress: Double) {
        self.unit = unit
        self.threshold = threshold
        self.remaining = remaining
        self.progress = progress
    }
}

/// One of the four records a lift has now. The kind is text, so an app that
/// does not know a later one leaves it out rather than losing the page.
public struct LiftStandingRecordPayload: Codable, Sendable, Equatable {
    public let kind: String
    /// Kilograms, or repetitions for `mostReps`. Of a lift done with the body,
    /// what was added to it, or below nothing what helped.
    public let figure: Double
    /// The set it came from, as it was typed.
    public let weightKilograms: Double
    public let repetitions: Double
    /// The end of the workout that first reached it.
    public let reachedAt: Date
    public let workoutID: String
    /// What stood before that workout. Nil when it has stood since the first time.
    public let previousFigure: Double?
    /// Nil for a plain weight, and from a server that had records for no other.
    public let loadKind: LiftLoadKind?
    public var load: LiftLoadKind { loadKind ?? .load }

    public init(kind: String, figure: Double, weightKilograms: Double, repetitions: Double, reachedAt: Date, workoutID: String,
                previousFigure: Double?, load: LiftLoadKind = .load) {
        loadKind = load == .load ? nil : load
        self.kind = kind
        self.figure = figure
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.reachedAt = reachedAt
        self.workoutID = workoutID
        self.previousFigure = previousFigure
    }

    public var knownKind: LiftRecordKind? { LiftRecordKind(rawValue: kind) }
}

/// One lift's full record: every equipment variant folded into a single
/// count, the best estimate, lifetime volume and its milestone history.
public struct LiftRecordPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let skill: Skill
    public let variants: [LiftVariantPayload]
    public let sessions: Int
    public let workingSets: Int
    public let repetitions: Int
    public let bestEstimatedOneRepMaxKilograms: Double?
    public let lifetimeVolumeKilograms: Double
    public let firstLoggedAt: Date?
    /// Newest first.
    public let milestones: [LiftMilestonePayload]
    /// Nil when `sessions == 0`.
    public let nextMilestone: LiftNextMilestonePayload?
    /// In order of importance. Empty after one workout, since a first time wins
    /// nothing. Nil for a lift that can have none or was never done, while the
    /// older history is still being read, and from a server that predates it.
    public let standingRecords: [LiftStandingRecordPayload]?

    public init(
        key: String,
        name: String,
        skill: Skill,
        variants: [LiftVariantPayload],
        sessions: Int,
        workingSets: Int,
        repetitions: Int,
        bestEstimatedOneRepMaxKilograms: Double?,
        lifetimeVolumeKilograms: Double,
        firstLoggedAt: Date?,
        milestones: [LiftMilestonePayload],
        nextMilestone: LiftNextMilestonePayload?,
        standingRecords: [LiftStandingRecordPayload]? = nil
    ) {
        self.key = key
        self.name = name
        self.skill = skill
        self.variants = variants
        self.sessions = sessions
        self.workingSets = workingSets
        self.repetitions = repetitions
        self.bestEstimatedOneRepMaxKilograms = bestEstimatedOneRepMaxKilograms
        self.lifetimeVolumeKilograms = lifetimeVolumeKilograms
        self.firstLoggedAt = firstLoggedAt
        self.milestones = milestones
        self.nextMilestone = nextMilestone
        self.standingRecords = standingRecords
    }
}

/// Where the counting-only Hevy history importer stands for this user.
public enum LiftHistoryState: String, Codable, Sendable {
    case waiting
    case counting
    case complete
    case failed
    case disabled
}

/// Read-time summary of the history importer, shown as a status line above
/// the lift list while it is not yet `.complete`.
public struct LiftHistoryStatusPayload: Codable, Sendable, Equatable {
    public let state: LiftHistoryState
    public let workoutsCounted: Int
    public let countedFrom: Date?

    public init(state: LiftHistoryState, workoutsCounted: Int, countedFrom: Date?) {
        self.state = state
        self.workoutsCounted = workoutsCounted
        self.countedFrom = countedFrom
    }
}

/// The lifts page for one skill: `GET /skills/{skill}/lifts`.
public struct SkillLiftsPayload: Codable, Sendable, Equatable {
    public let skill: Skill
    public let lifts: [LiftRecordPayload]
    public let tried: Int
    public let total: Int
    public let history: LiftHistoryStatusPayload

    public init(skill: Skill, lifts: [LiftRecordPayload], tried: Int, total: Int, history: LiftHistoryStatusPayload) {
        self.skill = skill
        self.lifts = lifts
        self.tried = tried
        self.total = total
        self.history = history
    }
}

/// One OSRS-style count line for a lift trained in a workout.
public struct WorkoutLiftCountLinePayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let sessions: Int
    public let repetitions: Int
    public let milestones: [LiftMilestonePayload]
    public let newBest: WorkoutNewBestPayload?

    public init(key: String, name: String, sessions: Int, repetitions: Int, milestones: [LiftMilestonePayload], newBest: WorkoutNewBestPayload? = nil) {
        self.key = key
        self.name = name
        self.sessions = sessions
        self.repetitions = repetitions
        self.milestones = milestones
        self.newBest = newBest
    }
}

/// The count lines for one workout: `GET /workouts/{workoutID}/counts`.
public struct WorkoutLiftCountsPayload: Codable, Sendable, Equatable {
    public let workoutID: String
    public let lines: [WorkoutLiftCountLinePayload]

    public init(workoutID: String, lines: [WorkoutLiftCountLinePayload]) {
        self.workoutID = workoutID
        self.lines = lines
    }
}

/// How a set's weight relates to the lifter's body, so the ledger can say
/// "+10 kg" on a weighted dip and "−20 kg" on an assisted one rather than
/// passing either off as a load moved.
public enum LiftLoadKind: String, Codable, Sendable, Equatable {
    case load
    case added
    case assisted

    /// Hevy's own types are `bodyweight_weighted` and `bodyweight_assisted`
    /// (`HevyExerciseType`); a `_reps` suffix is matched too.
    public init(templateType: String?) {
        let type = templateType ?? ""
        if type.hasPrefix("bodyweight_weighted") {
            self = .added
        } else if type.hasPrefix("bodyweight_assisted") {
            self = .assisted
        } else {
            self = .load
        }
    }
}

/// One working set in a lift's history. Warm-ups never appear, for the
/// same reason they never count.
public struct LiftSessionSetPayload: Codable, Sendable, Equatable {
    /// The variant's equipment mark ("DB", "BB"), nil when it has none.
    public let mark: String?
    public let loadKind: LiftLoadKind
    public let weightKilograms: Double?
    public let repetitions: Double?

    public init(mark: String?, loadKind: LiftLoadKind, weightKilograms: Double?, repetitions: Double?) {
        self.mark = mark
        self.loadKind = loadKind
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
    }
}

/// One workout in which the lift had at least one working set: exactly
/// the sessions `LiftRecordPayload.sessions` counts.
public struct LiftSessionPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { workoutID }
    public let workoutID: String
    public let endedAt: Date
    /// In the order they were lifted.
    public let sets: [LiftSessionSetPayload]
    /// The best this lift set here. Nil when it set none, when the older
    /// history is not fully counted, and from a server that predates it.
    public let newBest: WorkoutNewBestPayload?

    public init(workoutID: String, endedAt: Date, sets: [LiftSessionSetPayload], newBest: WorkoutNewBestPayload? = nil) {
        self.workoutID = workoutID
        self.endedAt = endedAt
        self.sets = sets
        self.newBest = newBest
    }
}

/// One lift's session history: `GET /skills/{skill}/lifts/sessions?lift={key}`.
public struct LiftSessionsPayload: Codable, Sendable, Equatable {
    public let skill: Skill
    public let key: String
    public let name: String
    /// Newest first.
    public let sessions: [LiftSessionPayload]

    public init(skill: Skill, key: String, name: String, sessions: [LiftSessionPayload]) {
        self.skill = skill
        self.key = key
        self.name = name
        self.sessions = sessions
    }
}
