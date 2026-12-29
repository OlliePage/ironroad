import Foundation

/// What would tick an open diary task, for the half-height sheet its row
/// opens: an example the player can step, what counts, and which exercises.
/// Optional and additive on `DiaryTaskPayload`, like `advancingTemplateIDs`.
public struct DiaryGuidePayload: Codable, Sendable, Equatable {
    /// Nil where any set or outing will do, and where a task measured
    /// against body weight has no reading to work from.
    public let example: DiaryExample?
    /// What counts, in record-tier words.
    public let note: String?
    /// The player's best so far and how far short of the task it is. Nil
    /// where there is none, and from a server that predates it.
    public let shortfall: String?
    /// The names of library exercises that count, the player's own most
    /// recent first, and one for each lift where the task counts lifts.
    public let exercises: [String]
    /// How many more count beyond `exercises`.
    public let moreExercises: Int

    public init(example: DiaryExample?, note: String?, exercises: [String] = [],
                moreExercises: Int = 0, shortfall: String? = nil) {
        self.shortfall = shortfall
        self.example = example
        self.note = note
        self.exercises = exercises
        self.moreExercises = moreExercises
    }
}

/// Builds each open task's guide from the evidence the judge reads.
public enum DiaryGuides {
    /// The most exercises one task lists before "and N more".
    public static let maximumExercises = 8

    /// One guide per task that is not ticked, a struck one included: its
    /// evidence no longer counts, so something new has to.
    public static func guides(
        tasks: [DiaryTask],
        standings: [DiaryStanding],
        evidence: DiaryEvidence,
        library: [DiaryLibraryTemplate],
        rules: DiaryRules = .default
    ) -> [String: DiaryGuidePayload] {
        let standingByTask = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let history = PlayerHistory(evidence, rules: rules)
        var guides: [String: DiaryGuidePayload] = [:]
        for task in tasks {
            guard let standing = standingByTask[task.id], standing.completion == nil else { continue }
            guides[task.id] = GuideBuilder(requirement: task.requirement, progress: standing.progress,
                                           history: history, library: library, rules: rules).guide
        }
        return guides
    }
}

/// What a guide starts from: today's body weight and the player's latest
/// sets and outings, sorted once for the whole book.
private struct PlayerHistory {
    let bodyMass: Double?
    /// Working, sound sets, newest first.
    let sets: [DiarySetEvidence]
    let outings: [DiaryOutingEvidence]
    let lastDone: [String: Date]

    init(_ evidence: DiaryEvidence, rules: DiaryRules) {
        let reading = evidence.bodyMass(evidence.now)
        bodyMass = reading.flatMap { DiaryJudge.isVerified($0, at: evidence.now, rules: rules) ? $0.kilograms : nil }
        sets = evidence.sets.filter { rules.isWorking($0) && rules.isSound($0) }.sorted {
            ($0.occurredAt, $0.exerciseIndex, $0.setIndex) > ($1.occurredAt, $1.exerciseIndex, $1.setIndex)
        }
        outings = DiaryOutings.markingIndoorCopies(
            DiaryOutings.fromHevy(sets: evidence.sets, rules: rules) + evidence.healthOutings, rules: rules)
            .filter { DiaryOutings.isUsable($0) && rules.isPlausible($0) }
            .sorted { $0.endedAt > $1.endedAt }
        lastDone = Dictionary(sets.compactMap { set in set.templateID.map { ($0, set.occurredAt) } },
                              uniquingKeysWith: { newest, _ in newest })
    }
}

private struct GuideBuilder {
    let requirement: DiaryRequirement
    let progress: DiaryProgress?
    let history: PlayerHistory
    let library: [DiaryLibraryTemplate]
    let rules: DiaryRules

    /// Where a player with nothing to go on starts. Display only: none of
    /// these scores anything.
    private enum Opening {
        static let kilograms = 40.0
        /// One dumbbell, lighter than a loaded bar.
        static let dumbbellKilograms = 20.0
        static let repetitions = 10.0
        /// A plain working set, lighter than the two repetitions the
        /// estimate also allows.
        static let estimateRepetitions = 5.0
        static let metres = 5_000.0
        static let climb = 300.0
        static let minutes = 30.0
        /// Squat, bench press and deadlift, in the proportions the diaries'
        /// own single-lift goals use.
        static let shares = [4.0, 3.0, 5.0]
        static let climbsInAWindow = 3.0
        /// Plain lifts, listed before the rest by title, where the first can
        /// be an odd one or a much harder one ("Clap Push Ups").
        static let exercises = ["Bench Press (Barbell)", "Push Up", "Shoulder Press (Dumbbell)", "Dumbbell Row"]
    }

    private enum Step {
        static let kilograms = 2.5
        static let seconds = 5.0
        static let climb = 50.0
        static let minutes = 5.0
        static let clock = 15.0
    }

    var guide: DiaryGuidePayload {
        let listed = exercises
        return DiaryGuidePayload(
            example: example(with: listed.first), note: note,
            exercises: listed.prefix(DiaryGuides.maximumExercises).map(\.title),
            moreExercises: max(0, listed.count - DiaryGuides.maximumExercises), shortfall: progress?.shortfall)
    }

    // MARK: Exercises

    private var exercises: [DiaryLibraryTemplate] {
        let matchers = requirement.liftMatchers
        guard !matchers.isEmpty else { return [] }
        let listed = library.filter { template in
            matchers.contains {
                $0.matches(title: template.title, type: template.type, primaryMuscleGroup: template.primaryMuscleGroup,
                           isCustom: template.isCustom, templateID: template.id)
            }
        }.sorted { first, second in
            switch (history.lastDone[first.id], history.lastDone[second.id]) {
            case (let first?, let second?) where first != second: first > second
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): (openingRank(first), first.title) < (openingRank(second), second.title)
            default: first.title < second.title
            }
        }
        guard requirement.advancementExcludesCountedTemplates else { return listed }
        // The judge counts lifts, not exercises: one already counted is left
        // out, and each of the others is named once.
        var counted = progress?.countedIdentities ?? []
        return listed.filter { counted.insert(LiftMovement.parse(title: $0.title, templateType: $0.type).key).inserted }
    }

    private func openingRank(_ template: DiaryLibraryTemplate) -> Int {
        Opening.exercises.firstIndex(of: template.title) ?? Opening.exercises.count
    }

    // MARK: Notes

    private var note: String? {
        if needsBodyMass, history.bodyMass == nil { return DiaryCopy.addBodyWeight }
        switch requirement {
        case .logLift:
            return DiaryCopy.anyWorkingSet
        case .distinctLifts(_, let count):
            return DiaryCopy.moreLifts(count - (progress?.countedIdentities?.count ?? 0))
        case .repetitionsInSet:
            return DiaryCopy.noAddedWeight
        case .loadForRepetitions, .addedLoadForRepetitions, .estimatedMax, .estimatedMaxWithRepLimit:
            return history.bodyMass.map(DiaryCopy.fromBodyWeight)
        case .estimatedTotal:
            return history.bodyMass.map { "\(DiaryCopy.fromBodyWeight($0)) \(DiaryCopy.anyDays)" }
        case .holdSeconds, .ascentWithin, .weeksInARow:
            return nil
        case .volumeInSitting:
            return DiaryCopy.anyMix
        case .lifetimeVolume(_, let target):
            return "\(DiaryCopy.toGo(DiaryFormat.kilograms(DiaryFormat.unmet(left(of: target), goal: 0, step: 0.1)))) \(DiaryCopy.anyMix)"
        case .lifetimeRepetitions(_, let target):
            return "\(DiaryCopy.toGo(DiaryCopy.repetitions(DiaryFormat.unmet(left(of: target), goal: 0)))) \(DiaryCopy.anyMix)"
        case .logOuting:
            return DiaryCopy.anyLength
        case .logEachOuting(let groups):
            let logged = Set(progress?.counted ?? [])
            let left = groups.filter { group in !group.contains { logged.contains($0.summaryName) } }
            return DiaryCopy.stillToLog(left.map { DiaryCopy.list(ordered($0).map(\.summaryName), joining: "or") })
        case .outingDistance(let kinds, _), .outingPace(let kinds, _, _), .outingDuration(let kinds, _),
             .outingAscent(let kinds, _):
            return kinds.count > 1 ? DiaryCopy.allCount(ordered(kinds)) : nil
        case .totalDistance(let kinds, let target):
            let metres = left(of: target)
            return total(left: DiaryFormat.distance(metres: DiaryFormat.unmet(metres, goal: 0, step: metres < 1_000 ? 1 : 10)), kinds)
        case .totalDuration(let kinds, let target):
            return total(left: hoursOrMinutes(left(of: target)), kinds)
        case .totalAscent(let kinds, let target):
            return total(left: DiaryFormat.metres(DiaryFormat.unmet(left(of: target), goal: 0)), kinds)
        }
    }

    private func total(left: String, _ kinds: Set<DiaryOutingKind>) -> String {
        "\(DiaryCopy.toGo(left)) \(DiaryCopy.allCount(ordered(kinds)))"
    }

    /// Under an hour in whole minutes, rounded up so it never reads 0.
    private func hoursOrMinutes(_ seconds: Double) -> String {
        let minutes = (seconds / 60).rounded(.up)
        return minutes < 60 ? DiaryFormat.minutesWord(seconds: minutes * 60) : DiaryFormat.hoursWord(seconds: seconds)
    }

    private func ordered(_ kinds: Set<DiaryOutingKind>) -> [DiaryOutingKind] {
        DiaryOutingKind.allCases.filter(kinds.contains)
    }

    private var needsBodyMass: Bool {
        switch requirement {
        case .loadForRepetitions, .addedLoadForRepetitions, .estimatedMax, .estimatedMaxWithRepLimit, .estimatedTotal: true
        default: false
        }
    }

    // MARK: Examples

    /// `exercise` is the one the sheet names, so its weight and repetitions
    /// are that exercise's own.
    private func example(with exercise: DiaryLibraryTemplate?) -> DiaryExample? {
        switch requirement {
        case .logLift, .distinctLifts, .logOuting, .logEachOuting:
            return nil
        case .repetitionsInSet(_, let target):
            return DiaryExample(rule: .each, target: target, numbers: [repetitions(target, from: target)])
        case .loadForRepetitions(_, let ratio, let target):
            return load(ratio, repetitions: target, unit: .kilograms)
        case .addedLoadForRepetitions(_, let ratio, let target):
            return load(ratio, repetitions: target, unit: .addedKilograms)
        case .estimatedMax(_, let ratio):
            return estimate(ratio, names: [nil], maximumRepetitions: rules.maximumRepetitionsForEstimate)
        case .estimatedMaxWithRepLimit(_, let ratio, let limit):
            return estimate(ratio, names: [nil], maximumRepetitions: min(limit, rules.maximumRepetitionsForEstimate))
        case .estimatedTotal(let matchers, let ratio):
            return estimate(ratio, names: matchers.map { DiaryCopy.sentenceCase(DiaryCopy.totalLiftName($0.id)) },
                            maximumRepetitions: rules.maximumRepetitionsForEstimate)
        case .holdSeconds(_, let target):
            return DiaryExample(rule: .each, target: target, numbers: [.init(
                unit: .seconds, value: target, step: Step.seconds, minimum: target, maximum: rules.maximumOutingSeconds)])
        case .volumeInSitting(_, let target):
            return volume(target, with: exercise)
        case .lifetimeVolume(_, let target):
            return volume(left(of: target), with: exercise)
        case .lifetimeRepetitions(_, let target):
            let recent = latestSet(of: exercise) { positive($0.repetitions) != nil }
            let each = recent?.repetitions?.rounded(.down) ?? Opening.repetitions
            return product(left(of: target), [repetitions(max(1, each), from: 1)], times: .sets)
        case .outingDistance(let kinds, let target):
            return DiaryExample(rule: .each, target: target, numbers: [distance(target, from: target, kinds)])
        case .outingPace(let kinds, let target, let limit):
            return DiaryExample.pace(distance: distance(target, from: target, kinds), limitSeconds: limit,
                                     clockStep: Step.clock, fastestSeconds: (target / fastest(kinds)).rounded(.up))
        case .outingDuration(let kinds, let target):
            return DiaryExample(rule: .each, target: target / 60, numbers: [minutes(target / 60, from: target / 60, kinds)])
        case .outingAscent(_, let target):
            return DiaryExample(rule: .each, target: target, numbers: [climb(target, from: target)])
        case .totalDistance(let kinds, let target):
            let step = distance(0, from: 0, kinds).step
            let recent = recentOuting(kinds, \.distanceMetres).map { max(step, ($0 / step).rounded() * step) }
            return product(left(of: target), [distance(recent ?? Opening.metres, from: step, kinds)], times: .outings)
        case .totalDuration(let kinds, let target):
            let recent = recentOuting(kinds, { $0.durationSeconds / 60 }).map { max(Step.minutes, ($0 / Step.minutes).rounded() * Step.minutes) }
            return product(left(of: target) / 60, [minutes(recent ?? Opening.minutes, from: Step.minutes, kinds)], times: .sittings)
        case .totalAscent(let kinds, let target):
            let recent = recentOuting(kinds, \.ascentMetres).map { max(Step.climb, ($0 / Step.climb).rounded() * Step.climb) }
            return product(left(of: target), [climb(recent ?? Opening.climb, from: Step.climb)], times: .outings)
        case .ascentWithin(_, let target, _):
            let each = (target / Opening.climbsInAWindow / Step.climb).rounded(.up) * Step.climb
            return product(target, [climb(each, from: Step.climb)], times: .outings)
        case .weeksInARow(let kinds, let weeks, let minimum):
            return DiaryExample(rule: .each, target: Double(weeks), numbers: [
                minutes(minimum / 60, from: minimum / 60, kinds),
                .init(unit: .weeks, value: Double(weeks), step: 1, minimum: Double(weeks), maximum: Double(weeks))
            ])
        }
    }

    /// What a running total still needs. An open total is always short of
    /// its target, so this is never zero.
    private func left(of target: Double) -> Double { target - (progress?.achieved ?? 0) }

    private func positive(_ value: Double?) -> Double? {
        value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private func latestSet(of exercise: DiaryLibraryTemplate?, where isUsable: (DiarySetEvidence) -> Bool) -> DiarySetEvidence? {
        guard let exercise else { return nil }
        return history.sets.first { $0.templateID == exercise.id && isUsable($0) }
    }

    private func recentOuting(_ kinds: Set<DiaryOutingKind>, _ amount: (DiaryOutingEvidence) -> Double?) -> Double? {
        for outing in history.outings where kinds.contains(outing.kind) {
            if let value = positive(amount(outing)) { return value }
        }
        return nil
    }

    /// The lightest 2.5 kg step the judge accepts, which it asks as a ratio.
    private func load(_ ratio: Double, repetitions target: Double, unit: DiaryExample.Unit) -> DiaryExample? {
        guard let mass = history.bodyMass else { return nil }
        var lightest = max(1, (ratio * mass / Step.kilograms).rounded(.down) - 1) * Step.kilograms
        while lightest / mass < ratio { lightest += Step.kilograms }
        guard lightest <= rules.maximumSetKilograms else { return nil }
        return DiaryExample(rule: .each, target: ratio, numbers: [
            weight(lightest, from: lightest, unit: unit), repetitions(target, from: target)
        ])
    }

    /// One lift's weight, or several that add up, at five repetitions each.
    private func estimate(_ ratio: Double, names: [String?], maximumRepetitions: Double) -> DiaryExample? {
        guard let mass = history.bodyMass else { return nil }
        let bests = progress?.parts ?? []
        let shares: [Double]
        if names.count == 1 {
            shares = [1]
        } else if bests.count == names.count, bests.allSatisfy({ $0 > 0 }) {
            shares = bests
        } else if names.count == Opening.shares.count {
            shares = Opening.shares
        } else {
            shares = names.map { _ in 1 }
        }
        let each = min(Opening.estimateRepetitions, maximumRepetitions)
        let lifted = (try? LiftingXP.estimatedOneRepMax(weightKilograms: 1, repetitions: each)) ?? 1
        let together = ratio * mass / lifted
        let weights = zip(names, shares).map { name, share in
            let part = weight(together * share / shares.reduce(0, +), from: Step.kilograms, name: name)
            return part.at(part.nearestStep(to: part.value))
        }
        return DiaryExample(rule: .estimate, target: ratio, bodyMassKilograms: mass, numbers: weights + [
            .init(unit: .repetitions, value: each, step: 1, minimum: rules.minimumRepetitionsForEstimate,
                  maximum: maximumRepetitions)
        ]).settled()
    }

    private func volume(_ target: Double, with exercise: DiaryLibraryTemplate?) -> DiaryExample? {
        let recent = latestSet(of: exercise) { positive($0.weightKilograms) != nil && positive($0.repetitions) != nil }
        let isDumbbell = exercise?.title.contains("Dumbbell") ?? false
        let opening = isDumbbell ? Opening.dumbbellKilograms : Opening.kilograms
        return product(target, [
            weight(recent?.weightKilograms ?? opening, from: Step.kilograms),
            repetitions(recent?.repetitions ?? Opening.repetitions, from: 1)
        ], times: .sets)
    }

    /// `each` repeated as often as it takes to reach `target`.
    private func product(_ target: Double, _ each: [DiaryExample.Number], times unit: DiaryExample.Unit) -> DiaryExample? {
        DiaryExample(rule: .product, target: target, numbers: each + [
            .init(unit: unit, value: 1, step: 1, minimum: 1, maximum: 100_000)
        ]).settled()
    }

    private func weight(_ value: Double, from minimum: Double, unit: DiaryExample.Unit = .kilograms,
                        name: String? = nil) -> DiaryExample.Number {
        .init(unit: unit, name: name, value: value, step: Step.kilograms, minimum: min(value, minimum),
              maximum: rules.maximumSetKilograms)
    }

    private func repetitions(_ value: Double, from minimum: Double) -> DiaryExample.Number {
        .init(unit: .repetitions, value: value, step: 1, minimum: min(value, minimum), maximum: rules.maximumSetRepetitions)
    }

    private func minutes(_ value: Double, from minimum: Double, _ kinds: Set<DiaryOutingKind>) -> DiaryExample.Number {
        let longest = kinds.isSubset(of: DiaryOutingKind.mobility) ? rules.maximumMobilitySeconds : rules.maximumOutingSeconds
        return .init(unit: .minutes, value: value, step: Step.minutes, minimum: min(value, minimum), maximum: longest / 60)
    }

    private func climb(_ value: Double, from minimum: Double) -> DiaryExample.Number {
        .init(unit: .metresClimbed, value: value, step: Step.climb, minimum: min(value, minimum), maximum: rules.maximumAscentMetres)
    }

    /// Pools and rowing machines count in metres, everything else in
    /// kilometres, as the tasks themselves are worded.
    private func distance(_ value: Double, from minimum: Double, _ kinds: Set<DiaryOutingKind>) -> DiaryExample.Number {
        let inMetres = kinds.isSubset(of: [.swimming, .rowing])
        return .init(unit: inMetres ? .metres : .kilometres, value: value, step: inMetres ? 100 : 500,
                     minimum: min(value, minimum), maximum: rules.maximumOutingMetres)
    }

    /// The speed beyond which the judge treats an outing as misrecorded.
    private func fastest(_ kinds: Set<DiaryOutingKind>) -> Double {
        if kinds.contains(.cycling) { return rules.maximumCyclingMetresPerSecond }
        return kinds.isSubset(of: DiaryOutingKind.water) ? rules.maximumWaterMetresPerSecond : rules.maximumOnFootMetresPerSecond
    }
}

extension DiaryRequirement {
    /// The movements whose sets can tick this, none for an outing.
    var liftMatchers: [DiaryLiftMatcher] {
        switch self {
        case .volumeInSitting(let matcher, _), .lifetimeVolume(let matcher, _), .lifetimeRepetitions(let matcher, _):
            [matcher]
        default:
            advancementMatchers ?? []
        }
    }
}
