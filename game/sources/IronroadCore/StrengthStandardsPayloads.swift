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
        matchedTemplateIDs: [String]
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
