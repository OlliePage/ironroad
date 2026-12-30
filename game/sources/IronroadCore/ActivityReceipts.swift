import Foundation

/// Stage 5's activity receipt: how one award was worked out, shown inside
/// the Hevy workout's own entry when a Hevy row recorded it (owner decision
/// 6), or on the activity's own Adventure Log entry when it has no Hevy
/// record. Every string here is registered under `DisplayCopyRegistry`'s
/// "activities" context and passes `DisplayCopyPolicy`, like
/// `ActivityDisplayCopy` and `ActivityScoreCopy` beside it.
public enum ActivityReceiptCopy: String, Sendable, CaseIterable {
    case measured, estimated
    case recordedInHevy, recordedInHealth, recordedInBoth
    case recordedInIronroad, recordedInIronroadAndHealth
    case recordedInIronroadAndHevy, recordedInAllThree
    case ironroad, hevy, appleHealth
    case revisedLinked, revisedConfirmedSame, revisedSeparated, revisedCorrection, revisedAfterDeletion
    case revisedFullerReading, revisedAfterDataDeletion, deletedByPlayer, beforeJoining
    case questionPrompt, questionDetail, questionDetailIronroad, questionDetailTwoApps, answerSame, answerSeparate
    case findsPending, findsSealed, noFinds
    case time, totalTime, distance, averageSpeed, averagePace, averagePower
    case workingTitle, workingTotal, energyMultiplier, fromHeartRate, flexibilityCurve
    case levelsHeldBefore, neglectBonus, gearWornThen, energyLeavesHealthAlone, figuresRounded
    case fromThisActivity

    public var message: String {
        switch self {
        case .measured: "Measured"
        case .estimated: "Estimated from duration"
        case .recordedInHevy: "Recorded in Hevy"
        case .recordedInHealth: "Recorded in Apple Health"
        case .recordedInBoth: "Recorded in Hevy and Apple Health, and counted once"
        case .recordedInIronroad: "Recorded in Ironroad"
        case .recordedInIronroadAndHealth: "Recorded in Ironroad and Apple Health, and counted once"
        case .recordedInIronroadAndHevy: "Recorded in Ironroad and Hevy, and counted once"
        case .recordedInAllThree: "Recorded in Ironroad, Hevy and Apple Health, and counted once"
        case .ironroad: "Ironroad"
        case .hevy: "Hevy"
        case .appleHealth: "Apple Health"
        case .revisedLinked: "Updated when the other app's recording of this activity arrived"
        case .revisedConfirmedSame: "Updated after you confirmed these were the same activity"
        case .revisedSeparated: "Counted on its own after you said these were separate"
        case .revisedCorrection: "Corrected once under the activity rules introduced in September 2026"
        case .revisedAfterDeletion: "Updated when you deleted an earlier recording that day"
        case .revisedFullerReading: "Updated when a fuller Apple Health reading arrived"
        case .revisedAfterDataDeletion: "Updated when you deleted the other app's recording"
        case .deletedByPlayer: "You deleted this from your Ironroad record"
        case .beforeJoining: "From before you joined Ironroad"
        case .questionPrompt: "Same activity?"
        case .questionDetail: "Hevy and Apple Health both recorded something like this. It counts once until you choose."
        case .questionDetailIronroad: "Ironroad and Apple Health both recorded something like this. It counts once until you choose."
        case .questionDetailTwoApps: "Two apps recorded something like this. It counts once until you choose."
        case .answerSame: "Same"
        case .answerSeparate: "Separate"
        case .findsPending: "Finds for this activity are still being decided."
        case .findsSealed: "A loot box is waiting to be opened."
        case .noFinds: "No finds this time."
        case .time: "Time"
        case .totalTime: "Total time"
        case .distance: "Distance"
        case .averageSpeed: "Average speed"
        case .averagePace: "Average pace"
        case .averagePower: "Average power"
        case .workingTitle: "How this XP was worked out"
        case .workingTotal: "Total"
        case .energyMultiplier: "Energy multiplier"
        case .fromHeartRate: "Scored from heart rate in Apple Health"
        case .flexibilityCurve: "Minutes practised, on the Flexibility curve"
        case .levelsHeldBefore: "Levels are the ones you held just before this activity."
        case .neglectBonus:
            "A muscle more than 10 levels below your lifting average earns a neglect bonus until it closes the gap."
        case .gearWornThen: "Gear counts as you wore it when this activity arrived."
        case .energyLeavesHealthAlone: "Energy does not change XP from Apple Health."
        case .figuresRounded:
            "Figures here are rounded, so they can differ slightly from the rows above or from working it out by hand."
        case .fromThisActivity: "From this activity"
        }
    }
}

/// The lines of a receipt that carry figures, which arrive already formatted.
extension ActivityReceiptCopy {
    public static func includesMuscleMemory(xp: String) -> String { "Includes \(xp) muscle memory" }

    static func minutesAtReference(distance: String, reference: String, minutes: String) -> String {
        "\(distance) at the \(reference) reference takes \(minutes)"
    }
    static func minuteRate(minutes: String, xp: String) -> String { "\(minutes) at \(xp) XP a minute" }

    static func fullSpeedBonus(from limit: String) -> String { "Full speed bonus for \(limit) or faster" }
    static func lowestSpeedRate(from limit: String) -> String { "Lowest rate, for \(limit) or slower" }
    static func speedBonus(average: String) -> String { "Speed bonus for averaging \(average)" }
    static func slowerThanReference(average: String) -> String { "Averaging \(average), slower than the reference" }

    static func fullPowerBonus(from limit: String) -> String { "Full power bonus for \(limit) or more" }
    static func lowestPowerRate(from limit: String) -> String { "Lowest rate, for \(limit) or less" }
    static func powerAgainstReference(average: String, reference: String) -> String {
        "\(average) against the \(reference) reference"
    }

    static func timeAlone(percent: String) -> String { "Estimated from time alone, so \(percent) counts" }
    static func multiplied(_ line: String, by multiplier: String) -> String { "\(line), × \(multiplier)" }
    static func multiplied(_ line: String, by multiplier: String, forLevel level: Int) -> String {
        "\(line), × \(multiplier) for level \(level)"
    }
    static func multiplied(_ line: String, byNeglectBonus multiplier: String) -> String {
        "\(line), × \(multiplier) neglect bonus"
    }
    static func multiplied(_ line: String, byGear multiplier: String) -> String { "\(line), × \(multiplier) for your gear" }

    static func wholeShare(skill: String) -> String { "\(skill): all of it" }
    static func partShare(skill: String, percent: String, xp: String) -> String { "\(skill): \(percent) (\(xp) XP)" }
    static func rememberedLine(skill: String) -> String { "\(skill): muscle memory" }

    /// Each of them with sample values, for `DisplayCopyRegistry` to hold to
    /// the same rules as the fixed ones above.
    public static func sampleStrings() -> [String] {
        [
            includesMuscleMemory(xp: "277"),
            minutesAtReference(distance: "15.32 km", reference: "25 km/h", minutes: "36.76 minutes"),
            minuteRate(minutes: "36.76 minutes", xp: "210"),
            multiplied(fullSpeedBonus(from: "37.5 km/h"), by: "1.5"),
            multiplied(lowestSpeedRate(from: "15:00 per km"), by: "0.4"),
            multiplied(speedBonus(average: "28.3 km/h"), by: "1.133"),
            multiplied(slowerThanReference(average: "2:40 per 500 m"), by: "0.938"),
            multiplied(fullPowerBonus(from: "506 W"), by: "2.25"),
            multiplied(lowestPowerRate(from: "10 W"), by: "0.16"),
            multiplied(powerAgainstReference(average: "187 W", reference: "150 W"), by: "1.158"),
            timeAlone(percent: "50%"),
            multiplied(wholeShare(skill: Skill.endurance.displayName), by: "1.405", forLevel: 21),
            multiplied(partShare(skill: Skill.quads.displayName, percent: "33%", xp: "3,821"), by: "2.62", forLevel: 42),
            multiplied(wholeShare(skill: Skill.quads.displayName), byNeglectBonus: "1.701"),
            multiplied(wholeShare(skill: Skill.endurance.displayName), byGear: "1.206"),
            rememberedLine(skill: Skill.endurance.displayName)
        ]
    }
}

/// One source's contribution to the activity's receipt, in `sources` order
/// (founding, linked, pending — never separated: that record founds its own
/// activity instead). `isPaying` is true for `founding`/`linked`/`separated`
/// (the record backing `activity.scored_record_id`), matching
/// `ActivityLinkState`'s own "pays" rule.
public struct ActivitySourcePayload: Codable, Sendable, Equatable {
    public let source: ActivitySource
    public let state: ActivityLinkState
    public let isPaying: Bool

    public init(source: ActivitySource, state: ActivityLinkState, isPaying: Bool) {
        self.source = source
        self.state = state
        self.isPaying = isPaying
    }
}

/// One audited change to the activity's award. Revision 1 (`cause ==
/// .initial`) carries no reason: it is the founding, not a change.
public struct ActivityRevisionPayload: Codable, Sendable, Equatable {
    public let revision: Int
    public let cause: ActivityRevisionCause
    public let reason: String?
    public let recordedAt: Date

    public init(revision: Int, cause: ActivityRevisionCause, reason: String?, recordedAt: Date) {
        self.revision = revision
        self.cause = cause
        self.reason = reason
        self.recordedAt = recordedAt
    }
}

/// A still-doubtful match, shown as "Same activity?" on the phone
/// (`Task 7`'s `answerActivityQuestion`) and quietly on the Watch.
public struct ActivityQuestionPayload: Codable, Sendable, Equatable {
    public let recordID: String
    public let source: ActivitySource
    public let prompt: String
    public let detail: String
    public let sameLabel: String
    public let separateLabel: String

    public init(recordID: String, source: ActivitySource, prompt: String, detail: String,
               sameLabel: String, separateLabel: String) {
        self.recordID = recordID
        self.source = source
        self.prompt = prompt
        self.detail = detail
        self.sameLabel = sameLabel
        self.separateLabel = separateLabel
    }
}

/// Everything a receipt shows: how the award was worked out, what it paid,
/// which apps recorded it, every revision, its finds once settled and any
/// pending question. Built server-side from what was stored
/// (`game/sources/IronroadPersistence/SQLiteActivityReceipts.swift`): the XP is
/// never re-derived from raw evidence, and `basis` only explains it.
public struct ActivityReceiptPayload: Codable, Sendable, Equatable {
    public let activityID: String
    public let activity: ActivityType
    public let title: String
    public let method: ActivityScoreMethod
    public let explanation: String
    /// "Measured" or "Estimated from duration" (`ActivityReceipts.evidenceLabel`).
    public let evidenceLabel: String
    /// Speed ÷ reference speed, on the distance/power paths only.
    public let speedFactor: Double?
    /// What the skills actually received (after the level multiplier P),
    /// from the stored `xp_event` rows — never recomputed from `baseXP`.
    public let credited: [WorkoutXPAttributionPayload]
    public let sources: [ActivitySourcePayload]
    public let sourcesLine: String
    public let revisions: [ActivityRevisionPayload]
    public let question: ActivityQuestionPayload?
    /// Whether stage 4's `activity_settlement` row exists for this activity.
    public let settled: Bool
    /// The activity's session drops once settled; empty before.
    public let finds: [SessionDropItemPayload]
    /// True while the loot box holding `finds` is still shut, when no page may
    /// name them. Nil once it is open, when there is none, and from a server
    /// that does not send it yet.
    public let findsSealed: Bool?
    /// The exercise index of this activity's Hevy record within its Hevy
    /// workout (review fix, finding 1, PR #228 re-review, 28 Sep 2026) —
    /// `nil` when the activity has no Hevy record at all (Health-only).
    /// Read from that record's own `record_id`/`source_workout_id`, never
    /// from `activityID`: a Health-*founded* activity's id never carries a
    /// Hevy shape, even once a Hevy record links to or waits on it, so a
    /// client that tried to parse the index out of `activityID` silently
    /// dropped this activity's receipt from its exercise row.
    public let bonusWeekend: BonusWeekend?
    public let comeback: Comeback?
    public let hevyExerciseIndex: Int?
    /// What the paying recording measured. Nil from a server that does not
    /// send it yet.
    public let measurements: ActivityMeasurementsPayload?
    /// The sum behind `credited`. Nil when it could not be worked back out
    /// exactly from what was stored: the receipt then shows no sum at all.
    public let basis: ActivityXPBasisPayload?

    public init(
        activityID: String, activity: ActivityType, title: String,
        method: ActivityScoreMethod, explanation: String, evidenceLabel: String,
        speedFactor: Double?, credited: [WorkoutXPAttributionPayload],
        sources: [ActivitySourcePayload], sourcesLine: String,
        revisions: [ActivityRevisionPayload], question: ActivityQuestionPayload?,
        settled: Bool, finds: [SessionDropItemPayload], findsSealed: Bool? = nil, hevyExerciseIndex: Int? = nil,
        bonusWeekend: BonusWeekend? = nil,
        comeback: Comeback? = nil, measurements: ActivityMeasurementsPayload? = nil, basis: ActivityXPBasisPayload? = nil
    ) {
        self.activityID = activityID
        self.activity = activity
        self.title = title
        self.method = method
        self.explanation = explanation
        self.evidenceLabel = evidenceLabel
        self.speedFactor = speedFactor
        self.credited = credited
        self.sources = sources
        self.sourcesLine = sourcesLine
        self.revisions = revisions
        self.bonusWeekend = bonusWeekend
        self.comeback = comeback
        self.hevyExerciseIndex = hevyExerciseIndex
        self.question = question
        self.settled = settled
        self.finds = finds
        self.findsSealed = findsSealed
        self.measurements = measurements
        self.basis = basis
    }
}

/// The receipt's small, pure helpers — shared by the persistence reader
/// (Task 2) and anything else that needs to describe a receipt without
/// rebuilding one.
public enum ActivityReceipts {
    /// Both apps' names once both have recorded the activity (`founding`,
    /// `linked` or `separated` — any state but `pending`), regardless of
    /// which one currently pays it (D5's payer is an economic detail, not a
    /// recording one): a pending record has not counted as a recording yet,
    /// so it never earns a mention here.
    /// - Parameter isLoggedHere: the record kept as Hevy's belongs to a workout
    ///   logged in Ironroad (`LoggedWorkouts.isLoggedHere`), whose rows are
    ///   scored by Hevy's way and never came from it.
    public static func sourcesLine(for sources: [ActivitySourcePayload], isLoggedHere: Bool = false) -> String {
        sourcesLine(recordingApps: Set(sources.filter { $0.state != .pending }.map { source -> LogBadge in
            source.source == .health ? .health : (isLoggedHere ? .ironroad : .hevy)
        }))
    }

    /// A workout recorded in Ironroad can arrive through either import route.
    /// Name each recording app once, independently of which record paid the XP.
    public static func sourcesLine(recordingApps apps: Set<LogBadge>) -> String {
        let line: ActivityReceiptCopy
        switch (apps.contains(.ironroad), apps.contains(.hevy), apps.contains(.health)) {
        case (true, true, true): line = .recordedInAllThree
        case (true, true, false): line = .recordedInIronroadAndHevy
        case (true, false, true): line = .recordedInIronroadAndHealth
        case (true, false, false): line = .recordedInIronroad
        case (false, true, true): line = .recordedInBoth
        case (false, false, true): line = .recordedInHealth
        case (false, _, false): line = .recordedInHevy
        }
        return line.message
    }

    /// The app that recorded an entry with no Hevy workout behind it: an
    /// activity with a row of its own (the first of the two, if both did), or
    /// an Apple Health award from before activities were scored. Read from the
    /// id, because a list row carries no sources. Nil for a workout, whose row
    /// counts its exercises instead.
    public static func recordingApp(entryID: String) -> ActivitySource? {
        if DerivedAwards.isDerivedAwardID(entryID) { return .health }
        guard ActivityAwards.isActivityAwardID(entryID) else { return nil }
        return entryID.hasPrefix(ActivityAwards.idPrefix + "hevy-") ? .hevy : .health
    }

    public static func recordedLine(for app: ActivitySource) -> String {
        switch app {
        case .hevy: ActivityReceiptCopy.recordedInHevy.message
        case .health: ActivityReceiptCopy.recordedInHealth.message
        }
    }

    /// The app's name alone, for a row too narrow for `recordedLine`.
    public static func appName(for app: LogBadge) -> String {
        switch app {
        case .ironroad: ActivityReceiptCopy.ironroad.message
        case .hevy: ActivityReceiptCopy.hevy.message
        case .health: ActivityReceiptCopy.appleHealth.message
        }
    }

    /// The revision's reason sentence; `nil` for the founding revision,
    /// which is not a change to explain.
    public static func reason(for cause: ActivityRevisionCause) -> String? {
        switch cause {
        case .initial: nil
        case .linked: ActivityReceiptCopy.revisedLinked.message
        case .confirmedSame: ActivityReceiptCopy.revisedConfirmedSame.message
        case .separated: ActivityReceiptCopy.revisedSeparated.message
        case .correction: ActivityReceiptCopy.revisedCorrection.message
        }
    }

    /// Whether the method measured the activity or estimated it from
    /// duration alone.
    public static func evidenceLabel(for method: ActivityScoreMethod) -> String {
        switch method {
        case .durationEstimate:
            ActivityReceiptCopy.estimated.message
        case .performanceDistance, .performancePower, .heartRateFallback, .flexibilityMinutes,
             .insufficientEvidence, .invalid:
            ActivityReceiptCopy.measured.message
        }
    }
}
