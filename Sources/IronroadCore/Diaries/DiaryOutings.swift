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

    /// One activity counts once. Outings of the same family whose spans
    /// overlap by at least `duplicateOverlapFraction` of the shorter span are
    /// merged into the one with the larger distance (else the longer
    /// duration, else the earlier id), keeping the larger ascent.
    public static func merged(_ outings: [DiaryOutingEvidence], rules: DiaryRules = .default) -> [DiaryOutingEvidence] {
        let ordered = outings.filter(isUsable).sorted {
            $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id < $1.id
        }
        var clusters: [[DiaryOutingEvidence]] = []
        for outing in ordered {
            if let index = clusters.firstIndex(where: { cluster in
                cluster.contains { isDuplicate($0, outing, rules: rules) }
            }) {
                clusters[index].append(outing)
            } else {
                clusters.append([outing])
            }
        }
        return clusters.map(survivor).sorted {
            $0.endedAt != $1.endedAt ? $0.endedAt < $1.endedAt : $0.id < $1.id
        }
    }

    private static func isUsable(_ outing: DiaryOutingEvidence) -> Bool {
        outing.durationSeconds.isFinite && outing.durationSeconds >= 0
            && outing.startedAt <= outing.endedAt
    }

    private static func isDuplicate(_ a: DiaryOutingEvidence, _ b: DiaryOutingEvidence, rules: DiaryRules) -> Bool {
        guard a.kind.family == b.kind.family else { return false }
        let spanA = a.endedAt.timeIntervalSince(a.startedAt)
        let spanB = b.endedAt.timeIntervalSince(b.startedAt)
        let shorter = min(spanA, spanB)
        guard shorter > 0 else { return false }
        let overlap = min(a.endedAt, b.endedAt).timeIntervalSince(max(a.startedAt, b.startedAt))
        return overlap >= rules.duplicateOverlapFraction * shorter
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
