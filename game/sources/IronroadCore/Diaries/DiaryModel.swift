import Foundation

/// Lowercase letters, digits and hyphens: the one character rule shared by
/// every slug-shaped column in the content pipeline — a diary id, a
/// movement id, a task id's segments, and an icon name. A scalar walk, not
/// a `$`-anchored regular expression, because ICU's `$` can also match just
/// before a trailing line terminator.
enum SlugShape {
    static func isValid(_ value: String, requireLeadingLetter: Bool, maximumLength: Int? = nil) -> Bool {
        let scalars = value.unicodeScalars
        guard let first = scalars.first else { return false }
        if let maximumLength, scalars.count > maximumLength { return false }
        if requireLeadingLetter, !("a"..."z").contains(first) { return false }
        return scalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }
}

/// A diary's id and its name at once: a short slug that is also its
/// identity, validated by shape rather than closed to a fixed case list, so
/// diaries come from a content file Ollie edits (`DiaryCatalogue.builtIn`)
/// with no code change needed to add one. The wire shape never changes: an
/// id still travels as the same bare JSON string it always has.
///
/// `docs/product/2026-09-22-diaries.md`: diaries are grouped by kind of
/// training rather than by region, as `ironroad-app-spec.md`, *Diaries*,
/// asked.
public struct DiaryID: RawRepresentable, Codable, Hashable, Sendable, Comparable, ExpressibleByStringLiteral,
    CustomStringConvertible {
    public let rawValue: String

    /// Valid when it could be typed into a URL path segment or a file name
    /// with no escaping: 1-40 characters of `a-z`, `0-9` and `-`, starting
    /// with a letter.
    public init?(rawValue: String) {
        guard DiaryID.isValidShape(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// A literal written into source is trusted at compile time: an invalid
    /// one is a programmer error caught by the precondition, not an
    /// optional every call site has to unwrap.
    public init(stringLiteral value: String) {
        precondition(DiaryID.isValidShape(value), "Invalid diary id: \(value)")
        self.rawValue = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard DiaryID.isValidShape(value) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid diary id: \(value)")
        }
        self.rawValue = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }

    public static func < (lhs: DiaryID, rhs: DiaryID) -> Bool { lhs.rawValue < rhs.rawValue }

    private static func isValidShape(_ value: String) -> Bool {
        SlugShape.isValid(value, requireLeadingLetter: true, maximumLength: 40)
    }
}

/// Easy is a first step, Medium a keen amateur after months, Hard years of
/// steady work, Elite the top few per cent (the spec's calibration for 99).
public enum DiaryTier: String, Sendable, Equatable, Hashable, Codable, CaseIterable, Comparable {
    case easy
    case medium
    case hard
    case elite

    private var order: Int {
        switch self {
        case .easy: 0
        case .medium: 1
        case .hard: 2
        case .elite: 3
        }
    }

    public static func < (lhs: DiaryTier, rhs: DiaryTier) -> Bool { lhs.order < rhs.order }
}

/// A recorded activity's kind, whichever app recorded it. The raw values of
/// the shared kinds match activity scoring's planned `ActivityType`, so the
/// two can converge when Health activity summaries reach the server.
public enum DiaryOutingKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case running
    case walking
    case hiking
    case swimming
    case rowing
    case paddling
    case yoga
    case pilates
    case stretching
    case mindAndBody
    case cycling
    /// A ride on a bike that stays where it is. It is a ride, and nothing
    /// about it can be measured in metres (`DiaryOutingEvidence.init`).
    case indoorCycling
    /// One mindful sitting, read back from the Prayer award the phone sent
    /// for it (`DiaryOutings.mindfulSitting`), never submitted as an outing.
    case mindful

    public static let onFoot: Set<DiaryOutingKind> = [.running, .walking, .hiking]
    public static let water: Set<DiaryOutingKind> = [.swimming, .rowing, .paddling]
    public static let mobility: Set<DiaryOutingKind> = [.yoga, .pilates, .stretching, .mindAndBody]

    /// Outings of one family that overlap in time are one activity recorded
    /// twice. A run logged in Hevy and on the Watch is one run; a walk and a
    /// yoga practice at the same time are not the same thing.
    public var family: String {
        switch self {
        case .running, .walking, .hiking: "on-foot"
        case .swimming: "swimming"
        case .rowing: "rowing"
        case .paddling: "paddling"
        case .yoga, .pilates, .stretching, .mindAndBody: "mobility"
        case .cycling, .indoorCycling: "cycling"
        case .mindful: "mindful"
        }
    }

    /// The verb or noun an evidence summary opens with ("Run 5.02 km in 24:31").
    public var summaryName: String {
        switch self {
        case .running: "Run"
        case .walking: "Walk"
        case .hiking: "Hike"
        case .swimming: "Swim"
        case .rowing: "Row"
        case .paddling: "Paddle"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .stretching: "Stretching"
        case .mindAndBody: "Mind and body"
        case .cycling: "Ride"
        case .indoorCycling: "Indoor ride"
        case .mindful: "Mindful time"
        }
    }
}

public enum DiaryOutingSource: String, Sendable, Equatable, Hashable, Codable {
    case hevy
    case health
}

/// One set from the stored Hevy trace, joined to its template and workout by
/// the caller. `title` is the template's title when the cache has it, else
/// the exercise's own; a set whose template is missing from the cache has a
/// nil `templateType` and therefore matches nothing.
public struct DiarySetEvidence: Sendable, Equatable {
    public let workoutID: String
    public let startedAt: Date?
    /// The workout's end: the moment a diary task it completes is dated.
    public let occurredAt: Date
    public let exerciseIndex: Int
    public let setIndex: Int
    public let templateID: String?
    public let title: String
    public let templateType: String?
    public let primaryMuscleGroup: String?
    public let isCustom: Bool
    /// Hevy's raw set type ("normal", "warmup", "dropset", "failure", …).
    public let setType: String
    public let weightKilograms: Double?
    public let repetitions: Double?
    public let durationSeconds: Double?
    public let distanceMetres: Double?

    public init(
        workoutID: String,
        startedAt: Date?,
        occurredAt: Date,
        exerciseIndex: Int,
        setIndex: Int,
        templateID: String?,
        title: String,
        templateType: String?,
        primaryMuscleGroup: String?,
        isCustom: Bool,
        setType: String,
        weightKilograms: Double?,
        repetitions: Double?,
        durationSeconds: Double?,
        distanceMetres: Double?
    ) {
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.occurredAt = occurredAt
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.templateID = templateID
        self.title = title
        self.templateType = templateType
        self.primaryMuscleGroup = primaryMuscleGroup
        self.isCustom = isCustom
        self.setType = setType
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.durationSeconds = durationSeconds
        self.distanceMetres = distanceMetres
    }
}

/// One recorded activity: a Health workout summary the phone submitted, or a
/// Hevy cardio exercise derived from the trace. Summaries only; raw Health
/// samples never reach the server.
public struct DiaryOutingEvidence: Sendable, Equatable {
    public let id: String
    public let source: DiaryOutingSource
    public let kind: DiaryOutingKind
    public let startedAt: Date
    public let endedAt: Date
    /// Moving time as the source recorded it (Health's workout duration,
    /// Hevy's summed set durations), which pace tasks divide by.
    public let durationSeconds: Double
    public let distanceMetres: Double?
    public let ascentMetres: Double?

    public init(
        id: String,
        source: DiaryOutingSource,
        kind: DiaryOutingKind,
        startedAt: Date,
        endedAt: Date,
        durationSeconds: Double,
        distanceMetres: Double?,
        ascentMetres: Double?
    ) {
        self.id = id
        self.source = source
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        // An indoor bike's own distance and climb are no measure (decided 22
        // December 2026, as in `ActivityScoring.scoredDistance`). Dropped
        // here, the one way in for Hevy and Health alike, so nothing later
        // can add them up, quote them or hold them to a speed limit.
        self.distanceMetres = kind == .indoorCycling ? nil : distanceMetres
        self.ascentMetres = kind == .indoorCycling ? nil : ascentMetres
    }
}

/// Everything the judge reads. The caller supplies the clock and the body
/// mass lookup, so the judge stays pure.
public struct DiaryEvidence: Sendable {
    public let sets: [DiarySetEvidence]
    public let healthOutings: [DiaryOutingEvidence]
    public let bodyMass: @Sendable (Date) -> BodyMassReading?
    /// Decay pauses (`pr-pause`). A week they overlap neither breaks nor
    /// extends a streak, because the pause exists for injury and illness.
    public let pauses: [DateInterval]
    public let now: Date

    public init(
        sets: [DiarySetEvidence],
        healthOutings: [DiaryOutingEvidence] = [],
        bodyMass: @escaping @Sendable (Date) -> BodyMassReading? = { _ in nil },
        pauses: [DateInterval] = [],
        now: Date
    ) {
        self.sets = sets
        self.healthOutings = healthOutings
        self.bodyMass = bodyMass
        self.pauses = pauses
        self.now = now
    }
}

/// Every number the diaries depend on, named here and nowhere else. Every
/// one is an **Assumption** for Ollie to move
/// (`docs/product/2026-09-22-diaries.md`, *Open for Ollie*).
public struct DiaryRules: Sendable, Equatable {
    /// Hevy set types that count. The same three `LiftingXP` scores and the
    /// strength standards accept: a warm-up never earns a feat.
    public var workingSetTypes: Set<String>
    /// An estimated one-rep maximum comes from a set of at least this many
    /// repetitions, never a true single (the spec's injury rule).
    public var minimumRepetitionsForEstimate: Double
    /// ...and at most this many: Epley has no ceiling, so a high-rep set
    /// (60 kg × 30) would flatter a light weight into an implausible
    /// estimate (it-diaries, 2026-09-23; F5).
    public var maximumRepetitionsForEstimate: Double
    /// A measured body mass older than this at the lift does not verify it.
    public var bodyMassStaleAfterDays: Double
    /// A distance counts when it reaches this share of the target, so a
    /// GPS-short 4.96 km parkrun is still 5 km.
    public var distanceTolerance: Double
    /// Hevy's Treadmill is a run at or under this pace, a walk above it.
    public var treadmillRunningSecondsPerKilometre: Double
    /// Two outings of one family overlapping by at least this share of the
    /// shorter one's span are the same activity.
    public var duplicateOverlapFraction: Double
    /// Streak weeks run Monday to Sunday in this time zone.
    public var weekTimeZoneIdentifier: String
    // The route's bounds on a submitted Health outing, and the bounds a
    // stored set must fall within to be sound (it-diaries, 2026-09-23; F6).
    public var maximumOutingsPerSubmission: Int
    public var maximumOutingSeconds: Double
    public var maximumOutingMetres: Double
    public var maximumAscentMetres: Double
    public var maximumFutureSkewSeconds: Double
    public var maximumAcknowledgedTasks: Int
    public var maximumSetKilograms: Double
    public var maximumSetRepetitions: Double
    // An outing's own plausibility, over and above each set being sound
    // (it-diaries, 2026-09-23; S2): summed sound numbers can still describe
    // a physically impossible outing.
    /// A Hevy outing's summed duration may not exceed its workout's own
    /// span (end − start, when the start is known) by more than this.
    public var hevySpanToleranceSeconds: Double
    /// Average speed (distance ÷ duration) beyond this is not a walk, hike
    /// or run, whichever source recorded it.
    public var maximumOnFootMetresPerSecond: Double
    /// Average speed beyond this is not a swim, row or paddle.
    public var maximumWaterMetresPerSecond: Double
    /// Average speed beyond this is not a ride but a car or a train.
    public var maximumCyclingMetresPerSecond: Double
    /// A single mobility-family outing longer than this is not plausible.
    public var maximumMobilitySeconds: Double

    public init(
        workingSetTypes: Set<String> = ["normal", "dropset", "failure"],
        minimumRepetitionsForEstimate: Double = 2,
        maximumRepetitionsForEstimate: Double = 12,
        bodyMassStaleAfterDays: Double = 14,
        distanceTolerance: Double = 0.99,
        treadmillRunningSecondsPerKilometre: Double = 480,
        duplicateOverlapFraction: Double = 0.5,
        weekTimeZoneIdentifier: String = "Europe/London",
        maximumOutingsPerSubmission: Int = 50,
        maximumOutingSeconds: Double = 172_800,
        maximumOutingMetres: Double = 1_000_000,
        maximumAscentMetres: Double = 20_000,
        maximumFutureSkewSeconds: Double = 300,
        maximumAcknowledgedTasks: Int = 200,
        maximumSetKilograms: Double = 1_000,
        maximumSetRepetitions: Double = 1_000,
        hevySpanToleranceSeconds: Double = 60,
        maximumOnFootMetresPerSecond: Double = 30 / 3.6,
        maximumWaterMetresPerSecond: Double = 25 / 3.6,
        maximumCyclingMetresPerSecond: Double = 60 / 3.6,
        maximumMobilitySeconds: Double = 14_400
    ) {
        self.workingSetTypes = workingSetTypes
        self.minimumRepetitionsForEstimate = minimumRepetitionsForEstimate
        self.maximumRepetitionsForEstimate = maximumRepetitionsForEstimate
        self.bodyMassStaleAfterDays = bodyMassStaleAfterDays
        self.distanceTolerance = distanceTolerance
        self.treadmillRunningSecondsPerKilometre = treadmillRunningSecondsPerKilometre
        self.duplicateOverlapFraction = duplicateOverlapFraction
        self.weekTimeZoneIdentifier = weekTimeZoneIdentifier
        self.maximumOutingsPerSubmission = maximumOutingsPerSubmission
        self.maximumOutingSeconds = maximumOutingSeconds
        self.maximumOutingMetres = maximumOutingMetres
        self.maximumAscentMetres = maximumAscentMetres
        self.maximumFutureSkewSeconds = maximumFutureSkewSeconds
        self.maximumAcknowledgedTasks = maximumAcknowledgedTasks
        self.maximumSetKilograms = maximumSetKilograms
        self.maximumSetRepetitions = maximumSetRepetitions
        self.hevySpanToleranceSeconds = hevySpanToleranceSeconds
        self.maximumOnFootMetresPerSecond = maximumOnFootMetresPerSecond
        self.maximumWaterMetresPerSecond = maximumWaterMetresPerSecond
        self.maximumCyclingMetresPerSecond = maximumCyclingMetresPerSecond
        self.maximumMobilitySeconds = maximumMobilitySeconds
    }

    public static let `default` = DiaryRules()

    func isWorking(_ set: DiarySetEvidence) -> Bool {
        workingSetTypes.contains(set.setType.lowercased())
    }

    /// A set is sound when every present number is finite, non-negative and
    /// within a plausible bound. An unsound set (a `NaN`, a negative value,
    /// or an absurd Hevy number) is filtered out once, here, rather than
    /// trusted by every evaluator that reads it (spec: bad numbers are
    /// skipped, never thrown; it-diaries, 2026-09-23; F6).
    func isSound(_ set: DiarySetEvidence) -> Bool {
        func within(_ value: Double?, _ maximum: Double) -> Bool {
            guard let value else { return true }
            return value.isFinite && value >= 0 && value <= maximum
        }
        return within(set.weightKilograms, maximumSetKilograms)
            && within(set.repetitions, maximumSetRepetitions)
            && within(set.durationSeconds, maximumOutingSeconds)
            && within(set.distanceMetres, maximumOutingMetres)
    }

    /// An outing is implausible, and skipped everywhere (presence,
    /// single-outing checks and grouping alike), when its numbers describe
    /// something no body can do, even though every set that built it was
    /// individually sound: a Hevy outing's summed duration outrunning its
    /// own workout's span, an average speed beyond a walk/hike/run, a
    /// swim/row/paddle or a ride, or a mobility session past four hours (S2
    /// ruling, closing a gap in F6/R2; it-diaries, 2026-09-23).
    func isPlausible(_ outing: DiaryOutingEvidence) -> Bool {
        if outing.source == .hevy {
            let span = outing.endedAt.timeIntervalSince(outing.startedAt)
            if outing.durationSeconds > span + hevySpanToleranceSeconds { return false }
        }
        if let distance = outing.distanceMetres, distance.isFinite, distance > 0,
           outing.durationSeconds.isFinite, outing.durationSeconds > 0 {
            let metresPerSecond = distance / outing.durationSeconds
            if DiaryOutingKind.onFoot.contains(outing.kind), metresPerSecond > maximumOnFootMetresPerSecond {
                return false
            }
            if DiaryOutingKind.water.contains(outing.kind), metresPerSecond > maximumWaterMetresPerSecond {
                return false
            }
            if outing.kind == .cycling, metresPerSecond > maximumCyclingMetresPerSecond {
                return false
            }
        }
        if DiaryOutingKind.mobility.contains(outing.kind), outing.durationSeconds > maximumMobilitySeconds {
            return false
        }
        return true
    }
}
