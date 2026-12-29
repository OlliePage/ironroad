import IronroadCore
import SwiftUI

/// A workout done before, or today's plan of a routine that has gone: what a
/// routine's page shows, with nothing on it to change.
struct PastWorkoutPage: View {
    let store: LiveWorkoutStore
    let page: TrainPlace.PastPage
    let button: RoutineButton
    let margin: CGFloat
    let press: (TrainStartPayload) -> Void
    let close: () -> Void

    @State private var read: RoutineStore.Page?
    @State private var opened: UUID?

    private let sizes = RoutineSizes.phone

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                RoutineBackButton(action: close)
                IronroadStyle.wordsText(read?.start.title ?? page.title, size: page.title.count > 24 ? 24 : 34)
                    .foregroundStyle(IronroadStyle.figure)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("train.past.name")
                Spacer(minLength: 0)
            }
            .frame(minHeight: 50)
            if let read {
                shown(read)
            } else if store.homeProblem != nil {
                TrainProblemNotice(store: store).frame(maxHeight: .infinity, alignment: .top)
            } else {
                ProgressView().tint(IronroadStyle.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
        // Again once the signal is back.
        .task(id: store.homeProblem == nil) {
            guard read == nil, let start = await store.read(page.start) else { return }
            read = store.routines.page(of: start)
        }
        .containerIdentifier("train.past")
    }

    @ViewBuilder
    private func shown(_ read: RoutineStore.Page) -> some View {
        HStack(spacing: 10) {
            RoutineSize(page: read, size: 20)
            Spacer(minLength: 0)
            if read.plan.total >= 0.5 { CountingXP(xp: read.plan.total, isPartial: read.plan.isPartial, unit: " XP", size: 28) }
        }
        ScrollView {
            VStack(spacing: sizes.gap) {
                ForEach(read.document.exercises) { exercise in row(RoutineExerciseFacts(exercise: exercise, page: read)) }
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 0, for: .scrollContent)
        Button(button.title) { press(read.start) }
            .buttonStyle(TrainStartButtonStyle(height: 60, text: 24))
            .modifier(WaitingButton(isBusy: button.isBusy))
            .accessibilityIdentifier("train.start")
    }

    /// A tap shows its sets, one line each.
    private func row(_ facts: RoutineExerciseFacts) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10), id = facts.exercise.id, isOpen = opened == id
        return VStack(spacing: 0) {
            RoutineExerciseRow(facts: facts, sizes: sizes, isLast: true) { opened = isOpen ? nil : id }
            if isOpen {
                VStack(spacing: 6) {
                    ForEach(Array(facts.exercise.sets.enumerated()), id: \.element.id) { index, planned in
                        HStack(spacing: 8) {
                            IronroadStyle.wordsText("\(index + 1)", size: 20).foregroundStyle(IronroadStyle.muted).frame(width: 34, alignment: .leading)
                            IronroadStyle.wordsText(WorkoutLogCopy.plan([planned.set], kind: facts.kind), size: 20).foregroundStyle(IronroadStyle.cream)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(EdgeInsets(top: 2, leading: 14, bottom: 12, trailing: 14))
            }
        }
        .background(isOpen ? TrainPalette.openCard : TrainPalette.card, in: shape)
        .overlay { shape.strokeBorder(TrainPalette.edge) }
    }
}
