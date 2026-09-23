import Foundation

/// Hevy's built-in cardio exercises that count as outings, by exact title.
/// Hevy's library titles are the stable identity here, as they are for the
/// strength standards; the ids are pinned in `qa/fixtures`, not here.
enum DiaryOutingTemplates {
    enum Kind: Equatable {
        case fixed(DiaryOutingKind)
        /// A treadmill is a run or a walk depending on its pace.
        case treadmill
    }

    private static let byTitle: [String: (types: Set<String>, kind: Kind)] = [
        "running": (["distance_duration"], .fixed(.running)),
        "treadmill": (["distance_duration"], .treadmill),
        "walking": (["distance_duration"], .fixed(.walking)),
        "hiking": (["distance_duration"], .fixed(.hiking)),
        "swimming": (["distance_duration"], .fixed(.swimming)),
        "rowing machine": (["distance_duration"], .fixed(.rowing)),
        "yoga": (["duration"], .fixed(.yoga)),
        "pilates": (["duration"], .fixed(.pilates)),
        "stretching": (["duration"], .fixed(.stretching))
    ]

    static func kind(of set: DiarySetEvidence) -> Kind? {
        guard !set.isCustom, let type = set.templateType,
              let entry = byTitle[set.title.lowercased()],
              entry.types.contains(type)
        else { return nil }
        return entry.kind
    }
}

public enum DiaryOutings {

    /// Hevy cardio exercises as outings: one per workout and kind, working
    /// sets only, distance and duration summed.
    public static func fromHevy(sets: [DiarySetEvidence], rules: DiaryRules = .default) -> [DiaryOutingEvidence] {
        struct ExerciseKey: Hashable { let workout: String; let exercise: Int }
        struct Accumulated {
            var first: DiarySetEvidence
            var kind: DiaryOutingTemplates.Kind
            var metres: Double = 0
            var hasDistance = false
            var seconds: Double = 0
        }

        var exercises: [ExerciseKey: Accumulated] = [:]
        var exerciseOrder: [ExerciseKey] = []
        for set in sets where rules.isWorking(set) {
            guard let kind = DiaryOutingTemplates.kind(of: set) else { continue }
            let key = ExerciseKey(workout: set.workoutID, exercise: set.exerciseIndex)
            if exercises[key] == nil {
                exercises[key] = Accumulated(first: set, kind: kind)
                exerciseOrder.append(key)
            }
            if let metres = set.distanceMetres, metres.isFinite, metres > 0 {
                exercises[key]?.metres += metres
                exercises[key]?.hasDistance = true
            }
            if let seconds = set.durationSeconds, seconds.isFinite, seconds > 0 {
                exercises[key]?.seconds += seconds
            }
        }

        struct OutingKey: Hashable { let workout: String; let kind: DiaryOutingKind }
        var outings: [OutingKey: (first: DiarySetEvidence, metres: Double, hasDistance: Bool, seconds: Double)] = [:]
        var outingOrder: [OutingKey] = []
        for key in exerciseOrder {
            guard let exercise = exercises[key], exercise.seconds > 0 || exercise.hasDistance else { continue }
            let kind: DiaryOutingKind
            switch exercise.kind {
            case .fixed(let fixed):
                kind = fixed
            case .treadmill:
                let isRun = exercise.hasDistance && exercise.seconds > 0
                    && exercise.seconds / (exercise.metres / 1_000) <= rules.treadmillRunningSecondsPerKilometre
                kind = isRun ? .running : .walking
            }
            let outingKey = OutingKey(workout: key.workout, kind: kind)
            if var existing = outings[outingKey] {
                existing.metres += exercise.metres
                existing.hasDistance = existing.hasDistance || exercise.hasDistance
                existing.seconds += exercise.seconds
                outings[outingKey] = existing
            } else {
                outings[outingKey] = (exercise.first, exercise.metres, exercise.hasDistance, exercise.seconds)
                outingOrder.append(outingKey)
            }
        }

        return outingOrder.compactMap { key in
            guard let outing = outings[key] else { return nil }
            let end = outing.first.occurredAt
            let start = outing.first.startedAt ?? end.addingTimeInterval(-outing.seconds)
            return DiaryOutingEvidence(
                id: "hevy:\(key.workout):\(key.kind.rawValue)",
                source: .hevy,
                kind: key.kind,
                startedAt: min(start, end),
                endedAt: end,
                durationSeconds: outing.seconds,
                distanceMetres: outing.hasDistance ? outing.metres : nil,
                ascentMetres: nil
            )
        }
    }

    /// One activity counts once, but a Hevy outing is never merged with
    /// another Hevy outing: `fromHevy` already gives at most one outing per
    /// workout and kind, so two Hevy entries (a walk and a run inside the
    /// same session, say) are two different activities even when they share
    /// a family and fully overlap in time. Health outings first collapse
    /// among themselves — two apps recording one activity — then each
    /// collapsed Health outing joins at most one Hevy outing, which may
    /// absorb several (it-diaries, 2026-09-23; F1).
    public static func merged(_ outings: [DiaryOutingEvidence], rules: DiaryRules = .default) -> [DiaryOutingEvidence] {
        let usable = outings.filter(isUsable)
        let hevy = usable.filter { $0.source == .hevy }
        let health = usable.filter { $0.source == .health }.sorted {
            $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id < $1.id
        }

        // Health outings collapse among themselves first. Each joins the
        // first existing group whose *current survivor* it duplicates —
        // never a past member — so a chain of partial overlaps (A–B, B–C,
        // A and C apart) cannot pull C into A's group through B.
        var healthGroups: [[DiaryOutingEvidence]] = []
        var healthSurvivors: [DiaryOutingEvidence] = []
        for candidate in health {
            if let index = healthSurvivors.firstIndex(where: { isDuplicate($0, candidate, rules: rules) }) {
                healthGroups[index].append(candidate)
                healthSurvivors[index] = survivor(healthGroups[index])
            } else {
                healthGroups.append([candidate])
                healthSurvivors.append(candidate)
            }
        }

        // Each collapsed Health group then joins at most one Hevy outing:
        // among the Hevy outings it duplicates, prefer the same kind, then
        // the larger time overlap, then the smaller id. A Hevy outing may
        // absorb several Health groups.
        var absorbedByHevyID: [String: [DiaryOutingEvidence]] = [:]
        var unabsorbed: [[DiaryOutingEvidence]] = []
        for (index, group) in healthGroups.enumerated() {
            let candidateSurvivor = healthSurvivors[index]
            let candidates = hevy.filter { isDuplicate($0, candidateSurvivor, rules: rules) }
            if let chosen = bestHevyMatch(candidates, joining: candidateSurvivor) {
                absorbedByHevyID[chosen.id, default: []].append(contentsOf: group)
            } else {
                unabsorbed.append(group)
            }
        }

        let fromHevy = hevy.map { survivor([$0] + (absorbedByHevyID[$0.id] ?? [])) }
        let fromHealth = unabsorbed.map(survivor)
        return (fromHevy + fromHealth).sorted {
            $0.endedAt != $1.endedAt ? $0.endedAt < $1.endedAt : $0.id < $1.id
        }
    }

    /// The Hevy outing among `candidates` that `outing` should join: the
    /// same kind wins first, then the larger overlap, then the smaller id.
    private static func bestHevyMatch(_ candidates: [DiaryOutingEvidence], joining outing: DiaryOutingEvidence)
        -> DiaryOutingEvidence? {
        var best: DiaryOutingEvidence?
        var bestOverlap = 0.0
        for candidate in candidates {
            let overlap = overlapSeconds(candidate, outing)
            guard let current = best else {
                best = candidate
                bestOverlap = overlap
                continue
            }
            let candidateMatchesKind = candidate.kind == outing.kind
            let currentMatchesKind = current.kind == outing.kind
            let better: Bool
            if candidateMatchesKind != currentMatchesKind {
                better = candidateMatchesKind
            } else if overlap != bestOverlap {
                better = overlap > bestOverlap
            } else {
                better = candidate.id < current.id
            }
            if better {
                best = candidate
                bestOverlap = overlap
            }
        }
        return best
    }

    private static func isUsable(_ outing: DiaryOutingEvidence) -> Bool {
        outing.durationSeconds.isFinite && outing.durationSeconds >= 0
            && outing.startedAt <= outing.endedAt
    }

    private static func overlapSeconds(_ a: DiaryOutingEvidence, _ b: DiaryOutingEvidence) -> Double {
        max(0, min(a.endedAt, b.endedAt).timeIntervalSince(max(a.startedAt, b.startedAt)))
    }

    private static func isDuplicate(_ a: DiaryOutingEvidence, _ b: DiaryOutingEvidence, rules: DiaryRules) -> Bool {
        guard a.kind.family == b.kind.family else { return false }
        let spanA = a.endedAt.timeIntervalSince(a.startedAt)
        let spanB = b.endedAt.timeIntervalSince(b.startedAt)
        let shorter = min(spanA, spanB)
        guard shorter > 0 else { return false }
        return overlapSeconds(a, b) >= rules.duplicateOverlapFraction * shorter
    }

    private static func survivor(_ cluster: [DiaryOutingEvidence]) -> DiaryOutingEvidence {
        let best = cluster.max { lhs, rhs in
            let left = lhs.distanceMetres ?? -1
            let right = rhs.distanceMetres ?? -1
            if left != right { return left < right }
            if lhs.durationSeconds != rhs.durationSeconds { return lhs.durationSeconds < rhs.durationSeconds }
            return lhs.id > rhs.id
        } ?? cluster[0]
        let ascent = cluster.compactMap(\.ascentMetres).max()
        return DiaryOutingEvidence(
            id: best.id, source: best.source, kind: best.kind,
            startedAt: best.startedAt, endedAt: best.endedAt,
            durationSeconds: best.durationSeconds,
            distanceMetres: best.distanceMetres, ascentMetres: ascent
        )
    }
}
