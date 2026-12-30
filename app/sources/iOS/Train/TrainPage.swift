import IronroadCore
import SwiftUI

/// TRAIN: what there is to start, from the same list the week is planned with.
/// On a wide iPad the one that is ticked stands open beside it.
struct TrainPage: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    /// Where the levels in reach get how far off they are.
    @ObservedObject var skills: SkillGridViewModel
    /// The week's own store, which has what each routine would pay. Nil where there is no forecast.
    var forecast: XPForecastPhoneStore?
    let openWorkout: () -> Void

    @Environment(\.shellLayout) private var shellLayout
    @Environment(\.pageIsInFront) private var isInFront
    @State private var isStarting = false
    /// What START begins, once it has been read.
    @State private var begun: Begun?

    struct Begun { let start: LiveWorkoutStore.Start, payload: TrainStartPayload }

    /// As wide as an iPad's page has to be for the list and the workout beside it.
    private static let twoColumns: CGFloat = 760
    /// The list beside it: how wide its rows are, and what its frame takes round them (`PadTrainPage`).
    private static let listWidth: CGFloat = 392, listFrame: CGFloat = 26

    private var isPad: Bool { shellLayout.style == .pad }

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
                } else if isPad, place.isPageOpenInTrain {
                    opened(proxy.size)
                } else if isPad, place.isEveryExerciseOpen {
                    EveryExercisePage(store: store, place: place, isPad: true, openWorkout: openWorkout)
                } else if let home = store.home {
                    page(home, in: proxy.size)
                }
            }
        }
        .refreshable { await refresh() }
        .task(id: waitsForSignal) {
            // The signal comes back by itself, so the page does too.
            while waitsForSignal {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await store.refreshHome()
            }
        }
        .onChange(of: First(plan: model?.opensExercise, isRead: model != nil, records: records), initial: true) { _, first in
            if first.isRead { place.follow(first.plan, records: first.records) }
        }
        .task(id: reading) {
            guard let start = reading.start, let payload = await store.read(start) else { return }
            begun = Begun(start: start, payload: payload)
        }
        // Its XP is for today, whichever day of the week was planned last.
        .task(id: Pricing(isInFront: isInFront, asOf: forecast?.week?.asOf, connection: forecast?.connection)) {
            guard isInFront, let forecast, forecast.connection != nil else { return }
            await forecast.loadLibrary(for: forecast.today, refresh: false)
        }
        .overlay(alignment: .bottom) {
            if !place.isPageOpen || isPad {
                // Over START, which stands at the foot of the page.
                UndoStrip(store: store.routines).padding(.bottom, isPad ? 10 : place.footInset(store) + 68)
            }
        }
        .containerIdentifier("train.page")
    }

    private struct First: Equatable { let plan: TrainPlannedToday?, isRead: Bool, records: Bool }
    private struct Pricing: Equatable { let isInFront: Bool, asOf: Date?, connection: XPForecastPhoneStore.Connection? }

    private var waitsForSignal: Bool { isInFront && store.homeProblem == .noSignal }
    private var records: Bool { store.home?.parts[.run] == true && place.run.source != nil }
    /// Switched on for each player by the server, whether they may run or not.
    private var stretches: Bool { store.home?.parts[.stretch] == true && place.run.source != nil }

    /// The routines from Hevy again, and then what each would pay.
    private func refresh() async {
        await store.refreshRoutines()
        if let forecast, forecast.connection != nil { await forecast.loadLibrary(for: forecast.today, refresh: false) }
    }

    /// Nil on a server where no lift can be done.
    private var model: ChooserModel? { store.home.flatMap { $0.parts[.lift] ? place.chooser(store, forecast, $0) : nil } }

    /// What is ticked, or the routine on its own page. Read as it comes in front, so
    /// that START has it on the device when the gym has no signal, and again when
    /// a problem is over, or a page opened with no signal would stay empty.
    private struct Reading: Equatable {
        let start: LiveWorkoutStore.Start?
        let hasProblem: Bool
    }

    private var reading: Reading {
        let opened = place.isRoutineOpen && place.planningDay == nil ? place.openedRoutineID.map(LiveWorkoutStore.Start.routine) : nil
        return Reading(start: isInFront ? opened ?? model?.start : nil, hasProblem: isInFront && store.homeProblem != nil)
    }

    @ViewBuilder
    private func page(_ home: TrainHomePayload, in size: CGSize) -> some View {
        let model = model
        if isPad, size.width >= Self.twoColumns {
            let width = min(Self.listWidth + Self.listFrame, (size.width * 0.46).rounded(.down))
            PadTrainPage(store: store, place: place, home: home, model: model, begun: begun, snapshots: skills.snapshots, listWidth: width,
                         showsExercise: records && place.list == .exercises && store.workout == nil, open: { place.open($0, store) }) {
                chooser(home, model, beside: width - Self.listFrame)
            }
        } else if place.lookedAtID != nil {
            // The window was made narrow with it open.
            HevyVersionBesideList(store: store, place: place).padding(.bottom, isPad ? 0 : place.footInset(store))
        } else {
            chooser(home, model).padding(.bottom, isPad ? 0 : place.footInset(store))
        }
    }

    /// `beside` is how wide the column is that it has beside the page of what is ticked. Nil where it is the whole page.
    private func chooser(_ home: TrainHomePayload, _ model: ChooserModel?, beside: CGFloat? = nil) -> some View {
        TrainChooser(store: store, place: place, forecast: forecast, model: model, isBeside: beside != nil,
                     isTight: beside.map { ChooserRow.isTight(in: $0) } ?? !isPad, hasHeader: isPad, records: records, stretches: stretches,
                     // Beside the page's own title where that has the room.
                     make: store.canMakeRoutines && !shellLayout.titleHoldsSwitch ? { place.makeRoutine(store) } : nil,
                     startEmpty: startEmpty(home), refresh: { Task { await refresh() } }, press: press)
    }

    /// On iPad a routine is this page's own. On iPhone it has the screen (`RoutineHost`).
    @ViewBuilder
    private func opened(_ size: CGSize) -> some View {
        let layout = TrainPageLayout.make(size: size, widestList: 340)
        if let past = place.pastPage {
            PastWorkoutPage(store: store, page: past, button: place.button(store), margin: 0,
                            press: { place.pressPast($0, store) }, close: { place.closeRoutine(store) })
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
        } else if let page = store.routines.page {
            let shelf = RoutineShelf(store.home, page.document), button = place.button(store)
            if layout.columns == 2 {
                PadTrainRoutine(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: shelf, exercises: store.exerciseList.exercises, layout: layout,
                                button: button, close: { place.closeRoutine(store) })
            } else {
                RoutinePage(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: shelf, exercises: store.exerciseList.exercises, showsName: false, margin: 0,
                            button: button, close: { place.closeRoutine(store) })
            }
        }
    }

    private func startEmpty(_ home: TrainHomePayload) -> (() -> Void)? {
        guard home.routines.isEmpty, home.suggested == nil, store.canMakeRoutines else { return nil }
        return {
            begin {
                let isNew = store.workout == nil
                try await store.startEmpty()
                if isNew { place.panel = .addExercises }
            }
        }
    }

    /// START, or back to the workout that is already going.
    private func press(_ model: ChooserModel) {
        place.leaveLook(store)
        if let kind = model.startsExercise, store.workout == nil {
            place.run.setUp(kind)
            if case .pastSession(let id)? = model.ticked.first, let session = forecast?.pastSessions?.sessions.first(where: { $0.id == id }) {
                place.run.race(from: session.occurredAt)
            }
        } else if let start = model.start {
            begin { try await store.start(start) }
        }
    }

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

extension TrainPlace {
    /// What START keeps clear of at the foot of an iPhone's page: the bar with
    /// the player's Health, or the one of a workout that was shrunk.
    func footInset(_ store: LiveWorkoutStore) -> CGFloat {
        PhoneShellOverlayLayout.resourceOverlap + 6 + max(0, (store.workout == nil ? 0 : barHeight) - PhoneShellOverlayLayout.resourceHeight)
    }

    /// The list as TRAIN has it: what is planned for today is ticked, or else the routine left longest.
    func chooser(_ store: LiveWorkoutStore, _ forecast: XPForecastPhoneStore?, _ home: TrainHomePayload, matching query: String? = nil) -> ChooserModel {
        ChooserModel(way: .training, home: home, library: forecast?.libraryForToday, past: forecast?.pastSessions, ticked: ticked, search: query ?? search,
                     newIDs: store.newRoutineIDs, now: store.now, calendar: forecast?.calendar ?? XPForecastCalendar(timeZone: .current))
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
