import IronroadCore
import SwiftUI

/// TRAIN on an iPad with room for two columns: every routine at the left, the
/// chosen one at the right. A tap on the card opens that routine's own page.
struct PadTrainPage: View {
    let home: TrainHomePayload
    let chosen: TrainRoutineCard?
    let opened: TrainStartPayload?
    let plan: LiveWorkoutPresentation?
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
                    PadRoutineExercises(routine: opened?.routineID == chosen.routineID ? opened : nil, plan: plan, canLog: canLog,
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

/// A routine's exercises down the left of its page, each with what it would
/// pay, then what the whole session would, with START at the foot.
private struct PadRoutineExercises: View {
    let routine: TrainStartPayload?
    let plan: LiveWorkoutPresentation?
    let canLog: Bool
    let start: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: canLog ? 8 : 0) {
                    if let routine {
                        ForEach(Array(routine.exercises.enumerated()), id: \.offset) { index, exercise in
                            row(exercise, of: routine, at: index)
                        }
                        if let road = plan?.road { SessionPays(road: road) }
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

    @ViewBuilder
    private func row(_ exercise: TrainStartPayload.Exercise, of routine: TrainStartPayload, at index: Int) -> some View {
        let kind = routine.figures.exercises.first { $0.templateID == exercise.templateID }?.entryKind
        let facts = WorkoutLogCopy.plan(exercise.targets, kind: kind), block = plan?.workout.blocks[index]
        if canLog {
            PadExerciseRow(templateID: exercise.templateID, name: block.flatMap { plan?.name($0) } ?? exercise.title,
                           facts: IronroadStyle.wordsText(facts, size: 17), xp: block.flatMap { plan?.toCome($0) }, isInFront: index == 0)
        } else {
            TrainPlainExercise(templateID: exercise.templateID, title: exercise.title, plan: facts, isFirst: index == 0)
        }
    }
}

/// What a routine done as planned would pay, and to which skills.
private struct SessionPays: View {
    let road: LiveWorkoutScorer.Road

    var body: some View {
        let skills = road.xpBySkill.filter { $0.value >= 0.5 }.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
        let most = skills.first?.value ?? 1
        VStack(spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                Text(WorkoutLogCopy.sessionPays)
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 8)
                figure(road.total, size: 30)
            }
            ForEach(skills, id: \.key) { skill, xp in
                HStack(spacing: 10) {
                    SkillIcon(skill: skill).frame(width: 38, height: 38)
                    VStack(spacing: 4) {
                        HStack(alignment: .lastTextBaseline) {
                            Text(skill.displayName)
                                .font(IronroadStyle.gameFont(size: 20))
                                .foregroundStyle(IronroadStyle.cream)
                            Spacer(minLength: 8)
                            figure(xp, size: 20)
                        }
                        GeometryReader { proxy in
                            Capsule().fill(TrainPalette.roadGround)
                            Capsule().fill(IronroadStyle.figure).frame(width: proxy.size.width * xp / most)
                        }
                        .frame(height: 8)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
        .background {
            let shape = RoundedRectangle(cornerRadius: 8)
            shape.fill(TrainPalette.row).overlay { shape.strokeBorder(TrainPalette.edge) }
        }
        .containerIdentifier("train.session-pays")
    }

    private func figure(_ xp: Double, size: CGFloat) -> some View {
        IronroadStyle.numberText(XPFormat.whole(xp), size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
            .fixedSize()
    }
}
