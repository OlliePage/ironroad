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
        let rest = shown.rest.map { Rest(startedAt: $0.startedAt, endsAt: $0.endsAt, isOver: now >= $0.endsAt) }
        // Nothing has been earned by a hold that is still going on.
        let answer = workout.hold == nil ? lastAnswer(workout, reading) : nil
        return TrainPanelState(revision: revision, body: .lift(.init(next: nextSet(shown, picture), rest: rest, answer: answer)))
    }

    private static func nextSet(_ workout: LiveWorkout, _ picture: (String) -> String?) -> NextSet? {
        let page = LiveWorkoutPresentation(workout: workout, reading: nil, road: nil)
        guard let current = workout.current, let block = workout.block(current.block), let set = workout.row(current)?.set,
              let up = page.nextUp else { return nil }
        let kind = page.kind(block), isCounted = kind != .timed && kind != .distance
        // Body weight alone is no load to read.
        let hasLoad = kind != .bodyweight && !(isCounted && (set.weightKilograms ?? 0) == 0)
        return NextSet(
            rowID: current.row, name: up.name, setLabel: up.place ?? "", load: hasLoad ? WorkoutLogCopy.load(set, kind: kind) : nil,
            repetitions: isCounted ? page.aim(current) : nil, mostRepetitions: LiveWorkoutScorer.stripLength(workout, row: current),
            picture: picture(block.templateID), action: workout.isReadyToLog(current) ? .log : .open)
    }

    /// A lift never done before is paid as one sum, when its last set is in.
    private static func lastAnswer(_ workout: LiveWorkout, _ reading: LiveWorkoutScorer.Reading?) -> Answer? {
        let logged = workout.blocks.flatMap { block in block.rows.compactMap { row in row.loggedAt.map { (block: block.id, row: row.id, at: $0) } } }
        guard let last = logged.max(by: { $0.at < $1.at }) else { return nil }
        let xp: Double? = if case .xp(let xp)? = reading?.rows[last.row] { xp } else { reading?.sums[last.block] }
        return Answer(xp: xp.map { Int($0.rounded(.toNearestOrEven)) })
    }
}
