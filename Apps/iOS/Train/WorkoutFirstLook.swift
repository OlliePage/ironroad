import IronroadCore
import SwiftUI

/// The workout before a set can be logged (`TrainBuild.canLog`): its name, how
/// long it has gone on, and what is planned. The set table (`sh-train-set-table`)
/// takes this place once workouts can be saved.
struct WorkoutFirstLook: View {
    let workout: LiveWorkout
    let isInFront: Bool
    let isPad: Bool
    let contentPadding: CGFloat
    let shrink: () -> Void
    /// Nil where a workout can be logged, and so is not simply left.
    let leave: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // On iPad the page's own title says both, and any tab shrinks it.
            if !isPad { header }
            GeometryReader { proxy in
                let layout = TrainPageLayout.make(size: proxy.size)
                if let list = layout.exercises {
                    HStack(alignment: .top, spacing: layout.work.minX - list.maxX) {
                        VStack(spacing: 12) {
                            exercises
                            footLeave
                        }
                        .frame(width: list.width)
                        // Where the sets will be, so "here" is the place itself.
                        notice(size: 26).padding(.top, 8)
                    }
                } else {
                    VStack(spacing: 12) {
                        notice(size: isPad ? 24 : 20).padding(.top, isPad ? 0 : 8)
                        exercises
                        if isPad { footLeave }
                    }
                }
            }
            .padding(.horizontal, isPad ? contentPadding : 16)
            .padding(.bottom, isPad ? contentPadding : 0)
        }
        // Shrunk, it is still there to come back to, so it must not be found as open.
        .containerIdentifier(isInFront ? "train.workout" : "train.workout.shrunk")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: shrink) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 8, y: 8))
                    path.addLine(to: CGPoint(x: 16, y: 0))
                }
                .stroke(IronroadStyle.cream, lineWidth: 2.5)
                .frame(width: 16, height: 8)
                .padding(.leading, 8)
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.shrink")
            Spacer(minLength: 0)
            Text(workout.title)
                .font(IronroadStyle.gameFont(size: 26))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
            WorkoutClock(startedAt: workout.startedAt)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.muted)
                .fixedSize()
            Spacer(minLength: 0)
            if let leave {
                Button(action: leave) {
                    leaveWord.padding(.horizontal, 6).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier("train.leave")
            } else {
                // As wide as the chevron, so the title stands in the middle.
                Color.clear.frame(width: 44, height: 1)
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16)
    }

    private var leaveWord: some View {
        Text(WorkoutLogCopy.leave)
            .font(IronroadStyle.gameFont(size: 22))
            .foregroundStyle(IronroadStyle.figure)
    }

    /// iPad: where Finish will stand, under the exercises.
    @ViewBuilder
    private var footLeave: some View {
        if let leave {
            Button(action: leave) {
                leaveWord
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background {
                        RoundedRectangle(cornerRadius: 8).fill(TrainPalette.quiet)
                            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.quietEdge) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.leave")
        }
    }

    @ViewBuilder
    private func notice(size: CGFloat) -> some View {
        if leave != nil {
            Text(WorkoutLogCopy.firstLook)
                .font(IronroadStyle.gameFont(size: size))
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("train.first-look")
        }
    }

    private var exercises: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(workout.blocks) { block in
                    let kind = workout.figures.exercises.first { $0.templateID == block.templateID }?.entryKind
                    TrainPlainExercise(templateID: block.templateID, title: block.title,
                                       plan: WorkoutLogCopy.plan(block.rows.compactMap(\.target), kind: kind),
                                       isFirst: block.id == workout.blocks.first?.id)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

/// An exercise as facts, with no frame: a framed row in Train is one that can
/// be tapped, and until a set can be logged none of these can.
struct TrainPlainExercise: View {
    let templateID: String
    let title: String
    let plan: String
    let isFirst: Bool

    var body: some View {
        if !isFirst { TrainPalette.edge.frame(height: 1) }
        HStack(spacing: 12) {
            TrainExerciseArt(templateID: templateID).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.cream)
                Text(plan)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .containerIdentifier("train.exercise")
    }
}
