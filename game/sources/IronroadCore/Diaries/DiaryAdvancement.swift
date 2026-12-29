import Foundation

/// One Hevy library exercise, as `DiaryLiftMatcher.matches(title:type:
/// primaryMuscleGroup:isCustom:)` needs it — the same four columns
/// `DiarySetEvidence` itself carries, read here from the whole cached
/// library rather than only the templates a set has used.
public struct DiaryLibraryTemplate: Sendable, Equatable {
    public let id: String
    public let title: String
    public let type: String?
    public let primaryMuscleGroup: String?
    public let isCustom: Bool

    public init(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool) {
        self.id = id
        self.title = title
        self.type = type
        self.primaryMuscleGroup = primaryMuscleGroup
        self.isCustom = isCustom
    }
}

extension DiaryRequirement {
    /// The matcher(s) this requirement's "counts towards" mark reads, or nil
    /// for a requirement kind the rule excludes entirely.
    ///
    /// Owner decision, 28 Sep 2026: a lift is marked only when training it
    /// would tick or advance an unfinished, non-struck task that names that
    /// lift or its movement group (`.logLift`, a strength or hold threshold
    /// on it, `.estimatedMax`), or a counting task it is not yet counted in
    /// (`.distinctLifts`; `.estimatedTotal`'s named movements read the same
    /// way — each one advances only its own share of the total). A
    /// total-volume task (`.volumeInSitting`, `.lifetimeVolume`,
    /// `.lifetimeRepetitions`) never marks: every lift of the matcher's
    /// family advances it, so the mark would lose its meaning. Every outing
    /// requirement is nil too — the rule is lift rows only.
    var advancementMatchers: [DiaryLiftMatcher]? {
        switch self {
        case .logLift(let matcher), .repetitionsInSet(let matcher, _), .holdSeconds(let matcher, _),
             .loadForRepetitions(let matcher, _, _), .addedLoadForRepetitions(let matcher, _, _),
             .estimatedMaxWithRepLimit(let matcher, _, _), .estimatedMax(let matcher, _), .distinctLifts(let matcher, _):
            [matcher]
        case .estimatedTotal(let matchers, _):
            matchers
        case .volumeInSitting, .lifetimeVolume, .lifetimeRepetitions,
             .logOuting, .logEachOuting, .outingDistance, .outingPace, .outingDuration, .outingAscent,
             .totalDistance, .totalDuration, .totalAscent, .ascentWithin, .weeksInARow:
            nil
        }
    }

    /// True only for `.distinctLifts`: the one requirement kind whose
    /// advancing set excludes every library template of a lift already
    /// counted towards it (`DiaryProgress.countedIdentities`, lift keys —
    /// owner decision, 28 Sep 2026), not merely the one template trained.
    /// Every other matcher-kind requirement has no such exclusion — a fresh
    /// set always moves its own number (a new best ratio, a longer hold),
    /// so a lift already trained still marks while the task stays open.
    var advancementExcludesCountedTemplates: Bool {
        if case .distinctLifts = self { return true }
        return false
    }
}

/// Which library templates would tick or advance an open diary task —
/// `app/sources/iOS/PhoneLogLiftsSection.swift`'s diary mark, and
/// `PhoneLiftRecordScreen`'s "Counts towards" list, both read this rather
/// than re-deriving the rule themselves.
public enum DiaryAdvancement {
    /// Per unfinished, non-struck task, the library template ids that would
    /// tick or advance it if trained. A task with no entry here — because
    /// its requirement kind is excluded, it is complete, it is struck, or
    /// nothing in `library` matches — marks nothing.
    public static func templateIDs(
        tasks: [DiaryTask], standings: [DiaryStanding], struckTaskIDs: Set<String>,
        library: [DiaryLibraryTemplate]
    ) -> [String: Set<String>] {
        guard !library.isEmpty else { return [:] }
        let standingByTask = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: Set<String>] = [:]
        for task in tasks {
            guard let matchers = task.requirement.advancementMatchers else { continue }
            guard let standing = standingByTask[task.id], standing.completion == nil else { continue }
            guard !struckTaskIDs.contains(task.id) else { continue }
            let excludesCounted = task.requirement.advancementExcludesCountedTemplates
            let alreadyCounted = excludesCounted ? (standing.progress?.countedIdentities ?? []) : []
            var ids = Set<String>()
            for template in library {
                guard matchers.contains(where: {
                    $0.matches(title: template.title, type: template.type,
                               primaryMuscleGroup: template.primaryMuscleGroup, isCustom: template.isCustom, templateID: template.id)
                }) else { continue }
                // Excludes the WHOLE lift a counted template belongs to
                // (its `LiftMovement` key), not just that one template id —
                // an untrained sibling variant of an already-counted lift
                // (a barbell version once the dumbbell one is logged) must
                // not still promise it would advance the task.
                if excludesCounted,
                   alreadyCounted.contains(LiftMovement.parse(title: template.title, templateType: template.type).key) {
                    continue
                }
                ids.insert(template.id)
            }
            guard !ids.isEmpty else { continue }
            result[task.id] = ids
        }
        return result
    }
}
