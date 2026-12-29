import IronroadCore
import SwiftUI

/// The list for the chosen day, always open beside the week on iPad. Tick and
/// add, or drag one onto a day. A row opens in full in the same pane, over the list.
struct PadPlanRoutines: View {
    @Bindable var store: XPForecastPhoneStore
    @Bindable var plan: PlanPlace
    let layout: PlanPageLayout
    let isLit: Bool
    let isSearching: FocusState<Bool>.Binding
    let add: () -> Void
    @Environment(ShellPlace.self) private var place
    @Environment(LiveWorkoutStore.self) private var live: LiveWorkoutStore?
    @Environment(\.pageIsInFront) private var isInFront
    /// How much of the list the on-screen keyboard covers.
    @State private var keyboardRoom: CGFloat = 0

    private var day: Date { store.dayToPlan }

    private var columnWidth: CGFloat {
        let inside = layout.routines.width - 30
        return columns == 1 ? inside : (inside - 18) / 2
    }

    private var columns: Int { layout.routines.width - 30 >= PlanPageLayout.twoColumnWidth ? 2 : 1 }

    private var showsPage: Bool { plan.exercise != nil || plan.isEveryExerciseOpen || plan.routinePage != nil || place.train.isPageOpenInPlan }

    var body: some View {
        ZStack {
            // It stays under a routine that is open, and keeps its place there.
            list
                .opacity(showsPage ? 0 : 1)
                .allowsHitTesting(!showsPage)
            if let open = plan.exercise {
                PlanExercisePage(store: store, plan: plan, open: open, desk: place.train.run, isPhone: false).padding(.horizontal, -16)
            } else if plan.isEveryExerciseOpen, let live {
                PlanEveryExercise(store: store, live: live, place: place, day: day, isPad: true).padding(.horizontal, -16)
                    // A day that is over takes nothing more.
                    .disabled(store.selectedTile?.canPlan == false)
            } else if place.train.isPageOpenInPlan, let live {
                PlanRoutinePane(store: live, forecast: store, plan: plan, place: place.train)
            } else if let page = plan.routinePage {
                XPForecastRoutineScreen(store: store, page: page, day: day, back: { plan.routinePage = nil }) {
                    Task { await plan.add(page.pick, to: day, in: store) }
                }
                .id(page)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(Color(hex: 0x0A0906).opacity(0.34), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(isLit ? IronroadStyle.figure : IronroadStyle.muted.opacity(0.38), lineWidth: isLit ? 2 : 1)
                .allowsHitTesting(false)
        }
        .containerIdentifier("pad.plan.routines")
        .task(id: Reading(isInFront: isInFront, day: day, asOf: store.week?.asOf, connection: store.connection)) { await read() }
        // A routine that is open is for whichever day is chosen under it.
        .onChange(of: day) {
            if place.train.planningDay != nil { place.train.planningDay = day }
            // One that is planned stays on its own day.
            if plan.exercise?.plan == nil { plan.exercise?.day = day }
        }
    }

    /// What asks for the estimates again: another day, a plan that has changed,
    /// or coming back from TRAIN, which reads the same routines for today.
    private struct Reading: Equatable {
        let isInFront: Bool
        let day: Date
        let asOf: Date?
        let connection: XPForecastPhoneStore.Connection?
    }

    /// The server works out every routine for the day it is asked about, so a
    /// player going from day to day is waited for. What was read stays until then.
    private func read() async {
        guard isInFront else { return }
        if store.library != nil { try? await Task.sleep(for: .seconds(0.5)) }
        guard !Task.isCancelled else { return }
        let day = day
        // Not this task: the next day chosen would take an answer half read with it.
        await Task { await store.loadLibrary(for: day, refresh: false) }.value
    }

    private var list: some View {
        let isBeside = layout.isBeside, model = store.chooser(for: day, matching: plan.search, home: live?.home), look = store.look(day: day, isTight: isTight)
        let head = isBeside ? AnyLayout(VStackLayout(alignment: .leading, spacing: 11)) : AnyLayout(HStackLayout(spacing: 18))
        return VStack(alignment: .leading, spacing: 11) {
            let takesExercises = model.takesExercises, showsExercises = takesExercises && plan.list == .exercises
            head {
                ChooserHeader(words: model.topLine, make: showsExercises ? nil : make)
                    // A day that is over takes nothing more.
                    .opacity(store.selectedTile?.canPlan == false ? 0 : 1)
                if takesExercises { ChooserSwitch(list: $plan.list) }
                if !showsExercises, isBeside || !takesExercises { tally(model) }
            }
            if showsExercises {
                PlanExercises(plan: plan, day: day, live: model.takesLifts ? live : nil)
                    .disabled(store.selectedTile?.canPlan == false)
                    .opacity(store.selectedTile?.canPlan == false ? 0.45 : 1)
            } else {
                // The switch has its place beside the day where the pane is wide.
                if !isBeside, takesExercises { tally(model) }
                HStack(spacing: 8) {
                    ChooserSearch(search: $plan.search, look: look, focus: isSearching, height: 44) {
                        Task { await store.loadLibrary(for: day, refresh: true) }
                    }
                    if !isBeside { addButton(model).frame(width: 190, height: 44) }
                }
                if let words = look.updateWords { ChooserUpdateLine(words: words) }
                folders(model, look)
                if isBeside { addButton(model).frame(height: 50) }
            }
        }
        .containerIdentifier("chooser")
    }

    private func tally(_ model: ChooserModel) -> some View {
        ChooserTally(model: model).frame(maxWidth: layout.isBeside ? .infinity : 400)
    }

    private var isTight: Bool { columnWidth < 380 }

    private var make: (() -> Void)? {
        guard let live, live.canMakeRoutines else { return nil }
        return { place.train.makeRoutine(live, for: day) }
    }

    private func addButton(_ model: ChooserModel) -> some View {
        PadPlanButton(title: model.button, isPrimary: true,
                      enabled: model.canPress && !store.isSaving && store.selectedTile?.canPlan == true, action: add)
            .accessibilityIdentifier("chooser.press")
    }

    private func folders(_ model: ChooserModel, _ look: ChooserLook) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ChooserNotices(model: model, look: look, search: plan.search)
                    if columns == 1 {
                        column(model.groups)
                    } else {
                        // By everything that is in them: opening one, or a search, moves no other.
                        let sides = PlanFolders.columns(everything.map { ($0.id, $0.rows.count) })
                        HStack(alignment: .top, spacing: 18) {
                            column(model.groups.filter { sides.left.contains($0.id) })
                            column(model.groups.filter { sides.right.contains($0.id) })
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, keyboardRoom, for: .scrollContent)
            // Putting it away would bring the list down again from under the finger.
            .scrollDismissesKeyboard(layout.coversDay ? .never : .immediately)
            .padKeyboardRoom($keyboardRoom)
            .refreshable { await Task { await store.loadLibrary(for: day, refresh: true) }.value }
            .onChange(of: store.library?.folders.map(\.routines.count), initial: true) {
                let all = everything
                plan.settleFolders(all.map { ($0.id, $0.rows.count) }, headings: all.count + (store.pastSessions == nil ? 1 : 0),
                                   height: proxy.size.height * CGFloat(columns))
            }
        }
    }

    /// The whole list, whatever has been typed.
    private var everything: [ChooserModel.Group] { store.chooser(for: day).groups }

    private func column(_ groups: [ChooserModel.Group]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { group in
                let isOpen = plan.isOpen(folder: group.id, in: store)
                ChooserHeading(group: group, isOpen: isOpen) { plan.toggle(folder: group.id, in: store) }
                    .padHover()
                if let empty = group.empty {
                    XPForecastNoPastSessions(message: empty)
                } else if isOpen {
                    ForEach(group.rows) { row($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ row: ChooserModel.Row) -> some View {
        let isLifted = plan.target != nil && plan.dragging.map { carries(row.id, in: $0) } == true
        return ChooserRow(row: row, isTight: isTight, tick: { store.tick(row.id) },
                          open: { plan.open(row, for: day, live: live, train: place.train) })
            .padHover(cornerRadius: 8)
            .opacity(isLifted ? 0.38 : 1)
            .planDrag(drag(row.id), plan: plan, store: store)
            .padding(.bottom, 4)
    }

    private func drag(_ pick: ChooserPick) -> PlanDrag {
        switch pick {
        case .pastSession(let id): .pastSession(id, picked: store.pickedRoutineIDs, pickedPast: store.pickedPastSessionIDs)
        // Today's plans are in TRAIN's list only.
        case .routine(let id), .plan(let id): .routine(id, picked: store.pickedRoutineIDs, pickedPast: store.pickedPastSessionIDs)
        }
    }

    private func carries(_ pick: ChooserPick, in drag: PlanDrag) -> Bool {
        switch pick {
        case .routine(let id): drag.carries(routineID: id)
        case .pastSession(let id): drag.carries(pastSessionID: id)
        case .plan: false
        }
    }
}

/// The page TRAIN opens for the same row, in the list's own pane.
private struct PlanRoutinePane: View {
    let store: LiveWorkoutStore
    let forecast: XPForecastPhoneStore
    let plan: PlanPlace
    let place: TrainPlace

    var body: some View {
        let close = { place.closeRoutine(store, forecast) }, button = place.button(store, forecast, plan)
        Group {
            if let past = place.pastPage {
                PastWorkoutPage(store: store, page: past, button: button, margin: 0,
                                press: { place.pressPast($0, store, forecast, plan) }, close: close)
            } else if let page = store.routines.page {
                RoutinePage(store: store.routines, own: store.exerciseList, place: place, page: page, shelf: RoutineShelf(store.home, page.document),
                            exercises: store.exerciseList.exercises, showsName: true, margin: 0, button: button, close: close)
            } else {
                VStack(spacing: 20) {
                    RoutineName(store: store.routines, title: place.routineTitle(store), size: 36, back: close)
                    TrainProblemNotice(store: store)
                    Spacer(minLength: 0)
                }
            }
        }
        .overlay(alignment: .bottom) { UndoStrip(store: store.routines).padding(.bottom, 80) }
    }
}
