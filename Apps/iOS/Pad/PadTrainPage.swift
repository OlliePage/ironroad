import IronroadCore
import SwiftUI

/// TRAIN on an iPad with room for two columns: every routine at the left, the
/// chosen one at the right. A tap on the card opens that routine's own page.
struct PadTrainPage: View {
    let home: TrainHomePayload
    let chosen: TrainRoutineCard?
    let opened: TrainStartPayload?
    let isRoutineOpen: Bool
    let canLog: Bool
    let snapshots: [SkillSnapshot]
    let layout: TrainPageLayout
    let start: (String) -> Void
    let choose: (String) -> Void
    let open: (String) -> Void

    private let sizes = TrainSizes.pad

    var body: some View {
        HStack(alignment: .top, spacing: layout.work.minX - (layout.exercises?.maxX ?? 0)) {
            Group {
                if isRoutineOpen, let chosen {
                    PadRoutineExercises(routine: opened?.routineID == chosen.routineID ? opened : nil, canLog: canLog,
                                        start: { start(chosen.routineID) })
                } else {
                    ScrollView {
                        TrainRoutineList(routines: home.routines, chosenID: chosen?.routineID, isEmpty: home.routines.isEmpty,
                                         sizes: sizes, choose: choose)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(width: layout.exercises?.width)
            if isRoutineOpen {
                // The list of every exercise comes here (`sh-train-any-exercise`).
                Color.clear
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let chosen {
                            TrainRoutineBigCard(card: chosen, sizes: sizes, start: { start(chosen.routineID) },
                                                open: { open(chosen.routineID) })
                            TrainInReach(levels: chosen.inReach, snapshots: snapshots, sizes: sizes)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

/// A routine's exercises down the left of its page, with START at the foot.
private struct PadRoutineExercises: View {
    let routine: TrainStartPayload?
    let canLog: Bool
    let start: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: canLog ? 8 : 0) {
                    ForEach(Array((routine?.exercises ?? []).enumerated()), id: \.offset) { index, exercise in
                        let kind = routine?.figures.exercises.first { $0.templateID == exercise.templateID }?.entryKind
                        let plan = WorkoutLogCopy.plan(exercise.targets, kind: kind)
                        if canLog {
                            row(exercise, plan: plan, isFirst: index == 0)
                        } else {
                            TrainPlainExercise(templateID: exercise.templateID, title: exercise.title, plan: plan, isFirst: index == 0)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            Button(WorkoutLogCopy.start, action: start)
                .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
                .accessibilityIdentifier("train.start")
        }
        .containerIdentifier("train.routine-page")
    }

    private func row(_ exercise: TrainStartPayload.Exercise, plan: String, isFirst: Bool) -> some View {
        HStack(spacing: 10) {
            TrainExerciseArt(templateID: exercise.templateID).frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.title)
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(isFirst ? IronroadStyle.figure : IronroadStyle.cream)
                Text(plan)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 7, leading: 6, bottom: 7, trailing: 12))
        .frame(minHeight: 76)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(isFirst ? TrainPalette.chosenRow : TrainPalette.row)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isFirst ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isFirst ? 2 : 1)
                }
        }
    }
}
