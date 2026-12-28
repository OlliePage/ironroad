import IronroadCore
import SwiftUI

private struct WorkoutInstantKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    /// Set only while a board is photographed: every clock of the workout
    /// stands at this instant.
    var workoutInstant: Date? {
        get { self[WorkoutInstantKey.self] }
        set { self[WorkoutInstantKey.self] = newValue }
    }
}

/// How long the workout has gone on. Counted from its start, never added up, so
/// it is right after the app has been away.
struct WorkoutClock: View {
    let startedAt: Date
    @Environment(\.workoutInstant) private var still

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
            Text(WorkoutLogCopy.clock((still ?? timeline.date).timeIntervalSince(startedAt)))
        }
    }
}

/// A workout shrunk so that the rest of the app can be used: the exercise, the
/// set, and the rest or the run's clock while one goes. One tap brings the workout back.
struct LiveWorkoutBar: View {
    let workout: LiveWorkout
    let isPad: Bool
    /// The first look goes by the exercise's whole title, as its page does.
    let canLog: Bool
    let open: () -> Void
    @Environment(\.workoutInstant) private var still

    var body: some View {
        Button(action: open) {
            HStack(spacing: isPad ? 14 : 10) {
                TrainExerciseArt(templateID: block?.templateID)
                    .frame(width: isPad ? 48 : 40, height: isPad ? 48 : 40)
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(name, size: isPad ? 24 : 20)
                        .foregroundStyle(IronroadStyle.figure)
                    if let place {
                        Text(place)
                            .font(IronroadStyle.gameFont(size: isPad ? 20 : 17))
                            .foregroundStyle(IronroadStyle.cream)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let clock = workout.distanceClock {
                    TimelineView(.periodic(from: clock.startedAt, by: 1)) { timeline in
                        Text(WorkoutLogCopy.clock((still ?? timeline.date).timeIntervalSince(clock.startedAt)))
                            .font(IronroadStyle.gameFont(size: isPad ? 40 : 32))
                            .foregroundStyle(IronroadStyle.figure)
                            .fixedSize()
                            .accessibilityIdentifier("train.bar.clock")
                    }
                } else if let rest = workout.rest {
                    TimelineView(.periodic(from: rest.startedAt, by: 1)) { timeline in
                        let left = rest.endsAt.timeIntervalSince(still ?? timeline.date)
                        if left > 0 {
                            Text(WorkoutLogCopy.clock(left.rounded(.up)))
                                .font(IronroadStyle.gameFont(size: isPad ? 40 : 32))
                                .foregroundStyle(IronroadStyle.figure)
                                .fixedSize()
                                .accessibilityIdentifier("train.bar.rest")
                        }
                    }
                }
            }
            // 2 more than on the boards, whose insets start inside the border.
            .padding(.leading, isPad ? 18 : 10)
            .padding(.trailing, isPad ? 28 : 18)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: isPad ? 58 : 50)
            .background {
                // Round ends at its usual height, and the same corners when a long name makes it taller.
                let shape = RoundedRectangle(cornerRadius: isPad ? 29 : 25)
                shape.fill(TrainPalette.bar).overlay { shape.strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.bar")
    }

    /// Where the next set is, or the last exercise once every set is done.
    private var block: LiveWorkout.Block? { (workout.current?.block).flatMap(workout.block) ?? workout.blocks.last }

    private var page: LiveWorkoutPresentation { LiveWorkoutPresentation(workout: workout, reading: nil, road: nil) }
    private var name: String { block.map { canLog ? page.name($0) : $0.title } ?? workout.title }
    private var place: String? {
        canLog ? page.nextUp?.place : workout.current == nil ? nil : block.flatMap { LiveWorkoutPresentation.place(in: $0, kind: .weighted) }
    }
}
