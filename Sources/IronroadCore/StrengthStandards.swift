import Foundation

/// Every number the strength standards projection uses, in one place.
public struct StrengthStandardsConstants: Sendable, Equatable {
    /// A ratio standard's qualifying set must have at least this many
    /// repetitions. The spec forbids rewarding a true max single; a single's
    /// e1RM is its weight, so excluding singles is the mechanical form of
    /// that rule. Default 2.
    public var minimumRepetitions: Double
    /// A measured body mass reading older than this many days, at the time
    /// of the qualifying lift, greys the standard out (`verified: false`)
    /// rather than awarding it outright. A configured mass has no
    /// measurement date and is never stale. Default 14.
    public var bodyMassStaleAfterDays: Double
    /// Seconds in a day, for turning the staleness check above into a day
    /// count. A tunable of its own — `LiftingXP.Constants.secondsPerDay`
    /// belongs to a different struct and this evaluator must not reach
    /// across to it. Default 86,400.
    public var secondsPerDay: Double
    /// A set only counts towards a standard when its Hevy set type is one of
    /// these (lower-cased raw values). Default `normal`, `dropset`,
    /// `failure` — the same three kinds `LiftingXP.calculate`'s
    /// `workingSets` filter scores. Warm-ups are deliberately excluded (the
    /// spec asks for "a real working set") and an unrecognised type is
    /// excluded because it might be an assisted or partial-range variant
    /// that should not stand in for the full lift, mirroring why
    /// `LiftingXP` refuses to score it too.
    public var qualifyingSetTypes: Set<String>

    /// - Precondition: `minimumRepetitions`, `bodyMassStaleAfterDays` and
    ///   `secondsPerDay` are finite and strictly positive.
    public init(
        minimumRepetitions: Double = 2,
        bodyMassStaleAfterDays: Double = 14,
        secondsPerDay: Double = 86_400,
        qualifyingSetTypes: Set<String> = ["normal", "dropset", "failure"]
    ) {
        precondition(minimumRepetitions.isFinite && minimumRepetitions > 0)
        precondition(bodyMassStaleAfterDays.isFinite && bodyMassStaleAfterDays > 0)
        precondition(secondsPerDay.isFinite && secondsPerDay > 0)
        self.minimumRepetitions = minimumRepetitions
        self.bodyMassStaleAfterDays = bodyMassStaleAfterDays
        self.secondsPerDay = secondsPerDay
        self.qualifyingSetTypes = qualifyingSetTypes
    }

    public static let `default` = StrengthStandardsConstants()
}

/// One of the spec's five strength standards, entirely as data: the
/// requirement it sets, the skill it feeds and the template matcher that
/// decides which library exercises can qualify. Content, not code — a
/// mismatched template is fixed by editing an entry here, never the engine.
public struct StrengthStandardDefinition: Sendable, Equatable, Identifiable {
    public enum Requirement: Sendable, Equatable {
        /// e1RM must reach at least `ratio` × the body mass on the day of
        /// the qualifying set.
        case bodyMassRatio(Double)
        /// A single set must reach at least this many repetitions,
        /// unweighted.
        case repetitions(Double)
    }

    /// A title/type/muscle-group matcher over the cached exercise template
    /// cache, in the style of `ScoringWorkoutProcessor`'s Barbell matcher.
    /// Every string is registry data rather than an inline literal at the
    /// call site.
    public struct TemplateMatcher: Sendable, Equatable {
        /// The title must contain at least one of these (case-insensitive).
        /// Empty means no such requirement.
        public var anyOf: [String]
        /// The title must contain every one of these (case-insensitive).
        public var allOf: [String]
        /// The title must contain none of these (case-insensitive).
        public var noneOf: [String]
        /// Hevy's exercise `type` raw values a matching template may have.
        public var types: Set<String>
        /// Hevy's `primary_muscle_group` raw values a matching template may
        /// have.
        public var primaryMuscleGroups: Set<String>

        public init(
            anyOf: [String] = [],
            allOf: [String] = [],
            noneOf: [String] = [],
            types: Set<String>,
            primaryMuscleGroups: Set<String>
        ) {
            self.anyOf = anyOf
            self.allOf = allOf
            self.noneOf = noneOf
            self.types = types
            self.primaryMuscleGroups = primaryMuscleGroups
        }

        /// Custom templates never qualify: the spec's item table is Hevy's
        /// library, not something the user typed in.
        public func matches(
            title: String,
            type: String?,
            primaryMuscleGroup: String?,
            isCustom: Bool
        ) -> Bool {
            guard !isCustom else { return false }
            guard let type, types.contains(type) else { return false }
            guard let primaryMuscleGroup, primaryMuscleGroups.contains(primaryMuscleGroup) else {
                return false
            }
            let lowered = title.lowercased()
            if !anyOf.isEmpty, !anyOf.contains(where: { lowered.contains($0.lowercased()) }) {
                return false
            }
            guard allOf.allSatisfy({ lowered.contains($0.lowercased()) }) else { return false }
            guard !noneOf.contains(where: { lowered.contains($0.lowercased()) }) else { return false }
            return true
        }
    }

    /// Templates that log the same movement on equipment the standard does
    /// not accept ("Bench Press (Dumbbell)" beside a barbell standard), and
    /// why they do not count. Sets on them are counted, never assessed, so
    /// the screen can say why an empty standard is empty (audit F48).
    public struct NearMiss: Sendable, Equatable {
        public var matcher: TemplateMatcher
        public var reason: StrengthStandardExclusionReason

        public init(matcher: TemplateMatcher, reason: StrengthStandardExclusionReason) {
            self.matcher = matcher
            self.reason = reason
        }
    }

    public let id: String
    /// Spec wording, e.g. "Bodyweight bench". A strength standard is a
    /// `DisplayCopyPolicy.ContextTier.record` context (`Sources/IronroadCore
    /// /DisplayCopyRegistry.swift`'s "strengthStandards", listed in
    /// `DisplayCopyPolicy.Contexts.record`) — coordinator ruling on this
    /// task's report: a record may name the movement it measures and the
    /// threshold it takes to meet it, so this stays the spec's own literal
    /// exercise name rather than a reworded stand-in.
    public let title: String
    public let requirement: Requirement
    public let matcher: TemplateMatcher
    /// The skill this lift feeds, so the grid can show the standard beside
    /// the right tile.
    public let skill: Skill
    /// Nil when no excluded variant is worth explaining.
    public let nearMiss: NearMiss?

    public init(
        id: String,
        title: String,
        requirement: Requirement,
        matcher: TemplateMatcher,
        skill: Skill,
        nearMiss: NearMiss? = nil
    ) {
        self.id = id
        self.title = title
        self.requirement = requirement
        self.matcher = matcher
        self.skill = skill
        self.nearMiss = nearMiss
    }
}

/// Why logged sets were left out of a standard. Sent as its raw value, so an
/// older app ignores it and a newer reason never fails an older decode.
public enum StrengthStandardExclusionReason: String, Codable, Sendable, Equatable, CaseIterable {
    /// The movement was logged with dumbbells, a machine, a cable or a Smith
    /// machine; the standard counts barbell sets only.
    case barbellOnly
}

/// The spec's five strength standards, in spec order. Captured built-ins
/// resolve through `CanonicalLiftMovements`; these matchers retain the strict
/// variant requirements and provide a fallback for new uncatalogued templates.
public enum StrengthStandardsRegistry {
    public static let standards: [StrengthStandardDefinition] = [
        StrengthStandardDefinition(
            id: "bench-press",
            title: "Bodyweight bench",
            requirement: .bodyMassRatio(1.0),
            matcher: StrengthStandardDefinition.TemplateMatcher(
                allOf: ["bench press", "barbell"],
                noneOf: ["incline", "decline", "close grip", "wide grip", "feet up"],
                types: ["weight_reps"],
                primaryMuscleGroups: ["chest"]
            ),
            skill: .chest,
            nearMiss: .init(
                matcher: StrengthStandardDefinition.TemplateMatcher(
                    allOf: ["bench press"],
                    // "barbell" here too: a barbell variant the standard
                    // leaves out (incline, a captured other movement) is
                    // not "the wrong equipment", so it is no near miss.
                    noneOf: ["barbell", "incline", "decline", "close grip", "wide grip", "feet up"],
                    types: ["weight_reps"],
                    primaryMuscleGroups: ["chest"]
                ),
                reason: .barbellOnly
            )
        ),
        StrengthStandardDefinition(
            id: "overhead-press",
            title: "Bodyweight overhead press",
            requirement: .bodyMassRatio(1.0),
            matcher: StrengthStandardDefinition.TemplateMatcher(
                anyOf: ["overhead press", "military press"],
                allOf: ["barbell"],
                noneOf: ["seated", "push press"],
                types: ["weight_reps"],
                primaryMuscleGroups: ["shoulders"]
            ),
            skill: .shoulders,
            nearMiss: .init(
                matcher: StrengthStandardDefinition.TemplateMatcher(
                    anyOf: ["overhead press", "military press"],
                    noneOf: ["barbell", "seated", "push press"],
                    types: ["weight_reps"],
                    primaryMuscleGroups: ["shoulders"]
                ),
                reason: .barbellOnly
            )
        ),
        StrengthStandardDefinition(
            id: "squat",
            title: "1.5× squat",
            requirement: .bodyMassRatio(1.5),
            matcher: StrengthStandardDefinition.TemplateMatcher(
                allOf: ["squat", "barbell"],
                noneOf: [
                    "front", "box", "pause", "hack", "split", "bulgarian", "goblet", "zercher", "sumo"
                ],
                types: ["weight_reps"],
                primaryMuscleGroups: ["quadriceps"]
            ),
            skill: .quads,
            nearMiss: .init(
                matcher: StrengthStandardDefinition.TemplateMatcher(
                    allOf: ["squat"],
                    noneOf: [
                        "barbell", "overhead", "front", "box", "pause", "hack", "split", "bulgarian", "goblet", "zercher", "sumo"
                    ],
                    types: ["weight_reps"],
                    primaryMuscleGroups: ["quadriceps"]
                ),
                reason: .barbellOnly
            )
        ),
        StrengthStandardDefinition(
            id: "deadlift",
            title: "2× deadlift",
            requirement: .bodyMassRatio(2.0),
            matcher: StrengthStandardDefinition.TemplateMatcher(
                allOf: ["deadlift", "barbell"],
                noneOf: [
                    "romanian", "stiff", "sumo", "deficit", "trap bar", "hex", "single leg", "rdl"
                ],
                types: ["weight_reps"],
                // Hevy's own library files `Deadlift (Barbell)` under glutes
                // (`qa/fixtures/exercise-templates.json`); without it this
                // standard could never be awarded.
                primaryMuscleGroups: ["glutes", "lower_back", "hamstrings"]
            ),
            skill: .back,
            nearMiss: .init(
                matcher: StrengthStandardDefinition.TemplateMatcher(
                    allOf: ["deadlift"],
                    noneOf: [
                        "barbell", "romanian", "stiff", "sumo", "deficit", "trap bar", "hex", "single leg", "rdl"
                    ],
                    types: ["weight_reps"],
                    primaryMuscleGroups: ["glutes", "lower_back", "hamstrings"]
                ),
                reason: .barbellOnly
            )
        ),
        StrengthStandardDefinition(
            id: "pull-up",
            title: "Ten strict pull-ups",
            requirement: .repetitions(10),
            matcher: StrengthStandardDefinition.TemplateMatcher(
                anyOf: ["pull up", "pull-up", "pullup"],
                // Kipping and scapular pulls are not strict pull-ups; wide,
                // ring and sternum are variants, left out like the chin-up.
                noneOf: [
                    "assisted", "weighted", "band", "machine", "negative", "chin",
                    "kipping", "scapular", "wide", "ring", "sternum"
                ],
                types: ["bodyweight_reps", "reps_only"],
                primaryMuscleGroups: ["lats", "upper_back"]
            ),
            skill: .back
        )
    ]
}

/// A body mass reading as of a date. Today the configured constant answers
/// every date; a weigh-in log slots in behind the same shape later.
public struct BodyMassReading: Sendable, Equatable {
    public enum Source: String, Sendable, Codable {
        case configured
        case measured
    }

    public let kilograms: Double
    /// Nil for a configured reading, which has no measurement date and is
    /// always current.
    public let measuredAt: Date?
    public let source: Source

    public init(kilograms: Double, measuredAt: Date?, source: Source) {
        self.kilograms = kilograms
        self.measuredAt = measuredAt
        self.source = source
    }
}

/// One set from the immutable workout trace, already joined to its template
/// and workout by the caller.
public struct StrengthStandardObservation: Sendable, Equatable {
    public let workoutID: String
    public let endedAt: Date
    public let exerciseIndex: Int
    public let setIndex: Int
    public let templateID: String
    public let templateTitle: String
    public let weightKilograms: Double?
    public let repetitions: Double?
    /// Hevy's raw `set_type` ("normal", "warmup", "dropset", "failure", or
    /// an unrecognised string). Only `StrengthStandardsConstants
    /// .qualifyingSetTypes` count towards a standard.
    public let setType: String

    public init(
        workoutID: String,
        endedAt: Date,
        exerciseIndex: Int,
        setIndex: Int,
        templateID: String,
        templateTitle: String,
        weightKilograms: Double?,
        repetitions: Double?,
        setType: String
    ) {
        self.workoutID = workoutID
        self.endedAt = endedAt
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.templateID = templateID
        self.templateTitle = templateTitle
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.setType = setType
    }
}

/// Pure strength-standards maths. No I/O, no clock reads: the caller supplies
/// the library and the trace, already joined into observations, and this
/// turns them into the payload the app renders.
public enum StrengthStandards {

    /// Pure: which templates in the library each standard covers.
    public static func templateIDs(
        for standard: StrengthStandardDefinition,
        templates: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)]
    ) -> Set<String> {
        Set(templates.compactMap { template in
            guard !template.isCustom else { return nil }
            let captured = CanonicalLiftMovements.entry(for: template.id)
            // The same movement identity drives records and standards. The
            // strict captured variant still has to pass the standard's own
            // type/equipment rules: a machine bench is not a barbell bench.
            if let captured, captured.movement.key != standard.id { return nil }
            return standard.matcher.matches(
                title: captured?.capturedTitle ?? template.title,
                type: template.type,
                primaryMuscleGroup: template.primaryMuscleGroup,
                isCustom: template.isCustom
            ) ? template.id : nil
        })
    }

    /// Pure: the library templates that log a standard's movement on
    /// equipment it does not accept (its `nearMiss` matcher), never any
    /// template the standard itself covers. Empty when the standard has no
    /// near-miss rule. Custom templates are left out, as they are above.
    public static func nearMissTemplateIDs(
        for standard: StrengthStandardDefinition,
        templates: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)],
        excluding matched: Set<String>
    ) -> Set<String> {
        guard let nearMiss = standard.nearMiss else { return [] }
        return Set(templates.compactMap { template in
            guard !template.isCustom, !matched.contains(template.id) else { return nil }
            return nearMiss.matcher.matches(
                title: template.title,
                type: template.type,
                primaryMuscleGroup: template.primaryMuscleGroup,
                isCustom: template.isCustom
            ) ? template.id : nil
        })
    }

    /// Evaluates one standard over its observations (already filtered to its
    /// matched templates), in chronological order, looking body mass up per
    /// set date through `bodyMass`.
    ///
    /// `nearMissObservations` are sets on the standard's near-miss templates.
    /// They are never assessed; the working sets among them are counted into
    /// `excludedSetCount` so the phone can say why they did not count.
    ///
    /// `matchedTemplateIDs` is reported on the payload verbatim (sorted) so
    /// the phone can explain what counts; it plays no part in the maths,
    /// because `observations` is already scoped to those templates.
    public static func evaluate(
        _ standard: StrengthStandardDefinition,
        observations: [StrengthStandardObservation],
        matchedTemplateIDs: Set<String> = [],
        nearMissObservations: [StrengthStandardObservation] = [],
        bodyMass: (Date) -> BodyMassReading?,
        constants: StrengthStandardsConstants = .default,
        liftingConstants: LiftingXP.Constants = .default
    ) -> StrengthStandardPayload {
        let ordered = observations.sorted { lhs, rhs in
            if lhs.endedAt != rhs.endedAt { return lhs.endedAt < rhs.endedAt }
            if lhs.workoutID != rhs.workoutID { return lhs.workoutID < rhs.workoutID }
            if lhs.exerciseIndex != rhs.exerciseIndex { return lhs.exerciseIndex < rhs.exerciseIndex }
            return lhs.setIndex < rhs.setIndex
        }

        var achievedAt: Date?
        var qualifyingLift: StrengthStandardLiftPayload?
        var achievedMassSource: BodyMassReading.Source?
        var bestProgress: Double = 0
        var bestLift: StrengthStandardLiftPayload?
        var bestMassSource: BodyMassReading.Source?
        var verified = true

        for observation in ordered {
            // A standard is only ever won by a real working set — the same
            // "normal"/"dropset"/"failure" kinds `LiftingXP.calculate`'s
            // `workingSets` filter scores. A warm-up or an unrecognised type
            // (which might be an assisted or partial-range variant) never
            // counts, whether the standard is a ratio or a pull-up rep count.
            guard constants.qualifyingSetTypes.contains(observation.setType) else { continue }
            guard let repetitions = observation.repetitions,
                  repetitions.isFinite, repetitions > 0
            else { continue }

            switch standard.requirement {
            case .bodyMassRatio(let ratio):
                guard repetitions >= constants.minimumRepetitions else { continue }
                guard let weight = observation.weightKilograms,
                      weight.isFinite, weight > 0
                else { continue }
                guard let e1RM = try? LiftingXP.estimatedOneRepMax(
                    weightKilograms: weight, repetitions: repetitions, constants: liftingConstants
                ) else { continue }
                guard let reading = bodyMass(observation.endedAt),
                      reading.kilograms.isFinite, reading.kilograms > 0
                else { continue }

                let requiredMass = ratio * reading.kilograms
                let lift = StrengthStandardLiftPayload(
                    workoutID: observation.workoutID,
                    occurredAt: observation.endedAt,
                    templateID: observation.templateID,
                    title: observation.templateTitle,
                    weightKilograms: weight,
                    repetitions: repetitions,
                    estimatedOneRepMaxKilograms: e1RM,
                    bodyMassKilograms: reading.kilograms
                )
                let progress = e1RM / requiredMass
                if progress > bestProgress {
                    bestProgress = progress
                    bestLift = lift
                    bestMassSource = reading.source
                }
                if achievedAt == nil, e1RM >= requiredMass {
                    achievedAt = observation.endedAt
                    qualifyingLift = lift
                    achievedMassSource = reading.source
                    verified = isVerified(reading: reading, at: observation.endedAt, constants: constants)
                }

            case .repetitions(let required):
                let isBodyweight = observation.weightKilograms == nil || observation.weightKilograms == 0
                guard isBodyweight else { continue }

                let lift = StrengthStandardLiftPayload(
                    workoutID: observation.workoutID,
                    occurredAt: observation.endedAt,
                    templateID: observation.templateID,
                    title: observation.templateTitle,
                    weightKilograms: observation.weightKilograms,
                    repetitions: repetitions,
                    estimatedOneRepMaxKilograms: nil,
                    bodyMassKilograms: nil
                )
                let progress = repetitions / required
                if progress > bestProgress {
                    bestProgress = progress
                    bestLift = lift
                }
                if achievedAt == nil, repetitions >= required {
                    achievedAt = observation.endedAt
                    qualifyingLift = lift
                }
            }
        }

        // Working sets of the same movement on excluded equipment. Nil (not
        // zero) for a standard with no near-miss rule, which has nothing to
        // explain.
        let excludedSetCount: Int? = standard.nearMiss == nil ? nil : nearMissObservations.filter {
            guard constants.qualifyingSetTypes.contains($0.setType),
                  let repetitions = $0.repetitions else { return false }
            return repetitions.isFinite && repetitions > 0
        }.count

        let resolvedSource = achievedAt != nil ? achievedMassSource : bestMassSource
        let isAchieved = achievedAt != nil
        let isVerified = isAchieved ? verified : true
        // Still shown, not awarded: a standard hit against a stale measured
        // mass is `achieved` (the lift happened) but not `awarded` until the
        // reading backing it is trustworthy.
        let isAwarded = isAchieved && isVerified

        return StrengthStandardPayload(
            id: standard.id,
            title: standard.title,
            skill: standard.skill.rawValue,
            requirement: requirementText(standard.requirement),
            ratio: ratioValue(standard.requirement),
            repetitions: repetitionsValue(standard.requirement),
            achieved: isAchieved,
            verified: isVerified,
            awarded: isAwarded,
            achievedAt: achievedAt,
            qualifyingLift: qualifyingLift,
            bestLift: bestLift,
            progress: bestProgress,
            bodyMassSource: resolvedSource?.rawValue,
            matchedTemplateIDs: matchedTemplateIDs.sorted(),
            excludedSetCount: excludedSetCount,
            exclusionReason: excludedSetCount.flatMap { $0 > 0 ? standard.nearMiss?.reason.rawValue : nil }
        )
    }

    /// A reading counts only when it was measured on or before the lift it
    /// verifies, and no more than `bodyMassStaleAfterDays` before it. A
    /// reading measured *after* the lift's date cannot be the mass the
    /// lifter carried on that day — negative age is not freshness, it is a
    /// reading from the future relative to the set — so it is treated as
    /// unverified rather than as trivially fresh.
    private static func isVerified(
        reading: BodyMassReading,
        at date: Date,
        constants: StrengthStandardsConstants
    ) -> Bool {
        guard reading.source == .measured, let measuredAt = reading.measuredAt else { return true }
        guard measuredAt <= date else { return false }
        let ageInDays = date.timeIntervalSince(measuredAt) / constants.secondsPerDay
        return ageInDays <= constants.bodyMassStaleAfterDays
    }

    /// Not `private`: `DisplayCopyRegistry`'s "strengthStandards" context
    /// calls this directly to register every standard's requirement text
    /// alongside its title, rather than duplicating this formatting.
    static func requirementText(_ requirement: StrengthStandardDefinition.Requirement) -> String {
        switch requirement {
        case .bodyMassRatio(let ratio):
            return "\(String(format: "%.1f", ratio)) × body mass"
        case .repetitions(let count):
            guard count.isFinite else { return "a bodyweight repetition standard" }
            return "\(Int(count)) repetitions"
        }
    }

    private static func ratioValue(_ requirement: StrengthStandardDefinition.Requirement) -> Double? {
        guard case .bodyMassRatio(let ratio) = requirement else { return nil }
        return ratio
    }

    private static func repetitionsValue(_ requirement: StrengthStandardDefinition.Requirement) -> Double? {
        guard case .repetitions(let count) = requirement else { return nil }
        return count
    }
}
