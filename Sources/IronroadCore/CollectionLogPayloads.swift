import Foundation

/// One slot in the collection log: a Hevy library exercise template and
/// what the user has logged against it.
///
/// `ironroad-app-spec.md`'s *Collection log*: "Every distinct template is a
/// slot; logging it once fills it." An empty slot is still sent, because the
/// empty slots do the log's work — they "quietly point out that you've
/// trained hamstrings with nothing but a leg curl for two years."
public struct CollectionLogEntryPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { templateID }
    public let templateID: String
    public let title: String
    /// Hevy's primary muscle group raw value (e.g. "upper_back"). Several
    /// groups map to one skill, so it is kept for display.
    public let muscleGroup: String
    /// Distinct workouts in which this template was logged. 0 means an
    /// empty slot.
    public let sessions: Int
    /// Best Epley estimated one-rep max in kilograms across the sets that
    /// had both a weight and repetitions; nil when none did.
    public let bestEstimatedOneRepMaxKilograms: Double?
    /// Sum of weight × repetitions over sets that had both; 0 otherwise.
    public let lifetimeVolumeKilograms: Double
    public let firstLoggedAt: Date?
    /// 0 for an empty slot, then 1, 2, 3 as `sessions` reaches each
    /// threshold in `CollectionLogConstants.tierSessionThresholds`.
    public let tier: Int

    public init(
        templateID: String,
        title: String,
        muscleGroup: String,
        sessions: Int,
        bestEstimatedOneRepMaxKilograms: Double?,
        lifetimeVolumeKilograms: Double,
        firstLoggedAt: Date?,
        tier: Int
    ) {
        self.templateID = templateID
        self.title = title
        self.muscleGroup = muscleGroup
        self.sessions = sessions
        self.bestEstimatedOneRepMaxKilograms = bestEstimatedOneRepMaxKilograms
        self.lifetimeVolumeKilograms = lifetimeVolumeKilograms
        self.firstLoggedAt = firstLoggedAt
        self.tier = tier
    }
}

/// One group of slots, the "Back: 23/61" line of the spec.
///
/// Groups mirror the skill grid rather than Hevy's muscle groups, because
/// the spec wants the log to read like the grid; several Hevy groups fold
/// into one skill and the per-entry `muscleGroup` keeps the finer detail.
public struct CollectionLogGroupPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    /// A `Skill` raw value for the eleven lifting skills, or
    /// `CollectionLog.otherGroupKey` ("other") for library templates whose
    /// muscle group maps to no skill.
    public let key: String
    public let title: String
    public let filled: Int
    public let total: Int
    public let entries: [CollectionLogEntryPayload]

    public init(
        key: String,
        title: String,
        filled: Int,
        total: Int,
        entries: [CollectionLogEntryPayload]
    ) {
        self.key = key
        self.title = title
        self.filled = filled
        self.total = total
        self.entries = entries
    }
}

/// The whole collection log, as returned to the app.
public struct CollectionLogPayload: Codable, Sendable, Equatable {
    public let groups: [CollectionLogGroupPayload]
    /// Filled slots across every group.
    public let filled: Int
    public let total: Int
    /// Library templates flagged custom, excluded from the slots because the
    /// spec's item table is Hevy's library. Reported so the exclusion is
    /// visible rather than silent.
    public let customTemplatesExcluded: Int

    public init(
        groups: [CollectionLogGroupPayload],
        filled: Int,
        total: Int,
        customTemplatesExcluded: Int
    ) {
        self.groups = groups
        self.filled = filled
        self.total = total
        self.customTemplatesExcluded = customTemplatesExcluded
    }
}
