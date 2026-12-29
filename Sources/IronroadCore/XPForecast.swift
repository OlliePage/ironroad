import Foundation

/// What planned sessions would earn, worked out by the same code that scores
/// real ones.
///
/// The forecast never has formulas of its own. It takes the player's
/// authoritative running state, a `Projection.Accumulator` the caller has
/// already folded through `asOf` from the raw stream, and appends the planned
/// sessions to a copy of it, exactly as ingest would append real ones. Lifting
/// goes through `WorkoutScoring.calculate` (and so `LiftingXP.calculate`, its
/// rolling bests, warm-up cap, failure multiplier and secondary shares), the
/// level multiplier and muscle memory; Atrophy runs between and after the
/// sessions in chronological order; the Energy multiplier is applied where
/// the fold applies it; Kinetics forge through `Kinetics.forge`. When the
/// engine's scoring rules change (`pr-presession-best`), the forecast changes
/// with them.
///
/// Planning writes nothing. The accumulator is a value: the caller's copy is
/// never touched, and nothing here reaches a store, the Energy ledger or a
/// notification queue. Drops, pets, clue scrolls and random events are never
/// predicted: `SessionRewardDraws` is not called.
public enum XPForecast {

    public enum Error: Swift.Error, Sendable, Equatable {
        /// A planned session sits before the state it is forecast from. A
        /// past day cannot be planned, and a session already in the history
        /// is an actual, not a plan.
        case sessionBeforeState(sessionID: String)
        case horizonBeforeState
        case duplicateSessionID(String)
        case invalidEnergyMultiplier(sessionID: String)
        case invalidBodyMass(sessionID: String)
        case invalidActivityXP(sessionID: String)
        /// Ids must be non-empty and free of control characters, which the
        /// projection's entry ordering relies on.
        case invalidSessionID(String)
        case duplicateExerciseID(sessionID: String, exerciseID: String)
    }

    // MARK: - Inputs

    /// The authoritative state both scenarios start from.
    public struct State {
        /// Folded through `asOf` from the player's raw stream, decay pauses
        /// already set. Appending to it is the caller's business only.
        public var accumulator: Projection.Accumulator
        public var asOf: Date
        public var kineticsWallet: KineticsWallet
        /// True when a real session whose Energy was still pending was
        /// counted at an assumed tier rather than as nothing.
        public var assumedPendingEnergy: Bool
        /// When the last recorded session ended, while the comeback bonus is
        /// on. Nil when it is off, or nothing has been recorded yet.
        public var comebackGapStartedAt: Date?
        /// The gaps the comeback bonus has already paid for.
        public var paidComebackGaps: [Comeback.PaidGap]
        /// A shake or potion already drunk that no workout has used yet, while drinks
        /// can be drunk. The next workout with any lifting XP spends it.
        public var waitingDrink: WorkoutDrinkPayload?
        /// What each Whetstone at work has still to add. It pays every session
        /// that trains its skill, until it runs out.
        public var whetstonesLeft: [Skill: Double]
        /// Minutes of flexibility already done on the scorer's day of `asOf`
        /// (`ActivityDay`), before it.
        public var flexibilityMinutesEarlierToday: Double

        public init(accumulator: Projection.Accumulator, asOf: Date, kineticsWallet: KineticsWallet,
                    assumedPendingEnergy: Bool = false, comebackGapStartedAt: Date? = nil,
                    paidComebackGaps: [Comeback.PaidGap] = [], waitingDrink: WorkoutDrinkPayload? = nil,
                    whetstonesLeft: [Skill: Double] = [:], flexibilityMinutesEarlierToday: Double = 0) {
            self.accumulator = accumulator
            self.asOf = asOf
            self.kineticsWallet = kineticsWallet
            self.assumedPendingEnergy = assumedPendingEnergy
            self.comebackGapStartedAt = comebackGapStartedAt
            self.paidComebackGaps = paidComebackGaps
            self.waitingDrink = waitingDrink
            self.whetstonesLeft = whetstonesLeft
            self.flexibilityMinutesEarlierToday = flexibilityMinutesEarlierToday
        }
    }

    /// Why part of a session could not be estimated, in the words the
    /// planner shows. Built from the same skip reasons ingest records, but
    /// one entry per exercise and kind rather than one per set.
    public struct NotEstimated: Sendable, Equatable, Codable {
        /// The kinds the planner words for itself. Planner copy lives here,
        /// apart from `IngestCopy`, so the Adventure Log's wording for a
        /// finished workout is not touched by how a plan describes a gap.
        public enum Kind: String, Sendable, Equatable, Codable {
            case noWeight
            case customExercise
            case noSetsPlanned
            case unrecognisedSetType

            /// The short line the planner shows for this kind.
            public var shortLine: String {
                switch self {
                case .noWeight: "No weight yet"
                case .customExercise: "Not yet known to the road"
                case .noSetsPlanned: "No sets planned"
                case .unrecognisedSetType: "A set type the road doesn't know"
                }
            }
        }

        public let exerciseTitle: String
        public let reason: String
        public let sourceExerciseIndex: Int?
        /// Nil when the whole exercise is left out; otherwise the first of
        /// the sets listed in `setIndices`.
        public let sourceSetIndex: Int?
        public let kind: Kind?
        /// Every set of the exercise this entry covers, in routine order.
        public let setIndices: [Int]?

        public init(exerciseTitle: String, reason: String, sourceExerciseIndex: Int? = nil, sourceSetIndex: Int? = nil,
                    kind: Kind? = nil, setIndices: [Int]? = nil) {
            self.exerciseTitle = exerciseTitle
            self.reason = reason
            self.sourceExerciseIndex = sourceExerciseIndex
            self.sourceSetIndex = sourceSetIndex
            self.kind = kind
            self.setIndices = setIndices
        }
    }

    /// A planned lifting set with no weight yet. The engine refuses a
    /// working set without a positive load, so these never enter the
    /// forecast; they exist so the weight editor can open the exercise and
    /// show every set the routine plans.
    public struct UnweightedSet: Sendable, Equatable {
        public let coordinate: WorkoutSetCoordinate
        public let repetitions: Double
        public let kind: LiftingXP.SetKind

        public init(coordinate: WorkoutSetCoordinate, repetitions: Double, kind: LiftingXP.SetKind) {
            self.coordinate = coordinate
            self.repetitions = repetitions
            self.kind = kind
        }
    }

    /// An exercise (by template id) with at least one unweighted set.
    public struct UnweightedExercise: Sendable, Equatable {
        public let id: String
        public let attribution: [LiftingXP.Attribution]
        public let sets: [UnweightedSet]

        public init(id: String, attribution: [LiftingXP.Attribution], sets: [UnweightedSet]) {
            self.id = id
            self.attribution = attribution
            self.sets = sets
        }
    }

    /// How much of a session the estimate covers. A partly estimated
    /// session must never look complete, so the planner reads `isComplete`
    /// rather than inferring it from a non-zero XP figure.
    public struct Coverage: Sendable, Equatable, Codable {
        public let exerciseCount: Int
        /// Exercises with at least one estimated set.
        public let estimatedExerciseCount: Int
        /// Whole exercises and single sets left out, in source order.
        public let notEstimated: [NotEstimated]

        public init(exerciseCount: Int, estimatedExerciseCount: Int, notEstimated: [NotEstimated]) {
            self.exerciseCount = exerciseCount
            self.estimatedExerciseCount = estimatedExerciseCount
            self.notEstimated = notEstimated
        }

        public var isComplete: Bool {
            exerciseCount > 0 && estimatedExerciseCount == exerciseCount && notEstimated.isEmpty
        }
        public var isEstimatedAtAll: Bool { estimatedExerciseCount > 0 }
        /// Exercises with nothing estimated.
        public var notEstimatedExerciseCount: Int { max(0, exerciseCount - estimatedExerciseCount) }
    }

    /// A labelled assumption behind an estimate. The planner may show the
    /// copy; it never shows the arithmetic.
    public enum Assumption: String, Sendable, Equatable, Codable, CaseIterable {
        /// A rep range was estimated from its bottom (Ollie, 4 Oct 2026).
        case repRangeFromBottom
        /// A failure set was estimated at its planned reps.
        case failureSetAtPlannedReps
        /// Energy is assumed to stay at today's tier.
        case energyAtTodaysTier
        /// No Energy reading was available, so the normal tier is assumed.
        case energyUnknown
        /// The player's latest body mass is assumed for bodyweight loads.
        case latestBodyMass
        /// A planned weight or rep count was changed for this plan only.
        case plannedOverride
        /// A bodyweight set with no added or assisting weight planned.
        case noAddedWeightPlanned
        /// Flexibility done or planned earlier that day leaves less of the
        /// day's pay for this session.
        case flexibilityEarlierThatDay
        /// A recent session still waiting on Energy counts at today's tier.
        case pendingEnergyAtTodaysTier
        /// An Atrophy pause that is on stays on through the forecast.
        case pauseStaysOn
        /// A repeated activity scored by heart rate reuses that session's own
        /// heart-rate figure, since the samples never leave the phone. The
        /// service names the session's date in place of this copy.
        case heartRateEffortRepeated
        /// The planned session is the first back after a gap, so it is doubled.
        case comebackBonus
        /// This is the session that uses the shake already drunk.
        case waitingShake
        /// This is the session that uses the potion already drunk.
        case waitingPotion
        /// A Whetstone at work pays this session. The service says how much in
        /// place of this copy.
        case whetstone

        public var copy: String {
            switch self {
            case .repRangeFromBottom: "Rep ranges count from the bottom of the range."
            case .failureSetAtPlannedReps: "Sets to failure count at their planned reps."
            case .energyAtTodaysTier: "Assumes your Energy stays where it is today."
            case .energyUnknown: "Assumes normal Energy."
            case .latestBodyMass: "Uses your latest body weight."
            case .plannedOverride: "Includes changes made for this plan."
            case .noAddedWeightPlanned: "Sets with no added or assisting weight count at body weight."
            case .flexibilityEarlierThatDay: "Pays less because of the flexibility earlier that day."
            case .pendingEnergyAtTodaysTier: "Recent sessions still settling count at today's Energy."
            case .pauseStaysOn: "Assumes your atrophy pause stays on."
            case .heartRateEffortRepeated: "Repeats the heart-rate effort of your earlier session."
            case .comebackBonus:
                "Includes a comeback bonus, \(SessionBonus(kind: .comeback, multiplier: Comeback.multiplier).figure)."
            case .waitingShake:
                "Includes your shake, \(DiaryFormat.ratio(ItemDrinking.boostMultiplier))× lifting XP."
            case .waitingPotion:
                "Includes your potion, \(DiaryFormat.ratio(ItemDrinking.potionMultiplier))× lifting XP."
            case .whetstone: "Includes what your Whetstone adds."
            }
        }
    }

    /// Cardio or flexibility work inside a planned session, already priced
    /// by `ActivityScoring.score` (base XP per skill, before P and Energy),
    /// flexibility as if it were the first of its day.
    public struct PlannedActivity: Sendable, Equatable {
        /// Distinguishes several activities in one session.
        public let key: String
        public let title: String
        public let baseXPBySkill: [Skill: Double]
        /// What it is, for the gear that counts in one kind only.
        public let activity: ActivityType?
        /// What it was priced from. A forecast prices flexibility from it again,
        /// after the rest of its day (`payingFlexibilityByDay`).
        public let evidence: ActivityEvidence?

        public init(key: String, title: String, baseXPBySkill: [Skill: Double], activity: ActivityType? = nil,
                    evidence: ActivityEvidence? = nil) {
            self.key = key
            self.title = title
            self.baseXPBySkill = baseXPBySkill
            self.activity = activity
            self.evidence = evidence
        }

        /// How long it is, as the scorer counts a day's flexibility. 0 for
        /// anything else.
        var flexibilityMinutes: Double {
            guard let evidence, evidence.activity.isFlexibility else { return 0 }
            return (evidence.activeSeconds ?? evidence.elapsedSeconds ?? 0) / 60
        }

        /// The same flexibility once `minutes` of that day's are done.
        func paid(afterFlexibility minutes: Double, version: ScoringVersion) throws -> PlannedActivity {
            guard flexibilityMinutes > 0, var evidence else { return self }
            evidence.flexibilityMinutesEarlierToday = minutes
            let xp = try ActivityScoring.score(evidence, version: version).skillShares.filter { $0.value > 0 }
            return PlannedActivity(key: key, title: title, baseXPBySkill: xp, activity: activity, evidence: evidence)
        }
    }

    /// One planned session, in the scorer's own input shape.
    public struct PlannedSession: Sendable, Equatable {
        public let id: String
        public let title: String
        public let plannedAt: Date
        /// The soonest it can be done: `plannedAt`, or now once the player's
        /// own time for it has passed. It then waits at the end of the day, but
        /// a gap or a bonus is judged as if it began now.
        public let startsAt: Date
        /// Which of two that begin at the same moment comes first. Nil for one
        /// that is not in the plan yet: it follows those that are, as it would
        /// once it was added.
        public let turn: Turn?
        public let scoringVersion: Int
        /// Adapted lifting input, without rolling bests: the fold attaches
        /// the projected ones, so a second planned session sees the first.
        public let exercises: [LiftingXP.Exercise]
        public let bodyMassKilograms: Double
        public let modifiersByExerciseID: [String: [Skill: Double]]
        public fileprivate(set) var activities: [PlannedActivity]
        /// What the player has on now, as if it were still on that day.
        public let worn: [WornSlot: ItemID]
        /// The terminal multiplier this plan assumes, applied as the fold
        /// applies a real one.
        public let bonusWeekend: BonusWeekend?
        public var trainingMultiplier: Double { bonusWeekend?.contains(startsAt) == true ? BonusWeekend.multiplier : 1 }
        public let energyMultiplier: Double
        public let coverage: Coverage
        public fileprivate(set) var assumptions: [Assumption]
        /// Exercise titles by adapted id, for the breakdown.
        public let exerciseTitles: [String: String]
        /// Each adapted set's position in the source routine, in the same
        /// order as the exercise's sets, so a row maps back to the set a
        /// player would change.
        public let sourceCoordinatesByExerciseID: [String: [WorkoutSetCoordinate]]
        /// Exercises whose load includes body mass.
        public let bodyMassExerciseIDs: Set<String>
        /// Sets left out of `exercises` only because they have no weight.
        public let unweightedExercises: [UnweightedExercise]

        public init(
            id: String, title: String, plannedAt: Date, scoringVersion: Int,
            exercises: [LiftingXP.Exercise], bodyMassKilograms: Double,
            modifiersByExerciseID: [String: [Skill: Double]] = [:],
            activities: [PlannedActivity] = [], energyMultiplier: Double,
            coverage: Coverage, assumptions: [Assumption] = [], exerciseTitles: [String: String] = [:],
            sourceCoordinatesByExerciseID: [String: [WorkoutSetCoordinate]] = [:],
            bodyMassExerciseIDs: Set<String> = [],
            unweightedExercises: [UnweightedExercise] = [],
            bonusWeekend: BonusWeekend? = nil,
            startsAt: Date? = nil,
            worn: [WornSlot: ItemID] = [:],
            turn: Turn? = nil
        ) {
            self.id = id
            self.title = title
            self.plannedAt = plannedAt
            self.startsAt = startsAt ?? plannedAt
            self.turn = turn
            self.scoringVersion = scoringVersion
            self.exercises = exercises
            self.bodyMassKilograms = bodyMassKilograms
            self.modifiersByExerciseID = modifiersByExerciseID
            self.activities = activities
            self.worn = worn
            self.bonusWeekend = bonusWeekend
            self.energyMultiplier = energyMultiplier
            self.coverage = coverage
            self.assumptions = assumptions
            self.exerciseTitles = exerciseTitles
            self.sourceCoordinatesByExerciseID = sourceCoordinatesByExerciseID
            self.bodyMassExerciseIDs = bodyMassExerciseIDs
            self.unweightedExercises = unweightedExercises
        }

        /// The place a plan has in the player's own list: the one due first,
        /// then the one made first. `dueAt` is the time the player chose, also
        /// once it has passed and `startsAt` has moved on to now.
        public struct Turn: Sendable, Equatable, Comparable {
            public let dueAt: Date
            public let madeAt: Date
            static let last = Turn(dueAt: .distantFuture, madeAt: .distantFuture)

            public init(dueAt: Date, madeAt: Date) {
                self.dueAt = dueAt
                self.madeAt = madeAt
            }

            public static func < (one: Turn, other: Turn) -> Bool {
                (one.dueAt, one.madeAt) < (other.dueAt, other.madeAt)
            }
        }

        /// One planned set as the weight editor shows it.
        public struct EditableSet: Sendable, Equatable {
            public let coordinate: WorkoutSetCoordinate?
            /// Zero when the set has no weight yet.
            public let weightKilograms: Double
            public let repetitions: Double
            public let kind: LiftingXP.SetKind
            public let isUnweighted: Bool
        }

        /// An exercise's weighted and unweighted sets together, in routine
        /// order. The weighted ones keep the engine's order, so the Nth
        /// weighted entry is the engine's Nth set row.
        public func editableSets(exerciseID: String) -> [EditableSet] {
            let weighted = exercises.first { $0.id == exerciseID }?.sets ?? []
            let coordinates = sourceCoordinatesByExerciseID[exerciseID] ?? []
            var rows: [EditableSet] = weighted.enumerated().map { index, set in
                EditableSet(coordinate: coordinates.indices.contains(index) ? coordinates[index] : nil,
                            weightKilograms: set.weightKilograms, repetitions: set.repetitions, kind: set.kind,
                            isUnweighted: false)
            }
            for set in unweightedExercises.first(where: { $0.id == exerciseID })?.sets ?? [] {
                let row = EditableSet(coordinate: set.coordinate, weightKilograms: 0, repetitions: set.repetitions,
                                      kind: set.kind, isUnweighted: true)
                let position = rows.firstIndex { other in
                    guard let c = other.coordinate else { return false }
                    return (c.exerciseIndex, c.setIndex) > (set.coordinate.exerciseIndex, set.coordinate.setIndex)
                } ?? rows.endIndex
                rows.insert(row, at: position)
            }
            return rows
        }

        /// Every exercise the weight editor can open: the adapted ones, then
        /// those with only unweighted sets.
        public var editableExerciseIDs: [String] {
            exercises.map(\.id) + unweightedExercises.map(\.id).filter { id in !exercises.contains { $0.id == id } }
        }

        /// What its activities are priced at, before P and Energy.
        var activityBaseXP: Double { activities.reduce(0) { $0 + $1.baseXPBySkill.total } }

        /// The same session on another day, for reschedules and repeats.
        public func moved(to date: Date, id newID: String? = nil) -> PlannedSession {
            PlannedSession(
                id: newID ?? id, title: title, plannedAt: date, scoringVersion: scoringVersion,
                exercises: exercises, bodyMassKilograms: bodyMassKilograms,
                modifiersByExerciseID: modifiersByExerciseID, activities: activities,
                energyMultiplier: energyMultiplier, coverage: coverage, assumptions: assumptions,
                exerciseTitles: exerciseTitles, sourceCoordinatesByExerciseID: sourceCoordinatesByExerciseID,
                bodyMassExerciseIDs: bodyMassExerciseIDs, unweightedExercises: unweightedExercises, bonusWeekend: bonusWeekend,
                startsAt: startsAt.addingTimeInterval(date.timeIntervalSince(plannedAt)), turn: turn
            )
        }
    }

    // MARK: - Outputs

    /// Levels and XP at one instant.
    public struct Standing: Sendable, Equatable {
        public let xpBySkill: [Skill: Double]
        public let levelsBySkill: [Skill: Int]
        public let decayedBySkill: [Skill: Double]
        public let power: Int
        public let totalLevel: Int

        public init(totals: [Skill: SkillTotals]) {
            var xp: [Skill: Double] = [:]
            var levels: [Skill: Int] = [:]
            var decayed: [Skill: Double] = [:]
            for skill in Skill.allCases {
                let row = totals[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
                xp[skill] = row.total
                levels[skill] = row.level
                decayed[skill] = row.decayed
            }
            xpBySkill = xp
            levelsBySkill = levels
            decayedBySkill = decayed
            power = HeadlineNumbers.powerLevel(levelsBySkill: levels)
            totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels)
        }

        /// XP still needed for each skill's next level; nil at the cap.
        public func xpToNextLevel(_ skill: Skill) -> Double? {
            let level = levelsBySkill[skill] ?? LevelCurve.minimumLevel
            guard level < LevelCurve.maximumLevel else { return nil }
            return max(0, Double(LevelCurve.xp(forLevel: level + 1)) - (xpBySkill[skill] ?? 0))
        }
    }

    /// One scenario over the whole period.
    public struct Scenario: Sendable, Equatable {
        public let end: Standing
        /// Credited XP: progression and muscle memory after Energy, and what a
        /// Whetstone adds.
        public let xpEarnedBySkill: [Skill: Double]
        public let atrophyBySkill: [Skill: Double]
        public let kineticsForged: Int64
        public let kineticsWallet: KineticsWallet

        public var xpEarned: Double { xpEarnedBySkill.total }
        public var atrophy: Double { atrophyBySkill.total }
    }

    /// One exercise's share of a session, for the breakdown screens.
    public struct ExerciseForecast: Sendable, Equatable {
        public let exerciseID: String
        public let title: String
        /// Credited XP per skill, before muscle memory.
        public let xpBySkill: [Skill: Double]
        /// Set rows in the exercise's adapted order, credited XP per skill.
        public let sets: [LiftingXP.SetResult]

        public var xp: Double { xpBySkill.total }
    }

    /// The next level of one skill, counted in repeats of this session.
    public struct NextLevel: Sendable, Equatable {
        public let level: Int
        public let xpRemaining: Double
        /// Repeats of this session needed, as a plain count at this
        /// session's rate. Nil when the session earns nothing for the skill.
        public let repeats: Int?
    }

    public struct SessionForecast: Sendable, Equatable {
        public let id: String
        public let title: String
        public let plannedAt: Date
        public let before: Standing
        public let after: Standing
        /// Credited XP (progression plus muscle memory, after Energy), and
        /// what a Whetstone adds.
        public let xpBySkill: [Skill: Double]
        /// Of which muscle memory, after Energy.
        public let muscleMemoryBySkill: [Skill: Double]
        /// Of which a Whetstone's. No exercise or activity has it in its own XP,
        /// and it forges no Kinetics.
        public let whetstoneBySkill: [Skill: Double]
        public let exercises: [ExerciseForecast]
        public let activities: [PlannedActivity]
        public let kineticsForged: Int64
        public let kineticsWalletAfter: KineticsWallet
        public let coverage: Coverage
        public let assumptions: [Assumption]
        /// 2 for the planned session the comeback bonus doubles, else 1.
        public let comebackMultiplier: Double
        /// 1.1 or 2 for the planned session that uses the drink already drunk,
        /// else 1. It raises that session's lifting XP and nothing else.
        public let drinkMultiplier: Double
        public let nextLevels: [Skill: NextLevel]
        /// The projected totals and rolling bests just before the session,
        /// so a client can re-score it with `WorkoutScoring.calculate`.
        public let totalsBefore: [Skill: SkillTotals]
        public let rollingBestsBefore: [String: LiftingXP.RollingBest]

        public var xp: Double { xpBySkill.total }
        public var whetstoneXP: Double { whetstoneBySkill.total }
        public var levelsGained: Int { max(0, after.totalLevel - before.totalLevel) }
        public var powerGained: Int { max(0, after.power - before.power) }

        /// The skill that gains the most XP, for the day tile's one icon.
        /// Ties fall to the skill's declaration order.
        public var topSkill: Skill? {
            Skill.allCases.filter { (xpBySkill[$0] ?? 0) > 0 }
                .max { (xpBySkill[$0] ?? 0) < (xpBySkill[$1] ?? 0) }
        }

        public func levelsGained(_ skill: Skill) -> Int {
            max(0, (after.levelsBySkill[skill] ?? 1) - (before.levelsBySkill[skill] ?? 1))
        }
    }

    public struct Forecast: Sendable, Equatable {
        public let asOf: Date
        public let horizon: Date
        public let start: Standing
        /// No further training through `horizon`.
        public let rest: Scenario
        /// The planned sessions through `horizon`.
        public let plan: Scenario
        public let sessions: [SessionForecast]

        public var levelDifference: Int { plan.end.totalLevel - rest.end.totalLevel }
        public var powerDifference: Int { plan.end.power - rest.end.power }
        public var kineticsDifference: Int64 { plan.kineticsForged - rest.kineticsForged }

        /// The first session after which Power rises, and the level reached.
        public var nextPowerLevel: (session: SessionForecast, power: Int)? {
            sessions.first { $0.after.power > $0.before.power }.map { ($0, $0.after.power) }
        }

        /// The first session that levels any skill.
        public var nextLevellingSession: SessionForecast? {
            sessions.first { $0.levelsGained > 0 }
        }

        /// Per-skill difference between the two scenarios' end XP. This is
        /// not workout XP: it also holds the Atrophy the plan prevents.
        public var xpDifferenceBySkill: [Skill: Double] {
            Dictionary(uniqueKeysWithValues: Skill.allCases.map {
                ($0, (plan.end.xpBySkill[$0] ?? 0) - (rest.end.xpBySkill[$0] ?? 0))
            })
        }
    }

    // MARK: - The calculation

    /// Forecasts `sessions` from `state` through `horizon`, beside no
    /// training over the same period. Sessions after `horizon` earn nothing,
    /// so one plan serves the week, the month and the comparison screen; they
    /// only help to tell which session the comeback bonus and a waiting drink
    /// are for, and what a day has left to pay for flexibility.
    public static func forecast(
        state: State,
        sessions: [PlannedSession],
        horizon: Date
    ) throws -> Forecast {
        guard horizon >= state.asOf else { throw Error.horizonBeforeState }
        try validate(sessions, asOf: state.asOf)

        let startTotals = try state.accumulator.totals(evaluateDecayThrough: state.asOf)
        let start = Standing(totals: startTotals)
        let restTotals = try state.accumulator.totals(evaluateDecayThrough: horizon)
        let rest = Scenario(
            end: Standing(totals: restTotals),
            xpEarnedBySkill: [:],
            atrophyBySkill: atrophy(from: startTotals, to: restTotals),
            kineticsForged: 0,
            kineticsWallet: state.kineticsWallet
        )

        let priced = try payingFlexibilityByDay(sessions, asOf: state.asOf, minutesEarlierToday: state.flexibilityMinutesEarlierToday)
        let ordered = Self.ordered(priced.filter { $0.plannedAt <= horizon })

        var accumulator = state.accumulator
        var bankedUnits = state.kineticsWallet.balance * Kinetics.unitsPerCoin + state.kineticsWallet.remainderUnits
        var earned: [Skill: Double] = [:]
        var forged: Int64 = 0
        var results: [SessionForecast] = []
        var stones = state.whetstonesLeft

        let comebackID = comebackSessionID(in: sessions, asOf: state.asOf, gapStartedAt: state.comebackGapStartedAt, paidGaps: state.paidComebackGaps)
        let drinkID = try drinkSessionID(in: sessions, asOf: state.asOf, drink: state.waitingDrink, comebackID: comebackID)
        let drinkLine = state.waitingDrink?.itemID == "bonus_xp_potion" ? Assumption.waitingPotion : .waitingShake

        for (place, session) in ordered.enumerated() {
            let comeback = session.id == comebackID ? Comeback.multiplier : 1
            let drink = session.id == drinkID ? state.waitingDrink?.multiplier ?? 1 : 1
            let before = try accumulator.totals(evaluateDecayThrough: session.plannedAt)
            let bestsBefore = accumulator.rollingBests
            var lifting: WorkoutScoring.Result?
            var xp: [Skill: Double] = [:]
            var memory: [Skill: Double] = [:]
            var fromDrink: [Skill: Double] = [:]
            var unboosted: [Skill: Double] = [:]
            var fromStones: [Skill: Double] = [:]
            var receipt: KineticsForgeReceipt?
            for entry in entries(for: session, place: place, comebackMultiplier: comeback, drinkMultiplier: drink) {
                let creditedBefore = credited(accumulator.currentTotals)
                try accumulator.append(entry)
                var entryDrink = 1.0
                if case .workout = entry { (lifting, entryDrink) = (accumulator.lastWorkoutScoringResult, drink) }
                let creditedAfter = credited(accumulator.currentTotals)
                var entryXP = 0.0
                for skill in Skill.allCases {
                    let gained = (creditedAfter.earned[skill] ?? 0) - (creditedBefore.earned[skill] ?? 0)
                    let bonus = (creditedAfter.memory[skill] ?? 0) - (creditedBefore.memory[skill] ?? 0)
                    if gained + bonus > 0 { xp[skill, default: 0] += gained + bonus }
                    if bonus > 0 { memory[skill, default: 0] += bonus }
                    if skill.isLifting, entryDrink > 1 { fromDrink[skill] = (gained + bonus) * (1 - 1 / entryDrink) }
                    entryXP += gained + bonus
                    let boosts = session.trainingMultiplier * comeback * (skill.isLifting ? entryDrink : 1)
                    unboosted[skill, default: 0] += Whetstone.bonus(earnedXP: gained, boosts: boosts, left: .infinity)
                    let paid = Whetstone.bonus(earnedXP: gained, boosts: boosts, left: stones[skill] ?? 0)
                    if paid > 0 {
                        stones[skill, default: 0] -= paid
                        fromStones[skill, default: 0] += paid
                    }
                }
                // Production forges once per award (a workout, or each
                // activity in it), from the same credited figure.
                let forge = try Kinetics.forge(xp: max(0, entryXP), bankedUnits: bankedUnits)
                bankedUnits += forge.eligibleUnits
                forged += forge.forged
                receipt = KineticsForgeReceipt(
                    eligibleUnits: (receipt?.eligibleUnits ?? 0) + forge.eligibleUnits,
                    forged: (receipt?.forged ?? 0) + forge.forged,
                    remainderBefore: receipt?.remainderBefore ?? forge.remainderBefore,
                    remainderAfter: forge.remainderAfter, balanceAfter: forge.balanceAfter
                )
            }
            // Repeats of a return are not returns, and have no drink, so they count at the normal rate.
            let rates = Dictionary(uniqueKeysWithValues: xp.map { skill, amount in
                (skill, (amount - (fromDrink[skill] ?? 0)) / comeback)
            })
            if !fromStones.isEmpty {
                try accumulator.append(whetstoneGrant(fromStones, for: session, place: place))
                xp.merge(fromStones, uniquingKeysWith: +)
            }
            let after = try accumulator.totals(evaluateDecayThrough: session.plannedAt)
            for (skill, amount) in xp { earned[skill, default: 0] += amount }
            let wallet = receipt?.walletAfter ?? KineticsWallet(
                balance: bankedUnits / Kinetics.unitsPerCoin, remainderUnits: bankedUnits % Kinetics.unitsPerCoin)

            let beforeStanding = Standing(totals: before)
            let afterStanding = Standing(totals: after)
            results.append(SessionForecast(
                id: session.id, title: session.title, plannedAt: session.plannedAt,
                before: beforeStanding, after: afterStanding,
                xpBySkill: xp, muscleMemoryBySkill: memory, whetstoneBySkill: fromStones,
                exercises: exerciseForecasts(lifting, session: session, comebackMultiplier: comeback, drinkMultiplier: drink),
                activities: session.activities,
                kineticsForged: receipt?.forged ?? 0, kineticsWalletAfter: wallet,
                coverage: session.coverage,
                assumptions: session.assumptions + (comeback > 1 ? [.comebackBonus] : []) + (drink > 1 ? [drinkLine] : [])
                    + (fromStones.isEmpty ? [] : [.whetstone]),
                comebackMultiplier: comeback, drinkMultiplier: drink,
                nextLevels: nextLevels(after: afterStanding, xp: rates, doubled: unboosted, stones: stones),
                totalsBefore: before, rollingBestsBefore: bestsBefore
            ))
        }

        let planTotals = try accumulator.totals(evaluateDecayThrough: horizon)
        let plan = Scenario(
            end: Standing(totals: planTotals),
            xpEarnedBySkill: earned,
            atrophyBySkill: atrophy(from: startTotals, to: planTotals),
            kineticsForged: forged,
            kineticsWallet: KineticsWallet(balance: bankedUnits / Kinetics.unitsPerCoin,
                                           remainderUnits: bankedUnits % Kinetics.unitsPerCoin)
        )
        return Forecast(asOf: state.asOf, horizon: horizon, start: start, rest: rest, plan: plan, sessions: results)
    }

    /// The day the plan, repeated cycle after cycle, first reaches `power`.
    ///
    /// "If the plan holds": `cycle` repeats every `cycleDays` local days of
    /// `calendar` (7 for a week), keeping each session's local time across
    /// clock changes, for at most `maximumCycles` cycles. Nil when the
    /// target is not reached inside that bound, or the cycle is empty.
    public static func dateReaching(
        power target: Int,
        state: State,
        cycle: [PlannedSession],
        cycleDays: Int,
        calendar: Calendar,
        maximumCycles: Int
    ) throws -> Date? {
        guard !cycle.isEmpty, cycleDays > 0, maximumCycles > 0 else { return nil }
        try validate(cycle, asOf: state.asOf)
        let startPower = Standing(totals: try state.accumulator.totals(evaluateDecayThrough: state.asOf)).power
        if startPower >= target { return state.asOf }
        var accumulator = state.accumulator
        let repeats = ordered(try payingFlexibilityByDay((0..<maximumCycles).flatMap { index in
            cycle.compactMap { session -> PlannedSession? in
                guard let date = calendar.date(byAdding: .day, value: index * cycleDays, to: session.plannedAt),
                      date >= state.asOf else { return nil }
                return session.moved(to: date, id: "\(session.id)#\(index)")
            }
        }, asOf: state.asOf, minutesEarlierToday: state.flexibilityMinutesEarlierToday))
        let comebackID = comebackSessionID(in: repeats, asOf: state.asOf, gapStartedAt: state.comebackGapStartedAt, paidGaps: state.paidComebackGaps)
        let drinkID = try drinkSessionID(in: repeats, asOf: state.asOf, drink: state.waitingDrink, comebackID: comebackID)
        var stones = state.whetstonesLeft
        for (place, session) in repeats.enumerated() {
            let comeback = session.id == comebackID ? Comeback.multiplier : 1
            let drink = session.id == drinkID ? state.waitingDrink?.multiplier ?? 1 : 1
            var fromStones: [Skill: Double] = [:]
            for entry in entries(for: session, place: place, comebackMultiplier: comeback, drinkMultiplier: drink) {
                let before = accumulator.currentTotals
                try accumulator.append(entry)
                var entryDrink = 1.0
                if case .workout = entry { entryDrink = drink }
                for (skill, left) in stones where left > 0 {
                    let gained = (accumulator.currentTotals[skill]?.earned ?? 0) - (before[skill]?.earned ?? 0)
                    let boosts = session.trainingMultiplier * comeback * (skill.isLifting ? entryDrink : 1)
                    let paid = Whetstone.bonus(earnedXP: gained, boosts: boosts, left: left)
                    guard paid > 0 else { continue }
                    stones[skill] = left - paid
                    fromStones[skill, default: 0] += paid
                }
            }
            if !fromStones.isEmpty { try accumulator.append(whetstoneGrant(fromStones, for: session, place: place)) }
            let totals = try accumulator.totals(evaluateDecayThrough: session.plannedAt)
            if Standing(totals: totals).power >= target { return session.plannedAt }
        }
        return nil
    }

    /// The next round Power milestone above `power`: the next multiple of 5.
    public static func nextPowerMilestone(above power: Int) -> Int {
        (power / 5 + 1) * 5
    }

    /// The pause intervals a forecast through `horizon` uses: the raw
    /// pauses made effective as at `horizon`, so a pause that is on now
    /// stays on in both scenarios (label it `.pauseStaysOn`), still within
    /// the yearly allowance. Pass the result to `fold`.
    public static func decayPauses(
        raw: [SkillDecay.PauseInterval], rules: SkillDecay.PauseRules, through horizon: Date
    ) -> [SkillDecay.PauseInterval] {
        SkillDecay.effectiveIntervals(raw, rules: rules, now: horizon)
    }

    /// Folds a raw stream into the forecast's starting state, and reads the
    /// standing at each checkpoint on the way (the start of the week for
    /// "so far", the start of a month). Checkpoints after `asOf` read as at
    /// `asOf`'s fold; pass only past instants.
    ///
    /// A real session whose Energy is still pending would fold as nothing,
    /// so the forecast would price the plan against totals that are too
    /// low. `pendingEnergyMultiplier` counts such sessions at an assumed
    /// tier instead and marks the state (`.pendingEnergyAtTodaysTier`); nil
    /// keeps the projection's own pending rule.
    /// What one real entry credited, read from the fold (progression and
    /// muscle memory after Energy), for days already done.
    public struct Credit: Sendable, Equatable {
        public let entryID: String
        public let occurredAt: Date
        public let xpBySkill: [Skill: Double]
    }

    public static func fold(
        stream: [ProjectionEntry],
        versions: [Int: ScoringVersion],
        decayPauses: [SkillDecay.PauseInterval] = [],
        decaySpeeds: [SkillDecay.SpeedChange] = [],
        asOf: Date,
        kineticsWallet: KineticsWallet,
        pendingEnergyMultiplier: Double? = nil,
        checkpoints: [Date] = []
    ) throws -> (state: State, standings: [Date: Standing]) {
        let result = try foldRecordingCredits(
            stream: stream, versions: versions, decayPauses: decayPauses, decaySpeeds: decaySpeeds, asOf: asOf,
            kineticsWallet: kineticsWallet, pendingEnergyMultiplier: pendingEnergyMultiplier,
            checkpoints: checkpoints, creditsFrom: nil)
        return (result.state, result.standings)
    }

    /// `fold`, also returning what each workout or derived award at or
    /// after `creditsFrom` credited. What a Whetstone added to one is a credit
    /// of its own, under the stone's award id and on the session's day.
    public static func foldRecordingCredits(
        stream: [ProjectionEntry],
        versions: [Int: ScoringVersion],
        decayPauses: [SkillDecay.PauseInterval] = [],
        decaySpeeds: [SkillDecay.SpeedChange] = [],
        asOf: Date,
        kineticsWallet: KineticsWallet,
        pendingEnergyMultiplier: Double? = nil,
        checkpoints: [Date] = [],
        creditsFrom: Date?
    ) throws -> (state: State, standings: [Date: Standing], credits: [Credit]) {
        var credits: [Credit] = []
        var accumulator = Projection.Accumulator(versions: versions)
        accumulator.decayPauses = decayPauses
        accumulator.decaySpeeds = decaySpeeds
        var pending = checkpoints.sorted()
        var standings: [Date: Standing] = [:]
        var assumed = false
        let settled = stream.filter { $0.occurredAt <= asOf }.map { entry -> ProjectionEntry in
            guard let multiplier = pendingEnergyMultiplier else { return entry }
            switch entry {
            case .workout(let w) where w.energyMultiplier == nil && !w.deleted:
                assumed = true
                return .workout(WorkoutEntry(
                    id: w.id, occurredAt: w.occurredAt, scoringVersion: w.scoringVersion, exercises: w.exercises,
                    energyMultiplier: multiplier, bodyMassKilograms: w.bodyMassKilograms, deleted: w.deleted,
                    frozen: w.frozen, modifiersByExerciseID: w.modifiersByExerciseID,
                    sourceCoordinatesByExerciseID: w.sourceCoordinatesByExerciseID, trainingMultiplier: w.trainingMultiplier,
                    comebackMultiplier: w.comebackMultiplier, drinkMultiplier: w.drinkMultiplier))
            case .derivedAward(let a) where a.energyMultiplier == nil:
                assumed = true
                return .derivedAward(DerivedAwardEntry(
                    id: a.id, occurredAt: a.occurredAt, scoringVersion: a.scoringVersion,
                    xpBySkill: a.xpBySkill, source: a.source, energyMultiplier: multiplier, trainingMultiplier: a.trainingMultiplier,
                    comebackMultiplier: a.comebackMultiplier, worn: a.worn, activity: a.activity))
            default:
                return entry
            }
        }
        let sessionDates: [String: Date] = creditsFrom == nil ? [:] : settled.reduce(into: [String: Date]()) { dates, entry in
            switch entry {
            case .workout(let workout) where workout.deleted: break
            case .grant: break
            default: dates[entry.id] = entry.occurredAt
            }
        }
        for entry in settled.sorted(by: { $0.precedes($1) }) {
            while let next = pending.first, next < entry.occurredAt {
                standings[next] = Standing(totals: try accumulator.totals(evaluateDecayThrough: next))
                pending.removeFirst()
            }
            let recording: Bool
            switch entry {
            case .grant(let grant):
                recording = false
                if let creditsFrom, let session = Whetstone.parse(awardID: grant.id)?.sessionID,
                   let date = sessionDates[session], date >= creditsFrom {
                    credits.append(Credit(entryID: grant.id, occurredAt: date, xpBySkill: grant.xpBySkill))
                }
            default: recording = creditsFrom.map { entry.occurredAt >= $0 } ?? false
            }
            let before: (earned: [Skill: Double], memory: [Skill: Double]) = recording ? credited(accumulator.currentTotals) : ([:], [:])
            try accumulator.append(entry)
            if recording {
                let after = credited(accumulator.currentTotals)
                var xp: [Skill: Double] = [:]
                for skill in Skill.allCases {
                    let earned: Double = (after.earned[skill] ?? 0) - (before.earned[skill] ?? 0)
                    let memory: Double = (after.memory[skill] ?? 0) - (before.memory[skill] ?? 0)
                    if earned + memory > 0 { xp[skill] = earned + memory }
                }
                if !xp.isEmpty { credits.append(Credit(entryID: entry.id, occurredAt: entry.occurredAt, xpBySkill: xp)) }
            }
        }
        for next in pending {
            standings[next] = Standing(totals: try accumulator.totals(evaluateDecayThrough: min(next, asOf)))
        }
        return (State(accumulator: accumulator, asOf: asOf, kineticsWallet: kineticsWallet,
                      assumedPendingEnergy: assumed), standings, credits)
    }

    // MARK: - Private

    static func validate(_ sessions: [PlannedSession], asOf: Date) throws {
        var seen: Set<String> = []
        for session in sessions {
            guard !session.id.isEmpty,
                  !session.id.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  session.activities.allSatisfy({ !$0.key.isEmpty }) else {
                throw Error.invalidSessionID(session.id)
            }
            guard seen.insert(session.id).inserted else { throw Error.duplicateSessionID(session.id) }
            guard session.plannedAt >= asOf else { throw Error.sessionBeforeState(sessionID: session.id) }
            guard session.energyMultiplier.isFinite, session.energyMultiplier >= 0 else {
                throw Error.invalidEnergyMultiplier(sessionID: session.id)
            }
            guard session.bodyMassKilograms.isFinite, session.bodyMassKilograms > 0 else {
                throw Error.invalidBodyMass(sessionID: session.id)
            }
            var exerciseIDs: Set<String> = []
            for exercise in session.exercises where !exerciseIDs.insert(exercise.id).inserted {
                throw Error.duplicateExerciseID(sessionID: session.id, exerciseID: exercise.id)
            }
            for activity in session.activities {
                guard activity.baseXPBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                    throw Error.invalidActivityXP(sessionID: session.id)
                }
            }
        }
    }

    /// Sessions in the order they are done: by instant, then by their turn. The
    /// id, which means nothing to a player, only settles what those leave open.
    static func ordered(_ sessions: [PlannedSession]) -> [PlannedSession] {
        sessions.sorted {
            ($0.plannedAt, $0.turn ?? .last, $0.id) < ($1.plannedAt, $1.turn ?? .last, $1.id)
        }
    }

    /// A plan has a start and no length. An hour stands in for it, which
    /// also stops one session a week reading as a return when the clocks
    /// go back.
    static let plannedSessionAllowance: TimeInterval = 3_600

    /// One whose time has passed is taken to begin now.
    private static func start(_ session: PlannedSession, asOf: Date) -> Date { max(session.startsAt, asOf) }

    /// The order planned sessions begin in. One whose time has passed comes
    /// before those still ahead, although it waits at the end of the day, and
    /// two of those in the order they were due.
    private static func byStart(_ sessions: [PlannedSession], asOf: Date) -> [PlannedSession] {
        sessions.sorted {
            (start($0, asOf: asOf), $0.turn ?? .last, $0.id) < (start($1, asOf: asOf), $1.turn ?? .last, $1.id)
        }
    }

    /// The sessions with their flexibility paid as its day pays it, by the
    /// scorer's own rule: the first hour in full, half an hour more at half,
    /// then nothing. What was already done today counts first, then what is
    /// planned to begin before it on the same `ActivityDay`. As for a real
    /// workout, two in one session do not count against each other. `sessions`
    /// must hold every planned session, not just some of them.
    static func payingFlexibilityByDay(_ sessions: [PlannedSession], asOf: Date, minutesEarlierToday: Double) throws -> [PlannedSession] {
        var minutes = [ActivityDay.bounds(containing: asOf).start: minutesEarlierToday]
        var paid: [String: PlannedSession] = [:]
        for session in byStart(sessions.filter { $0.activities.contains { $0.flexibilityMinutes > 0 } }, asOf: asOf) {
            let day = ActivityDay.bounds(containing: start(session, asOf: asOf)).start
            let earlier = minutes[day] ?? 0
            minutes[day] = earlier + session.activities.reduce(0) { $0 + $1.flexibilityMinutes }
            guard earlier > 0, let version = ScoringVersion.supported(id: session.scoringVersion) else { continue }
            var later = session
            later.activities = try session.activities.map { try $0.paid(afterFlexibility: earlier, version: version) }
            // Rounding alone is no loss.
            guard later.activityBaseXP < session.activityBaseXP - 1e-6 else { continue }
            later.assumptions.append(.flexibilityEarlierThatDay)
            paid[session.id] = later
        }
        return sessions.map { paid[$0.id] ?? $0 }
    }

    /// The one planned session that uses a shake or potion already drunk: the
    /// first to begin that pays any lifting XP and can use it beside the
    /// comeback bonus, which `comebackID` gets. That is when a real workout
    /// spends it (`spendWaitingDrink`). `sessions` must hold every planned
    /// session, not just some of them.
    static func drinkSessionID(in sessions: [PlannedSession], asOf: Date, drink: WorkoutDrinkPayload?, comebackID: String?) throws -> String? {
        guard let drink, drink.multiplier > 1 else { return nil }
        return try byStart(sessions, asOf: asOf).first { session in
            try drink.isUsed(withComeback: session.id == comebackID ? Comeback.multiplier : 1)
                && LiftingXP.calculate(exercises: session.exercises, at: session.plannedAt)
                    .xpBySkill.contains { $0.key.isLifting && $0.value > 0 }
        }?.id
    }

    /// The one planned session the comeback bonus doubles: the first after a
    /// long enough gap that has not been paid for, and long enough after the
    /// last double (`Comeback.earned`). The gap is measured from the last
    /// recorded session and then from the plan before it. `sessions` must hold
    /// every planned session, not just some of them.
    static func comebackSessionID(in sessions: [PlannedSession], asOf: Date, gapStartedAt: Date?, paidGaps: [Comeback.PaidGap]) -> String? {
        let sessions = byStart(sessions, asOf: asOf)
        guard let gapStartedAt, let first = sessions.first else { return nil }
        if Comeback.earned(start: start(first, asOf: asOf), previousEnd: gapStartedAt, paidGaps: paidGaps) != nil { return first.id }
        return zip(sessions, sessions.dropFirst()).first { previous, session in
            let (began, before) = (start(session, asOf: asOf), start(previous, asOf: asOf))
            return began.timeIntervalSince(before) > Comeback.minimumGap + plannedSessionAllowance
                && Comeback.earned(start: began, previousEnd: before, paidGaps: paidGaps) != nil
        }?.1.id
    }

    /// The projection orders entries of one instant by id, so an id starts with
    /// the session's place among those `ordered`. An activity's joins it with
    /// U+0001, which is below every character an id may hold.
    static func entryID(_ sessionID: String, place: Int = 0, activity key: String? = nil) -> String {
        let digits = String(place)
        let id = "plan:" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits + ":" + sessionID
        return key.map { id + "\u{1}" + $0 } ?? id
    }

    static func entries(for session: PlannedSession, place: Int, comebackMultiplier: Double, drinkMultiplier: Double) -> [ProjectionEntry] {
        var entries: [ProjectionEntry] = []
        if !session.exercises.isEmpty {
            entries.append(.workout(WorkoutEntry(
                id: entryID(session.id, place: place), occurredAt: session.plannedAt,
                scoringVersion: session.scoringVersion, exercises: session.exercises,
                energyMultiplier: session.energyMultiplier, bodyMassKilograms: session.bodyMassKilograms,
                deleted: false, modifiersByExerciseID: session.modifiersByExerciseID, trainingMultiplier: session.trainingMultiplier,
                comebackMultiplier: comebackMultiplier, drinkMultiplier: drinkMultiplier
            )))
        }
        for activity in session.activities where !activity.baseXPBySkill.isEmpty {
            // A Hevy-founded activity takes its workout's Energy tier.
            entries.append(.derivedAward(DerivedAwardEntry(
                id: entryID(session.id, place: place, activity: activity.key), occurredAt: session.plannedAt,
                scoringVersion: session.scoringVersion, xpBySkill: activity.baseXPBySkill,
                source: "plan", energyMultiplier: session.energyMultiplier, trainingMultiplier: session.trainingMultiplier,
                comebackMultiplier: comebackMultiplier, worn: session.worn, activity: activity.activity
            )))
        }
        return entries.sorted { $0.precedes($1) }
    }

    /// What the stones paid one session, as the granted XP it is. Its id sorts
    /// after the session's own entries and before any other session's.
    private static func whetstoneGrant(_ paid: [Skill: Double], for session: PlannedSession, place: Int) -> ProjectionEntry {
        .grant(GrantedXPEntry(id: "\(entryID(session.id, place: place))\u{2}\(Whetstone.itemID.rawValue)", occurredAt: session.plannedAt, xpBySkill: paid))
    }

    private static func credited(_ totals: [Skill: SkillTotals]) -> (earned: [Skill: Double], memory: [Skill: Double]) {
        var earned: [Skill: Double] = [:]
        var memory: [Skill: Double] = [:]
        for (skill, row) in totals {
            earned[skill] = row.earned
            memory[skill] = row.muscleMemory
        }
        return (earned, memory)
    }

    private static func atrophy(from start: [Skill: SkillTotals], to end: [Skill: SkillTotals]) -> [Skill: Double] {
        var result: [Skill: Double] = [:]
        for skill in Skill.allCases {
            let lost = (end[skill]?.decayed ?? 0) - (start[skill]?.decayed ?? 0)
            if lost > 0 { result[skill] = lost }
        }
        return result
    }

    private static func exerciseForecasts(_ result: WorkoutScoring.Result?, session: PlannedSession,
                                          comebackMultiplier: Double, drinkMultiplier: Double) -> [ExerciseForecast] {
        guard let result else { return [] }
        let rows = Dictionary(grouping: result.progressionBeforeEnergy.setResults, by: \.exerciseID)
        return session.exercises.map { exercise in
            let sets = (rows[exercise.id] ?? []).map { row in
                LiftingXP.SetResult(
                    exerciseID: row.exerciseID, setIndex: row.setIndex,
                    xpBySkill: Dictionary(uniqueKeysWithValues: row.xpBySkill.map { skill, xp in
                        (skill, xp * session.trainingMultiplier * comebackMultiplier * (skill.isLifting ? drinkMultiplier : 1)
                            * session.energyMultiplier)
                    }),
                    isScored: row.isScored, message: row.message
                )
            }
            var xp: [Skill: Double] = [:]
            for row in sets { for (skill, amount) in row.xpBySkill { xp[skill, default: 0] += amount } }
            return ExerciseForecast(exerciseID: exercise.id, title: session.exerciseTitles[exercise.id] ?? exercise.id,
                                    xpBySkill: xp, sets: sets)
        }
    }

    /// How many more of one session the XP left takes, at what that session pays.
    /// Nil when it pays nothing, or so little that nobody could count them.
    static func repeats(remaining: Double, rate: Double) -> Int? {
        guard rate > 0, remaining / rate < 1_000_000 else { return nil }
        return max(1, Int((remaining / rate).rounded(.up)))
    }

    /// What `entry` would credit, muscle memory included, if it were done again
    /// at `date`: scored as a planned session is, at normal Energy, and with no
    /// bonus weekend, comeback or drink.
    static func creditedAgain(_ entry: ProjectionEntry, after accumulator: Projection.Accumulator, at date: Date) throws -> [Skill: Double] {
        let again: ProjectionEntry
        switch entry {
        case .workout(let done):
            again = .workout(WorkoutEntry(
                id: entryID(done.id), occurredAt: date, scoringVersion: done.scoringVersion, exercises: done.exercises,
                energyMultiplier: 1, bodyMassKilograms: done.bodyMassKilograms, deleted: false, frozen: done.frozen,
                modifiersByExerciseID: done.modifiersByExerciseID))
        case .derivedAward(let done):
            again = .derivedAward(DerivedAwardEntry(
                id: entryID(done.id), occurredAt: date, scoringVersion: done.scoringVersion, xpBySkill: done.xpBySkill, source: done.source))
        case .grant: return [:]
        }
        var next = accumulator
        let before = credited(next.currentTotals)
        try next.append(again)
        let after = credited(next.currentTotals)
        return Dictionary(uniqueKeysWithValues: Skill.allCases.map { skill in
            let earned: Double = (after.earned[skill] ?? 0) - (before.earned[skill] ?? 0)
            let memory: Double = (after.memory[skill] ?? 0) - (before.memory[skill] ?? 0)
            return (skill, earned + memory)
        })
    }

    /// `xp` is what a repeat earns, and `doubled` what of it a stone pays again
    /// while `stones` has any left.
    private static func nextLevels(after: Standing, xp: [Skill: Double], doubled: [Skill: Double],
                                   stones: [Skill: Double]) -> [Skill: NextLevel] {
        var result: [Skill: NextLevel] = [:]
        for skill in Skill.allCases {
            guard let remaining = after.xpToNextLevel(skill) else { continue }
            let rate = xp[skill] ?? 0
            // A stone adds the least of what it has left and what the repeats
            // earn, so there must be enough of them for either.
            let sharpened = Self.repeats(remaining: remaining, rate: rate + (doubled[skill] ?? 0))
            let spent = Self.repeats(remaining: remaining - (stones[skill] ?? 0), rate: rate)
            result[skill] = NextLevel(
                level: (after.levelsBySkill[skill] ?? 1) + 1,
                xpRemaining: remaining,
                repeats: spent.flatMap { spent in sharpened.map { max(spent, $0) } }
            )
        }
        return result
    }
}
