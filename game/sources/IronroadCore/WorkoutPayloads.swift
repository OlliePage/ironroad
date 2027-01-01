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
    /// The exercise template's own tagged primary muscle group, mapped to a
    /// skill — Hevy's designation of the compound lift's main muscle, read
    /// once at scoring time from `templatesByID`, never from a set's scored
    /// XP shares (those scale by the player's own level and equipment, so
    /// the "biggest" share can name a different muscle depending who is
    /// lifting; `RandomEventSession.Effort.primarySkill` reads this field
    /// rather than recomputing anything — PR #168 review, 2026-09-24). `nil`
    /// when there is no matching template, the template is custom and the
    /// workout's scoring version does not score it, or its primary muscle
    /// group maps to no skill.
    public let primarySkill: Skill?
    /// True only for a `weight_reps` (or `short_distance_weight`) exercise
    /// template — the set's logged weight is the load actually moved. False
    /// for a bodyweight, weighted-bodyweight, assisted or timed exercise,
    /// where the same field means something else entirely: an assisted
    /// pull-up's `weight_kg` is the *counterweight* subtracted from body
    /// mass, so logging more of it is an easier set, not a heavier one.
    /// `strength_goal` reads this so an assisted set can never complete a
    /// goal that assistance made easier (PR #168 review, 2026-09-24).
    /// Defaults to `false` — an exercise with no known template is never
    /// mistaken for one whose logged weight can be trusted as load lifted.
    public let isWeightAndReps: Bool

    public var id: Int { index }

    public init(
        index: Int,
        title: String,
        templateID: String?,
        sets: [WorkoutSetPayload],
        primarySkill: Skill? = nil,
        isWeightAndReps: Bool = false
    ) {
        self.index = index
        self.title = title
        self.templateID = templateID
        self.sets = sets
        self.attributions = Self.summedAttributions(
            sets.flatMap(\.attributions)
        )
        self.totalXP = self.attributions.reduce(0) { $0 + $1.xp }
        self.primarySkill = primarySkill
        self.isWeightAndReps = isWeightAndReps
    }

    private enum CodingKeys: String, CodingKey {
        case index, title, templateID, totalXP, attributions, sets, primarySkill, isWeightAndReps
    }

    /// A workout cached on a phone (or a row stored) before this task shipped
    /// has neither new key. Both default rather than throwing `keyNotFound`,
    /// the same legacy-decoding shape `RandomEventsPayload` and
    /// `RandomEventParameters` already use (PR #168 review, 2026-09-24).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = try c.decode(Int.self, forKey: .index)
        title = try c.decode(String.self, forKey: .title)
        templateID = try c.decodeIfPresent(String.self, forKey: .templateID)
        totalXP = try c.decode(Double.self, forKey: .totalXP)
        attributions = try c.decode([WorkoutXPAttributionPayload].self, forKey: .attributions)
        sets = try c.decode([WorkoutSetPayload].self, forKey: .sets)
        primarySkill = try c.decodeIfPresent(Skill.self, forKey: .primarySkill)
        isWeightAndReps = try c.decodeIfPresent(Bool.self, forKey: .isWeightAndReps) ?? false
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

/// The app a workout was logged in or recorded by, shown as one small badge.
/// The server says which; an app only looks up what it was sent.
public enum LogBadge: String, Codable, Sendable {
    case ironroad, hevy, health

    /// The server's rule for an entry in the Log. An Ironroad lift is stored
    /// with Hevy's source, the lifting path, so its id is what tells them apart.
    /// So is a run inside one, which has a row of its own once the lift is removed.
    public init(entryID: String) {
        let runInside = ActivityAwards.idPrefix + "hevy-"
        let workoutID = entryID.hasPrefix(runInside) ? String(entryID.dropFirst(runInside.count)) : entryID
        if LoggedWorkouts.isLoggedHere(workoutID: workoutID) {
            self = .ironroad
        } else {
            self = ActivityReceipts.recordingApp(entryID: entryID) == .health ? .health : .hevy
        }
    }
}

/// The reverse-chronological row shown in the Adventure Log.
public struct WorkoutSummaryPayload: Codable, Sendable, Equatable, Identifiable {
    private var newBest: Bool?
    public var hasNewBest: Bool {
        get { newBest ?? false }
        set { newBest = newValue ? true : nil }
    }
    /// The first confirmed best in exercise order. Older lists have only the rosette flag.
    public var bestSet: WorkoutNewBestPayload?
    /// The best it holds, for one of its player's three fastest at a distance.
    /// Worked out when the Log is read, so it moves when another is deleted.
    public var medal: MedalHolder?
    /// How it stands beside the last one, in counts. Nil with none before it, and from an older server.
    public var comparison: WorkoutComparison?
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
    public let bonusWeekend: BonusWeekend?
    public let comeback: Comeback?
    /// Drinks from the bag this workout used. Missing when it used none.
    public let drinks: [WorkoutDrinkPayload]?
    public let bonusAttributions: [WorkoutXPAttributionPayload]?
    public let historyAdjustments: [WorkoutHistoryAdjustmentPayload]?
    /// A `LogBadge`, kept as the word that was sent so that one from a later
    /// server is passed over. Missing from an older server and older kept pages.
    public let badge: String?
    public var logBadge: LogBadge? { badge.flatMap(LogBadge.init(rawValue:)) }
    /// The exercise whose picture stands for this entry where it is listed.
    /// Missing from an older server, and where nothing in the entry has one.
    public let pictureTemplateID: String?

    private enum CodingKeys: String, CodingKey {
        case id, title, startedAt, endedAt, totalXP, exerciseCount, attributions, detailsAvailable, recoveryEnergyDebit, recoveryEnergyXP, bonusWeekend, comeback, drinks, bonusAttributions, historyAdjustments, badge, pictureTemplateID, medal, comparison
        case newBest = "hasNewBest"
        case bestSet
    }

    public init(
        id: String,
        title: String,
        startedAt: Date?,
        endedAt: Date,
        exerciseCount: Int,
        attributions: [WorkoutXPAttributionPayload],
        detailsAvailable: Bool,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit? = nil,
        recoveryEnergyXP: RecoveryEnergyXPOutcomePayload? = nil,
        bonusWeekend: BonusWeekend? = nil,
        comeback: Comeback? = nil,
        drinks: [WorkoutDrinkPayload]? = nil,
        bonusAttributions: [WorkoutXPAttributionPayload]? = nil,
        historyAdjustments: [WorkoutHistoryAdjustmentPayload]? = nil,
        badge: String? = nil,
        pictureTemplateID: String? = nil
    ) {
        self.newBest = nil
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
        self.bonusWeekend = bonusWeekend
        self.comeback = comeback
        self.drinks = drinks
        self.bonusAttributions = bonusAttributions
        self.historyAdjustments = historyAdjustments
        self.badge = badge
        self.pictureTemplateID = pictureTemplateID
    }
}

public struct WorkoutListPayload: Codable, Sendable, Equatable {
    public let workouts: [WorkoutSummaryPayload]
    /// Missing with none, and from an older server.
    public let waiting: [WaitingWorkoutPayload]?

    public init(workouts: [WorkoutSummaryPayload], waiting: [WaitingWorkoutPayload] = []) {
        self.workouts = workouts
        self.waiting = waiting.isEmpty ? nil : waiting
    }
}

/// A lift logged in Ironroad that is not paid yet, because its player has not
/// said what they weigh. It has no XP to show and no page to open.
public struct WaitingWorkoutPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let startedAt: Date
    public let endedAt: Date
    public let setCount: Int

    public init(id: String, title: String, startedAt: Date, endedAt: Date, setCount: Int) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.setCount = setCount
    }
}

/// A workout drill-down. Legacy XP awards still return a useful summary with
/// `detailsAvailable == false`, empty exercises, and an explanatory message;
/// historical set XP is never fabricated or recalculated.
public struct WorkoutDetailPayload: Codable, Sendable, Equatable, Identifiable {
    public var newBests: [WorkoutNewBestPayload]?
    /// All four kinds, of which `newBests` is the first. Nil from an older server.
    public var records: [WorkoutRecordPayload]?
    /// What it holds now, the best first. Nil with none, and from an older server.
    public var medals: [MedalHolder]?
    /// How it stands beside the last one. Nil with nothing to say, and from an older server.
    public var comparison: WorkoutComparison?
    /// The result this workout or activity came to, read or not, for
    /// `GET /outcomes/<id>`. The list of unread ones holds the oldest first and
    /// only so many, so today's may be on no page of it.
    public var resultID: String?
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
    public let bonusWeekend: BonusWeekend?
    public let comeback: Comeback?
    /// Drinks from the bag this workout used. Missing when it used none.
    public let drinks: [WorkoutDrinkPayload]?
    public let bonusAttributions: [WorkoutXPAttributionPayload]?
    public let historyAdjustments: [WorkoutHistoryAdjustmentPayload]?
    /// Stage 5: set only on the detail of an activity with no Hevy record
    /// (its own Adventure Log entry). Older payloads and older apps decode
    /// a missing key as `nil` — the synthesized `Decodable` conformance
    /// treats an absent key as `nil` for an `Optional` stored property, so
    /// no custom decoder is needed for either new field.
    public let activity: ActivityReceiptPayload?
    /// Stage 5: set on a Hevy workout's own detail, one receipt per activity
    /// whose founding or linked Hevy record came from that workout, in
    /// source exercise order (owner decision 6).
    public let activities: [ActivityReceiptPayload]?
    public let frozenOriginal: Bool?
    public let sourceRemoved: Bool?
    /// A `LogBadge`, kept as the word that was sent so that one from a later
    /// server is passed over. Missing from an older server and older kept pages.
    public let badge: String?
    public var logBadge: LogBadge? { badge.flatMap(LogBadge.init(rawValue:)) }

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
        recoveryEnergyXP: RecoveryEnergyXPOutcomePayload? = nil,
        bonusWeekend: BonusWeekend? = nil,
        comeback: Comeback? = nil,
        drinks: [WorkoutDrinkPayload]? = nil,
        activity: ActivityReceiptPayload? = nil,
        activities: [ActivityReceiptPayload]? = nil,
        bonusAttributions: [WorkoutXPAttributionPayload]? = nil,
        historyAdjustments: [WorkoutHistoryAdjustmentPayload]? = nil,
        frozenOriginal: Bool? = nil,
        sourceRemoved: Bool? = nil,
        badge: String? = nil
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
        self.bonusWeekend = bonusWeekend
        self.comeback = comeback
        self.drinks = drinks
        self.bonusAttributions = bonusAttributions
        self.historyAdjustments = historyAdjustments
        self.activity = activity
        self.activities = activities
        self.frozenOriginal = frozenOriginal
        self.sourceRemoved = sourceRemoved
        self.badge = badge
    }
}
