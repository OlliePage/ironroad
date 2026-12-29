import Foundation

/// Hevy's built-in cardio exercises that count as outings, by exact title.
/// Hevy's library titles are the stable identity here, as they are for the
/// strength standards; the ids are pinned in `tools/qa/fixtures`, not here.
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
        "stretching": (["duration"], .fixed(.stretching)),
        "cycling": (["distance_duration"], .fixed(.cycling)),
        "recumbent bike": (["distance_duration"], .fixed(.indoorCycling)),
        "spinning": (["duration"], .fixed(.indoorCycling))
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

    /// The sitting one mindful-minutes award was paid for. The phone sends
    /// no minutes, only the XP it worked out from them, so they come back by
    /// dividing by the rate of the version it priced them with. These are
    /// credited minutes: exact for a day's first hour, fewer after it, never
    /// more than the sitting lasted. Nil for an award with no XP to divide,
    /// or priced by a version this build does not know.
    public static func mindfulSitting(
        awardID: String, xp: Double, endedAt: Date, formulaVersion: Int
    ) -> DiaryOutingEvidence? {
        guard DerivedAwards.isDerivedAwardID(awardID),
              let version = ScoringVersion.supported(id: formulaVersion) else { return nil }
        // To the millisecond: an award is the difference between two points
        // on the day's curve, and the hair of rounding that leaves would turn
        // a ten-minute sitting into 9 minutes 59.9999.
        let seconds = (xp / version.cardio.prayerXPPerMinute * 60_000).rounded() / 1_000
        guard seconds.isFinite, seconds > 0 else { return nil }
        return DiaryOutingEvidence(
            id: String(awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count)),
            source: .health, kind: .mindful,
            startedAt: endedAt.addingTimeInterval(-seconds), endedAt: endedAt,
            durationSeconds: seconds, distanceMetres: nil, ascentMetres: nil)
    }

    /// Hevy cardio exercises as outings: one per workout and kind, working
    /// sound sets only (`rules.isSound`, the same bound the lift sets use —
    /// otherwise an absurd Hevy value permanently ticks a distance, pace or
    /// total task; it-diaries, 2026-09-23; R2), distance and duration summed.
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
        for set in sets where rules.isWorking(set) && rules.isSound(set) {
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

    /// Every copy of a ride Health marks as indoor, read as an indoor ride.
    /// Hevy's Cycling cannot say where the bike stood, and a second app may
    /// leave Health's mark off, so an unmarked copy would bring back the very
    /// distance and climb the marked one drops. Copy by copy, before anything
    /// is judged or grouped. A copy keeps its id, so a strike on it holds.
    ///
    /// Two outings are copies as they are anywhere here (`isDuplicate`), and
    /// the marked records must also cover `duplicateOverlapFraction` of the
    /// copy's own riding time: a stored outing is never taken back, so a
    /// minute recorded as indoor by mistake must not strip a whole ride on
    /// the road. A ride logged by distance alone is given the least time that
    /// distance could have taken. Only Health's mark counts. A Hevy entry
    /// spans its workout, so a gym bike in it says nothing about the ride home.
    static func markingIndoorCopies(_ outings: [DiaryOutingEvidence], rules: DiaryRules) -> [DiaryOutingEvidence] {
        let indoors = outings.filter { $0.source == .health && $0.kind == .indoorCycling && isUsable($0) }
            .sorted { $0.startedAt < $1.startedAt }
        guard !indoors.isEmpty else { return outings }
        return outings.map { ride in
            guard ride.kind == .cycling else { return ride }
            // The time covered, not the records added up: two apps may each
            // have marked the same hour.
            var covered = 0.0
            var reached = ride.startedAt
            for indoor in indoors where isDuplicate(indoor, ride, rules: rules) {
                covered += max(0, min(indoor.endedAt, ride.endedAt).timeIntervalSince(max(indoor.startedAt, reached)))
                reached = max(reached, indoor.endedAt)
            }
            let ridden = ride.durationSeconds > 0
                ? ride.durationSeconds : (ride.distanceMetres ?? 0) / rules.maximumCyclingMetresPerSecond
            guard covered > 0, covered >= rules.duplicateOverlapFraction * ridden else { return ride }
            return DiaryOutingEvidence(
                id: ride.id, source: ride.source, kind: .indoorCycling,
                startedAt: ride.startedAt, endedAt: ride.endedAt,
                durationSeconds: ride.durationSeconds, distanceMetres: nil, ascentMetres: nil)
        }
    }

    /// Duplicates only matter when outings are added together (R1 ruling,
    /// it-diaries, 2026-09-23, replacing F1's merge). A presence or
    /// single-outing requirement reads every recorded outing raw, with no
    /// de-duplication at all — `fromHevy(sets:rules:)` plus every Health
    /// outing, simply concatenated; a second copy of one activity cannot
    /// make "one outing reached X" truer than the best single copy. Only an
    /// aggregate requirement (a running total, a window, a streak) needs
    /// `groups`, below: linking a Health outing to every Hevy outing it
    /// could be a copy of, so a real second activity that only shares a
    /// Hevy workout's time window is never mistaken for the same one.
    ///
    /// Groups a flat list of Hevy and Health outings for an aggregate
    /// requirement: Health outings first collapse among themselves — two
    /// apps recording one activity — exactly as before (sort by start then
    /// id; each candidate joins the first existing group whose *current
    /// survivor* it duplicates, never a past member, so a chain of partial
    /// overlaps cannot pull two genuinely separate outings together; the
    /// survivor is the larger distance, else longer duration, else smaller
    /// id, with ascent the maximum). Each collapsed Health activity — one
    /// node now, carrying its survivor's numbers — then links to *every*
    /// Hevy outing of the same family it duplicates (never to another Hevy
    /// outing directly). A group is a connected component of Hevy outings
    /// and collapsed Health activities joined by those links; an unlinked
    /// outing is a group of one. Linking to every match, not just the best
    /// one, is what fixes F1's over-count and lost-kind bugs: a Watch run
    /// spanning a Hevy walk-then-run workout now links both Hevy outings
    /// into one group instead of absorbing only the closer kind match.
    static func groups(_ outings: [DiaryOutingEvidence], rules: DiaryRules = .default) -> [DiaryOutingGroup] {
        let usable = outings.filter(isUsable)
        let hevy = usable.filter { $0.source == .hevy }
        let health = usable.filter { $0.source == .health }.sorted {
            $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id < $1.id
        }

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

        // Union-find over Hevy outings (indices 0..<hevy.count) and
        // collapsed Health activities (indices hevy.count...), linked
        // wherever a Health survivor duplicates a Hevy outing.
        let nodes = hevy + healthSurvivors
        var parent = Array(nodes.indices)
        func find(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { parent[index] = parent[parent[index]]; index = parent[index] }
            return index
        }
        func union(_ a: Int, _ b: Int) {
            let rootA = find(a), rootB = find(b)
            if rootA != rootB { parent[Swift.max(rootA, rootB)] = Swift.min(rootA, rootB) }
        }
        for (healthOffset, healthSurvivor) in healthSurvivors.enumerated() {
            for (hevyIndex, hevyOuting) in hevy.enumerated() where isDuplicate(hevyOuting, healthSurvivor, rules: rules) {
                union(hevy.count + healthOffset, hevyIndex)
            }
        }

        // Every id folded into each node: a Hevy outing contributes only its
        // own id; a collapsed Health activity contributes every id in its
        // whole duplicate cluster (`healthGroups`), not just its current
        // survivor's — a strike named against a copy that later loses the
        // survivor election to a better one must still hold (fix round 1,
        // it-diaries, 2026-09-23: evidence identity is the activity, not the
        // recording).
        let foldedByNode: [Set<String>] = hevy.map { Set([$0.id]) } + healthGroups.map { Set($0.map(\.id)) }

        var membersByRoot: [Int: [DiaryOutingEvidence]] = [:]
        var foldedByRoot: [Int: Set<String>] = [:]
        for index in nodes.indices {
            let root = find(index)
            membersByRoot[root, default: []].append(nodes[index])
            foldedByRoot[root, default: []].formUnion(foldedByNode[index])
        }
        // `foldedByRoot[root]` is always present here: both dictionaries are
        // filled from the very same `nodes.indices` loop above, for the very
        // same `root` each time, so every key of `membersByRoot` is also a
        // key of `foldedByRoot`.
        return membersByRoot.map { root, members in
            DiaryOutingGroup(members: members, foldedIDs: foldedByRoot[root]!)
        }.sorted {
            $0.endedAt != $1.endedAt ? $0.endedAt < $1.endedAt : $0.id < $1.id
        }
    }

    /// Sound enough to consider at all — a finite, non-negative duration
    /// and a start on or before its end. Shared by `groups` and by
    /// `DiaryJudge`'s raw (undeduplicated) outing list.
    static func isUsable(_ outing: DiaryOutingEvidence) -> Bool {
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

/// One connected component from `DiaryOutings.groups`: Hevy outings and
/// collapsed Health activities that duplicate-link into a single stretch of
/// activity. Members on one side are always distinct activities (separate
/// Hevy exercises; already-collapsed Health activities), and both sides
/// measure the same stretch of time, so for any kind set the larger side
/// total is the best measure of it without double counting (R1 ruling,
/// it-diaries, 2026-09-23).
struct DiaryOutingGroup: Sendable, Equatable {
    let members: [DiaryOutingEvidence]
    let startedAt: Date
    let endedAt: Date
    /// The id of the member that ends last (ties: the smaller id).
    let id: String
    /// Every outing id `DiaryOutings.groups` folded into this group: each
    /// Hevy member's own id, and — for a Health member, already collapsed to
    /// one survivor per duplicate cluster — every id in that whole cluster,
    /// not just the survivor's. Always a superset of `members.map(\.id)`, and
    /// always contains `id`. This is what a strike expands a ref through, so
    /// naming any one copy of an activity holds even once a better copy
    /// takes over as survivor (fix round 1, it-diaries, 2026-09-23).
    let foldedIDs: Set<String>

    init(members: [DiaryOutingEvidence], foldedIDs: Set<String>) {
        self.members = members
        self.foldedIDs = foldedIDs
        self.startedAt = members.map(\.startedAt).min() ?? .distantPast
        let last = members.max { lhs, rhs in
            lhs.endedAt != rhs.endedAt ? lhs.endedAt < rhs.endedAt : lhs.id > rhs.id
        }
        self.endedAt = last?.endedAt ?? .distantPast
        self.id = last?.id ?? ""
    }

    /// `max(Σ Hevy members of a kind in `kinds`, Σ Health members of a kind
    /// in `kinds`)`, a missing value counting as 0 within a side's sum. nil
    /// only when every member counted towards `kinds` has none at all.
    func distanceMetres(for kinds: Set<DiaryOutingKind>) -> Double? { amount(for: kinds, measure: \.distanceMetres) }

    /// Same rule as `distanceMetres(for:)`.
    func ascentMetres(for kinds: Set<DiaryOutingKind>) -> Double? { amount(for: kinds, measure: \.ascentMetres) }

    /// Duration is never optional on a `DiaryOutingEvidence`, so this is
    /// never nil: `max(Σ Hevy, Σ Health)` over members of a kind in `kinds`,
    /// 0 when the group has none.
    func durationSeconds(for kinds: Set<DiaryOutingKind>) -> Double {
        let relevant = members.filter { kinds.contains($0.kind) }
        let hevySum = relevant.filter { $0.source == .hevy }.reduce(0.0) { $0 + $1.durationSeconds }
        let healthSum = relevant.filter { $0.source == .health }.reduce(0.0) { $0 + $1.durationSeconds }
        return Swift.max(hevySum, healthSum)
    }

    private func amount(for kinds: Set<DiaryOutingKind>, measure: KeyPath<DiaryOutingEvidence, Double?>) -> Double? {
        let relevant = members.filter { kinds.contains($0.kind) }
        guard relevant.contains(where: { $0[keyPath: measure] != nil }) else { return nil }
        let hevySum = relevant.filter { $0.source == .hevy }.reduce(0.0) { $0 + ($1[keyPath: measure] ?? 0) }
        let healthSum = relevant.filter { $0.source == .health }.reduce(0.0) { $0 + ($1[keyPath: measure] ?? 0) }
        return Swift.max(hevySum, healthSum)
    }
}
