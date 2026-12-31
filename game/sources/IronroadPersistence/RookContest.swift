import Foundation
import IronroadCore
import IronroadServer

/// The server freezes only the figures needed to score the scheduled sets.
/// No future edit of the routine or player-provided forecast can change them.
struct RookContest: Codable {
    let figures: TrainFiguresPayload
    let baseline: [RookWager.Set]

    init(_ start: TrainStartPayload) throws {
        figures = start.figures
        var slots: [RookWager.Set] = []
        var seen = Set<String>()
        for exercise in start.exercises {
            let id = exercise.templateID
            guard seen.insert(id).inserted,
                  let known = figures.exercises.first(where: { $0.templateID == id }),
                  known.entryKind == .weighted, known.activity == nil, known.rollingBest != nil else {
                throw RookWagerError.unavailable
            }
            var index = 0
            for (position, target) in exercise.targets.enumerated() where !target.isWarmUp {
                guard target.kind == "normal",
                      let last = LastTime.set(position, of: exercise.targets, in: known.lastSets), last.kind == "normal",
                      let kg = last.weightKilograms, kg > 0, kg <= LoggedWorkoutLimits.kilograms,
                      let reps = last.repetitions, (1...50).contains(reps),
                      let weight = target.weightKilograms, abs(weight - kg) <= kg * 0.1 else {
                    throw RookWagerError.unavailable
                }
                slots.append(.init(templateID: id, index: index, lift: .init(kilograms: kg, reps: reps)))
                index += 1
            }
            guard index > 0 else { throw RookWagerError.unavailable }
        }
        baseline = slots
        guard (1...LoggedWorkoutLimits.sets).contains(slots.count), try score(slots) > 0 else {
            throw RookWagerError.unavailable
        }
    }

    /// One good or bad day affects all the lifts, then form and fatigue vary by set.
    /// The recent record shifts both the quoted stakes and the distribution of the draw.
    func draw(chance: Int) -> [RookWager.Set] {
        let day = Int.random(in: 0..<100)
        let form = day < 5 ? -25 : day >= 95 ? 25 : Int.random(in: -12...12)
        return baseline.map { slot in
            guard let last = slot.lift else { return slot }
            let roll = Int.random(in: 0..<100) + form + (50 - chance) - min(6, slot.index)
            let delta = roll < 25 ? -1 : roll >= 75 ? 1 : 0
            let lift = RookLift(kilograms: last.kilograms, reps: min(50, max(1, last.reps + delta)))
            return .init(templateID: slot.templateID, index: slot.index, lift: lift)
        }
    }

    func score(_ slots: [RookWager.Set]) throws -> Double {
        guard let scorer = LiveWorkoutScorer(figures) else { throw RookWagerError.unavailable }
        return try scorer.wagerXP(slots.map { slot in
            guard let lift = slot.lift else { throw RookWagerError.unavailable }
            return (slot.templateID, LoggedSet(kind: "normal", weightKilograms: lift.kilograms, repetitions: lift.reps))
        })
    }

    func score(_ submission: LoggedWorkoutSubmission) throws -> Double {
        guard let indices = submission.rookSlots, indices.count == submission.exercises.reduce(0, { $0 + $1.sets.count }),
              let scorer = LiveWorkoutScorer(figures) else { throw LoggedWorkoutError.invalid("rookSlots") }
        var scheduled: [Int: (String, LoggedSet)] = [:]
        var offset = 0
        for exercise in submission.exercises {
            for set in exercise.sets {
                let index = indices[offset]
                offset += 1
                if index == -1 { continue }
                guard baseline.indices.contains(index), baseline[index].templateID == exercise.templateID,
                      scheduled[index] == nil, set.kind == "normal", (set.weightKilograms ?? 0) > 0,
                      (set.repetitions ?? 0) > 0 else { throw LoggedWorkoutError.invalid("rookSlots") }
                scheduled[index] = (exercise.templateID, set)
            }
        }
        return try scorer.wagerXP(baseline.indices.compactMap { scheduled[$0] })
    }
}
