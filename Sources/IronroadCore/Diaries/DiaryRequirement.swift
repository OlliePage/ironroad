import Foundation

/// What one diary task asks for, as data the judge evaluates. Every case is
/// judged over working sets or merged outings in time order; the semantics
/// table in `docs/superpowers/specs/2026-09-22-diaries-design.md` is the
/// contract.
public indirect enum DiaryRequirement: Sendable, Equatable {
    /// Any working set of the movement.
    case logLift(DiaryLiftMatcher)
    /// This many different library exercises of the movement.
    case distinctLifts(DiaryLiftMatcher, count: Int)
    /// One unloaded set of at least this many repetitions.
    case repetitionsInSet(DiaryLiftMatcher, repetitions: Double)
    /// One set at `bodyMassRatio` × the day's verified mass for the repetitions.
    case loadForRepetitions(DiaryLiftMatcher, bodyMassRatio: Double, repetitions: Double)
    /// The same on a weighted bodyweight template, whose weight is the added load.
    case addedLoadForRepetitions(DiaryLiftMatcher, bodyMassRatio: Double, repetitions: Double)
    /// An Epley estimate from a set of two to twelve repetitions.
    case estimatedMax(DiaryLiftMatcher, bodyMassRatio: Double)
    /// An estimate using the normal minimum and an explicit upper repetition limit.
    case estimatedMaxWithRepLimit(DiaryLiftMatcher, bodyMassRatio: Double, maximumRepetitions: Double)
    /// The best estimate of each movement, each against its own day's mass, added.
    case estimatedTotal([DiaryLiftMatcher], bodyMassRatio: Double)
    /// One timed set of at least this many seconds.
    case holdSeconds(DiaryLiftMatcher, seconds: Double)
    /// Weight × repetitions over one workout.
    case volumeInSitting(DiaryLiftMatcher, kilograms: Double)
    case lifetimeVolume(DiaryLiftMatcher, kilograms: Double)
    case lifetimeRepetitions(DiaryLiftMatcher, repetitions: Double)
    /// Any outing of one of these kinds.
    case logOuting(Set<DiaryOutingKind>)
    /// At least one outing from every group ("a swim, a row and a paddle").
    case logEachOuting([Set<DiaryOutingKind>])
    case outingDistance(Set<DiaryOutingKind>, metres: Double)
    /// An outing of at least `metres` at an average pace no slower than `seconds` for `metres`.
    case outingPace(Set<DiaryOutingKind>, metres: Double, seconds: Double)
    case outingDuration(Set<DiaryOutingKind>, seconds: Double)
    case outingAscent(Set<DiaryOutingKind>, metres: Double)
    case totalDistance(Set<DiaryOutingKind>, metres: Double)
    case totalDuration(Set<DiaryOutingKind>, seconds: Double)
    case totalAscent(Set<DiaryOutingKind>, metres: Double)
    /// Ascent from outings that start and end inside one window.
    case ascentWithin(Set<DiaryOutingKind>, metres: Double, windowSeconds: Double)
    /// Consecutive calendar weeks each holding at least the minimum activity.
    case weeksInARow(Set<DiaryOutingKind>, weeks: Int, minimumSecondsPerWeek: Double)
}

/// One task in a diary. The id encodes the threshold, so changing a
/// threshold means a new id and a stored completion always means what it
/// said when it was written.
public struct DiaryTask: Sendable, Equatable, Identifiable {
    public let id: String
    public let diary: DiaryID
    public let tier: DiaryTier
    public let text: String
    public let detail: String?
    public let requirement: DiaryRequirement

    public init(
        _ id: String,
        _ diary: DiaryID,
        _ tier: DiaryTier,
        _ text: String,
        detail: String? = nil,
        _ requirement: DiaryRequirement
    ) {
        self.id = id
        self.diary = diary
        self.tier = tier
        self.text = text
        self.detail = detail
        self.requirement = requirement
    }
}
