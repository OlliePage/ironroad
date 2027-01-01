import Foundation

/// What a routine's own page says of it: what each set, each exercise and the
/// whole would pay if all of it were done as planned, by the scorer that pays
/// for a workout.
public struct RoutinePlan: Sendable {
    public let total: Double
    /// A set that will be done has no figure, for want of a weight or because
    /// only the server can say.
    public let isPartial: Bool
    /// What it raises, most first. With no XP to go by, how much of the work is
    /// each skill's, and every figure is nought.
    public let skills: [(skill: Skill, xp: Double)]

    private let sets: [UUID: Double]
    private let exercises: [UUID: Double]
    private let scorer: LiveWorkoutScorer?
    /// Every set done. Its blocks and rows have the document's own IDs.
    private let finished: LiveWorkout
    private let instant: Date
    /// The routine as a workout with nothing logged, for the list of exercises.
    public let workout: LiveWorkout
    private let unpriced: Set<String>

    /// `start` is the routine as START would begin it (`carrying`), and
    /// `unpriced` the exercises whose figures have not been read.
    public init(_ start: TrainStartPayload, document: RoutineDocument, unpriced: Set<String> = [], at instant: Date) {
        // A workout asks for its IDs in this order: an exercise, then its sets.
        var ids = document.exercises.flatMap { [$0.id] + $0.sets.map(\.id) }[...]
        let workout = LiveWorkout(start, id: UUID(), at: instant) { ids.popFirst() ?? UUID() }
        let scorer = LiveWorkoutScorer(start.figures)
        let finished = scorer?.finished(workout, at: instant) ?? workout
        let reading = try? scorer?.read(finished, at: instant, isFinishing: true)
        var sets: [UUID: Double] = [:], exercises: [UUID: Double] = [:], isPartial = false
        for exercise in document.exercises {
            if unpriced.contains(exercise.templateID) {
                isPartial = true
                continue
            }
            var paid = reading?.sums[exercise.id]
            for planned in exercise.sets {
                guard case .xp(let xp)? = reading?.rows[planned.id] else {
                    if reading?.sums[exercise.id] == nil, !planned.set.isWarmUp { isPartial = true }
                    continue
                }
                sets[planned.id] = xp
                paid = (paid ?? 0) + xp
            }
            if let paid, paid >= 0.5 { exercises[exercise.id] = paid }
        }
        (self.workout, self.unpriced) = (workout, unpriced)
        total = max(0, reading?.total ?? 0)
        self.isPartial = isPartial
        (self.sets, self.exercises, self.scorer, self.finished, self.instant) = (sets, exercises, scorer, finished, instant)
        let paid = (reading?.xpBySkill ?? [:]).filter { $0.value >= 0.5 }
        if paid.isEmpty {
            var work: [Skill: Double] = [:]
            for exercise in document.exercises {
                for share in start.figures.exercises.first(where: { $0.templateID == exercise.templateID })?.shares ?? [] {
                    if let skill = Skill(rawValue: share.skill) { work[skill, default: 0] += share.share * Double(exercise.sets.count) }
                }
            }
            skills = Self.sorted(work).map { ($0.key, 0) }
        } else {
            skills = Self.sorted(paid).map { ($0.key, $0.value) }
        }
    }

    private static func sorted(_ amounts: [Skill: Double]) -> [(key: Skill, value: Double)] {
        amounts.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
    }

    /// Nil where it cannot be said.
    public func xp(set id: UUID) -> Double? { sets[id] }
    public func xp(exercise id: UUID) -> Double? { exercises[id] }

    /// What the set would pay with each count from one up, in fives of seconds
    /// for a hold, beside the rest of the routine done as planned.
    public func strip(set: UUID, of exercise: UUID) -> [SetXP] {
        let row = LiveWorkout.RowReference(block: exercise, row: set)
        let steps = LiveWorkoutScorer.stripLength(finished, row: row)
        let isRead = finished.block(exercise).map { !unpriced.contains($0.templateID) } ?? false
        guard isRead, let strip = try? scorer?.strip(finished, row: row, through: steps, at: instant), strip.count == steps else {
            return Array(repeating: .waiting, count: steps)
        }
        return strip
    }
}

extension TrainStartPayload {
    /// The routine as its page shows it: with the weights START would offer. An
    /// older server sends no document, and then it is made from what START has.
    public var routine: RoutineDocument { document.map(filled) ?? asBegun }

    /// What START begins, set for set. A plan's changes for its day and a past
    /// workout's own sets are here, and not in `routine`.
    public var asBegun: RoutineDocument {
        RoutineDocument(id: routineID, title: title, createdAt: figures.player.instant, exercises: exercises.map {
            .init(templateID: $0.templateID, title: $0.title, notes: $0.notes, restSeconds: $0.restSeconds ?? LiveWorkout.usualRest,
                  supersetID: $0.supersetID, sets: $0.targets.map { .init(set: $0) })
        })
    }

    private func filled(_ document: RoutineDocument) -> RoutineDocument {
        var document = document
        for index in document.exercises.indices {
            let own = figures.exercises.first { $0.templateID == document.exercises[index].templateID }
            let weights = RoutineEdits.offered(document.exercises[index].sets, last: own?.lastSets ?? [], lastDoneAt: own?.lastDoneAt)
            for (place, weight) in weights.enumerated() {
                document.exercises[index].sets[place].set = document.exercises[index].sets[place].set.weighing(weight)
            }
        }
        return document
    }

    /// The same routine once it has been changed on this device.
    public func carrying(_ document: RoutineDocument) -> TrainStartPayload {
        let filled = filled(document)
        var result = TrainStartPayload(
            schemaVersion: schemaVersion, routineID: document.id, title: document.title,
            exercises: filled.exercises.map {
                .init(templateID: $0.templateID, title: $0.title, notes: $0.notes, supersetID: $0.supersetID, restSeconds: $0.restSeconds,
                      targets: $0.sets.map(\.set))
            },
            figures: figures, lastXP: lastXP, document: document, recentSeconds: recentSeconds, planID: planID)
        if let rivalLiftPlan, routineID == result.routineID, rivalLiftPlan.matches(result) {
            result.rivalLiftPlan = rivalLiftPlan
        }
        return result
    }
}

extension LoggedSet {
    /// Unlike `with`, it can take the weight away.
    fileprivate func weighing(_ kilograms: Double?) -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions, durationSeconds: durationSeconds, distanceMetres: distanceMetres)
    }
}
