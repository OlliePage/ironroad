import Foundation

// What the server tells the app about training: what is switched on, the
// player's routines, and the figures a set is priced from while it is being
// logged. The figures are the forecast's own (`XPForecastScoringContextPayload`),
// so the phone's number is the scorer's number.

/// A part of Train that the server switches on (`IRONROAD_TRAIN_PARTS`).
public enum TrainPart: String, Codable, CaseIterable, CodingKey, Sendable {
    case lift, run, watch, lockScreen, watchRun, machines, stretch
}

/// Sent as one true or false for each part. One that is missing is off, so an
/// older server and a newer app agree, and one the app does not know is ignored.
public struct TrainParts: Codable, Sendable, Equatable {
    private let on: Set<TrainPart>

    public init(_ on: Set<TrainPart>) { self.on = on }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: TrainPart.self)
        on = Set(try TrainPart.allCases.filter { try container.decodeIfPresent(Bool.self, forKey: $0) ?? false })
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: TrainPart.self)
        for part in TrainPart.allCases { try container.encode(on.contains(part), forKey: part) }
    }

    public subscript(part: TrainPart) -> Bool { on.contains(part) }
}

/// What every exercise of a workout is scored against, at one instant.
public struct TrainPlayerFigures: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let scoringVersion: Int
    /// When these figures are true: the workout's end, or now while it runs.
    public let instant: Date
    /// Nil for a player who has given no weight, whose lifts cannot be scored.
    public let bodyMassKilograms: Double?
    public let energyMultiplier: Double
    /// Nil means there is no such bonus.
    public let trainingMultiplier: Double?
    public let comebackMultiplier: Double?
    public let drinkMultiplier: Double?
    /// Minutes of yoga, Pilates and stretching already paid on `instant`'s London day, by
    /// workouts that ended before it. A day pays for ninety, so a workout that
    /// ends at `instant` is scored with these as `ActivityEvidence`'s.
    public let flexibilityMinutesEarlierToday: Double
    public let totalsBefore: [XPForecastScoringContextPayload.Totals]
    /// What worn gear multiplies a run, row or ride by. Nil from an older
    /// server, and when nothing worn counts.
    public let skillGear: [SkillGearBoost]?

    public init(schemaVersion: Int, scoringVersion: Int, instant: Date, bodyMassKilograms: Double?, energyMultiplier: Double,
                trainingMultiplier: Double?, comebackMultiplier: Double?, drinkMultiplier: Double?,
                flexibilityMinutesEarlierToday: Double = 0, totalsBefore: [XPForecastScoringContextPayload.Totals],
                skillGear: [SkillGearBoost]? = nil) {
        self.schemaVersion = schemaVersion
        self.scoringVersion = scoringVersion
        self.instant = instant
        self.bodyMassKilograms = bodyMassKilograms
        self.energyMultiplier = energyMultiplier
        self.trainingMultiplier = trainingMultiplier
        self.comebackMultiplier = comebackMultiplier
        self.drinkMultiplier = drinkMultiplier
        self.flexibilityMinutesEarlierToday = flexibilityMinutesEarlierToday
        self.totalsBefore = totalsBefore
        self.skillGear = skillGear
    }
}

/// The records a set could beat, and what a rest may say of the lift's past.
public struct TrainRecordMarks: Codable, Sendable, Equatable {
    /// Nil from a server that did not know them yet.
    public let standing: LiftRecordMarks?
    /// Of this exercise alone, in the order to say them (`LiftHistoryFacts`), and
    /// true on the day of the player's `instant`. Nil from an older server.
    public let history: [LiftHistoryFact]?

    public init(standing: LiftRecordMarks?, history: [LiftHistoryFact]? = nil) {
        self.standing = standing
        self.history = history
    }
}

public struct TrainExerciseFigures: Codable, Sendable, Equatable {
    /// How a run, row or ride inside a lift is paid, which is not as a lift.
    public struct Activity: Codable, Sendable, Equatable {
        public let type: ActivityType
        /// False when only its time counts, as on an indoor bike.
        public let countsDistance: Bool

        public init(type: ActivityType, countsDistance: Bool) {
            self.type = type
            self.countsDistance = countsDistance
        }
    }

    public let templateID: String
    public let title: String
    /// The movement and its two-letter mark ("DB"), when the title says both.
    public let shortName: String?
    public let mark: String?
    public let entryKind: LiftEntryKind
    /// Nil for a lift.
    public let activity: Activity?
    /// Its sets score only with a weight typed on them.
    public let needsWeight: Bool
    /// Nothing the server reads names it yet. `mark` is what tells versions apart.
    public let equipment: String?
    /// Empty when its sets pay no lifting XP, or none that can be known here.
    public let shares: [XPForecastScoringContextPayload.Share]
    public let rollingBest: XPForecastScoringContextPayload.Best?
    public let modifiers: [XPForecastScoringContextPayload.Modifier]
    /// Every set of it in the newest workout that had it.
    public let lastSets: [LoggedSet]
    public let lastDoneAt: Date?
    /// The rest the player's routines give it.
    public let restSeconds: Int?
    /// Nil for a lift never done before, one with no weight, one done with the
    /// body by a player who has given no weight, and while the older history is
    /// still being read.
    public let marks: TrainRecordMarks?

    public init(templateID: String, title: String, shortName: String? = nil, mark: String? = nil, entryKind: LiftEntryKind,
                activity: Activity? = nil, needsWeight: Bool = false, equipment: String? = nil,
                shares: [XPForecastScoringContextPayload.Share], rollingBest: XPForecastScoringContextPayload.Best? = nil,
                modifiers: [XPForecastScoringContextPayload.Modifier] = [], lastSets: [LoggedSet] = [], lastDoneAt: Date? = nil,
                restSeconds: Int? = nil, marks: TrainRecordMarks? = nil) {
        self.templateID = templateID
        self.title = title
        self.shortName = shortName
        self.mark = mark
        self.entryKind = entryKind
        self.activity = activity
        self.needsWeight = needsWeight
        self.equipment = equipment
        self.shares = shares
        self.rollingBest = rollingBest
        self.modifiers = modifiers
        self.lastSets = lastSets
        self.lastDoneAt = lastDoneAt
        self.restSeconds = restSeconds
        self.marks = marks
    }

    /// A lift never done before. Its sets are marked against the best of
    /// themselves, so they are paid as one sum once they are all done.
    public var isFirstTime: Bool { activity == nil && !shares.isEmpty && rollingBest == nil }
}

/// `GET /train/figures`.
public struct TrainFiguresPayload: Codable, Sendable, Equatable {
    public let player: TrainPlayerFigures
    public let exercises: [TrainExerciseFigures]

    public init(player: TrainPlayerFigures, exercises: [TrainExerciseFigures]) {
        self.player = player
        self.exercises = exercises
    }
}

/// `GET /train/routines/:routineID`: everything a workout needs to begin, so
/// that it can be done with no signal.
public struct TrainStartPayload: Codable, Sendable, Equatable {
    public struct Exercise: Codable, Sendable, Equatable {
        public let templateID: String
        public let title: String
        public let notes: String?
        public let supersetID: Int?
        public let restSeconds: Int?
        /// What to aim for, with the weights already offered (`LastTime`).
        public let targets: [LoggedSet]

        public init(templateID: String, title: String, notes: String?, supersetID: Int?, restSeconds: Int?, targets: [LoggedSet]) {
            self.templateID = templateID
            self.title = title
            self.notes = notes
            self.supersetID = supersetID
            self.restSeconds = restSeconds
            self.targets = targets
        }
    }

    public let schemaVersion: Int
    /// Empty for a workout that counts as no routine of the library's: a plan
    /// whose routine has been deleted, or a past workout of none.
    public let routineID: String
    public let title: String
    public let exercises: [Exercise]
    /// One entry for each different exercise, in the order they come.
    public let figures: TrainFiguresPayload
    public let lastXP: Double?
    /// The routine as its page shows and changes it. Nil from an older server.
    public let document: RoutineDocument?
    /// How long it took, newest first, three times at most.
    public let recentSeconds: [Double]?
    /// The plan this begins, which the finished workout names (`GET
    /// /train/plans/:planID`). Its changes for the day are in `exercises` and
    /// never in `document`, or saving the routine's page would keep them for good.
    public let planID: String?
    /// Absent for older servers, a removed routine, or a repeated past workout.
    public var rivalLiftPlan: RivalLiftPlan?

    public init(schemaVersion: Int, routineID: String, title: String, exercises: [Exercise], figures: TrainFiguresPayload,
                lastXP: Double?, document: RoutineDocument? = nil, recentSeconds: [Double]? = nil, planID: String? = nil) {
        self.planID = planID
        self.document = document
        self.recentSeconds = recentSeconds
        self.schemaVersion = schemaVersion
        self.routineID = routineID
        self.title = title
        self.exercises = exercises
        self.figures = figures
        self.lastXP = lastXP
    }
}

/// A set that would beat a lift's best one-rep max, a repetition or two past
/// what the routine asks for.
public struct TrainRecordInReach: Codable, Sendable, Equatable {
    public let templateID: String
    /// The movement, "Bench Press": the weight says which version it is.
    public let title: String
    public let weightKilograms: Double
    public let repetitions: Int
    /// Nil for a plain weight.
    public let loadKind: LiftLoadKind?

    public init(templateID: String, title: String, weightKilograms: Double, repetitions: Int, load: LiftLoadKind = .load) {
        loadKind = load == .load ? nil : load
        self.templateID = templateID
        self.title = title
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
    }
}

public struct TrainRoutineCard: Codable, Sendable, Equatable {
    public let routineID: String
    public let title: String
    public let folderTitle: String?
    /// Where the routine is kept: "hevy", or "ironroad" for the player's own,
    /// or "starter" for a ready-made one.
    public let source: String
    public let exerciseCount: Int
    public let setCount: Int
    /// About how long it takes (`RoutineEdits.minutes`).
    public let minutes: Int?
    /// What it paid last time, runs and rides inside it included.
    public let lastXP: Double?
    public let lastDoneAt: Date?
    /// The skills it trains, most first.
    public let skills: [String]
    public let templateIDs: [String]
    /// Levels it would bring if it were done now, two at most.
    public let inReach: [XPForecastLevelUpPayload]
    /// Nil when no set of it comes near one, and from an older server.
    public let recordInReach: TrainRecordInReach?
    /// It came from Hevy, whether or not the player has changed it since. This
    /// and what follows are nil from an older server.
    public let isFromHevy: Bool?
    /// The player and Hevy have both changed it, and Hevy's version waits.
    public let isNewerInHevy: Bool?
    /// Nil in no folder too.
    public let folderID: Int?

    public init(routineID: String, title: String, folderTitle: String?, source: String, exerciseCount: Int, setCount: Int,
                minutes: Int?, lastXP: Double?, lastDoneAt: Date?, skills: [String], templateIDs: [String],
                inReach: [XPForecastLevelUpPayload], recordInReach: TrainRecordInReach? = nil, isFromHevy: Bool? = nil, isNewerInHevy: Bool? = nil, folderID: Int? = nil) {
        self.isFromHevy = isFromHevy
        self.isNewerInHevy = isNewerInHevy
        self.folderID = folderID
        self.routineID = routineID
        self.title = title
        self.folderTitle = folderTitle
        self.source = source
        self.exerciseCount = exerciseCount
        self.setCount = setCount
        self.minutes = minutes
        self.lastXP = lastXP
        self.lastDoneAt = lastDoneAt
        self.skills = skills
        self.templateIDs = templateIDs
        self.inReach = inReach
        self.recordInReach = recordInReach
    }
}

/// A plan still waiting today, as TRAIN shows and starts it.
public struct TrainPlannedToday: Codable, Sendable, Equatable {
    public let planID: String
    /// The library's, which may stand under another ID now. Nil when it has been
    /// deleted, and for a past session.
    public let routineID: String?
    public let title: String
    /// In the week, with the changes made for the day. Nil when nothing in it
    /// can be estimated.
    public let xp: Double?
    /// So that a list kept since yesterday is not taken for today's.
    public let plannedAt: Date
    /// The past session it repeats, as the list of those names it. An exercise
    /// has one that is in no list, by which an older app knows it for an
    /// activity: look at `exercise` first.
    public let pastSessionID: String?
    /// Set for an exercise planned by itself. Nil from an older server.
    public let exercise: PlannedExercisePayload?

    public init(planID: String, routineID: String?, title: String, xp: Double?, plannedAt: Date, pastSessionID: String? = nil,
                exercise: PlannedExercisePayload? = nil) {
        self.exercise = exercise
        self.planID = planID
        self.routineID = routineID
        self.title = title
        self.xp = xp
        self.plannedAt = plannedAt
        self.pastSessionID = pastSessionID
    }

    /// The same plan of a routine that goes by another name on this device, or
    /// that has been deleted here (nil).
    public func standing(under routineID: String?, title: String? = nil) -> TrainPlannedToday {
        TrainPlannedToday(planID: planID, routineID: routineID, title: title ?? self.title, xp: xp, plannedAt: plannedAt, pastSessionID: pastSessionID,
                          exercise: exercise)
    }
}

/// `GET /train`. Always answered: with every part off there is nothing in it.
public struct TrainHomePayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let parts: TrainParts
    /// Also in `routines`.
    public let suggested: TrainRoutineCard?
    /// Most recently done first.
    public let routines: [TrainRoutineCard]
    /// "library_unavailable" until the routines have been read once.
    public let problem: String?
    public let fetchedAt: Date?
    /// Those with a routine in them, in their order. Nil from an older server.
    public let folders: [RoutineFolder]?
    /// The plans still waiting today, the first first. Nil from an older server.
    public let planned: [TrainPlannedToday]?

    public init(schemaVersion: Int, parts: TrainParts, suggested: TrainRoutineCard? = nil, routines: [TrainRoutineCard] = [],
                problem: String? = nil, fetchedAt: Date? = nil, folders: [RoutineFolder]? = nil, planned: [TrainPlannedToday]? = nil) {
        self.planned = planned
        self.folders = folders
        self.schemaVersion = schemaVersion
        self.parts = parts
        self.suggested = suggested
        self.routines = routines
        self.problem = problem
        self.fetchedAt = fetchedAt
    }
}

extension TrainHomePayload {
    /// Today's plans that are still to be done. A list kept since yesterday may name others.
    public func plannedToday(now: Date, calendar: Calendar) -> [TrainPlannedToday] {
        (planned ?? []).filter { calendar.isDate($0.plannedAt, inSameDayAs: now) }
    }

    /// The first of today's plans that is of this routine.
    public func plan(of routineID: String, now: Date, calendar: Calendar) -> TrainPlannedToday? {
        plannedToday(now: now, calendar: calendar).first { $0.routineID == routineID }
    }

    /// The routines for a list with nothing above it: today's plans or else the
    /// suggested one, then what is `new`, then the others as they come.
    public func listed(new: Set<String>, now: Date, calendar: Calendar) -> [TrainRoutineCard] {
        var first: [TrainRoutineCard] = []
        for plan in plannedToday(now: now, calendar: calendar) where !first.contains(where: { $0.routineID == plan.routineID }) {
            if let card = routines.first(where: { $0.routineID == plan.routineID }) { first.append(card) }
        }
        if first.isEmpty, let card = suggested ?? routines.first { first = [card] }
        let ahead = Set(first.map(\.routineID)), others = routines.filter { !ahead.contains($0.routineID) }
        return first + others.filter { new.contains($0.routineID) } + others.filter { !new.contains($0.routineID) }
    }
}
