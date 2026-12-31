import IronroadCore
import SwiftUI

/// Plan your week on iPad. It covers Home while `PlanPlace.isOpen`: the week
/// across the top, the chosen day under it, and the player's routines always
/// open beside them. Every part has one place in the view tree, whichever way
/// the iPad is held, so turning it loses no scroll position.
struct PadPlanPage: View {
    @Bindable var store: XPForecastPhoneStore
    let initialDay: Date
    let close: () -> Void
    @Environment(ShellPlace.self) private var place
    @Environment(LiveWorkoutStore.self) private var live: LiveWorkoutStore?
    @Environment(\.shellOpenDestination) private var openDestination
    @FocusState private var isSearching: Bool
    /// The routines' pane is lit for a moment, by a button that leads there.
    @State private var pointsAtRoutines = false
    /// How much of the page the on-screen keyboard covers.
    @State private var keyboardRoom: CGFloat = 0

    private var plan: PlanPlace { place.plan }

    var body: some View {
        GeometryReader { proxy in
            let still = PlanPageLayout.make(size: proxy.size)
            let marks = PadRivalMarks(store: store, dates: store.week == nil ? [] : store.weekModel.tiles.map(\.day.start))
            let layout = isSearching ? still.searching(covered: keyboardRoom) : still
            ZStack(alignment: .topLeading) {
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        PadPlanDayPane(store: store, plan: plan, layout: layout, addToDay: addToDay)
                            .placed(at: layout.day, in: layout.viewport)
                            .opacity(layout.coversDay ? 0 : 1)
                            .allowsHitTesting(!layout.coversDay)
                        PadPlanRoutines(store: store, plan: plan, layout: layout, isLit: pointsAtRoutines,
                                        isSearching: $isSearching, add: addPicked)
                            .placed(at: layout.routines, in: layout.viewport)
                    }
                    .frame(width: layout.viewport.width, height: layout.contentHeight, alignment: .topLeading)
                    .scrollDisabled(false)
                }
                .scrollDisabled(!layout.scrolls)
                .scrollIndicators(.hidden)
                .frame(width: layout.viewport.width, height: layout.viewport.height)
                .offset(y: layout.viewport.minY)
                Group {
                    navigation
                        .overlay(alignment: .trailing) {
                            if let legend = marks.legend, layout.navigation.width >= 500 {
                                RivalForecastLabel(legend)
                                    .frame(maxWidth: (layout.navigation.width - 300) / 2, alignment: .trailing)
                            }
                        }
                        .placed(at: layout.navigation)
                    PadPlanStrip(store: store, plan: plan, layout: layout, marks: marks).placed(at: layout.strip)
                }
                .opacity(layout.coversWeek ? 0 : 1)
                .allowsHitTesting(!layout.coversWeek)
                foot(layout).placed(at: layout.foot)
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .animation(.easeOut(duration: 0.25), value: layout.coversDay)
            .animation(.easeOut(duration: 0.25), value: layout.coversWeek)
        }
        .padKeyboardRoom($keyboardRoom)
        // The keyboard would stay over the routine that was found.
        .onChange(of: showsRoutine) { if showsRoutine { isSearching = false } }
        .padPageKeys(openDestination == .home && !plan.showsReveal) { keys }
        .containerIdentifier("pad.plan")
        .task { await arrive() }
        .onChange(of: store.week?.asOf) { plan.forgetMissingSession(in: store.week) }
    }

    private var showsRoutine: Bool { plan.exercise != nil || plan.isEveryExerciseOpen || plan.routinePage != nil || place.train.isPageOpenInPlan }

    private func arrive() async {
        let isNew = plan.arriveOnPad(scope: store.connection?.scope)
        // Ticked for a week that was left, perhaps for another day.
        if isNew { store.ticked = [] }
        #if DEBUG
        store.pickedRoutineIDs.formUnion(plan.ticksOnArrival)
        #endif
        if isNew { await store.showPlan(on: initialDay) }
    }

    private var navigation: some View {
        ZStack(alignment: .leading) {
            XPForecastPeriodNavigator(
                label: store.weekModel.label, isCurrent: store.weekOffset == 0, canGoBack: store.weekOffset > 0,
                back: { show(week: store.weekOffset - 1) }, forward: { show(week: store.weekOffset + 1) },
                home: { show(week: 0) }, identifier: "phone.forecast.plan.week", labelSize: 20, spacing: 0, keepsHome: true)
                .fixedSize()
                .frame(maxWidth: .infinity)
            PadPlanBack(identifier: "pad.plan.back", action: close)
        }
    }

    private func show(week offset: Int) {
        plan.dayPage = nil
        Task { await store.showWeek(offset: offset) }
    }

    private func foot(_ layout: PlanPageLayout) -> some View {
        HStack(spacing: 12) {
            if let week = store.week {
                Button { plan.dayPage = .compare } label: {
                    XPForecastPlanTotals(week: week, isThisWeek: store.weekOffset == 0, isLarge: true)
                }
                .buttonStyle(.plain)
                .padHover()
                .accessibilityIdentifier("phone.forecast.plan.compare")
            } else {
                Spacer(minLength: 0)
            }
            PadPlanButton(title: "Save", enabled: plan.canPlayForecast(in: store)) {
                if store.showsFirstForecast { showReveal() } else { close() }
            }
            .frame(width: layout.saveWidth)
            .accessibilityIdentifier("phone.forecast.plan.save")
        }
    }

    /// It stands over the dimmed page, so it does not slide up from the bottom.
    private func showReveal() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { plan.showReveal() }
    }

    // MARK: Adding

    private func addPicked() {
        guard let tile = store.selectedTile, tile.canPlan, store.hasPicked, !store.isSaving else { return }
        plan.dayPage = nil
        let picked = PlanDrag.adding(routineIDs: store.pickedRoutineIDs, pastSessionIDs: store.pickedPastSessionIDs)
        Task { await plan.save(picked, to: tile.day.start, in: store) }
    }

    /// "Add to day" on an empty day adds what is ticked. With nothing ticked it
    /// leads the eye to the routines, which are already open.
    private func addToDay() {
        guard !store.hasPicked else { return addPicked() }
        withAnimation(.easeOut(duration: 0.15)) { pointsAtRoutines = true }
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.easeIn(duration: 0.4)) { pointsAtRoutines = false }
        }
    }

    /// The names are the ones iPadOS lists while Command is held.
    @ViewBuilder
    private var keys: some View {
        Button("Search routines") {
            plan.routinePage = nil
            plan.exercise = nil
            plan.isEveryExerciseOpen = false
            plan.list = .routines
            if place.train.isPageOpenInPlan, let live { place.train.closeRoutine(live, store) }
            isSearching = true
        }
        .keyboardShortcut("f")
        Button("Add") { addPicked() }.keyboardShortcut(.return, modifiers: [])
            .disabled(showsRoutine)
    }
}

private extension View {
    func placed(at rect: CGRect, in viewport: CGRect = .zero) -> some View {
        frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX - viewport.minX, y: rect.minY - viewport.minY)
    }
}

/// "‹ Back", at the head of the page and of a routine open in its pane.
struct PadPlanBack: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Back", systemImage: "chevron.left")
                .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                .foregroundStyle(IronroadStyle.figure)
                .frame(minWidth: 72, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover()
        .accessibilityIdentifier(identifier)
        .swipesBack(action)
    }
}

/// The page's buttons: bronze for what it is there to do, stone for the rest.
/// Its height is its place's.
struct PadPlanButton: View {
    let title: String
    var isPrimary = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                .foregroundStyle(enabled ? IronroadStyle.figure : IronroadStyle.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .stoneSurface(isPrimary && enabled ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                              border: enabled ? Color(hex: 0xA67C45) : Color(hex: 0x55524A), cornerRadius: 4, seed: 9_300)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .padHover(cornerRadius: 4)
    }
}
