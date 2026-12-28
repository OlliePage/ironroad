import Foundation

/// What only this device knows about the workout just saved, taken before the
/// draft is removed.
public struct WorkoutFinishSummary: Codable, Equatable, Sendable {
    public let workoutID: String
    public let title: String
    public let minutes: Int
    public let sets: Int
    /// What the same routine paid last time. Nil when there was none.
    public let lastXP: Double?
    public let setsBeaten: Int
    /// The rows of the finish, from the top down.
    public let skills: [Skill]
    /// A run, row or ride inside it, which is paid as an award of its own.
    public let hasDistance: Bool

    public init(workoutID: String, title: String, minutes: Int, sets: Int, lastXP: Double?, setsBeaten: Int,
                skills: [Skill], hasDistance: Bool) {
        self.workoutID = workoutID
        self.title = title
        self.minutes = minutes
        self.sets = sets
        self.lastXP = lastXP
        self.setsBeaten = setsBeaten
        self.skills = skills
        self.hasDistance = hasDistance
    }

    /// A row that says what went up beside last time's has beaten it. Warm-ups are not counted.
    /// - Parameter figures: the ones the finish shows, where they are newer than the workout's own.
    public init(_ workout: LiveWorkout, finishedAt: Date, figures: TrainFiguresPayload? = nil) {
        let done = workout.blocks.filter { $0.loggedCount > 0 }
        let known = done.map { block in workout.figures.exercises.first { $0.templateID == block.templateID } }
        let seconds = workout.endedAt(finishedAt: finishedAt).timeIntervalSince(workout.startedAt(finishedAt: finishedAt))
        self.init(
            workoutID: LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased()), title: workout.title,
            minutes: max(1, Int((seconds / 60).rounded())), sets: workout.setsDone, lastXP: workout.lastXP,
            setsBeaten: zip(done, known).reduce(0) { count, exercise in
                guard let figures = exercise.1 else { return count }
                let rows = exercise.0.rows, sets = rows.map(\.set)
                return count + rows.indices.count { index in
                    rows[index].loggedAt != nil && !sets[index].isWarmUp && SetComparison.line(
                        sets[index], last: LastTime.set(index, of: sets, in: figures.lastSets), kind: figures.entryKind) != nil
                }
            },
            skills: Self.order(workout, figures ?? workout.figures), hasDistance: known.contains { $0?.entryKind == .distance })
    }

    /// The skills in the order the workout came to them: down its exercises, and
    /// each one's largest share first. A run, ride or row has no share here.
    public static func order(_ workout: LiveWorkout, _ figures: TrainFiguresPayload) -> [Skill] {
        var seen: Set<Skill> = []
        return workout.blocks.filter { $0.loggedCount > 0 }.flatMap { block in
            (figures.exercises.first { $0.templateID == block.templateID }?.shares ?? [])
                .sorted { $0.share > $1.share }.compactMap { Skill(rawValue: $0.skill) }
        }.filter { seen.insert($0).inserted }
    }
}

/// The small prizes under the skills. One that was not won is left out.
public enum FinishTile: Equatable, Sendable {
    case best(name: String, kilograms: Double)
    case bests(count: Int)
    case kinetics(Int64)
    case setsBeaten(Int)

    public static func tiles(_ outcome: WorkoutOutcomePayload, detail: WorkoutDetailPayload?,
                             summary: WorkoutFinishSummary?) -> [FinishTile] {
        var tiles: [FinishTile] = []
        let bests = detail?.presentableNewBests ?? []
        if bests.count == 1 {
            tiles.append(.best(name: bests[0].exercise.title, kilograms: bests[0].best.estimatedOneRepMaxKilograms))
        } else if bests.count > 1 {
            tiles.append(.bests(count: bests.count))
        }
        if let forged = outcome.kinetics?.forged, forged > 0 { tiles.append(.kinetics(forged)) }
        if let beaten = summary?.setsBeaten, beaten > 0 { tiles.append(.setsBeaten(beaten)) }
        return tiles
    }
}

/// A run, ride or row inside the workout. It is paid by itself, so its XP is in
/// neither the result's total nor the rows.
public struct FinishExtraLine: Equatable, Sendable {
    public let title: String
    public let xp: Double
    /// The exercise it was logged as, for its drawing.
    public let templateID: String?

    public init(title: String, xp: Double, templateID: String? = nil) {
        self.title = title
        self.xp = xp
        self.templateID = templateID
    }

    public static func lines(_ detail: WorkoutDetailPayload?) -> [FinishExtraLine] {
        (detail?.activities ?? []).compactMap { activity in
            let xp = activity.credited.reduce(0) { $0 + $1.xp }
            let exercise = detail?.exercises.first { $0.index == activity.hevyExerciseIndex }
            return xp >= 1 ? FinishExtraLine(title: activity.title, xp: xp, templateID: exercise?.templateID) : nil
        }
    }
}
