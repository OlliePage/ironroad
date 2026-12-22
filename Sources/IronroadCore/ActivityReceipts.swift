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
    case revisedLinked, revisedConfirmedSame, revisedSeparated, revisedCorrection
    case questionPrompt, questionDetail, answerSame, answerSeparate, questionWaitingOnWatch
    case findsPending, noFinds

    public var message: String {
        switch self {
        case .measured: "Measured"
        case .estimated: "Estimated from duration"
        case .recordedInHevy: "Recorded in Hevy"
        case .recordedInHealth: "Recorded in Apple Health"
        case .recordedInBoth: "Recorded in Hevy and Apple Health, and counted once"
        case .revisedLinked: "Updated when the other app's recording of this activity arrived"
        case .revisedConfirmedSame: "Updated after you confirmed these were the same activity"
        case .revisedSeparated: "Counted on its own after you said these were separate"
        case .revisedCorrection: "Corrected once under the activity rules introduced in September 2026"
        case .questionPrompt: "Same activity?"
        case .questionDetail: "Hevy and Apple Health both recorded something like this. It counts once until you choose."
        case .answerSame: "Same"
        case .answerSeparate: "Separate"
        case .questionWaitingOnWatch: "Counted once. Answer Same activity? on your iPhone."
        case .findsPending: "Finds for this activity are decided once both apps have had time to record it."
        case .noFinds: "No finds this time."
        }
    }
}

extension ActivityReceiptCopy {
    /// Every line of a receipt that carries a figure, with sample values, for
    /// `DisplayCopyRegistry` to hold to the same rules as the fixed ones above.
    public static func sampleStrings() -> [String] { [] }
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
/// pending question. Built server-side from what was stored — never
/// re-derived from raw evidence (`Sources/IronroadPersistence/SQLiteActivityReceipts.swift`).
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
    /// The exercise index of this activity's Hevy record within its Hevy
    /// workout (review fix, finding 1, PR #228 re-review, 28 Sep 2026) —
    /// `nil` when the activity has no Hevy record at all (Health-only).
    /// Read from that record's own `record_id`/`source_workout_id`, never
    /// from `activityID`: a Health-*founded* activity's id never carries a
    /// Hevy shape, even once a Hevy record links to or waits on it, so a
    /// client that tried to parse the index out of `activityID` silently
    /// dropped this activity's receipt from its exercise row.
    public let bonusWeekend: BonusWeekend?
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
        settled: Bool, finds: [SessionDropItemPayload], hevyExerciseIndex: Int? = nil, bonusWeekend: BonusWeekend? = nil,
        measurements: ActivityMeasurementsPayload? = nil, basis: ActivityXPBasisPayload? = nil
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
        self.hevyExerciseIndex = hevyExerciseIndex
        self.question = question
        self.settled = settled
        self.finds = finds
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
    public static func sourcesLine(for sources: [ActivitySourcePayload]) -> String {
        let recordedSources = Set(sources.filter { $0.state != .pending }.map(\.source))
        if recordedSources.isSuperset(of: [.hevy, .health]) {
            return ActivityReceiptCopy.recordedInBoth.message
        }
        if recordedSources.contains(.hevy) {
            return ActivityReceiptCopy.recordedInHevy.message
        }
        if recordedSources.contains(.health) {
            return ActivityReceiptCopy.recordedInHealth.message
        }
        // No recorded source yet is not reachable in practice (an activity
        // always has a founding record), but a source line must still
        // resolve to something rather than trap.
        return ActivityReceiptCopy.recordedInHevy.message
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
