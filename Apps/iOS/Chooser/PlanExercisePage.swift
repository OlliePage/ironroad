import IronroadCore
import SwiftUI

/// A run or a swim by itself, to add to a day of the week: TRAIN's own page of it,
/// with what it would add and no ghost, which is chosen on the day.
struct PlanExercisePage: View {
    let store: XPForecastPhoneStore
    let plan: PlanPlace
    let open: PlanPlace.OpenExercise
    /// Where what was done before is kept, for the usual pace.
    let desk: RunDesk
    /// It will be done with this iPhone. Off on an iPad, which stays at home.
    let isPhone: Bool

    /// Its own, for TRAIN's are set to what TRAIN has open.
    @State private var runs: RunsToRace?
    @State private var read: (exercise: PlannedExercisePayload, estimate: XPForecastRoutineEstimatePayload?)?

    var body: some View {
        ExercisePage(aim: Binding(get: { open.aim }, set: { plan.exercise?.aim = $0 }), runs: runs, hasGhosts: false,
                     measures: isPhone ? true : nil, isPad: false, purpose: purpose, worth: worth,
                     button: open.plan == nil ? ChooserCopy.add(to: open.day, in: store.calendar) : ChooserCopy.save, isBusy: store.isSaving,
                     press: { Task { await plan.saveExercise(in: store) } },
                     remove: open.plan == nil ? nil : { Task { await plan.removeExercise(in: store) } },
                     back: { plan.exercise = nil })
            .onAppear { runs = desk.source?.runsToRace(open.aim.kind.activity) }
            .task(id: Question(exercise: open.exercise, day: open.day)) { await ask() }
    }

    private struct Question: Equatable { let exercise: PlannedExercisePayload, day: Date }

    private var purpose: String {
        open.plan == nil ? ChooserCopy.addTo(open.day, in: store.calendar) : store.calendar.dayTitle(store.calendar.day(containing: open.day)).uppercased()
    }

    private var worth: ExercisePage.Worth {
        if open.exercise.target == .none { return .words(ChooserCopy.needsTarget) }
        guard let read, read.exercise == open.exercise else { return .reading }
        // With no signal the page is there all the same.
        guard let estimate = read.estimate, estimate.coverage.estimatedExerciseCount > 0 else { return .words(ChooserCopy.noEstimate) }
        return .xp(XPForecastText.estimate(estimate.xp))
    }

    /// The server works it out, so a player who presses + five times is waited for.
    private func ask() async {
        let exercise = open.exercise
        guard exercise.target != .none else { return }
        if read != nil { do { try await Task.sleep(for: .seconds(0.4)) } catch { return } }
        let estimate = await store.estimate(exercise, on: open.day)
        if !Task.isCancelled { read = (exercise, estimate) }
    }
}

/// Every exercise there is, from the end of the ten, to plan one by itself.
struct PlanEveryExercise: View {
    let store: XPForecastPhoneStore
    let live: LiveWorkoutStore
    let place: ShellPlace
    let day: Date
    let isPad: Bool

    var body: some View {
        ExerciseListScreen(list: .init(choice: .only, workout: nil, exercises: live.exerciseList.exercises), store: live.exerciseList, place: place.train,
                           isPad: isPad, cancel: { place.plan.isEveryExerciseOpen = false }, remove: {}, choose: { chosen in
            guard let one = chosen.first else { return }
            Task { await place.plan.choose(one, for: day, in: store) }
        }, purpose: ChooserCopy.addTo(day, in: store.calendar))
        .containerIdentifier("plan.exercises.page")
    }
}

/// On iPhone they have the screen, as a routine's page does. On iPad they stand in the list's pane.
struct PlanExerciseHost: ViewModifier {
    let store: XPForecastPhoneStore
    let live: LiveWorkoutStore
    let place: ShellPlace
    let isPhone: Bool

    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if isPhone, place.plan.isEveryExerciseOpen, let day = place.plan.pickerDay {
                    PlanEveryExercise(store: store, live: live, place: place, day: day, isPad: false)
                        .padding(.top, 2)
                        .background { IronroadStyle.background.ignoresSafeArea() }
                        .transition(.move(edge: .trailing))
                }
                if isPhone, let open = place.plan.exercise {
                    PlanExercisePage(store: store, plan: place.plan, open: open, desk: place.train.run, isPhone: true)
                        .padding(.top, 2)
                        .background { IronroadStyle.background.ignoresSafeArea() }
                        .contentShape(Rectangle())
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(.easeOut(duration: 0.26), value: place.plan.exercise != nil)
            .animation(.easeOut(duration: 0.26), value: place.plan.isEveryExerciseOpen)
        }
    }
}
