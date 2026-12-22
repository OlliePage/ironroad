import Foundation

/// One line on a skill's "XP sources" page: where part of a workout skill
/// tile's XP came from.
public struct WorkoutSkillXPSource: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A Hevy exercise, with its matched activity receipt (if any) folded in.
        case exercise(index: Int, templateID: String?, setCount: Int)
        /// A Health activity that no exercise of this workout owns, or an
        /// Apple Health award from before activities were scored.
        case activity(id: String)
        /// The workout's muscle-memory bonus for this skill.
        case muscleMemory
    }

    public let kind: Kind
    public let title: String
    public let xp: Double
    /// Whole-number share of the skill's total; the shares of one page add to exactly 100.
    public fileprivate(set) var sharePercent: Int
    /// The whole XP this card shows. Rounded with the page's other cards so the
    /// cards add up to exactly the whole number on the tile (rounding each card
    /// alone can leave the list one or two XP off the tile).
    public fileprivate(set) var displayXP: Int = 0

    public var id: String {
        switch kind {
        case .exercise(let index, _, _): "exercise-\(index)"
        case .activity(let id): "activity-\(id)"
        case .muscleMemory: "muscle-memory"
        }
    }
}

/// The lines that add up to one skill tile on a workout page, largest first.
/// XP is taken as the server sent it (already after the workout's Energy
/// multiplier), so nothing is multiplied here. The total is what the tile
/// shows: `WorkoutSkillTileFigure.figures` over the merged split.
public struct WorkoutSkillXPSources: Equatable, Sendable {
    public let skill: Skill
    public let lines: [WorkoutSkillXPSource]
    public let totalXP: Double
    /// The whole number the tile shows, which the cards' `displayXP` add up to.
    public let displayTotalXP: Int
    public let contributingExercises: Int
    public let totalExercises: Int

    public init(detail: WorkoutDetailPayload, skill: Skill) {
        self.skill = skill
        self.totalExercises = detail.exercises.count

        func xp(_ attributions: [WorkoutXPAttributionPayload]) -> Double {
            attributions.filter { $0.skill == skill.rawValue }.reduce(0) { $0 + $1.xp }
        }

        let matched = ActivityReceiptMerging.byExerciseIndex(in: detail)
        let exerciseIndexes = Set(detail.exercises.map(\.index))

        // Ordered by rank: exercises by index, then unowned activities in
        // the order sent, then muscle memory. Equal XP keeps this order.
        var ranked: [WorkoutSkillXPSource] = []
        for exercise in detail.exercises {
            let receipt = matched[exercise.index]
            let earned = xp(exercise.attributions) + xp(receipt?.credited ?? [])
            guard earned > 0 else { continue }
            ranked.append(WorkoutSkillXPSource(
                kind: .exercise(index: exercise.index, templateID: exercise.templateID, setCount: exercise.sets.count),
                title: exercise.title, xp: earned, sharePercent: 0))
        }
        let contributing = ranked.count

        // A receipt no exercise page shows (no Hevy index, an index this
        // workout lacks, or a duplicate the page does not pick) is still in
        // the tile, so it gets a line of its own. So does the activity whose
        // own entry this is.
        for receipt in (detail.activities ?? []) + (detail.activity.map { [$0] } ?? []) {
            let shownOnExercise = receipt.hevyExerciseIndex.map {
                exerciseIndexes.contains($0) && matched[$0]?.activityID == receipt.activityID
            } ?? false
            guard !shownOnExercise else { continue }
            let credited = xp(receipt.credited)
            guard credited > 0 else { continue }
            ranked.append(WorkoutSkillXPSource(
                kind: .activity(id: receipt.activityID), title: receipt.title, xp: credited, sharePercent: 0))
        }

        // An older Health award has neither exercises nor a receipt, so what it
        // paid is its own line.
        if DerivedAwards.isDerivedAwardID(detail.id) {
            let awarded = xp(detail.attributions)
            if awarded > 0 {
                ranked.append(WorkoutSkillXPSource(
                    kind: .activity(id: detail.id), title: detail.title, xp: awarded, sharePercent: 0))
            }
        }

        // Muscle memory counts only on a skill that has a tile, as `figures` does.
        let tiled = ActivityReceiptMerging.mergedAttributions(detail.attributions, activities: detail.activities)
            .contains { $0.skill == skill.rawValue }
        if tiled {
            let bonus = xp((detail.bonusAttributions ?? []).filter { $0.xp > 0 })
            if bonus > 0 {
                ranked.append(WorkoutSkillXPSource(kind: .muscleMemory, title: "Muscle memory", xp: bonus, sharePercent: 0))
            }
        }

        // Stable sort: Swift's sort is stable from 5.0 in practice, but ties are
        // broken explicitly by the position above so it does not depend on that.
        let ordered = ranked.enumerated().sorted {
            $0.element.xp != $1.element.xp ? $0.element.xp > $1.element.xp : $0.offset < $1.offset
        }.map(\.element)

        let total = ordered.reduce(0) { $0 + $1.xp }
        self.totalXP = total
        self.contributingExercises = contributing
        // The tile rounds its own figure; the server keeps that figure equal to
        // the exercises' sum, so the cards are rounded to add up to it.
        let tile = WorkoutSkillTileFigure.figures(
            attributions: ActivityReceiptMerging.mergedAttributions(detail.attributions, activities: detail.activities),
            bonus: detail.bonusAttributions
        ).first { $0.attribution.skill == skill.rawValue }?.attribution.xp ?? total
        // Only a rounding-sized gap is absorbed. A frozen workout is not
        // reconciled server-side, so if its exercises and tile disagree by more,
        // the cards keep their own sum rather than showing XP no source earned.
        let target = abs(tile - total) < 1 ? tile : total
        let displayTotal = ordered.isEmpty ? 0 : Int(target.rounded(.toNearestOrEven))
        self.displayTotalXP = displayTotal
        let shares = total > 0 ? Self.apportion(ordered.map { $0.xp / total * 100 }, to: 100) : ordered.map { _ in 0 }
        let wholes = Self.apportion(ordered.map(\.xp), to: displayTotal)
        self.lines = ordered.indices.map { index in
            var line = ordered[index]
            line.sharePercent = shares[index]
            line.displayXP = wholes[index]
            return line
        }
    }

    /// Whether a skill's tile has anything to list, without building the page:
    /// an exercise, activity or older Health award crediting the skill, or its
    /// muscle-memory bonus.
    public static func hasSources(detail: WorkoutDetailPayload, skill: Skill) -> Bool {
        var credits = detail.exercises.flatMap(\.attributions)
        credits += (detail.activities ?? []).flatMap(\.credited)
        credits += detail.activity?.credited ?? []
        credits += detail.bonusAttributions ?? []
        if DerivedAwards.isDerivedAwardID(detail.id) { credits += detail.attributions }
        return credits.contains { $0.skill == skill.rawValue && $0.xp > 0 }
    }

    /// One exercise's per-skill figures as its cards on the skill pages show
    /// them, so the exercise's own page never reads one XP apart from the card
    /// that opened it (Ollie, 12 Oct 2026).
    public static func exerciseFigures(detail: WorkoutDetailPayload, exerciseIndex: Int) -> [WorkoutXPAttributionPayload] {
        Skill.allCases.compactMap { skill in
            WorkoutSkillXPSources(detail: detail, skill: skill).lines
                .first { if case .exercise(exerciseIndex, _, _) = $0.kind { true } else { false } }
                .map { WorkoutXPAttributionPayload(skill: skill, xp: Double($0.displayXP)) }
        }
    }

    /// Largest-remainder rounding: whole numbers that add to exactly `target`
    /// (rounding each value alone can give one or two too many or too few).
    /// Ties in the remainder go to the larger value, then the earlier line.
    static func apportion(_ values: [Double], to target: Int) -> [Int] {
        guard !values.isEmpty else { return [] }
        var wholes = values.map { Int($0.rounded(.down)) }
        let remainders = values.indices.map { values[$0] - Double(wholes[$0]) }
        let byRemainder = values.indices.sorted {
            if remainders[$0] != remainders[$1] { return remainders[$0] > remainders[$1] }
            if values[$0] != values[$1] { return values[$0] > values[$1] }
            return $0 < $1
        }
        var leftover = target - wholes.reduce(0, +)
        // Normally 0 ≤ leftover < count. A tile a fraction below the exercises'
        // sum (within the server's tolerance) can make it negative: take from
        // the smallest remainders first, never below zero.
        var cursor = 0
        while leftover > 0 {
            wholes[byRemainder[cursor % byRemainder.count]] += 1
            leftover -= 1
            cursor += 1
        }
        cursor = byRemainder.count - 1
        while leftover < 0, cursor >= 0 {
            let index = byRemainder[cursor]
            if wholes[index] > 0 { wholes[index] -= 1; leftover += 1 }
            cursor -= 1
        }
        return wholes
    }
}
