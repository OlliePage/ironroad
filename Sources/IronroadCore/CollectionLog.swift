import Foundation

/// Every number the collection log uses, in one place.
public struct CollectionLogConstants: Sendable, Equatable {
    /// Sessions logged at which an entry reaches tier 1, 2, 3: the spec's
    /// "logged once, 10 sessions, 100 sessions". Strictly increasing, first
    /// element >= 1, so that tier 0 always means an empty slot and each tier
    /// is reached exactly once.
    public var tierSessionThresholds: [Int]

    /// - Precondition: `tierSessionThresholds` is non-empty, strictly
    ///   increasing, and its first element is at least 1. A first threshold
    ///   of 0 would fill a slot nobody has logged, and a repeated threshold
    ///   would skip a tier.
    public init(tierSessionThresholds: [Int] = [1, 10, 100]) {
        precondition(!tierSessionThresholds.isEmpty)
        precondition(tierSessionThresholds[0] >= 1)
        precondition(
            zip(tierSessionThresholds, tierSessionThresholds.dropFirst()).allSatisfy { $0 < $1 }
        )
        self.tierSessionThresholds = tierSessionThresholds
    }

    public static let `default` = CollectionLogConstants()
}

/// One library template, as the caller has mapped it.
///
/// `IronroadCore` cannot see HevyKit, so the muscle-group-to-skill mapping
/// happens before the template reaches the builder; this type carries the
/// result of that mapping rather than the Hevy record itself.
public struct CollectionLogTemplate: Sendable, Equatable {
    public let id: String
    public let title: String
    /// Hevy's primary muscle group raw value. "" is allowed: Hevy leaves it
    /// blank on a few templates and the log should still list them.
    public let muscleGroup: String
    /// Nil when the group maps to no skill; such templates land in the
    /// "other" group rather than being dropped.
    public let skill: Skill?
    public let isCustom: Bool

    public init(id: String, title: String, muscleGroup: String, skill: Skill?, isCustom: Bool) {
        self.id = id
        self.title = title
        self.muscleGroup = muscleGroup
        self.skill = skill
        self.isCustom = isCustom
    }
}

/// Per-template aggregates the store computed over the immutable workout
/// trace. The builder trusts the counts but sanitises the doubles, because a
/// store fed a malformed set should not produce a payload JSON cannot encode.
public struct CollectionLogTemplateStatistics: Sendable, Equatable {
    public let sessions: Int
    public let bestEstimatedOneRepMaxKilograms: Double?
    public let lifetimeVolumeKilograms: Double
    public let firstLoggedAt: Date?

    public init(
        sessions: Int,
        bestEstimatedOneRepMaxKilograms: Double?,
        lifetimeVolumeKilograms: Double,
        firstLoggedAt: Date?
    ) {
        self.sessions = sessions
        self.bestEstimatedOneRepMaxKilograms = bestEstimatedOneRepMaxKilograms
        self.lifetimeVolumeKilograms = lifetimeVolumeKilograms
        self.firstLoggedAt = firstLoggedAt
    }
}

/// Pure collection-log maths. No I/O, no clock reads: the store supplies the
/// templates and the per-template aggregates, and this turns them into the
/// payload the app renders.
public enum CollectionLog {
    public static let otherGroupKey = "other"
    public static let otherGroupTitle = "Other"

    /// The tier for a session count under the constants: 0 below the first
    /// threshold, else the index (1-based) of the highest threshold reached.
    public static func tier(sessions: Int, constants: CollectionLogConstants = .default) -> Int {
        constants.tierSessionThresholds.lastIndex(where: { sessions >= $0 }).map { $0 + 1 } ?? 0
    }

    /// Builds the log.
    ///
    /// Only the eleven lifting skills get a group, in `Skill.allCases` order
    /// filtered to lifting, each present even when it has no templates
    /// (filled 0 / total 0) so the page mirrors the skill grid exactly. The
    /// "other" group follows only when it has at least one template; an
    /// empty "Other: 0/0" line would be noise. Custom templates are excluded
    /// and counted, because the spec's item table is Hevy's library.
    /// Templates with a nil skill go to "other". Entries within a group are
    /// sorted by title (case-insensitive), then id, so output is
    /// deterministic whatever order the store returns. Statistics for a
    /// template not in `templates` are ignored: no slot, so no history to
    /// show. Statistics with `sessions` 0 count as unfilled. A non-finite
    /// best e1RM becomes nil; a non-finite or negative volume becomes 0.
    public static func build(
        templates: [CollectionLogTemplate],
        statistics: [String: CollectionLogTemplateStatistics],
        constants: CollectionLogConstants = .default
    ) -> CollectionLogPayload {
        var customTemplatesExcluded = 0
        var entriesByKey: [String: [CollectionLogEntryPayload]] = [:]

        for template in templates {
            if template.isCustom {
                customTemplatesExcluded += 1
                continue
            }
            let key = template.skill?.rawValue ?? otherGroupKey
            entriesByKey[key, default: []].append(
                entry(for: template, statistics: statistics[template.id], constants: constants)
            )
        }

        var groups: [CollectionLogGroupPayload] = []
        for skill in Skill.lifting {
            groups.append(group(key: skill.rawValue, title: skill.displayName, entries: entriesByKey[skill.rawValue] ?? []))
        }
        if let other = entriesByKey[otherGroupKey], !other.isEmpty {
            groups.append(group(key: otherGroupKey, title: otherGroupTitle, entries: other))
        }

        return CollectionLogPayload(
            groups: groups,
            filled: groups.reduce(0) { $0 + $1.filled },
            total: groups.reduce(0) { $0 + $1.total },
            customTemplatesExcluded: customTemplatesExcluded
        )
    }

    private static func entry(
        for template: CollectionLogTemplate,
        statistics: CollectionLogTemplateStatistics?,
        constants: CollectionLogConstants
    ) -> CollectionLogEntryPayload {
        let sessions = max(0, statistics?.sessions ?? 0)
        let bestE1RM = statistics?.bestEstimatedOneRepMaxKilograms.flatMap { $0.isFinite ? $0 : nil }
        let volume = statistics?.lifetimeVolumeKilograms ?? 0
        return CollectionLogEntryPayload(
            templateID: template.id,
            title: template.title,
            muscleGroup: template.muscleGroup,
            sessions: sessions,
            bestEstimatedOneRepMaxKilograms: bestE1RM,
            lifetimeVolumeKilograms: volume.isFinite && volume >= 0 ? volume : 0,
            firstLoggedAt: statistics?.firstLoggedAt,
            tier: tier(sessions: sessions, constants: constants)
        )
    }

    private static func group(key: String, title: String, entries: [CollectionLogEntryPayload]) -> CollectionLogGroupPayload {
        let sorted = entries.sorted { lhs, rhs in
            let byTitle = lhs.title.caseInsensitiveCompare(rhs.title)
            if byTitle != .orderedSame { return byTitle == .orderedAscending }
            return lhs.templateID < rhs.templateID
        }
        return CollectionLogGroupPayload(
            key: key,
            title: title,
            filled: sorted.filter { $0.sessions > 0 }.count,
            total: sorted.count,
            entries: sorted
        )
    }
}
