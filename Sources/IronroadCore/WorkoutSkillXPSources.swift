import Foundation

/// One line on a skill's "XP sources" page: where part of a workout skill
/// tile's XP came from.
public struct WorkoutSkillXPSource: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A Hevy exercise, with its matched activity receipt (if any) folded in.
        case exercise(index: Int, templateID: String?, setCount: Int)
        /// A Health activity that no exercise of this workout owns.
        case activity(id: String)
        /// The workout's muscle-memory bonus for this skill.
        case muscleMemory
    }

    public let kind: Kind
    public let title: String
    public let xp: Double
    /// Whole-number share of the skill's total; the shares of one page add to exactly 100.
    public fileprivate(set) var sharePercent: Int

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
        // the tile, so it gets a line of its own.
        for receipt in detail.activities ?? [] {
            let shownOnExercise = receipt.hevyExerciseIndex.map {
                exerciseIndexes.contains($0) && matched[$0]?.activityID == receipt.activityID
            } ?? false
            guard !shownOnExercise else { continue }
            let credited = xp(receipt.credited)
            guard credited > 0 else { continue }
            ranked.append(WorkoutSkillXPSource(
                kind: .activity(id: receipt.activityID), title: receipt.title, xp: credited, sharePercent: 0))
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
        self.lines = Self.withShares(ordered, total: total)
    }

    /// Largest-remainder rounding, so the whole percentages add to exactly
    /// 100 (rounding each share alone can give 99 or 101). Ties in the
    /// remainder go to the larger source, then the earlier line.
    private static func withShares(_ lines: [WorkoutSkillXPSource], total: Double) -> [WorkoutSkillXPSource] {
        guard total > 0, !lines.isEmpty else { return lines }
        let exact = lines.map { $0.xp / total * 100 }
        var shares = exact.map { Int($0.rounded(.down)) }
        var leftover = 100 - shares.reduce(0, +)
        let byRemainder = exact.indices.sorted {
            let a = exact[$0] - Double(shares[$0]), b = exact[$1] - Double(shares[$1])
            return a != b ? a > b : $0 < $1
        }
        for index in byRemainder where leftover > 0 {
            shares[index] += 1
            leftover -= 1
        }
        return zip(lines, shares).map { line, share in
            var copy = line
            copy.sharePercent = share
            return copy
        }
    }
}
