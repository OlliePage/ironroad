import IronroadCore

/// Explicit numeric provenance for the candidate's actual scoring version.
/// Snapshot fields read Core's public values; no calibration defaults or
/// descriptions substitute for the rules passed to the shared scorer.
public struct CalibrationResolvedRules: Codable, Sendable {
    public let scoringVersionID: Int
    public let strengthExponent: Double?
    public let levelMultiplierCoefficient: Double
    public let skillsTakingLevelMultiplier: [String]
    public let levelMultipliersByLevel: [String: Double]
    public let lifting: Lifting
    public let cardio: Cardio
    public let muscleMemoryMultiplier: Double
    public let decay: Decay

    public init(version: ScoringVersion) {
        scoringVersionID = version.id
        strengthExponent = version.strengthExponent
        levelMultiplierCoefficient = version.levelMultiplierCoefficient
        skillsTakingLevelMultiplier = version.skillsTakingLevelMultiplier.map(\.rawValue).sorted()
        levelMultipliersByLevel = Dictionary(uniqueKeysWithValues:
            (LevelCurve.minimumLevel...LevelCurve.maximumLevel).map {
                (String($0), version.levelMultiplier(forLevel: $0))
            })
        lifting = Lifting(version.lifting)
        cardio = Cardio(version.cardio)
        muscleMemoryMultiplier = version.muscleMemory.multiplier
        decay = Decay(version.decay)
    }

    public struct Lifting: Codable, Sendable {
        public let epleyRepetitionDivisor: Double
        public let workingSetScale: Double
        public let intensityExponent: Double
        public let warmupIntensity: Double
        public let maximumWarmupSetsPerExercise: Int
        public let failureMultiplier: Double
        public let rollingBestGraceDays: Double
        public let rollingBestMonthlyRetention: Double
        public let rollingBestMonthDays: Double
        public let rollingBestFloorFraction: Double
        public let secondsPerDay: Double

        init(_ constants: LiftingXP.Constants) {
            epleyRepetitionDivisor = constants.epleyRepetitionDivisor
            workingSetScale = constants.workingSetScale
            intensityExponent = constants.intensityExponent
            warmupIntensity = constants.warmupIntensity
            maximumWarmupSetsPerExercise = constants.maximumWarmupSetsPerExercise
            failureMultiplier = constants.failureMultiplier
            rollingBestGraceDays = constants.rollingBestGraceDays
            rollingBestMonthlyRetention = constants.rollingBestMonthlyRetention
            rollingBestMonthDays = constants.rollingBestMonthDays
            rollingBestFloorFraction = constants.rollingBestFloorFraction
            secondsPerDay = constants.secondsPerDay
        }
    }

    public struct Cardio: Codable, Sendable {
        public let mepScale: Double
        public let xpPerMETMinute: Double
        public let metMinutesPerKilocaloriePerKilogram: Double
        public let ascentSharePer100Metres: Double
        public let ascentShareCap: Double
        public let flexibilityXPPerMinute: Double
        public let flexibilityLongSessionMinutes: Double
        public let flexibilityLongSessionMultiplier: Double
        public let prayerXPPerMinute: Double
        public let prayerDailyMinuteCap: Double
        public let zoneThreeLowerBoundPercent: Double
        public let ageFormulaConstant: Double

        init(_ constants: CardioXP.Constants) {
            mepScale = constants.mepScale
            xpPerMETMinute = constants.xpPerMETMinute
            metMinutesPerKilocaloriePerKilogram = constants.metMinutesPerKilocaloriePerKilogram
            ascentSharePer100Metres = constants.ascentSharePer100Metres
            ascentShareCap = constants.ascentShareCap
            flexibilityXPPerMinute = constants.flexibilityXPPerMinute
            flexibilityLongSessionMinutes = constants.flexibilityLongSessionMinutes
            flexibilityLongSessionMultiplier = constants.flexibilityLongSessionMultiplier
            prayerXPPerMinute = constants.prayerXPPerMinute
            prayerDailyMinuteCap = constants.prayerDailyMinuteCap
            // Preserve the calibration artifact field while Core stores all five edges.
            zoneThreeLowerBoundPercent = constants.bandLowerBoundsPercent[2]
            ageFormulaConstant = constants.ageFormulaConstant
        }
    }

    public struct Decay: Codable, Sendable {
        public let lifting: Group
        public let cardio: Group
        public let flexibility: Group
        public let prayer: Group

        init(_ rules: SkillDecay.Rules) {
            lifting = Group(rules.lifting)
            cardio = Group(rules.cardio)
            flexibility = Group(rules.flexibility)
            prayer = Group(rules.prayer)
        }

        public struct Group: Codable, Sendable {
            public let graceDays: Double
            public let halfLifeDays: Double
            public let floorLevelsBelowPeak: Int

            init(_ rules: SkillDecay.GroupRules) {
                graceDays = rules.graceDays
                halfLifeDays = rules.halfLifeDays
                floorLevelsBelowPeak = rules.floorLevelsBelowPeak
            }
        }
    }
}
