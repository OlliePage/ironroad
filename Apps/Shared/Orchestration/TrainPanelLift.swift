import Foundation
import IronroadCore

extension TrainPanelState {
    /// The panel of a lifting workout at `now`.
    ///
    /// A hold logs itself, so what follows it is known as it begins. The panel
    /// shows that: the next set, and the rest that will run once the hold ends.
    /// It is true during the hold and after it, with the app asleep all along.
    /// After the last hold nothing comes, and "All sets done" would be false
    /// while it is still held, so that one stays itself.
    static func lift(_ workout: LiveWorkout, reading: LiveWorkoutScorer.Reading?, revision: Int, now: Date,
                     picture: (String) -> String?) -> TrainPanelState {
        var shown = workout
        if let hold = workout.hold {
            var after = workout
            after.settleHold(now: hold.endsAt)
            if after.current != nil { shown = after }
        }
        let rest = shown.rest.map { rest in
            Rest(startedAt: rest.startedAt, endsAt: rest.endsAt, phase: now >= rest.endsAt ? .over : .running)
        }
        // Nothing has been earned by a hold that is still going on.
        let answer = workout.hold == nil ? lastAnswer(workout, reading) : nil
        let drawn = (shown.current?.block ?? lastLogged(shown)?.block).flatMap(shown.block)
        return TrainPanelState(revision: revision, body: .lift(.init(next: nextSet(shown), rest: rest, answer: answer,
                                                                     picture: drawn.flatMap { picture($0.templateID) })))
    }

    private static func nextSet(_ workout: LiveWorkout) -> NextSet? {
        let page = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil)
        guard let current = workout.current, let block = workout.block(current.block), let set = workout.row(current)?.set,
              let up = page.nextUp else { return nil }
        let kind = page.kind(block), isCounted = kind != .timed && kind != .distance
        // Body weight alone is no load to read.
        let hasLoad = kind != .bodyweight && !(isCounted && (set.weightKilograms ?? 0) == 0)
        // A hold's length reads as a clock, as the ring has it.
        let held = kind == .timed ? set.durationSeconds.map(WorkoutLogCopy.clock) : nil
        return NextSet(
            rowID: current.row, name: up.name, setLabel: up.place ?? "", count: count(block, current.row),
            load: held ?? (hasLoad ? WorkoutLogCopy.load(set, kind: kind) : nil),
            repetitions: isCounted ? page.aim(current) : nil, mostRepetitions: LiveWorkoutScorer.stripLength(workout, row: current),
            action: workout.isReadyToLog(current) ? .log : .open)
    }

    /// By the working sets, as `LiveWorkoutPresentation.place` counts them.
    private static func count(_ block: LiveWorkout.Block, _ row: UUID) -> String? {
        let working = block.rows.filter { !$0.set.isWarmUp }
        return working.firstIndex { $0.id == row }.map { WorkoutLogCopy.count($0 + 1, of: working.count) }
    }

    private static func lastLogged(_ workout: LiveWorkout) -> LiveWorkout.RowReference? {
        let logged = workout.blocks.flatMap { block in
            block.rows.compactMap { row in row.loggedAt.map { (row: LiveWorkout.RowReference(block: block.id, row: row.id), at: $0) } }
        }
        return logged.max { $0.at < $1.at }?.row
    }

    /// A lift never done before is paid as one sum, when its last set is in.
    private static func lastAnswer(_ workout: LiveWorkout, _ reading: LiveWorkoutScorer.Reading?) -> Answer? {
        guard let last = lastLogged(workout) else { return nil }
        let xp: Double? = if case .xp(let xp)? = reading?.rows[last.row] { xp } else { reading?.sums[last.block] }
        return Answer(xp: xp.map { Int($0.rounded(.toNearestOrEven)) }, record: record(workout, last))
    }

    /// Not only what was announced: with the app away nothing is, and here it is still to be read.
    private static func record(_ workout: LiveWorkout, _ row: LiveWorkout.RowReference) -> Record? {
        guard let block = workout.block(row.block), let line = LiveRecords(workout).line(for: row.row) else { return nil }
        let page = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil)
        return Record(name: page.name(block), text: WorkoutLogCopy.record(line))
    }
}
