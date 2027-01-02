import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The server freezes only the figures needed to score the scheduled sets.
/// No future edit of the routine or player-provided forecast can change them.
struct RookContest: Codable {
    let figures: TrainFiguresPayload
    let baseline: [RookWager.Set]

    // Absent only for practice and historical 10-coin contracts.
    var dice: RookDice?
    var rolledXP: Int?
    var rolledLifts: [String: [RookLift]]?

    /// Require two other recent, separately logged sessions per lift.
    /// Reject unstable histories and price the weakest repeat of each lift.
    func corroborate(at date: Date, in db: Database, for user: UserID) throws -> Int {
        guard (2...24).contains(baseline.count), let scorer = LiveWorkoutScorer(figures) else {
            throw RookWagerError.unavailable
        }
        var floor = 0
        for (id, slots) in Dictionary(grouping: baseline, by: { $0.templateID }) {
            guard let last = figures.exercises.first(where: { $0.templateID == id })?.lastDoneAt else {
                throw RookWagerError.unavailable
            }
            let latest = try slots.reduce(0) { sum, slot in
                guard let lift = slot.lift else { throw RookWagerError.unavailable }
                let set = LoggedSet(kind: "normal", weightKilograms: lift.kilograms, repetitions: lift.reps)
                return sum + (try scorer.rivalXP([(id, set)]))
            }
            var minimum = latest
            var before = last.timeIntervalSince1970
            for _ in 0..<2 {
                let rows = try Row.fetchAll(db, sql: """
                    WITH prior AS (
                        SELECT w.user_id, w.workout_id, w.ended_at, e.exercise_index
                        FROM workout_log w JOIN workout_exercise e USING (user_id, workout_id)
                        WHERE w.user_id = ? AND e.template_id = ? AND w.deleted_at IS NULL
                          AND w.ended_at <= ? AND w.ended_at >= ?
                        ORDER BY w.ended_at DESC, w.workout_id, e.exercise_index LIMIT 1
                    )
                    SELECT ended_at, set_type, weight_kg, repetitions, is_scored
                    FROM prior JOIN workout_set USING (user_id, workout_id, exercise_index)
                    WHERE set_type != 'warmup' ORDER BY set_index LIMIT ?
                    """, arguments: [user.rawValue, id, before - 43_200, date.timeIntervalSince1970 - 42 * 86_400, slots.count])
                guard rows.count == slots.count, let first = rows.first else { throw RookWagerError.unavailable }
                before = first["ended_at"]
                var points = 0
                for row in rows {
                    guard row["set_type"] as String == "normal", row["is_scored"] as Bool,
                          let kg: Double = row["weight_kg"], kg >= 0.5, kg <= LoggedWorkoutLimits.kilograms,
                          let count: Double = row["repetitions"], let reps = Int(exactly: count),
                          (1...50).contains(reps) else { throw RookWagerError.unavailable }
                    let set = LoggedSet(kind: "normal", weightKilograms: kg, repetitions: reps)
                    points += try scorer.rivalXP([(id, set)])
                }
                guard abs(latest - points) * 100 <= 4 * latest else { throw RookWagerError.unavailable }
                minimum = min(minimum, points)
            }
            floor += minimum
        }
        return floor
    }

    mutating func price(at date: Date, conservativeXP: Int? = nil, meeting: RivalMatch? = nil) throws -> RookWager.Terms {
        // Corroboration above protects the human stake. Each opponent die
        // starts at the rival's previous performance on that same lift.
        var opponent = baseline
        if let meeting {
            guard meeting.turns.count == baseline.count else { throw RookWagerError.unavailable }
            opponent = try zip(baseline, meeting.turns).map { slot, turn in
                guard slot.templateID == turn.templateID else { throw RookWagerError.unavailable }
                return .init(templateID: slot.templateID, index: slot.index, lift: turn.baseline)
            }
        }
        guard let dice = RookDice(baseline: opponent, figures: figures, at: date, conservativeXP: conservativeXP) else {
            throw RookWagerError.unavailable
        }
        self.dice = dice
        return dice.terms
    }

    /// The same odds for as much as both purses bear.
    mutating func raise(yours: Int64, rooks: Int64) throws -> RookWager.Terms {
        dice?.raise(yours: yours, rooks: rooks)
        guard let dice else { throw RookWagerError.unavailable }
        return dice.terms
    }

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
    /// For practice only. Paid workouts use the frozen Normal dice.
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
        let sets = baseline.indices.compactMap { scheduled[$0] }
        if dice != nil {
            return try sets.reduce(0.0) { $0 + Double(try scorer.rivalXP([$1])) }
        }
        return try scorer.wagerXP(sets)
    }
}
