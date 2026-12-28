import IronroadCore
import SwiftUI

/// TRAIN: a routine to start and the ones to choose from. How many columns it
/// has is its own width's business, so a window made narrow keeps its place.
struct TrainPage: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    /// Where the levels in reach get how far off they are.
    @ObservedObject var skills: SkillGridViewModel
    let openWorkout: () -> Void

    @Environment(\.shellLayout) private var shellLayout
    @Environment(\.pageIsInFront) private var isInFront
    @State private var isStarting = false

    var body: some View {
        VStack(spacing: 0) {
            if store.workout == nil { DraftProblemNotice(store: store).padding(.bottom, 10) }
            // The app closed on this question, so it is asked where the workout was.
            if let asked = store.unsent.first(where: { $0.question != nil }) {
                UnsentWorkoutRow(unsent: asked, store: store).padding(.bottom, 10)
            }
            ForEach(store.unreadable) { UnreadableWorkoutNotice(unreadable: $0, store: store).padding(.bottom, 10) }
            GeometryReader { proxy in
                // Before what was read last: START could do nothing, and say nothing.
                if store.homeProblem == .notConnected {
                    ScrollView { PhoneConnectPrompt() }
                } else if let home = store.home, home.parts[.lift] {
                    page(home, in: proxy.size)
                } else if place.exercises != nil, shellLayout.style == .pad {
                    exercisesPage
                } else if let openExercises {
                    ScrollView { TrainExercisesTile(isPad: shellLayout.style == .pad, open: openExercises) }
                }
            }
        }
        .refreshable { await store.refreshRoutines() }
        .task(id: waitsForSignal) {
            // The signal comes back by itself, so the page does too.
            while waitsForSignal {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await store.refreshHome()
            }
        }
        .task(id: routineRead) {
            if let id = routineRead.routineID { await store.read(routineID: id) }
        }
        .overlay(alignment: .bottom) {
            if !place.isRoutineOpen || shellLayout.style == .pad {
                // On iPhone the bar with the player's Health lies over the foot of the page.
                UndoStrip(store: store.routines, update: store.updateWords).padding(.bottom, shellLayout.style == .pad ? 10 : 34)
            }
        }
        // Deleted here, or on another device while it was open.
        .onChange(of: store.routines.page == nil) { _, isGone in
            if isGone, place.isRoutineOpen { place.closeRoutine(store) }
        }
        .containerIdentifier("train.page")
    }

    /// Nil where there is no exercise to start, and while a workout is going: there is one at a time.
    private var openExercises: (() -> Void)? {
        let records = store.home?.parts[.run] == true && place.run.source != nil
        let lifts = store.home?.parts[.lift] == true && canMake
        let stretches = store.home?.parts[.stretch] == true && place.run.source != nil
        guard records || lifts || stretches, store.workout == nil else { return nil }
        return { place.exercises = .ten }
    }

    private var exercisesPage: some View { ExercisesPage(store: store, place: place, isPad: true, openWorkout: openWorkout) }

    private var waitsForSignal: Bool { isInFront && store.homeProblem == .noSignal }

    /// The routine on the card or on its own page. Read as it comes in front, so
    /// that START has it on the device when the gym has no signal, and again when
    /// a problem is over, or a page opened with no signal would stay empty.
    private struct RoutineRead: Equatable {
        let routineID: String?
        let hasProblem: Bool
    }

    private var routineRead: RoutineRead {
        RoutineRead(routineID: isInFront ? store.home.flatMap { Self.chosen(in: $0, place: place)?.routineID } : nil,
                    hasProblem: isInFront && store.homeProblem != nil)
    }

    /// The chosen routine, or the suggested one until a row is tapped.
    static func chosen(in home: TrainHomePayload, place: TrainPlace) -> TrainRoutineCard? {
        if let id = place.chosenRoutineID, id != home.suggested?.routineID,
           let card = home.routines.first(where: { $0.routineID == id }) { return card }
        return home.suggested ?? home.routines.first
    }

    @ViewBuilder
    private func page(_ home: TrainHomePayload, in size: CGSize) -> some View {
        let layout = TrainPageLayout.make(size: size, widestList: 340)
        let chosen = Self.chosen(in: home, place: place)
        if place.isRoutineOpen, shellLayout.style == .pad {
            routine(layout)
        } else if place.exercises != nil, shellLayout.style == .pad {
            exercisesPage
        } else if place.isRoutineListOpen, shellLayout.style == .pad {
            RoutineListPage(routines: home.routines, newIDs: store.newRoutineIDs, canMake: canMake, isPad: true, open: open, make: { place.makeRoutine(store) },
                            close: { place.isRoutineListOpen = false })
        } else if layout.columns == 2 {
            PadTrainPage(home: home, newIDs: store.newRoutineIDs, chosen: chosen, snapshots: skills.snapshots, layout: layout, start: start, choose: choose, open: open,
                         startEmpty: startEmpty(home), openList: openList, openExercises: openExercises)
        } else {
            TrainScreen(home: home, newIDs: store.newRoutineIDs, chosen: chosen, snapshots: skills.snapshots,
                        sizes: size.width < 500 ? .phone : .pad, start: start, choose: choose, open: open,
                        startEmpty: startEmpty(home), openList: openList, openExercises: openExercises)
        }
    }

    /// On iPad a routine is this page's own. On iPhone it has the screen (`RoutineHost`).
    @ViewBuilder
    private func routine(_ layout: TrainPageLayout) -> some View {
        if let page = store.routines.page {
            let shelf = RoutineShelf(store.home, page.document)
            if layout.columns == 2 {
                PadTrainRoutine(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: shelf, exercises: store.exerciseList.exercises, layout: layout,
                                start: { place.startRoutine(store) }, close: { place.closeRoutine(store) })
            } else {
                RoutinePage(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: shelf, exercises: store.exerciseList.exercises, showsName: false, margin: 0,
                            start: { place.startRoutine(store) }, close: { place.closeRoutine(store) })
            }
        }
    }

    private var canMake: Bool { !store.exerciseList.exercises.isEmpty }
    private var openList: (() -> Void)? { canMake ? { place.isRoutineListOpen = true } : nil }

    private func choose(_ routineID: String) { place.chosenRoutineID = routineID }

    private func open(_ routineID: String) { place.openRoutine(routineID, store) }

    private func startEmpty(_ home: TrainHomePayload) -> (() -> Void)? {
        guard home.routines.isEmpty, home.suggested == nil, !store.exerciseList.exercises.isEmpty else { return nil }
        return {
            begin {
                let isNew = store.workout == nil
                try await store.startEmpty()
                if isNew { place.panel = .addExercises }
            }
        }
    }

    /// START, or back to the workout that is already going.
    private func start(_ routineID: String) { begin { try await store.start(routineID: routineID) } }

    private func begin(_ start: @escaping () async throws -> Void) {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            // The store says why beside the title when it cannot.
            guard (try? await start()) != nil else { return }
            openWorkout()
        }
    }
}

/// Over the page, or at the foot of the workout, while something is wrong with
/// the workout kept on this device: why START will not start, or that the last
/// set is not on disk.
struct DraftProblemNotice: View {
    let store: LiveWorkoutStore

    var body: some View {
        if let words {
            Text(words)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 8).fill(TrainPalette.quiet)
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.quietEdge) }
                }
                .accessibilityIdentifier("train.draft-problem")
        }
    }

    private var words: String? {
        switch store.problem {
        case .fromANewerApp: WorkoutLogCopy.updateToFinish(on: DeviceWords.kind)
        case .damagedAndKept: WorkoutLogCopy.damagedAndKept(on: DeviceWords.kind)
        case .couldNotOpen: WorkoutLogCopy.couldNotOpen(on: DeviceWords.kind)
        case .couldNotWrite: WorkoutLogCopy.couldNotKeep(on: DeviceWords.kind)
        case nil: nil
        }
    }
}

/// Beside TRAIN's title while its last read has failed. What was read before
/// stays on the page.
struct TrainProblemNotice: View {
    let store: LiveWorkoutStore

    var body: some View {
        if let words {
            HStack(spacing: 12) {
                Text(words)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
                Button { Task { await store.refreshHome() } } label: {
                    Text(WorkoutLogCopy.tryAgain)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.cream)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background {
                            RoundedRectangle(cornerRadius: 8).fill(TrainPalette.quiet)
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(TrainPalette.quietEdge) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.try-again")
            }
            .fixedSize()
        }
    }

    private var words: String? {
        switch store.homeProblem {
        case .noSignal: WorkoutLogCopy.noSignal
        case .server: WorkoutLogCopy.serverBusy
        case .notConnected, nil: nil
        }
    }
}
