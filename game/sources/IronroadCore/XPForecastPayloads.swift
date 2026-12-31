import Foundation

// The XP Forecast API's wire shapes, shared by the server and the phone.
// Encoded with `APIJSONCoding` (RFC 3339 dates). Skills travel by raw value
// in rows, never as dictionary keys, like `SkillPayload`. Every figure is an
// estimate except `XPForecastActualDayPayload`, which is what was earned.

// MARK: - Common rows

public struct XPForecastSkillAmountPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let xp: Double

    public init(skill: String, xp: Double) {
        self.skill = skill
        self.xp = xp
    }

    public static func rows(_ amounts: [Skill: Double]) -> [XPForecastSkillAmountPayload] {
        Skill.allCases.compactMap { skill in
            guard let xp = amounts[skill], xp != 0 else { return nil }
            return .init(skill: skill.rawValue, xp: xp)
        }
    }
}

public struct XPForecastSkillStandingPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let level: Int
    public let xp: Double
    /// Nil at level 99.
    public let xpToNextLevel: Double?
    /// Progress through the current level, 0 to 1.
    public let progress: Double

    public init(skill: String, level: Int, xp: Double, xpToNextLevel: Double?, progress: Double) {
        self.skill = skill
        self.level = level
        self.xp = xp
        self.xpToNextLevel = xpToNextLevel
        self.progress = progress
    }
}

public struct XPForecastStandingPayload: Codable, Sendable, Equatable {
    public let power: Int
    public let totalLevel: Int
    public let skills: [XPForecastSkillStandingPayload]

    public init(power: Int, totalLevel: Int, skills: [XPForecastSkillStandingPayload]) {
        self.power = power
        self.totalLevel = totalLevel
        self.skills = skills
    }

    public init(_ standing: XPForecast.Standing) {
        power = standing.power
        totalLevel = standing.totalLevel
        skills = Skill.allCases.map { skill in
            let xp = standing.xpBySkill[skill] ?? 0
            let level = standing.levelsBySkill[skill] ?? LevelCurve.minimumLevel
            return XPForecastSkillStandingPayload(
                skill: skill.rawValue, level: level, xp: xp,
                xpToNextLevel: standing.xpToNextLevel(skill),
                progress: LevelCurve.progressThroughLevel(fromXP: Int(max(0, xp).rounded(.down))))
        }
    }

    public func level(_ skill: Skill) -> Int {
        skills.first { $0.skill == skill.rawValue }?.level ?? LevelCurve.minimumLevel
    }

    public func row(_ skill: Skill) -> XPForecastSkillStandingPayload? {
        skills.first { $0.skill == skill.rawValue }
    }
}

public struct XPForecastScenarioPayload: Codable, Sendable, Equatable {
    public let end: XPForecastStandingPayload
    public let xpEarned: Double
    public let xpEarnedBySkill: [XPForecastSkillAmountPayload]
    public let atrophy: Double
    public let atrophyBySkill: [XPForecastSkillAmountPayload]
    public let kineticsForged: Int64

    public init(end: XPForecastStandingPayload, xpEarned: Double, xpEarnedBySkill: [XPForecastSkillAmountPayload],
                atrophy: Double, atrophyBySkill: [XPForecastSkillAmountPayload], kineticsForged: Int64) {
        self.end = end
        self.xpEarned = xpEarned
        self.xpEarnedBySkill = xpEarnedBySkill
        self.atrophy = atrophy
        self.atrophyBySkill = atrophyBySkill
        self.kineticsForged = kineticsForged
    }

    public init(_ scenario: XPForecast.Scenario) {
        self.init(end: .init(scenario.end), xpEarned: scenario.xpEarned,
                  xpEarnedBySkill: XPForecastSkillAmountPayload.rows(scenario.xpEarnedBySkill),
                  atrophy: scenario.atrophy, atrophyBySkill: XPForecastSkillAmountPayload.rows(scenario.atrophyBySkill),
                  kineticsForged: scenario.kineticsForged)
    }

    /// A period that is over: it ended here, and nothing is still to come.
    public init(endedAt standing: XPForecast.Standing) {
        self.init(end: .init(standing), xpEarned: 0, xpEarnedBySkill: [], atrophy: 0, atrophyBySkill: [], kineticsForged: 0)
    }
}

public struct XPForecastLevelUpPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let from: Int
    public let to: Int

    public init(skill: String, from: Int, to: Int) {
        self.skill = skill
        self.from = from
        self.to = to
    }

    public static func rows(before: [Skill: Int], after: [Skill: Int]) -> [XPForecastLevelUpPayload] {
        Skill.allCases.compactMap { skill in
            let from = before[skill] ?? 1
            let to = after[skill] ?? 1
            return to > from ? .init(skill: skill.rawValue, from: from, to: to) : nil
        }
    }
}

public struct XPForecastNotEstimatedPayload: Codable, Sendable, Equatable {
    public let exerciseTitle: String
    public let reason: String
    public let exerciseIndex: Int?
    public let setIndex: Int?
    /// A `XPForecast.NotEstimated.Kind` raw value; absent from older servers.
    public let kind: String?
    /// Every set this entry covers; absent from older servers.
    public let setIndices: [Int]?

    public init(exerciseTitle: String, reason: String, exerciseIndex: Int?, setIndex: Int?,
                kind: String? = nil, setIndices: [Int]? = nil) {
        self.exerciseTitle = exerciseTitle
        self.reason = reason
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.kind = kind
        self.setIndices = setIndices
    }

    public var notEstimatedKind: XPForecast.NotEstimated.Kind? { kind.flatMap(XPForecast.NotEstimated.Kind.init(rawValue:)) }
}

public struct XPForecastCoveragePayload: Codable, Sendable, Equatable {
    public let exerciseCount: Int
    public let estimatedExerciseCount: Int
    public let isComplete: Bool
    public let notEstimated: [XPForecastNotEstimatedPayload]

    public init(exerciseCount: Int, estimatedExerciseCount: Int, isComplete: Bool, notEstimated: [XPForecastNotEstimatedPayload]) {
        self.exerciseCount = exerciseCount
        self.estimatedExerciseCount = estimatedExerciseCount
        self.isComplete = isComplete
        self.notEstimated = notEstimated
    }

    public init(_ coverage: XPForecast.Coverage) {
        self.init(exerciseCount: coverage.exerciseCount, estimatedExerciseCount: coverage.estimatedExerciseCount,
                  isComplete: coverage.isComplete,
                  notEstimated: coverage.notEstimated.map {
                      .init(exerciseTitle: $0.exerciseTitle, reason: $0.reason,
                            exerciseIndex: $0.sourceExerciseIndex, setIndex: $0.sourceSetIndex,
                            kind: $0.kind?.rawValue, setIndices: $0.setIndices)
                  })
    }

    /// Exercises with nothing estimated.
    public var notEstimatedExerciseCount: Int { max(0, exerciseCount - estimatedExerciseCount) }
}

// MARK: - The on-phone scoring context

/// What the set-by-set screen needs to re-score one planned session on the
/// phone with `WorkoutScoring.calculate`, the same function ingest calls:
/// the projected totals and rolling bests just before the session, the
/// session's own inputs, and the multipliers the forecast assumed. The phone
/// never stores it; the next forecast replaces it.
public struct XPForecastScoringContextPayload: Codable, Sendable, Equatable {
    public struct Totals: Codable, Sendable, Equatable {
        public let skill: String
        public let earned: Double
        public let granted: Double
        public let decayed: Double
        public let muscleMemory: Double

        public init(skill: String, earned: Double, granted: Double, decayed: Double, muscleMemory: Double) {
            self.skill = skill
            self.earned = earned
            self.granted = granted
            self.decayed = decayed
            self.muscleMemory = muscleMemory
        }
    }

    public struct Best: Codable, Sendable, Equatable {
        public let exerciseID: String
        public let peak: Double
        public let referenceValue: Double
        public let lastObservation: Date

        public init(exerciseID: String, peak: Double, referenceValue: Double, lastObservation: Date) {
            self.exerciseID = exerciseID
            self.peak = peak
            self.referenceValue = referenceValue
            self.lastObservation = lastObservation
        }
    }

    public struct Modifier: Codable, Sendable, Equatable {
        public let exerciseID: String
        public let skill: String
        public let multiplier: Double

        public init(exerciseID: String, skill: String, multiplier: Double) {
            self.exerciseID = exerciseID
            self.skill = skill
            self.multiplier = multiplier
        }
    }

    public struct Share: Codable, Sendable, Equatable {
        public let skill: String
        public let share: Double

        public init(skill: String, share: Double) {
            self.skill = skill
            self.share = share
        }
    }

    public struct SetInput: Codable, Sendable, Equatable {
        public let weightKilograms: Double
        public let repetitions: Double
        /// "normal", "warmup", "dropset" or "failure".
        public let kind: String

        public init(weightKilograms: Double, repetitions: Double, kind: String) {
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.kind = kind
        }
    }

    public struct Exercise: Codable, Sendable, Equatable {
        public let id: String
        public let attribution: [Share]
        public let sets: [SetInput]

        public init(id: String, attribution: [Share], sets: [SetInput]) {
            self.id = id
            self.attribution = attribution
            self.sets = sets
        }
    }

    public let scoringVersion: Int
    public let occurredAt: Date
    public let bodyMassKilograms: Double
    public let energyMultiplier: Double
    public let trainingMultiplier: Double?
    public let comebackMultiplier: Double?
    public let drinkMultiplier: Double?
    public let totalsBefore: [Totals]
    public let rollingBests: [Best]
    public let modifiers: [Modifier]
    public let exercises: [Exercise]

    public init(scoringVersion: Int, occurredAt: Date, bodyMassKilograms: Double, energyMultiplier: Double,
                trainingMultiplier: Double?, comebackMultiplier: Double?, drinkMultiplier: Double?,
                totalsBefore: [Totals], rollingBests: [Best], modifiers: [Modifier], exercises: [Exercise]) {
        self.scoringVersion = scoringVersion
        self.occurredAt = occurredAt
        self.bodyMassKilograms = bodyMassKilograms
        self.energyMultiplier = energyMultiplier
        self.trainingMultiplier = trainingMultiplier
        self.comebackMultiplier = comebackMultiplier
        self.drinkMultiplier = drinkMultiplier
        self.totalsBefore = totalsBefore
        self.rollingBests = rollingBests
        self.modifiers = modifiers
        self.exercises = exercises
    }

    public init(session: XPForecast.PlannedSession, comebackMultiplier: Double = 1, drinkMultiplier: Double = 1,
                totalsBefore: [Skill: SkillTotals], rollingBests: [String: LiftingXP.RollingBest]) {
        scoringVersion = session.scoringVersion
        occurredAt = session.plannedAt
        bodyMassKilograms = session.bodyMassKilograms
        energyMultiplier = session.energyMultiplier
        trainingMultiplier = session.trainingMultiplier == 1 ? nil : session.trainingMultiplier
        self.comebackMultiplier = comebackMultiplier == 1 ? nil : comebackMultiplier
        self.drinkMultiplier = drinkMultiplier == 1 ? nil : drinkMultiplier
        self.totalsBefore = Skill.allCases.map { skill in
            let row = totalsBefore[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
            return Totals(skill: skill.rawValue, earned: row.earned, granted: row.granted,
                          decayed: row.decayed, muscleMemory: row.muscleMemory)
        }
        let ids = Set(session.editableExerciseIDs)
        self.rollingBests = rollingBests.keys.sorted().filter(ids.contains).map { id in
            let best = rollingBests[id]!
            return Best(exerciseID: id, peak: best.peak, referenceValue: best.referenceValue,
                        lastObservation: best.lastObservation)
        }
        modifiers = session.modifiersByExerciseID.keys.sorted().flatMap { id in
            Skill.allCases.compactMap { skill in
                session.modifiersByExerciseID[id]?[skill].map { Modifier(exerciseID: id, skill: skill.rawValue, multiplier: $0) }
            }
        }
        let editable = session.editableExerciseIDs.map { id -> Exercise in
            let attribution = session.exercises.first { $0.id == id }?.attribution
                ?? session.unweightedExercises.first { $0.id == id }?.attribution ?? []
            return Exercise(
                id: id, attribution: attribution.map { Share(skill: $0.skill.rawValue, share: $0.share) },
                sets: Self.sets(of: id, in: session))
        }
        exercises = editable
    }

    /// An exercise's sets as the phone changes them, those with no weight yet too.
    public static func sets(of exerciseID: String, in session: XPForecast.PlannedSession) -> [SetInput] {
        session.editableSets(exerciseID: exerciseID).map {
            SetInput(weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, kind: kindName($0.kind))
        }
    }

    public static func kindName(_ kind: LiftingXP.SetKind) -> String {
        switch kind {
        case .normal: "normal"
        case .warmup: "warmup"
        case .dropSet: "dropset"
        case .failure: "failure"
        case .unrecognised(let raw): raw
        }
    }

    public static func kind(named name: String) -> LiftingXP.SetKind {
        switch name {
        case "normal": .normal
        case "warmup": .warmup
        case "dropset": .dropSet
        case "failure": .failure
        default: .unrecognised(name)
        }
    }

    /// What a session is credited: its total, how that divides between the
    /// skills, and what each set of each exercise brings.
    public struct Credited: Sendable, Equatable {
        public let total: Double
        /// Adds up to `total`. Muscle memory is in here and not in `bySet`.
        public let xpBySkill: [Skill: Double]
        public let bySet: [String: [Double]]
    }

    public func creditedXP(exercises replacement: [Exercise]? = nil) throws -> (total: Double, bySet: [String: [Double]]) {
        let result = try credited(exercises: replacement)
        return (result.total, result.bySet)
    }

    /// Credited XP for the whole session with `exercises` substituted, by
    /// the production scorer: progression before Energy, times the assumed
    /// Energy, plus muscle memory times Energy. The same figure the
    /// forecast credits, so a what-if and the forecast agree. `instant` is when
    /// it is done, if not when the context says.
    public func credited(exercises replacement: [Exercise]? = nil, at instant: Date? = nil) throws -> Credited {
        guard let version = ScoringVersion.supported(id: scoringVersion) else {
            throw Projection.Error.unsupportedScoringVersion(scoringVersion)
        }
        var totals: [Skill: SkillTotals] = [:]
        for row in totalsBefore {
            guard let skill = Skill(rawValue: row.skill) else { continue }
            totals[skill] = SkillTotals(skill: skill, earned: row.earned, granted: row.granted,
                                        decayed: row.decayed, muscleMemory: row.muscleMemory)
        }
        let bests = Dictionary(uniqueKeysWithValues: rollingBests.map {
            ($0.exerciseID, LiftingXP.RollingBest(peak: $0.peak, referenceValue: $0.referenceValue, lastObservation: $0.lastObservation))
        })
        var modifiersByExerciseID: [String: [Skill: Double]] = [:]
        for row in modifiers {
            guard let skill = Skill(rawValue: row.skill) else { continue }
            modifiersByExerciseID[row.exerciseID, default: [:]][skill] = row.multiplier
        }
        // A set with no weight yet (zero) is not scored: the engine refuses a
        // working set without a positive load, and a plan never guesses one.
        // Its row is put back as zero XP so rows still match the editor.
        let source = replacement ?? exercises
        let lifting = source.compactMap { exercise -> LiftingXP.Exercise? in
            let weighted = exercise.sets.filter { $0.weightKilograms > 0 }
            guard !weighted.isEmpty else { return nil }
            return LiftingXP.Exercise(
                id: exercise.id,
                sets: weighted.map { .init(weightKilograms: $0.weightKilograms, repetitions: $0.repetitions,
                                           kind: Self.kind(named: $0.kind)) },
                attribution: exercise.attribution.compactMap { share in
                    Skill(rawValue: share.skill).map { LiftingXP.Attribution(skill: $0, share: share.share) }
                },
                rollingBest: bests[exercise.id])
        }
        let factor = (trainingMultiplier ?? 1) * (comebackMultiplier ?? 1), drink = drinkMultiplier ?? 1
        // As in a replay, a drink raises the lifting skills and no other.
        func credit(_ xpBySkill: [Skill: Double]) -> Double {
            xpBySkill.reduce(0) { $0 + $1.value * ($1.key.isLifting ? drink : 1) } * factor * energyMultiplier
        }
        let result = try WorkoutScoring.calculate(
            exercises: lifting, at: instant ?? occurredAt, version: version, totalsBefore: totals,
            bodyMassKilograms: bodyMassKilograms, modifiersByExerciseID: modifiersByExerciseID,
            creditedMultiplier: factor * drink * energyMultiplier)
        var scoredRows: [String: [Double]] = [:]
        for row in result.progressionBeforeEnergy.setResults {
            scoredRows[row.exerciseID, default: []].append(credit(row.xpBySkill))
        }
        var bySet: [String: [Double]] = [:]
        for exercise in source {
            var scored = (scoredRows[exercise.id] ?? [])[...]
            bySet[exercise.id] = exercise.sets.map { set in
                set.weightKilograms > 0 ? (scored.popFirst() ?? 0) : 0
            }
        }
        let progression = result.progressionBeforeEnergy.xpBySkill, memory = result.rawMuscleMemoryBonus
        var bySkill: [Skill: Double] = [:]
        for skill in Skill.allCases {
            let xp = credit([skill: (progression[skill] ?? 0) + (memory[skill] ?? 0)])
            if xp != 0 { bySkill[skill] = xp }
        }
        return Credited(total: credit(progression) + credit(memory), xpBySkill: bySkill, bySet: bySet)
    }

    /// The live rolling best for an exercise at the session, in kilograms,
    /// for "best estimate 101 kg".
    public func bestEstimate(exerciseID: String) -> Double? {
        guard let best = rollingBests.first(where: { $0.exerciseID == exerciseID }),
              let version = ScoringVersion.supported(id: scoringVersion) else { return nil }
        return try? LiftingXP.RollingBest(peak: best.peak, referenceValue: best.referenceValue,
                                          lastObservation: best.lastObservation)
            .value(at: occurredAt, constants: version.lifting)
    }
}

// MARK: - Sessions

public struct XPForecastPlannedSetPayload: Codable, Sendable, Equatable {
    /// The set's position in the routine (for overrides); nil for a set
    /// that cannot be traced back.
    public let exerciseIndex: Int?
    public let setIndex: Int
    public let weightKilograms: Double
    public let repetitions: Double
    public let kind: String
    public let xp: Double
    public let isScored: Bool
    public let message: String?

    public init(exerciseIndex: Int?, setIndex: Int, weightKilograms: Double, repetitions: Double, kind: String,
                xp: Double, isScored: Bool, message: String?) {
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.kind = kind
        self.xp = xp
        self.isScored = isScored
        self.message = message
    }
}

/// The player's last real performance of an exercise, offered beside a
/// planned set and labelled with its date.
public struct XPForecastPreviousPayload: Codable, Sendable, Equatable {
    public struct Set: Codable, Sendable, Equatable {
        public let weightKilograms: Double
        public let repetitions: Double
        public let kind: String

        public init(weightKilograms: Double, repetitions: Double, kind: String) {
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.kind = kind
        }
    }

    public let occurredAt: Date
    public let sets: [Set]

    public init(occurredAt: Date, sets: [Set]) {
        self.occurredAt = occurredAt
        self.sets = sets
    }
}

public struct XPForecastExercisePayload: Codable, Sendable, Equatable {
    public let exerciseID: String
    public let title: String
    public let xp: Double
    public let skills: [XPForecastSkillAmountPayload]
    public let sets: [XPForecastPlannedSetPayload]
    public let previous: XPForecastPreviousPayload?
    /// True when the load includes body mass (bodyweight, weighted,
    /// assisted or timed work): the set weights are then effective loads,
    /// not barbell weights, so the phone does not offer them for editing.
    public let usesBodyMass: Bool
    /// How many of `sets` have no weight yet (they score nothing until the
    /// player gives them one); absent from older servers.
    public let unweightedSetCount: Int?
    /// The routine's own sets, where this plan has changed them: what Reset
    /// goes back to. Nil where it has not, and from older servers.
    public let routineSets: [XPForecastScoringContextPayload.SetInput]?

    public init(exerciseID: String, title: String, xp: Double, skills: [XPForecastSkillAmountPayload],
                sets: [XPForecastPlannedSetPayload], previous: XPForecastPreviousPayload?, usesBodyMass: Bool = false,
                unweightedSetCount: Int? = nil, routineSets: [XPForecastScoringContextPayload.SetInput]? = nil) {
        self.usesBodyMass = usesBodyMass
        self.unweightedSetCount = unweightedSetCount
        self.routineSets = routineSets
        self.exerciseID = exerciseID
        self.title = title
        self.xp = xp
        self.skills = skills
        self.sets = sets
        self.previous = previous
    }
}

public struct XPForecastActivityPayload: Codable, Sendable, Equatable {
    public let activity: ActivityType?
    public let title: String
    public let xp: Double
    public let skills: [XPForecastSkillAmountPayload]

    public init(title: String, xp: Double, skills: [XPForecastSkillAmountPayload], activity: ActivityType? = nil) {
        self.activity = activity
        self.title = title
        self.xp = xp
        self.skills = skills
    }
}

public struct XPForecastNextLevelPayload: Codable, Sendable, Equatable {
    public let skill: String
    public let level: Int
    public let xpRemaining: Double
    public let repeats: Int?

    public init(skill: String, level: Int, xpRemaining: Double, repeats: Int?) {
        self.skill = skill
        self.level = level
        self.xpRemaining = xpRemaining
        self.repeats = repeats
    }
}

public struct XPForecastSessionPayload: Codable, Sendable, Equatable {
    public let planID: String
    public let routineID: String?
    public let title: String
    public let plannedAt: Date
    /// The local day, "2026-10-07", in the plan's display zone.
    public let day: String
    public let xp: Double
    public let skills: [XPForecastSkillAmountPayload]
    public let muscleMemoryXP: Double
    public let powerBefore: Int
    public let powerAfter: Int
    public let totalLevelBefore: Int
    public let totalLevelAfter: Int
    public let levelUps: [XPForecastLevelUpPayload]
    public let nextLevels: [XPForecastNextLevelPayload]
    public let kineticsForged: Int64
    public let topSkill: String?
    public let coverage: XPForecastCoveragePayload
    /// Player-facing copy for each labelled assumption.
    public let assumptions: [String]
    public let exercises: [XPForecastExercisePayload]
    public let activities: [XPForecastActivityPayload]
    public let scoringContext: XPForecastScoringContextPayload?

    public init(planID: String, routineID: String?, title: String, plannedAt: Date, day: String, xp: Double,
                skills: [XPForecastSkillAmountPayload], muscleMemoryXP: Double, powerBefore: Int, powerAfter: Int,
                totalLevelBefore: Int, totalLevelAfter: Int, levelUps: [XPForecastLevelUpPayload],
                nextLevels: [XPForecastNextLevelPayload], kineticsForged: Int64, topSkill: String?,
                coverage: XPForecastCoveragePayload, assumptions: [String], exercises: [XPForecastExercisePayload],
                activities: [XPForecastActivityPayload], scoringContext: XPForecastScoringContextPayload?) {
        self.planID = planID
        self.routineID = routineID
        self.title = title
        self.plannedAt = plannedAt
        self.day = day
        self.xp = xp
        self.skills = skills
        self.muscleMemoryXP = muscleMemoryXP
        self.powerBefore = powerBefore
        self.powerAfter = powerAfter
        self.totalLevelBefore = totalLevelBefore
        self.totalLevelAfter = totalLevelAfter
        self.levelUps = levelUps
        self.nextLevels = nextLevels
        self.kineticsForged = kineticsForged
        self.topSkill = topSkill
        self.coverage = coverage
        self.assumptions = assumptions
        self.exercises = exercises
        self.activities = activities
        self.scoringContext = scoringContext
    }

    public var levelsGained: Int { max(0, totalLevelAfter - totalLevelBefore) }
    public var raisesPower: Bool { powerAfter > powerBefore }
}

/// One past local day as it happened: credited XP and level-ups from the
/// real history, never a plan.
public struct XPForecastActualDayPayload: Codable, Sendable, Equatable {
    public let day: String
    public let titles: [String]
    public let xp: Double
    public let skills: [XPForecastSkillAmountPayload]
    public let levelUps: [XPForecastLevelUpPayload]
    public let powerBefore: Int
    public let powerAfter: Int
    public let topSkill: String?
    public let kineticsForged: Int64

    public init(day: String, titles: [String], xp: Double, skills: [XPForecastSkillAmountPayload],
                levelUps: [XPForecastLevelUpPayload], powerBefore: Int, powerAfter: Int, topSkill: String?,
                kineticsForged: Int64 = 0) {
        self.kineticsForged = kineticsForged
        self.day = day
        self.titles = titles
        self.xp = xp
        self.skills = skills
        self.levelUps = levelUps
        self.powerBefore = powerBefore
        self.powerAfter = powerAfter
        self.topSkill = topSkill
    }

    public var levelsGained: Int { levelUps.reduce(0) { $0 + ($1.to - $1.from) } }
    public var raisesPower: Bool { powerAfter > powerBefore }
}

public struct XPForecastPowerDatePayload: Codable, Sendable, Equatable {
    public let power: Int
    /// Nil when the plan, repeated, does not reach it within the bound.
    public let reachedAt: Date?
    public let planID: String?

    public init(power: Int, reachedAt: Date?, planID: String?) {
        self.power = power
        self.reachedAt = reachedAt
        self.planID = planID
    }
}

/// `GET /forecast`: the period from `from` to `to`, its plan beside no
/// training, the sessions in it, and the days already done. `plan` and `rest`
/// run from now to `to`, so for a later week they hold the sessions before it
/// too. What belongs to the period alone is counted from `sessions`.
/// A session planned for a day that has ended, and whether it was done on that day.
public struct XPForecastEndedPlanPayload: Codable, Sendable, Equatable {
    public let planID: String
    public let title: String
    /// "2026-10-08", as on `XPForecastActualDayPayload`.
    public let day: String
    public let isDone: Bool

    public init(planID: String, title: String, day: String, isDone: Bool) {
        self.planID = planID
        self.title = title
        self.day = day
        self.isDone = isDone
    }
}

public struct XPForecastPayload: Codable, Sendable, Equatable {
    public let asOf: Date
    public let from: Date
    public let to: Date
    public let timeZone: String
    /// The standing at `from`, for "so far" (levels 7 › 11).
    public let periodStart: XPForecastStandingPayload
    public let now: XPForecastStandingPayload
    public let rest: XPForecastScenarioPayload
    public let plan: XPForecastScenarioPayload
    public let sessions: [XPForecastSessionPayload]
    public let actualDays: [XPForecastActualDayPayload]
    /// What was planned for the days of this period that have ended, in their
    /// order. Nil when nothing was, and from a server too old to say.
    public let endedPlans: [XPForecastEndedPlanPayload]?
    /// The first planned session that raises Power, from any later plan
    /// too, not only this period's.
    public let nextPower: XPForecastPowerDatePayload?
    public let nextLevellingPlanID: String?
    /// The next round Power milestone if the plan repeats week after week.
    public let milestone: XPForecastPowerDatePayload?
    public let assumptions: [String]
    public let kineticsBalance: Int64
    public let kineticsRemainderXP: Double

    public init(asOf: Date, from: Date, to: Date, timeZone: String, periodStart: XPForecastStandingPayload,
                now: XPForecastStandingPayload, rest: XPForecastScenarioPayload, plan: XPForecastScenarioPayload,
                sessions: [XPForecastSessionPayload], actualDays: [XPForecastActualDayPayload],
                endedPlans: [XPForecastEndedPlanPayload]? = nil,
                nextPower: XPForecastPowerDatePayload?, nextLevellingPlanID: String?,
                milestone: XPForecastPowerDatePayload?, assumptions: [String],
                kineticsBalance: Int64, kineticsRemainderXP: Double) {
        self.asOf = asOf
        self.from = from
        self.to = to
        self.timeZone = timeZone
        self.periodStart = periodStart
        self.now = now
        self.rest = rest
        self.plan = plan
        self.sessions = sessions
        self.actualDays = actualDays
        self.endedPlans = endedPlans
        self.nextPower = nextPower
        self.nextLevellingPlanID = nextLevellingPlanID
        self.milestone = milestone
        self.assumptions = assumptions
        self.kineticsBalance = kineticsBalance
        self.kineticsRemainderXP = kineticsRemainderXP
    }

    /// Kinetics forged so far this period, from actual days only.
    public var kineticsSoFar: Int64 { actualDays.reduce(0) { $0 + $1.kineticsForged } }

    /// What the sessions planned in this period should earn, or nil when there
    /// are some and none of them could be estimated.
    public var plannedXP: Double? { estimate(sessions.reduce(0) { $0 + $1.xp }) }
    /// The Kinetics those sessions should forge.
    public var plannedKinetics: Int64 { sessions.reduce(0) { $0 + $1.kineticsForged } }
    /// What the whole plan should earn from now to the period's end, or nil
    /// when nothing it is known to hold could be estimated.
    public var planXP: Double? { estimate(plan.xpEarned) }
    /// Power as those sessions begin: now, or as a later period starts.
    public var powerBeforePlan: Int { from > asOf ? periodStart.power : now.power }
    /// Nothing in it is still to come.
    public var isOver: Bool { to <= asOf }

    /// Nothing planned is worth nothing. Sessions that could not be estimated
    /// are worth an unknown amount, which zero would hide.
    private func estimate(_ xp: Double) -> Double? {
        xp > 0 || sessions.isEmpty || sessions.contains { $0.coverage.estimatedExerciseCount > 0 } ? xp : nil
    }

    /// Levels gained so far this period, from actual days only.
    public var levelsSoFar: Int { max(0, now.totalLevel - periodStart.totalLevel) }
    /// Kinetics by the end of the period if the plan holds.
    public var kineticsByEnd: Int64 { kineticsSoFar + plannedKinetics }
    /// Levels by the end of the period if the plan holds.
    public var levelsByEnd: Int { max(0, plan.end.totalLevel - periodStart.totalLevel) }
}

// MARK: - Plans

/// A change to one set for this plan only (see `RoutinePlanOverride`). A
/// `setIndex` past the routine's last set adds a set.
public struct XPForecastOverridePayload: Codable, Sendable, Equatable, Hashable {
    public let exerciseIndex: Int
    public let setIndex: Int
    public let weightKilograms: Double?
    public let repetitions: Double?
    /// "normal", "warmup", "dropset" or "failure"; nil keeps the routine's.
    public let kind: String?

    public init(exerciseIndex: Int, setIndex: Int, weightKilograms: Double?, repetitions: Double?, kind: String? = nil) {
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.kind = kind
    }
}

public enum XPForecastPlanSource: String, Codable, Sendable, Equatable {
    /// The saved copy matches the routine in the library.
    case current
    /// The routine has changed since the plan was saved; "Update" refreshes.
    case newerAvailable
    /// The routine is no longer in the library; the saved copy still plans.
    case deleted
}

/// What a saved plan repeats: a routine from the library, or a session
/// already done (a past workout or activity), planned again as it was.
public enum XPForecastPlanKind: String, Codable, Sendable, Equatable {
    case routine
    case pastSession
}

/// One exercise planned by itself: a run, a walk, a cycle, a swim or a row, and
/// what it is set to.
public struct PlannedExercisePayload: Codable, Sendable, Equatable {
    public let kind: WorkoutRecordingKind
    public let target: WorkoutTarget
    /// "Treadmill run", whatever the target.
    public let name: String

    public init(kind: WorkoutRecordingKind, target: WorkoutTarget) {
        self.kind = kind
        self.target = target
        name = kind.name
    }

    /// "Treadmill run, 15 min", as its day and TRAIN name it.
    public var title: String {
        switch target {
        case .metres(let metres):
            let isToldInMetres = kind.activity == .rowing || kind.activity == .swimming
            return name + ", " + DiaryFormat.trimmed(isToldInMetres ? metres : metres / 1_000, maximumDecimals: 2) + (isToldInMetres ? " m" : " km")
        case .seconds(let seconds): return name + ", " + DiaryFormat.trimmed(seconds / 60, maximumDecimals: 2) + " min"
        case .none: return name
        }
    }

    /// One of the ten there are to record, set to what the app lets be typed.
    public var isPlannable: Bool {
        guard WorkoutRecordingKind.exercises.joined().contains(kind) else { return false }
        switch target {
        case .metres(let metres):
            let furthest: Double = switch kind.activity {
            case .cycling: 300_000
            case .swimming: 20_000
            default: 100_000
            }
            return (100...furthest).contains(metres)
        case .seconds(let seconds): return (60...720 * 60).contains(seconds)
        case .none: return true
        }
    }
}

public struct XPForecastPlanPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    /// The routine's id; for a past-session plan, the past session's id, so
    /// clients that predate past sessions still decode every plan. An exercise
    /// has one of its own, which is no session's.
    public let routineID: String
    public let routineTitle: String
    public let folderTitle: String?
    public let sourceRevision: String?
    public let plannedAt: Date
    public let timeZone: String
    public let day: String
    public let overrides: [XPForecastOverridePayload]
    public let source: XPForecastPlanSource
    public let createdAt: Date
    public let updatedAt: Date
    /// Absent from servers that predate past sessions: a routine plan.
    public let kind: XPForecastPlanKind
    /// When the repeated session was done; nil for a routine plan and for an
    /// exercise, which repeats none.
    public let sourceDate: Date?
    /// Set for an exercise planned by itself. Its `kind` is `pastSession`, for
    /// an older app refuses the whole list over a word it does not know.
    public let exercise: PlannedExercisePayload?

    public init(id: String, routineID: String, routineTitle: String, folderTitle: String?, sourceRevision: String?,
                plannedAt: Date, timeZone: String, day: String, overrides: [XPForecastOverridePayload],
                source: XPForecastPlanSource, createdAt: Date, updatedAt: Date,
                kind: XPForecastPlanKind = .routine, sourceDate: Date? = nil, exercise: PlannedExercisePayload? = nil) {
        self.exercise = exercise
        self.id = id
        self.routineID = routineID
        self.routineTitle = routineTitle
        self.folderTitle = folderTitle
        self.sourceRevision = sourceRevision
        self.plannedAt = plannedAt
        self.timeZone = timeZone
        self.day = day
        self.overrides = overrides
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.kind = kind
        self.sourceDate = sourceDate
    }

    private enum CodingKeys: String, CodingKey {
        case id, routineID, routineTitle, folderTitle, sourceRevision, plannedAt, timeZone, day, overrides, source,
             createdAt, updatedAt, kind, sourceDate, exercise
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        routineID = try container.decode(String.self, forKey: .routineID)
        routineTitle = try container.decode(String.self, forKey: .routineTitle)
        folderTitle = try container.decodeIfPresent(String.self, forKey: .folderTitle)
        sourceRevision = try container.decodeIfPresent(String.self, forKey: .sourceRevision)
        plannedAt = try container.decode(Date.self, forKey: .plannedAt)
        timeZone = try container.decode(String.self, forKey: .timeZone)
        day = try container.decode(String.self, forKey: .day)
        overrides = try container.decode([XPForecastOverridePayload].self, forKey: .overrides)
        source = try container.decode(XPForecastPlanSource.self, forKey: .source)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        kind = try container.decodeIfPresent(XPForecastPlanKind.self, forKey: .kind) ?? .routine
        sourceDate = try container.decodeIfPresent(Date.self, forKey: .sourceDate)
        exercise = try container.decodeIfPresent(PlannedExercisePayload.self, forKey: .exercise)
    }
}

public struct XPForecastPlanListPayload: Codable, Sendable, Equatable {
    public let plans: [XPForecastPlanPayload]

    public init(plans: [XPForecastPlanPayload]) {
        self.plans = plans
    }
}

/// Exactly one of `routineID`, `pastSessionID`, `exercise` and `templateID`. The
/// routine-only shape older clients send decodes unchanged; a past session is
/// sent without a `routineID` key, which servers that predate past sessions
/// refuse, an exercise only to a server that says `takesExercises`, and a
/// lift only to one that says `takesLifts`.
public struct XPForecastPlanCreateRequest: Codable, Sendable, Equatable {
    public let routineID: String?
    public let pastSessionID: String?
    public let exercise: PlannedExercisePayload?
    /// One lift by itself, as `TrainExerciseListing` names it. The server gives
    /// it last time's sets.
    public let templateID: String?
    public let plannedAt: Date
    public let timeZone: String

    public init(routineID: String, plannedAt: Date, timeZone: String) {
        self.routineID = routineID
        self.pastSessionID = nil
        exercise = nil
        templateID = nil
        self.plannedAt = plannedAt
        self.timeZone = timeZone
    }

    public init(pastSessionID: String, plannedAt: Date, timeZone: String) {
        self.routineID = nil
        self.pastSessionID = pastSessionID
        exercise = nil
        templateID = nil
        self.plannedAt = plannedAt
        self.timeZone = timeZone
    }

    public init(exercise: PlannedExercisePayload, plannedAt: Date, timeZone: String) {
        routineID = nil
        pastSessionID = nil
        self.exercise = exercise
        templateID = nil
        self.plannedAt = plannedAt
        self.timeZone = timeZone
    }

    public init(templateID: String, plannedAt: Date, timeZone: String) {
        routineID = nil
        pastSessionID = nil
        exercise = nil
        self.templateID = templateID
        self.plannedAt = plannedAt
        self.timeZone = timeZone
    }
}

/// Every field is required so a partial body cannot be misread; send the
/// current value to keep it. `refreshSource` replaces the saved routine copy
/// with the library's current version (the "Update" button) and moves the
/// plan's own changes to it, whatever `overrides` says.
public struct XPForecastPlanUpdateRequest: Codable, Sendable, Equatable {
    public let plannedAt: Date
    public let timeZone: String
    public let overrides: [XPForecastOverridePayload]
    public let refreshSource: Bool

    public init(plannedAt: Date, timeZone: String, overrides: [XPForecastOverridePayload], refreshSource: Bool) {
        self.plannedAt = plannedAt
        self.timeZone = timeZone
        self.overrides = overrides
        self.refreshSource = refreshSource
    }
}

// MARK: - The routine library

public enum XPForecastLibraryProblem: String, Codable, Sendable, Equatable {
    /// The connection's key was refused (expired, or Pro access ended).
    case unauthorised
    /// Too many requests; try again shortly.
    case throttled
    /// The routine service could not be reached.
    case unavailable
}

public struct XPForecastRoutineEstimatePayload: Codable, Sendable, Equatable {
    public let xp: Double
    public let coverage: XPForecastCoveragePayload
    public let topSkill: String?

    public init(xp: Double, coverage: XPForecastCoveragePayload, topSkill: String?) {
        self.xp = xp
        self.coverage = coverage
        self.topSkill = topSkill
    }
}

public struct XPForecastRoutineSummaryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let revision: String?
    public let exerciseCount: Int
    /// What the routine would add on the requested day, beside the saved
    /// plan; nil when no day was asked for.
    public let estimate: XPForecastRoutineEstimatePayload?
    /// As in `TrainRoutineCard`. Nil from an older server.
    public let isFromHevy: Bool?
    public let isNewerInHevy: Bool?

    public init(id: String, title: String, revision: String?, exerciseCount: Int, estimate: XPForecastRoutineEstimatePayload?,
                isFromHevy: Bool? = nil, isNewerInHevy: Bool? = nil) {
        self.isFromHevy = isFromHevy
        self.isNewerInHevy = isNewerInHevy
        self.id = id
        self.title = title
        self.revision = revision
        self.exerciseCount = exerciseCount
        self.estimate = estimate
    }
}

public struct XPForecastRoutineFolderPayload: Codable, Sendable, Equatable {
    public let folderID: Int?
    public let title: String
    public let routines: [XPForecastRoutineSummaryPayload]

    public init(folderID: Int?, title: String, routines: [XPForecastRoutineSummaryPayload]) {
        self.folderID = folderID
        self.title = title
        self.routines = routines
    }
}

public struct XPForecastRoutineLibraryPayload: Codable, Sendable, Equatable {
    /// Nil until the library has been read once.
    public let fetchedAt: Date?
    /// Set when the latest refresh failed; `folders` are then the last
    /// complete library, never a partial one.
    public let problem: XPForecastLibraryProblem?
    public let folders: [XPForecastRoutineFolderPayload]
    /// The picker's week with nothing ticked yet: what it has earned so far and
    /// what its own saved sessions should add. The Kinetics likewise.
    public let weekXP: Double?
    public let weekKinetics: Int64?
    /// The XP left towards the next Kinetics once that week is over.
    public let weekKineticsRemainderXP: Double?
    /// What a refresh brought. Nil for a plain reading, and when Hevy did not
    /// answer.
    public let update: RoutineUpdate?
    /// True where an exercise may be planned by itself. Nil from an older server,
    /// and for a player who may not lift in TRAIN.
    public let takesExercises: Bool?
    /// The same of a lift.
    public let takesLifts: Bool?

    public init(fetchedAt: Date?, problem: XPForecastLibraryProblem?, folders: [XPForecastRoutineFolderPayload],
                weekXP: Double?, weekKinetics: Int64?, weekKineticsRemainderXP: Double? = nil, update: RoutineUpdate? = nil,
                takesExercises: Bool? = nil, takesLifts: Bool? = nil) {
        self.takesExercises = takesExercises
        self.takesLifts = takesLifts
        self.update = update
        self.fetchedAt = fetchedAt
        self.problem = problem
        self.folders = folders
        self.weekXP = weekXP
        self.weekKinetics = weekKinetics
        self.weekKineticsRemainderXP = weekKineticsRemainderXP
    }

    public var isEmpty: Bool { folders.allSatisfy { $0.routines.isEmpty } }

    /// The week's Kinetics with `xp` more in it, or less. Nil when an older
    /// server does not say how far off the next one is.
    public func weekKinetics(adding xp: Double) -> Int64? {
        guard xp != 0 else { return weekKinetics }
        if xp < 0 {
            guard let weekKinetics, let weekKineticsRemainderXP,
                  let banked = try? Kinetics.units(forXP: weekKineticsRemainderXP),
                  let lost = try? Kinetics.units(forXP: -xp) else { return nil }
            let short = max(0, lost - banked), coin = Kinetics.unitsPerCoin
            return max(0, weekKinetics - (short + coin - 1) / coin)
        }
        guard let weekKinetics, let weekKineticsRemainderXP,
              let banked = try? Kinetics.units(forXP: weekKineticsRemainderXP),
              let added = try? Kinetics.forge(xp: xp, bankedUnits: banked) else { return nil }
        return weekKinetics + added.forged
    }
}

// MARK: - Past sessions

public enum XPForecastPastSessionSource: String, Codable, Sendable, Equatable {
    /// A workout from the workout app, with its exercises and sets.
    case workout
    /// An activity recorded only by Health (one with a workout-app record is
    /// listed as that workout instead).
    case activity
}

/// One session already done that can be planned again: the latest of its
/// kind (a workout by title, an activity by type) from the last 90 days.
public struct XPForecastPastSessionPayload: Codable, Sendable, Equatable, Identifiable {
    /// `workout:<id>` or `activity:<id>`; what a plan is created from.
    public let id: String
    public let source: XPForecastPastSessionSource
    /// The workout's title, or the activity's name ("Swimming").
    public let title: String
    public let occurredAt: Date
    /// Workouts only.
    public let exerciseCount: Int?
    /// Activities only.
    public let activeSeconds: Double?
    public let distanceMetres: Double?
    /// What repeating it would add on the requested day; nil when no day
    /// was asked for.
    public let estimate: XPForecastRoutineEstimatePayload?

    public init(id: String, source: XPForecastPastSessionSource, title: String, occurredAt: Date, exerciseCount: Int?,
                activeSeconds: Double?, distanceMetres: Double?, estimate: XPForecastRoutineEstimatePayload?) {
        self.id = id
        self.source = source
        self.title = title
        self.occurredAt = occurredAt
        self.exerciseCount = exerciseCount
        self.activeSeconds = activeSeconds
        self.distanceMetres = distanceMetres
        self.estimate = estimate
    }
}

/// `GET /forecast/past-sessions`: read-only, newest first.
public struct XPForecastPastSessionListPayload: Codable, Sendable, Equatable {
    public let sessions: [XPForecastPastSessionPayload]
    /// How far back the list reaches.
    public let days: Int

    public init(sessions: [XPForecastPastSessionPayload], days: Int) {
        self.sessions = sessions
        self.days = days
    }
}

public struct XPForecastRoutineSetPayload: Codable, Sendable, Equatable {
    public let index: Int
    public let kind: String?
    public let weightKilograms: Double?
    /// The one rep count shown and scored: the planned reps, or the bottom
    /// of the range.
    public let repetitions: Double?
    public let repRangeStart: Double?
    public let repRangeEnd: Double?
    public let distanceMetres: Double?
    public let durationSeconds: Double?

    public init(index: Int, kind: String?, weightKilograms: Double?, repetitions: Double?, repRangeStart: Double?,
                repRangeEnd: Double?, distanceMetres: Double?, durationSeconds: Double?) {
        self.index = index
        self.kind = kind
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.repRangeStart = repRangeStart
        self.repRangeEnd = repRangeEnd
        self.distanceMetres = distanceMetres
        self.durationSeconds = durationSeconds
    }
}

public struct XPForecastRoutineExercisePayload: Codable, Sendable, Equatable {
    public let index: Int
    public let title: String
    public let templateID: String?
    public let notes: String?
    public let restSeconds: Double?
    public let supersetID: Int?
    public let sets: [XPForecastRoutineSetPayload]
    /// Estimated XP for this exercise on the planned day; nil when it is
    /// not estimated (see `notEstimatedReason`).
    public let xp: Double?
    public let notEstimatedReason: String?

    public init(index: Int, title: String, templateID: String?, notes: String?, restSeconds: Double?, supersetID: Int?,
                sets: [XPForecastRoutineSetPayload], xp: Double?, notEstimatedReason: String?) {
        self.index = index
        self.title = title
        self.templateID = templateID
        self.notes = notes
        self.restSeconds = restSeconds
        self.supersetID = supersetID
        self.sets = sets
        self.xp = xp
        self.notEstimatedReason = notEstimatedReason
    }
}

/// `GET /forecast/routines/{id}`: one routine in full, from the library or a
/// saved plan's copy, with its estimate on the requested day.
public struct XPForecastRoutineDetailPayload: Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let folderTitle: String?
    public let revision: String?
    public let exercises: [XPForecastRoutineExercisePayload]
    public let session: XPForecastSessionPayload?
    /// Set when shown for a saved plan whose routine has changed or gone.
    public let source: XPForecastPlanSource?

    public init(id: String, title: String, folderTitle: String?, revision: String?,
                exercises: [XPForecastRoutineExercisePayload], session: XPForecastSessionPayload?,
                source: XPForecastPlanSource?) {
        self.id = id
        self.title = title
        self.folderTitle = folderTitle
        self.revision = revision
        self.exercises = exercises
        self.session = session
        self.source = source
    }
}
