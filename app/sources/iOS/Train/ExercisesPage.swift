import IronroadCore
import SwiftUI

/// Every exercise there is, from the end of TRAIN's ten, to do one as a whole workout.
struct EveryExercisePage: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let isPad: Bool
    let openWorkout: () -> Void

    private var records: Bool { store.home?.parts[.run] == true && place.run.source != nil }

    var body: some View {
        ExerciseListScreen(list: .init(choice: .only, workout: nil, exercises: store.exerciseList.exercises), store: store.exerciseList, place: place,
                           isPad: isPad, cancel: { place.isEveryExerciseOpen = false }, remove: {}, choose: { chosen in
            guard let one = chosen.first else { return }
            // A run is recorded as one, whichever list it was found in.
            if records, let kind = WorkoutRecordingKind(templateID: one.id) {
                place.isEveryExerciseOpen = false
                place.run.setUp(kind)
            } else {
                begin(one)
            }
        })
        .containerIdentifier("train.exercises.page")
    }

    @State private var isStarting = false

    private func begin(_ one: TrainExerciseListing) {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            guard (try? await store.start(only: one)) != nil, store.workout != nil else { return }
            place.isEveryExerciseOpen = false
            openWorkout()
        }
    }
}

/// On iPhone it has the screen, under a workout and a run. On iPad it is TRAIN's own (`TrainPage`).
struct ExercisesHost: ViewModifier {
    let store: LiveWorkoutStore
    let forecast: XPForecastPhoneStore?
    let place: TrainPlace
    let isPhone: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if isPhone, place.isFindingRoutine {
                        TrainRoutineSearch(store: store, place: place, forecast: forecast)
                            .transition(.move(edge: .trailing))
                    } else if isPhone, place.isEveryExerciseOpen {
                        EveryExercisePage(store: store, place: place, isPad: false) { place.isWorkoutOpen = true }
                            .padding(.top, 2)
                            .overlay(alignment: .bottom) { ExercisesProblem(store: store) }
                            .background { IronroadStyle.background.ignoresSafeArea() }
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeOut(duration: 0.26), value: place.isEveryExerciseOpen || place.isFindingRoutine)
                .onChange(of: isPhone) { _, phone in
                    if !phone { place.isFindingRoutine = false }
                }
            }
    }
}

/// Why a lift would not start, where the page's own title has no room to say it.
private struct ExercisesProblem: View {
    let store: LiveWorkoutStore

    var body: some View {
        if store.homeProblem != nil {
            TrainProblemNotice(store: store).padding(12)
                .background { RoundedRectangle(cornerRadius: 8).fill(TrainPalette.card).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) } }
                .padding(.bottom, 16)
        }
    }
}
