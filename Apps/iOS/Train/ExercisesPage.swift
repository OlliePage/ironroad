import IronroadCore
import SwiftUI

/// Exercises, from TRAIN: the ten there are to record, and every other to do as
/// a whole workout. On an iPad with room the one chosen is open beside them.
struct ExercisesPage: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let isPad: Bool
    let openWorkout: () -> Void

    private var desk: RunDesk { place.run }
    private var records: Bool { store.home?.parts[.run] == true && desk.source != nil }
    /// Switched on for each player by the server, whether they may run or not.
    private var stretches: Bool { store.home?.parts[.stretch] == true && desk.source != nil }
    private var openAll: (() -> Void)? { store.exerciseList.exercises.isEmpty ? nil : { place.exercises = .every } }

    var body: some View {
        Group {
            if place.exercises == .every { every } else {
                GeometryReader { proxy in
                    if isPad, records, proxy.size.width >= 900 { columns } else { column }
                }
            }
        }
        .containerIdentifier("train.exercises.page")
    }

    private var title: some View {
        HStack(spacing: 6) {
            RoutineBackButton { place.exercises = nil }
            VStack(alignment: .leading, spacing: 0) {
                Text(WorkoutLogCopy.trainNow).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                Text(WorkoutLogCopy.exercisesHead).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 50)
    }

    private var column: some View {
        VStack(spacing: 10) {
            title
            ScrollView { ExercisesList(records: records, open: desk.setUp, stretch: stretches ? desk.setUpStretches : nil, openAll: openAll).padding(.bottom, 20) }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, isPad ? 0 : 16)
        .frame(maxWidth: .infinity)
    }

    /// The iPad's: the exercise at the left, the list and START at the right.
    private var columns: some View {
        HStack(alignment: .top, spacing: 18) {
            Group {
                if let source = desk.source {
                    if stretches, desk.isStretching {
                        StretchPage(refusals: source.refusals(for: .stretching), isPad: true, isBeside: true, start: desk.start, back: desk.close)
                    } else {
                        ExercisePage(desk: desk, source: source, isPad: true, isBeside: true)
                    }
                }
            }
                .background { TrainPalette.card.opacity(0.93) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.edge) }
            VStack(spacing: 10) {
                title
                ScrollView {
                    ExercisesList(chosen: desk.isStretching ? nil : desk.aim.kind, isStretching: desk.isStretching, open: desk.choose,
                                  stretch: stretches ? desk.chooseStretches : nil, openAll: openAll)
                }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                Button(WorkoutLogCopy.start, action: desk.start)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 28))
                    .accessibilityIdentifier("train.run.start")
            }
            .frame(width: 392)
        }
        .onAppear { desk.openLast() }
        // A machine that was joined and not used is let go of, as on the page that covers everything.
        .onDisappear { if !desk.isOpen { desk.close() } }
    }

    private var every: some View {
        ExerciseListScreen(list: .init(choice: .only, workout: nil, exercises: store.exerciseList.exercises), store: store.exerciseList, place: place,
                           isPad: isPad, cancel: { place.exercises = .ten }, remove: {}, choose: { chosen in
            guard let one = chosen.first else { return }
            // A run is recorded as one, whichever list it was found in.
            if records, let kind = WorkoutRecordingKind(templateID: one.id) {
                place.exercises = .ten
                desk.setUp(kind)
            } else {
                begin(one)
            }
        })
    }

    @State private var isStarting = false

    private func begin(_ one: TrainExerciseListing) {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            guard (try? await store.start(only: one)) != nil, store.workout != nil else { return }
            place.exercises = nil
            openWorkout()
        }
    }
}

/// On iPhone it has the screen, under a workout and a run. On iPad it is TRAIN's own (`TrainPage`).
struct ExercisesHost: ViewModifier {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let isPhone: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if isPhone, place.exercises != nil {
                        ExercisesPage(store: store, place: place, isPad: false) { place.isWorkoutOpen = true }
                            .padding(.top, 2)
                            .overlay(alignment: .bottom) { ExercisesProblem(store: store) }
                            .background { IronroadStyle.background.ignoresSafeArea() }
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeOut(duration: 0.26), value: place.exercises != nil)
            }
            // The run is over this from its start, and TRAIN is there when it ends.
            .onChange(of: place.run.source?.stage != nil) { _, isGoing in if isGoing { place.exercises = nil } }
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
