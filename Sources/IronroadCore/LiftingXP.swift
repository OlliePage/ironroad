import Foundation

/// Pure lifting XP maths shared by the server and app.
///
/// This type deliberately knows nothing about Hevy. API models are adapted into
/// these inputs at the server boundary, which keeps the load-bearing formula in
/// the dependency-free shared module and makes unrecognised API values an
/// explicit ingest decision rather than a silent default.
public enum LiftingXP {

    /// Every calibrated or guessed number used by the lifting XP path.
    public struct Constants: Sendable, Equatable {
        public var epleyRepetitionDivisor: Double
        public var workingSetScale: Double
        public var intensityExponent: Double
        public var warmupIntensity: Double
        public var maximumWarmupSetsPerExercise: Int
        public var failureMultiplier: Double
        public var rollingBestGraceDays: Double
        public var rollingBestMonthlyRetention: Double
        public var rollingBestMonthDays: Double
        public var rollingBestFloorFraction: Double
        public var secondsPerDay: Double
        /// Seconds of a timed hold that count as one repetition, so a set on
        /// a Hevy `duration` template scores as a bodyweight set. Nil means
        /// holds are not scored; `ScoringVersion.v1` and `.v2` keep nil so
        /// their stamped workouts replay unchanged, `.v3` sets 3
        /// (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
        public var holdSecondsPerRepetition: Double?
        /// When true, a working set in an exercise with history is scored
        /// against the rolling best from before the session, with intensity
        /// capped at 1, so more reps or weight on any set never lowers the
        /// session's XP; a new best counts from the next session. An exercise
        /// with no history still uses the session's own best. False before
        /// `ScoringVersion.v7`, whose stamped workouts replay unchanged
        /// (roadmap node `pr-presession-best`, agreed with Ollie 4 Oct 2026).
        public var scoresAgainstPreSessionBest: Bool
        /// When true, an exercise the player made in Hevy can score, through
        /// the same per-exercise attribution as a built-in one: every set once
        /// the authored table has a row for it, and until then only as loaded
        /// work (`HevyExerciseTemplate.scoring`). A template that does not say
        /// whether it is custom is never scored. False before
        /// `ScoringVersion.v8`, whose stamped workouts replay unchanged
        /// (roadmap node `in-custom-templates`).
        public var scoresCustomTemplates: Bool
        /// When true, one set counts as only so many repetitions, so a single
        /// set far beyond the best no longer pays tens of thousands
        /// (`LiftingXP.countedRepetitions`). False before `ScoringVersion.v8`,
        /// whose stamped workouts replay unchanged (roadmap node
        /// `pr-hold-jump`).
        public var capsCountedRepetitions: Bool

        public init(
            epleyRepetitionDivisor: Double = 30,
            workingSetScale: Double = 100,
            intensityExponent: Double = 2.5,
            warmupIntensity: Double = 0.5,
            maximumWarmupSetsPerExercise: Int = 3,
            failureMultiplier: Double = 1.15,
            rollingBestGraceDays: Double = 21,
            rollingBestMonthlyRetention: Double = 0.96,
            rollingBestMonthDays: Double = 30,
            rollingBestFloorFraction: Double = 0.85,
            secondsPerDay: Double = 86_400,
            holdSecondsPerRepetition: Double? = nil,
            scoresAgainstPreSessionBest: Bool = false,
            scoresCustomTemplates: Bool = false,
            capsCountedRepetitions: Bool = false
        ) {
            self.epleyRepetitionDivisor = epleyRepetitionDivisor
            self.workingSetScale = workingSetScale
            self.intensityExponent = intensityExponent
            self.warmupIntensity = warmupIntensity
            self.maximumWarmupSetsPerExercise = maximumWarmupSetsPerExercise
            self.failureMultiplier = failureMultiplier
            self.rollingBestGraceDays = rollingBestGraceDays
            self.rollingBestMonthlyRetention = rollingBestMonthlyRetention
            self.rollingBestMonthDays = rollingBestMonthDays
            self.rollingBestFloorFraction = rollingBestFloorFraction
            self.secondsPerDay = secondsPerDay
            self.holdSecondsPerRepetition = holdSecondsPerRepetition
            self.scoresAgainstPreSessionBest = scoresAgainstPreSessionBest
            self.scoresCustomTemplates = scoresCustomTemplates
            self.capsCountedRepetitions = capsCountedRepetitions
        }

        public static let `default` = Constants()
    }

    /// The four set types whose scoring behaviour the spec defines, plus a
    /// case for anything Hevy introduces later.
    ///
    /// `unrecognised` carries the raw label and scores nothing. It is a
    /// distinct case rather than a default onto `normal` precisely so it
    /// cannot be scored by accident: XP is append-only, so crediting an
    /// unknown type as a working set would be permanent if the guess was
    /// wrong.
    public enum SetKind: Sendable, Equatable {
        case normal
        case warmup
        case dropSet
        case failure
        case unrecognised(String)
    }

    /// A set that arrived with a label this build does not know how to score.
    ///
    /// Recorded rather than dropped, so the set still appears in the workout —
    /// marked, not missing — and the raw label is visible rather than buried
    /// in a log.
    public struct UnrecognisedSet: Sendable, Equatable {
        public let exerciseID: String
        /// Position within the exercise, so the UI can mark the right row.
        public let setIndex: Int
        public let rawType: String

        public init(exerciseID: String, setIndex: Int, rawType: String) {
            self.exerciseID = exerciseID
            self.setIndex = setIndex
            self.rawType = rawType
        }

        /// UK English, and deliberately not an accusation: nothing is wrong
        /// with the training, only with what this build knows.
        public var message: String {
            IngestCopy.unrecognisedSetTypeMessage(raw: rawType)
        }
    }

    public struct Set: Sendable, Equatable {
        public let weightKilograms: Double
        public let repetitions: Double
        public let kind: SetKind

        public init(weightKilograms: Double, repetitions: Double, kind: SetKind) {
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.kind = kind
        }
    }

    public struct Attribution: Sendable, Equatable {
        public let skill: Skill
        public let share: Double

        public init(skill: Skill, share: Double) {
            self.skill = skill
            self.share = share
        }
    }

    /// The state needed to evaluate an exercise's rolling e1RM without I/O.
    ///
    /// `peak` is the highest estimate ever observed and anchors the 15% floor.
    /// `referenceValue` is the live best when data was last observed. Keeping
    /// both prevents a post-decay sub-peak session from restoring the old peak;
    /// it holds the live value for another grace period instead.
    public struct RollingBest: Sendable, Equatable {
        public let peak: Double
        public let referenceValue: Double
        public let lastObservation: Date

        public init(peak: Double, referenceValue: Double, lastObservation: Date) {
            self.peak = peak
            self.referenceValue = referenceValue
            self.lastObservation = lastObservation
        }

        public func value(
            at date: Date,
            constants: Constants = .default
        ) throws -> Double {
            try LiftingXP.validate(constants)
            guard peak.isFinite, peak > 0,
                  referenceValue.isFinite, referenceValue > 0
            else {
                throw Error.invalidWeight
            }
            let elapsedSeconds = date.timeIntervalSince(lastObservation)
            guard elapsedSeconds >= 0 else { throw Error.outOfOrderObservation }

            let elapsedDays = elapsedSeconds / constants.secondsPerDay
            let daysDecaying = max(0, elapsedDays - constants.rollingBestGraceDays)
            let monthsDecaying = daysDecaying / constants.rollingBestMonthDays
            let decayed = referenceValue * pow(
                constants.rollingBestMonthlyRetention,
                monthsDecaying
            )
            return max(peak * constants.rollingBestFloorFraction, decayed)
        }

        fileprivate func observing(
            candidate: Double,
            at date: Date,
            constants: Constants
        ) throws -> RollingBest {
            let liveValue = try value(at: date, constants: constants)
            return RollingBest(
                peak: max(peak, candidate),
                referenceValue: max(liveValue, candidate),
                lastObservation: date
            )
        }
    }

    public struct Exercise: Sendable, Equatable {
        public let id: String
        public let sets: [Set]
        public let attribution: [Attribution]
        public let rollingBest: RollingBest?

        public init(
            id: String,
            sets: [Set],
            attribution: [Attribution],
            rollingBest: RollingBest? = nil
        ) {
            self.id = id
            self.sets = sets
            self.attribution = attribution
            self.rollingBest = rollingBest
        }
    }

    public struct Result: Sendable, Equatable {
        /// Fractional XP is retained exactly as the formula produces it.
        /// Integer ledger rounding is a separate append-boundary decision.
        public let xpBySkill: [Skill: Double]
        public let rollingBestsByExerciseID: [String: RollingBest]

        /// Sets that could not be scored because their type is unknown to this
        /// build. Empty on every normal session. Non-empty means Hevy has
        /// shipped a new set type and this needs a code change.
        public let unrecognisedSets: [UnrecognisedSet]

        /// The exact set-level result produced in the same pass as
        /// `xpBySkill`. Consumers can persist a drill-down without copying the
        /// formula or trying to reconstruct an old award from provider data.
        public let setResults: [SetResult]

        public init(
            xpBySkill: [Skill: Double],
            rollingBestsByExerciseID: [String: RollingBest],
            unrecognisedSets: [UnrecognisedSet] = [],
            setResults: [SetResult] = []
        ) {
            self.xpBySkill = xpBySkill
            self.rollingBestsByExerciseID = rollingBestsByExerciseID
            self.unrecognisedSets = unrecognisedSets
            self.setResults = setResults
        }
    }

    public struct SetResult: Sendable, Equatable {
        public let exerciseID: String
        /// Position in the adapted exercise. `WorkoutAdapter` retains a trace
        /// from this value back to the original exercise occurrence and row.
        public let setIndex: Int
        public let xpBySkill: [Skill: Double]
        public let isScored: Bool
        public let message: String?

        public init(
            exerciseID: String,
            setIndex: Int,
            xpBySkill: [Skill: Double],
            isScored: Bool,
            message: String?
        ) {
            self.exerciseID = exerciseID
            self.setIndex = setIndex
            self.xpBySkill = xpBySkill
            self.isScored = isScored
            self.message = message
        }
    }

    public enum Error: Swift.Error, Sendable, Equatable {
        case duplicateExerciseID(String)
        case invalidWeight
        case invalidRepetitions
        case invalidAttributionShare
        case invalidConstants
        case outOfOrderObservation
    }

    public static func estimatedOneRepMax(
        weightKilograms: Double,
        repetitions: Double,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard weightKilograms.isFinite, weightKilograms > 0 else {
            throw Error.invalidWeight
        }
        guard repetitions.isFinite, repetitions > 0 else {
            throw Error.invalidRepetitions
        }
        return weightKilograms * (1 + repetitions / constants.epleyRepetitionDivisor)
    }

    /// The repetition count a timed hold scores as: its seconds divided by
    /// the version's tempo. Nil for a missing, non-finite or non-positive
    /// duration, or a tempo that is not finite and positive. `WorkoutAdapter`
    /// (ingest) and `SQLiteProjectionStore` (replay) both call this, so the
    /// two cannot disagree about a hold.
    public static func holdRepetitions(
        durationSeconds: Double?,
        secondsPerRepetition: Double
    ) -> Double? {
        guard secondsPerRepetition.isFinite, secondsPerRepetition > 0,
              let seconds = durationSeconds, seconds.isFinite, seconds > 0
        else { return nil }
        return seconds / secondsPerRepetition
    }

    /// How many repetitions a set counts as, for its XP here and for the
    /// strength term in `WorkoutScoring.calculate`. All of them, unless
    /// `Constants.capsCountedRepetitions` (v8 onwards), when:
    ///
    /// - A warm-up counts as at most 30 (`epleyRepetitionDivisor`, a 90-second
    ///   hold), whatever the exercise's history.
    /// - A working set counts as at most 30, or as many as the best ever
    ///   already predicted at that load, whichever is more. Repetitions past
    ///   that pay the same, not less.
    /// - A working set in an exercise with no history counts in full. It is its
    ///   own best, so more repetitions already lower its intensity.
    ///
    /// The best ever is `RollingBest.peak`, not the value that fades with time
    /// away, so a break never lowers the cap. Call it with a set `calculate`
    /// accepts: it validates nothing itself.
    ///
    /// The rolling best still records the set as it was done, by Ollie's rule
    /// that a new best is the yardstick from the next session (4 October 2026).
    /// So the repetitions past the cap pay nothing that day and lower what the
    /// next sessions pay. To end that, `calculate` would take its `sessionBest`
    /// from the counted repetitions: free to change until a workout is stamped 8.
    public static func countedRepetitions(of set: Set, rollingBest: RollingBest?, constants: Constants) -> Double {
        guard constants.capsCountedRepetitions else { return set.repetitions }
        let atLeast = constants.epleyRepetitionDivisor
        switch set.kind {
        case .warmup:
            return min(set.repetitions, atLeast)
        case .normal, .dropSet, .failure:
            guard let peak = rollingBest?.peak else { return set.repetitions }
            let predicted = constants.epleyRepetitionDivisor * (peak / set.weightKilograms - 1)
            return min(set.repetitions, max(atLeast, predicted))
        case .unrecognised:
            return set.repetitions
        }
    }

    /// Calculate one session. No state is read or written outside the values
    /// passed in and returned.
    ///
    /// Before `ScoringVersion.v7`, all working sets in an exercise use the
    /// best e1RM available by the end of that exercise. This makes the result
    /// independent of whether ascending or descending sets happened first and
    /// prevents early sets in a new exercise from being scored against an
    /// artificially low denominator, but a set that raises the best lowers
    /// every other set's intensity, so one more rep can cost XP.
    ///
    /// With `Constants.scoresAgainstPreSessionBest` (v7 onwards), an exercise
    /// with history scores every working set against the rolling best as it
    /// stood before this session, intensity capped at 1. The result is still
    /// order-independent and never falls when a set gains reps or weight. A
    /// new best is still recorded in `rollingBestsByExerciseID`, so it becomes
    /// the yardstick from the next session. An exercise with no history keeps
    /// the session's own best as its denominator.
    ///
    /// With `Constants.capsCountedRepetitions` (v8 onwards), a set far beyond
    /// the best is paid for `countedRepetitions` instead of all it has.
    ///
    /// Pure: a planned session (the XP forecast) can be scored with exactly
    /// the rule a logged one is, and nothing is persisted.
    public static func calculate(
        exercises: [Exercise],
        at date: Date,
        constants: Constants = .default
    ) throws -> Result {
        try validate(constants)

        var seenExerciseIDs: Swift.Set<String> = []
        var xpBySkill: [Skill: Double] = [:]
        var updatedBests: [String: RollingBest] = [:]
        var unrecognisedSets: [UnrecognisedSet] = []
        var setResults: [SetResult] = []

        for exercise in exercises {
            guard seenExerciseIDs.insert(exercise.id).inserted else {
                throw Error.duplicateExerciseID(exercise.id)
            }
            for attribution in exercise.attribution {
                guard attribution.share.isFinite, attribution.share >= 0 else {
                    throw Error.invalidAttributionShare
                }
            }

            // Unrecognised sets are kept out of the rolling best as well as
            // out of scoring. An unknown type could be an assisted or
            // partial-range variant, and letting one set the denominator would
            // quietly depress the intensity fraction of every other set in the
            // session — a much wider error than simply not scoring it.
            let workingSets = exercise.sets.filter {
                switch $0.kind {
                case .warmup, .unrecognised: false
                case .normal, .dropSet, .failure: true
                }
            }
            let sessionBest = try workingSets
                .map {
                    try estimatedOneRepMax(
                        weightKilograms: $0.weightKilograms,
                        repetitions: $0.repetitions,
                        constants: constants
                    )
                }
                .max()

            let previousBest = try exercise.rollingBest?.value(at: date, constants: constants)
            let scoresAgainstPreviousBest = constants.scoresAgainstPreSessionBest && previousBest != nil
            let denominator = scoresAgainstPreviousBest
                ? previousBest
                : [previousBest, sessionBest].compactMap { $0 }.max()

            if let sessionBest {
                if let rollingBest = exercise.rollingBest {
                    updatedBests[exercise.id] = try rollingBest.observing(
                        candidate: sessionBest,
                        at: date,
                        constants: constants
                    )
                } else {
                    updatedBests[exercise.id] = RollingBest(
                        peak: sessionBest,
                        referenceValue: sessionBest,
                        lastObservation: date
                    )
                }
            } else if let rollingBest = exercise.rollingBest {
                updatedBests[exercise.id] = rollingBest
            }

            var scoredWarmups = 0
            for (index, set) in exercise.sets.enumerated() {
                if case .unrecognised(let rawType) = set.kind {
                    // Recorded and skipped, not rejected. Throwing here would
                    // lose an otherwise good session over one unfamiliar
                    // label, and scoring it would write permanent XP on a
                    // guess. Neither is acceptable, so the set survives as a
                    // marked, unscored row carrying its raw label.
                    let unrecognised = UnrecognisedSet(
                        exerciseID: exercise.id,
                        setIndex: index,
                        rawType: rawType
                    )
                    unrecognisedSets.append(unrecognised)
                    setResults.append(SetResult(
                        exerciseID: exercise.id,
                        setIndex: index,
                        xpBySkill: [:],
                        isScored: false,
                        message: unrecognised.message
                    ))
                    continue
                }

                guard set.repetitions.isFinite, set.repetitions > 0 else {
                    throw Error.invalidRepetitions
                }

                let intensity: Double
                if set.kind == .warmup {
                    guard set.weightKilograms.isFinite, set.weightKilograms >= 0 else {
                        throw Error.invalidWeight
                    }
                    guard scoredWarmups < constants.maximumWarmupSetsPerExercise else {
                        setResults.append(SetResult(
                            exerciseID: exercise.id,
                            setIndex: index,
                            xpBySkill: [:],
                            isScored: false,
                            message: IngestCopy.warmupSetsCappedMessage(
                                maximum: constants.maximumWarmupSetsPerExercise
                            )
                        ))
                        continue
                    }
                    scoredWarmups += 1
                    intensity = constants.warmupIntensity
                } else {
                    guard let denominator, denominator > 0 else {
                        throw Error.invalidWeight
                    }
                    intensity = scoresAgainstPreviousBest
                        ? min(1, set.weightKilograms / denominator)
                        : set.weightKilograms / denominator
                }

                var setXP = countedRepetitions(of: set, rollingBest: exercise.rollingBest, constants: constants)
                    * constants.workingSetScale
                    * pow(intensity, constants.intensityExponent)
                if set.kind == .failure {
                    setXP *= constants.failureMultiplier
                }

                var setXPBySkill: [Skill: Double] = [:]
                for attribution in exercise.attribution {
                    let attributedXP = setXP * attribution.share
                    setXPBySkill[attribution.skill, default: 0] += attributedXP
                    xpBySkill[attribution.skill, default: 0] += attributedXP
                }
                setResults.append(SetResult(
                    exerciseID: exercise.id,
                    setIndex: index,
                    xpBySkill: setXPBySkill,
                    isScored: true,
                    message: nil
                ))
            }
        }

        return Result(
            xpBySkill: xpBySkill,
            rollingBestsByExerciseID: updatedBests,
            unrecognisedSets: unrecognisedSets,
            setResults: setResults
        )
    }

    private static func validate(_ constants: Constants) throws {
        let finitePositive = [
            constants.epleyRepetitionDivisor,
            constants.workingSetScale,
            constants.intensityExponent,
            constants.rollingBestGraceDays,
            constants.rollingBestMonthlyRetention,
            constants.rollingBestMonthDays,
            constants.rollingBestFloorFraction,
            constants.secondsPerDay
        ].allSatisfy { $0.isFinite && $0 > 0 }

        guard finitePositive,
              constants.warmupIntensity.isFinite,
              constants.warmupIntensity >= 0,
              constants.failureMultiplier.isFinite,
              constants.failureMultiplier > 0,
              constants.maximumWarmupSetsPerExercise >= 0,
              constants.rollingBestMonthlyRetention <= 1,
              constants.rollingBestFloorFraction <= 1,
              constants.holdSecondsPerRepetition.map({ $0.isFinite && $0 > 0 }) ?? true
        else {
            throw Error.invalidConstants
        }
    }
}
