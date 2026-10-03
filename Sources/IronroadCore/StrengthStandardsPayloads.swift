import Foundation

/// The one set that qualified — or came closest — for a standard.
public struct StrengthStandardLiftPayload: Codable, Sendable, Equatable {
    public let workoutID: String
    public let occurredAt: Date
    public let templateID: String
    public let title: String
    /// Nil for a bodyweight pull-up set with no logged weight.
    public let weightKilograms: Double?
    public let repetitions: Double
    /// Nil for the pull-up standard, which has no e1RM.
    public let estimatedOneRepMaxKilograms: Double?
    /// The body mass this lift was judged against; nil only when the
    /// standard has no body-mass requirement.
    public let bodyMassKilograms: Double?

    public init(
        workoutID: String,
        occurredAt: Date,
        templateID: String,
        title: String,
        weightKilograms: Double?,
        repetitions: Double,
        estimatedOneRepMaxKilograms: Double?,
        bodyMassKilograms: Double?
    ) {
        self.workoutID = workoutID
        self.occurredAt = occurredAt
        self.templateID = templateID
        self.title = title
        self.weightKilograms = weightKilograms
        self.repetitions = repetitions
        self.estimatedOneRepMaxKilograms = estimatedOneRepMaxKilograms
        self.bodyMassKilograms = bodyMassKilograms
    }
}

/// One of the spec's five strength standards, as returned to the app.
public struct StrengthStandardPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    /// A `Skill` raw value: the lift this standard feeds.
    public let skill: String
    /// Server-authoritative wording, e.g. "1.5 × body mass" or
    /// "10 repetitions".
    public let requirement: String
    /// Set for a body-mass-ratio standard.
    public let ratio: Double?
    /// Set for the pull-up standard.
    public let repetitions: Double?
    public let achieved: Bool
    /// False only when `achieved` against a stale measured body mass; true
    /// otherwise, including when the standard is unachieved.
    public let verified: Bool
    /// `achieved && verified`: the standard is still shown (`achieved`) when
    /// the body mass behind it has since gone stale, but it is not awarded
    /// until that reading is trustworthy again.
    public let awarded: Bool
    public let achievedAt: Date?
    /// The set that first met the standard, if any.
    public let qualifyingLift: StrengthStandardLiftPayload?
    /// The best set logged so far, whether or not it qualified — so an
    /// unachieved standard still says how far away it is.
    public let bestLift: StrengthStandardLiftPayload?
    /// Best ratio (or best repetitions ÷ 10) achieved so far. Uncapped: it
    /// may exceed 1. Zero when no matching set exists.
    public let progress: Double
    /// "configured" or "measured"; nil when the standard has never been
    /// judged against a body mass (the pull-up standard, or a ratio standard
    /// with no qualifying-shaped set at all).
    public let bodyMassSource: String?
    /// Sorted library template ids this standard matched, so the app can
    /// explain what counts.
    public let matchedTemplateIDs: [String]
    /// Working sets of this standard's movement logged on equipment it does
    /// not accept, such as dumbbell bench sets beside the barbell bench
    /// standard (audit F48). Nil from an older server, or for a standard
    /// with nothing to exclude.
    public let excludedSetCount: Int?
    /// A `StrengthStandardExclusionReason` raw value, set when
    /// `excludedSetCount` is above zero. A string on the wire so a reason
    /// this build does not know never fails the report's decode.
    public let exclusionReason: String?

    public init(
        id: String,
        title: String,
        skill: String,
        requirement: String,
        ratio: Double?,
        repetitions: Double?,
        achieved: Bool,
        verified: Bool,
        awarded: Bool,
        achievedAt: Date?,
        qualifyingLift: StrengthStandardLiftPayload?,
        bestLift: StrengthStandardLiftPayload?,
        progress: Double,
        bodyMassSource: String?,
        matchedTemplateIDs: [String],
        excludedSetCount: Int? = nil,
        exclusionReason: String? = nil
    ) {
        self.id = id
        self.title = title
        self.skill = skill
        self.requirement = requirement
        self.ratio = ratio
        self.repetitions = repetitions
        self.achieved = achieved
        self.verified = verified
        self.awarded = awarded
        self.achievedAt = achievedAt
        self.qualifyingLift = qualifyingLift
        self.bestLift = bestLift
        self.progress = progress
        self.bodyMassSource = bodyMassSource
        self.matchedTemplateIDs = matchedTemplateIDs
        self.excludedSetCount = excludedSetCount
        self.exclusionReason = exclusionReason
    }
}

/// The whole strength standards report, as returned to the app.
public struct StrengthStandardsPayload: Codable, Sendable, Equatable {
    public let standards: [StrengthStandardPayload]
    public let achieved: Int
    /// Count of standards that are `awarded` (achieved and verified) — the
    /// subset of `achieved` a stale measured mass keeps out.
    public let awarded: Int

    public init(standards: [StrengthStandardPayload]) {
        self.standards = standards
        self.achieved = standards.filter(\.achieved).count
        self.awarded = standards.filter(\.awarded).count
    }
}

public extension StrengthStandardPayload {
    /// Why logged sets of this movement did not count, or nil when none were
    /// left out (audit F48). Registered under `strengthStandards`, a record
    /// context, so it may name sets and equipment but never a schedule.
    var exclusionText: String? {
        guard let count = excludedSetCount, count > 0,
              let reason = exclusionReason.flatMap(StrengthStandardExclusionReason.init(rawValue:))
        else { return nil }
        return Self.exclusionText(count: count, reason: reason)
    }

    /// The status line for a standard with no assessed lift: it names the
    /// missing equipment when sets on other equipment were left out, rather
    /// than one message for both "nothing logged" and "nothing counted".
    var noAssessedLiftText: String {
        guard exclusionText != nil,
              let reason = exclusionReason.flatMap(StrengthStandardExclusionReason.init(rawValue:))
        else { return "No assessed lift yet" }
        switch reason {
        case .barbellOnly: return "No barbell lift yet"
        }
    }

    static func exclusionText(count: Int, reason: StrengthStandardExclusionReason) -> String {
        switch reason {
        case .barbellOnly:
            count == 1
                ? "1 set on dumbbells, a machine or a cable doesn't count: this standard needs a barbell."
                : "\(count) sets on dumbbells, machines or cables don't count: this standard needs a barbell."
        }
    }
}
