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
            secondsPerDay: Double = 86_400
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
        }

        public static let `default` = Constants()
    }

    /// Only the four set types whose scoring behaviour the spec defines.
    /// There is intentionally no `unknown` case to accidentally score as normal.
    public enum SetKind: Sendable, Equatable {
        case normal
        case warmup
        case dropSet
        case failure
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

        public init(
            xpBySkill: [Skill: Double],
            rollingBestsByExerciseID: [String: RollingBest]
        ) {
            self.xpBySkill = xpBySkill
            self.rollingBestsByExerciseID = rollingBestsByExerciseID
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

    /// Calculate one session. No state is read or written outside the values
    /// passed in and returned.
    ///
    /// All working sets in an exercise use the best e1RM available by the end
    /// of that exercise. This makes the result independent of whether ascending
    /// or descending sets happened first and prevents early sets in a new
    /// exercise from being scored against an artificially low denominator.
    public static func calculate(
        exercises: [Exercise],
        at date: Date,
        constants: Constants = .default
    ) throws -> Result {
        try validate(constants)

        var seenExerciseIDs: Swift.Set<String> = []
        var xpBySkill: [Skill: Double] = [:]
        var updatedBests: [String: RollingBest] = [:]

        for exercise in exercises {
            guard seenExerciseIDs.insert(exercise.id).inserted else {
                throw Error.duplicateExerciseID(exercise.id)
            }
            for attribution in exercise.attribution {
                guard attribution.share.isFinite, attribution.share >= 0 else {
                    throw Error.invalidAttributionShare
                }
            }

            let workingSets = exercise.sets.filter { $0.kind != .warmup }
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
            let denominator = [previousBest, sessionBest].compactMap { $0 }.max()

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
            for set in exercise.sets {
                guard set.repetitions.isFinite, set.repetitions > 0 else {
                    throw Error.invalidRepetitions
                }

                let intensity: Double
                if set.kind == .warmup {
                    guard set.weightKilograms.isFinite, set.weightKilograms >= 0 else {
                        throw Error.invalidWeight
                    }
                    guard scoredWarmups < constants.maximumWarmupSetsPerExercise else {
                        continue
                    }
                    scoredWarmups += 1
                    intensity = constants.warmupIntensity
                } else {
                    guard let denominator, denominator > 0 else {
                        throw Error.invalidWeight
                    }
                    intensity = set.weightKilograms / denominator
                }

                var setXP = set.repetitions
                    * constants.workingSetScale
                    * pow(intensity, constants.intensityExponent)
                if set.kind == .failure {
                    setXP *= constants.failureMultiplier
                }

                for attribution in exercise.attribution {
                    xpBySkill[attribution.skill, default: 0] += setXP * attribution.share
                }
            }
        }

        return Result(xpBySkill: xpBySkill, rollingBestsByExerciseID: updatedBests)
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
              constants.rollingBestFloorFraction <= 1
        else {
            throw Error.invalidConstants
        }
    }
}
