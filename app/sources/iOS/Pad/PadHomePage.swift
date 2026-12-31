import IronroadCore
import SwiftUI

/// Home, as the iPhone's page or the iPad's, by the window. Every page opened
/// from it is listed in `place` and `plan`, so changing between the two loses
/// nothing.
struct HomePage: View {
    let home: PhoneHomeScreen
    let place: HomePlace
    let plan: PlanPlace
    /// Home is the page on show, so its keys are its own.
    let isOpen: Bool
    /// Opens a workout, by its id, in the Log.
    let openLog: (String) -> Void
    @Environment(\.shellLayout) private var layout

    private var isPad: Bool {
        #if DEBUG
        if place.showsIPhonePage { return false }
        #endif
        return layout.style == .pad
    }

    var body: some View {
        if isPad {
            PadHomePage(home: home, place: place, plan: plan, isOpen: isOpen, openLog: openLog)
                #if DEBUG
                .modifier(PadHomePictureSize(size: place.pictureSize))
                #endif
        } else {
            // A folding iPhone changes its layout too.
            NavigationStack(path: place.pages(with: plan)) {
                root.navigationDestination(for: HomeRoute.self) { page($0) }
            }
            .environment(\.homeKeepsPath, true)
            .onChange(of: home.forecast?.nudgeDestination, initial: true) { place.follow(home.forecast, plan: plan) }
            .onChange(of: home.forecast?.week?.asOf) { plan.forgetMissingSession(in: home.forecast?.week) }
        }
    }

    private var root: some View {
        home
            .containerBackground(.clear, for: .navigation)
            .toolbar(.hidden, for: .navigationBar)
    }

    /// The iPhone's own pages, as its links open them.
    @ViewBuilder
    private func page(_ route: HomeRoute) -> some View {
        switch route {
        // These two have a Back of their own, as an iPad's pane needs one.
        case .planned(let page):
            if let store = home.forecast { XPForecastPlanDayPage(store: store, plan: plan, page: page) }
        case .inWorkout(let id, let page):
            LogInnerPage(route: page, model: home.workout(id, in: place), workoutDepth: depth(of: .workout(id: id)))
                .modifier(LogLookOutsideLog(isPad: false, opening: .inHome(id)))
        default:
            homesPage(route).phoneShellNavigationDepth(depth(of: route))
        }
    }

    private func depth(of route: HomeRoute) -> Int {
        PhoneShellNavigationDepth.root + max(1, place.depth(of: route, plan: plan))
    }

    private func homesPage(_ route: HomeRoute) -> some View {
        Group {
            switch route {
            case .energy:
                PhoneEnergyDetailScreen(store: home.energyStore, latestPolicy: home.latestEnergyPolicy,
                                        canWrite: home.settings.writeConfiguration != nil,
                                        publishedPolicy: home.syncStatus.snapshot?.liveWorkoutXPPolicy)
            case .workout(let id):
                KeptRow(home.history.workouts.first { $0.id == id } ?? place.summary(of: id)) { workout in
                    PhoneWorkoutDetailScreen(summary: workout, settings: home.settings,
                                             xpFinalizationRevision: home.xpFinalizationRevision, outcomeInbox: home.outcomeInbox,
                                             viewModel: home.workout(id, in: place), depth: depth(of: route))
                        .modifier(LogLookOutsideLog(isPad: false, opening: .inHome(id)))
                }
            case .holding(let id):
                if let store = home.forecast {
                    HoldingWorkoutPage(id: id, store: store, grid: home.viewModel, training: home.training, added: { place.back() })
                }
            default:
                if let store = home.forecast { HomeForecastPage(route: route, store: store, place: place) }
            }
        }
    }
}

/// A page that stays as it was opened when its row leaves the list.
private struct KeptRow<Row, Content: View>: View {
    let row: Row?
    @ViewBuilder let content: (Row) -> Content
    @State private var opened: Row?

    init(_ row: Row?, @ViewBuilder content: @escaping (Row) -> Content) {
        self.row = row
        self.content = content
        _opened = State(initialValue: row)
    }

    var body: some View {
        if let row = row ?? opened { content(row) }
    }
}

/// One of the forecast's iPhone pages, by its route.
private struct HomeForecastPage: View {
    let route: HomeRoute
    @Bindable var store: XPForecastPhoneStore
    @Bindable var place: HomePlace

    var body: some View {
        switch route {
        case .month: XPForecastMonthScreen(store: store, keptDay: $place.monthDay)
        case .compare: XPForecastCompare(store: store)
        case .session(let planID):
            if let session = store.session(planID: planID) { XPForecastSessionScreen(store: store, session: session, isHomes: true) }
        case .sets(let planID, let exerciseID):
            if let session = store.session(planID: planID) {
                XPForecastSetScreen(store: store, session: session, exerciseID: exerciseID, keptSet: $place.openSet)
            }
        case .plan(let day): XPForecastPlanScreen(store: store, initialDay: day)
        case .energy, .workout, .inWorkout, .planned, .holding: EmptyView()
        }
    }
}

/// How Home is arranged, by the page's own size.
struct PadHomeLayout: Equatable {
    enum Band: Equatable { case wide, middle, narrow }

    let size: CGSize
    let band: Band
    let columnWidth: CGFloat
    /// Between the left column and the work area.
    let gap: CGFloat
    /// Between cards.
    let spacing: CGFloat
    /// Left clear at the foot, where the shell fades what scrolls.
    let foot: CGFloat = 16

    init(size: CGSize) {
        self.size = size
        band = size.width >= PadPanes.threePanes ? .wide : size.width >= PadPanes.twoPanes ? .middle : .narrow
        columnWidth = size.width >= 1_150 ? 418 : size.width >= 1_020 ? 384 : 356
        let isRoomy = size.height >= 760
        gap = size.width >= 1_150 ? 20 : 16
        spacing = isRoomy ? 14 : 10
    }

    var isRoomy: Bool { size.height >= 760 }
    var workWidth: CGFloat { band == .wide ? size.width - columnWidth - gap : size.width }
    var workPadding: CGFloat { workWidth >= 700 ? 18 : band == .wide && size.height < 650 ? 12 : 14 }
    var tileHeight: CGFloat { band == .narrow ? 92 : size.height < 650 ? 86 : isRoomy ? 112 : 100 }
    /// The chosen day beside its session's breakdown.
    var dayWidth: CGFloat { workWidth >= 840 ? 336 : workWidth >= 740 ? 306 : ((workWidth - 2 * workPadding) * 0.42).rounded() }
    /// A page inside the work area, less its edges.
    var work: CGSize { CGSize(width: workWidth - 2 * workPadding, height: size.height - foot - 2 * workPadding) }
}

/// Home on iPad. What the player has, on the left, stays put; what it opens
/// stands on the right, beginning with the week. A narrower page stacks the
/// two, and what is opened covers them.
struct PadHomePage: View {
    let home: PhoneHomeScreen
    let place: HomePlace
    let plan: PlanPlace
    let isOpen: Bool
    /// Opens a workout, by its id, in the Log.
    let openLog: (String) -> Void
    @ObservedObject private var viewModel: SkillGridViewModel
    @ObservedObject private var settings: ConnectionSettings
    @ObservedObject private var energyStore: RecoveryEnergyStore
    @ObservedObject private var history: PhoneAdventureLogViewModel
    @ObservedObject private var syncStatus: PhoneWorkoutSyncStatusViewModel

    init(home: PhoneHomeScreen, place: HomePlace, plan: PlanPlace, isOpen: Bool, openLog: @escaping (String) -> Void) {
        self.home = home
        self.place = place
        self.plan = plan
        self.isOpen = isOpen
        self.openLog = openLog
        viewModel = home.viewModel
        settings = home.settings
        energyStore = home.energyStore
        history = home.history
        syncStatus = home.syncStatus
    }

    private var forecast: XPForecastPhoneStore? { home.forecast }
    private var isConnected: Bool { settings.configuration != nil || (forecast != nil && XPForecastDemo.isEnabled) }

    /// When the balance is another device's and last night is not in it yet,
    /// the time it was read.
    private var energyKnownAt: Date? {
        #if DEBUG
        if place.showsEnergyFromElsewhere { return Date.now.addingTimeInterval(-15 * 3_600) }
        #endif
        return energyStore.followedNightIsMissing ? energyStore.followedAsOf : nil
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = PadHomeLayout(size: proxy.size)
            let isWide = layout.band == .wide
            let work = shownWork(layout)
            let covers = !isWide && isCovering(work)
            ZStack(alignment: .topLeading) {
                Group {
                    if isWide { column(layout, work: showsGate ? nil : work) } else { stacked(layout) }
                }
                .frame(width: isWide ? layout.columnWidth : layout.size.width, height: layout.size.height)
                .opacity(covers ? 0 : 1)
                .allowsHitTesting(!covers)
                .zIndex(1)
                if isWide || covers {
                    workArea(work, layout, covers: covers)
                        .padding(.bottom, layout.foot)
                        .frame(width: layout.workWidth, height: layout.size.height)
                        .offset(x: isWide ? layout.columnWidth + layout.gap : 0)
                }
            }
            .environment(\.padHomeIsShort, isWide && !layout.isRoomy)
            .opacity(plan.isOpen ? 0 : 1)
            .allowsHitTesting(!plan.isOpen)
            .padPageKeys(isOpen && !plan.isOpen) {
                PadHomeKeys(home: home, place: place, work: work, size: layout.work, staysInWeek: layout.band != .narrow)
            }
            if let forecast, let day = plan.openedOn {
                PadPlanPage(store: forecast, initialDay: day) { plan.close() }
                    .frame(width: layout.size.width, height: layout.size.height)
            }
        }
        .preferredColorScheme(.dark)
        .containerIdentifier("phone.home.screen")
        .onAppear { home.syncForecast() }
        .onChange(of: settings.configurationVersion) { home.syncForecast() }
        .onChange(of: energyStore.balance) { forecast?.energy = home.energyTier }
        .onChange(of: energyStore.isKnown) { forecast?.energy = home.energyTier }
        .task(id: forecast?.connection?.scope) { await forecast?.readWeekIfNeeded() }
        .onChange(of: forecast?.nudgeDestination, initial: true) { place.follow(forecast, plan: plan) }
        .onChange(of: isGone, initial: true) { if isGone { place.closeWhatIsGone() } }
        .onAppear { if !plan.isOpen { place.matchDay(in: forecast) } }
        .onChange(of: plan.isOpen) { if !plan.isOpen { place.matchDay(in: forecast, afterPlanning: true) } }
    }

    // MARK: What is open

    /// What the work area shows: the player's choice, or Home's own.
    private func shownWork(_ layout: PadHomeLayout) -> HomeWork {
        let opening = HomeWork.opening(hasForecast: forecast != nil, latestWorkoutID: home.latestWorkout?.id)
        guard let opened = HomeWork(opened: place.path, showsBreakdownBeside: layout.band != .narrow) else { return opening }
        switch opened {
        case .workout(let id): return history.workouts.contains { $0.id == id } ? opened : opening
        case .month, .compare, .week, .holding: return forecast == nil ? opening : opened
        case .session(let planID, _): return forecast?.session(planID: planID) == nil ? opening : opened
        case .energy: return opened
        }
    }

    /// Nothing is connected and nothing was asked for: the shut gate stands
    /// where the week would, and no card has opened it.
    private var showsGate: Bool { !isConnected && place.path.isEmpty }

    /// A stacked Home has the week in it. Anything else covers it, once it was asked for.
    private func isCovering(_ work: HomeWork) -> Bool {
        if case .week = work { return false }
        return !place.path.isEmpty
    }

    /// The open session has been done or taken out of the plan, or the open
    /// workout is no longer in the Log, and the page that has it no longer says
    /// which it is.
    private var isGone: Bool {
        if let id = place.path.openWorkoutID {
            return history.lastSuccessfulUpdate != nil && !history.workouts.contains { $0.id == id }
        }
        guard let forecast, forecast.week != nil, forecast.unread == nil,
              let planID = place.openPlanID, !forecast.isUpdating(planID: planID) else { return false }
        return !forecast.holds(planID: planID)
    }

    // MARK: The left column

    private func column(_ layout: PadHomeLayout, work: HomeWork?) -> some View {
        PadHomeColumn(gap: layout.gap, minHeight: layout.size.height - layout.foot) {
            VStack(spacing: layout.spacing) {
                banner
                PadHomeProgressCard(home: home, viewModel: viewModel, isAcross: false, openSession: openSession)
                HomeFadingPanel(grid: viewModel, forecast: forecast, revision: home.xpFinalizationRevision, chosen: work?.holdingID,
                                gap: layout.gap) { place.open(.holding(id: $0)) }
                if let forecast, isConnected {
                    PadHomeForecastRow(store: forecast, isChosen: work?.isForecast == true, gap: layout.gap) { place.close() }
                }
                PadHomeEnergyCard(store: energyStore, home: home, isChosen: work == .energy, gap: layout.gap, knownAt: energyKnownAt,
                                  isTight: layout.columnWidth < 400) { place.open(.energy) }
                    .fixedSize(horizontal: false, vertical: true)
                PadHomeSkills(home: home, history: history, viewModel: viewModel, tileHeight: layout.isRoomy ? 128 : 110,
                              isTight: layout.columnWidth < 400)
                PadHomeWorkoutCard(home: home, history: history, columns: 1, isChosen: work?.isWorkout == true, gap: layout.gap, open: openLog)
                    .frame(maxHeight: .infinity)
                notice
            }
        }
        .refreshable { await home.refreshWorkoutProgress() }
    }

    @ViewBuilder
    private var banner: some View {
        if home.needsWeight { PhoneWeightPrompt() }
        if let weekend { PhoneBonusWeekendBanner(weekend: weekend) }
        SmithVisitorCard(home: true)
    }

    private var weekend: BonusWeekend? {
        #if DEBUG
        if let picture = place.pictureWeekend { return picture }
        #endif
        return viewModel.bonusWeekend
    }

    @ViewBuilder
    private var notice: some View {
        if let message = home.secondaryErrorMessage { PhoneHomeNotice(message: message) }
    }

    private func openSession(_ planID: String) {
        guard let forecast else { return }
        place.open(.session(planID: planID))
        forecast.showDay(of: planID)
    }

    // MARK: Stacked

    private func stacked(_ layout: PadHomeLayout) -> some View {
        let isNarrow = layout.band == .narrow
        let width = layout.size.width
        return ScrollView {
            VStack(spacing: layout.spacing) {
                banner
                PadHomeProgressCard(home: home, viewModel: viewModel, isAcross: width >= 560, openSession: openSession)
                HomeFadingPanel(grid: viewModel, forecast: forecast, revision: home.xpFinalizationRevision, columns: width >= 560 ? 8 : 5) {
                    place.open(.holding(id: $0))
                }
                if isConnected {
                    if forecast != nil {
                        week(layout).frame(maxHeight: .infinity)
                    }
                } else {
                    PadHomeGate().frame(minHeight: isNarrow ? 380 : 520, maxHeight: .infinity)
                }
                if isNarrow {
                    energy(layout)
                    PadHomeSkills(home: home, history: history, viewModel: viewModel, tileHeight: 112)
                } else {
                    HStack(spacing: layout.spacing) {
                        energy(layout).frame(width: ((width - layout.spacing) * (width < 800 ? 0.45 : 0.49)).rounded())
                        PadHomeSkills(home: home, history: history, viewModel: viewModel, isTight: width < 800)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                PadHomeWorkoutCard(home: home, history: history, columns: width >= 800 ? 3 : 2, isChosen: false, gap: nil, open: openLog)
                notice
            }
            .frame(minHeight: layout.size.height - layout.foot)
        }
        .scrollIndicators(.hidden)
        .refreshable { await home.refreshWorkoutProgress() }
    }

    private func energy(_ layout: PadHomeLayout) -> some View {
        let isHalf = layout.band == .middle && layout.size.width < 800
        return PadHomeEnergyCard(store: energyStore, home: home, isChosen: false, gap: nil, knownAt: energyKnownAt,
                                 isTight: isHalf, changeIsBelow: isHalf) { place.open(.energy) }
    }

    /// The week as one card of a stacked Home.
    @ViewBuilder
    private func week(_ layout: PadHomeLayout) -> some View {
        if let forecast {
            forecastWeek(forecast, layout, height: nil)
        }
    }

    // MARK: The work area

    @ViewBuilder
    private func workArea(_ work: HomeWork, _ layout: PadHomeLayout, covers: Bool) -> some View {
        if showsGate {
            PadHomeGate()
        } else if case .week = work, let forecast {
            forecastWeek(forecast, layout, height: layout.work.height)
        } else if case .workout(let id) = work, let workout = history.workouts.first(where: { $0.id == id }) {
            // Measured in each page: one measured round the stack is not passed on to an open page while the window is dragged.
            let look = LogLookOutsideLog(isPad: true, opening: .inHome(id))
            VStack(alignment: .leading, spacing: 4) {
                // A page inside the workout has Back at its own top.
                if covers, place.path.inside(workout: id).isEmpty { PadHomeBack { place.back() } }
                PadDetailStack(path: place.pages(inside: id)) {
                    PhoneWorkoutDetailScreen(summary: workout, settings: settings, xpFinalizationRevision: home.xpFinalizationRevision,
                                             outcomeInbox: home.outcomeInbox, viewModel: home.workout(id, in: place))
                        .modifier(look)
                } destination: { route in
                    if case .inWorkout(_, let page) = route {
                        LogInnerPage(route: page, model: home.workout(id, in: place)).modifier(look)
                    }
                }
                .id(workout.id)
            }
            .padWorkPane(padding: layout.workPadding)
        } else {
            page(work, layout, covers: covers).padWorkPane(padding: layout.workPadding)
        }
    }

    @ViewBuilder
    private func forecastWeek(_ store: XPForecastPhoneStore, _ layout: PadHomeLayout, height: CGFloat?) -> some View {
        if !store.isPlanned, let week = store.week, !store.weekModel.tiles.contains(where: { store.rivalDay($0.day.start) != nil }) {
            PadHomeTeaser(week: week, height: height) { plan.open(on: store.today) }
                .padWorkPane(padding: layout.workPadding)
        } else {
            PadHomeWeek(store: store, place: place, plan: plan, breakdown: place.openPlanID, height: height, width: layout.work.width,
                        showsBreakdown: layout.band != .narrow, tileHeight: layout.tileHeight, dayWidth: layout.dayWidth)
                .padWorkPane(padding: layout.workPadding)
        }
    }

    @ViewBuilder
    private func page(_ work: HomeWork, _ layout: PadHomeLayout, covers: Bool) -> some View {
        switch work {
        case .energy:
            // Unconnected, it stands where the gate would, so Back is needed there too.
            PadHomeEnergy(store: energyStore, home: home, knownAt: energyKnownAt,
                          back: covers || !isConnected ? { place.back() } : nil, size: layout.work)
        case .month:
            if let forecast { PadHomeMonth(store: forecast, place: place, plan: plan, isCovering: covers, size: layout.work) }
        case .compare:
            if let forecast { PadHomeCompare(store: forecast, size: layout.work) { place.back() } }
        case .session(let planID, let exerciseID):
            if let forecast, let session = forecast.session(planID: planID) {
                PadHomeSession(store: forecast, place: place, session: session, exerciseID: exerciseID, size: layout.work,
                               staysInWeek: layout.band != .narrow)
            }
        case .holding(let id):
            if let forecast {
                HoldingWorkoutPage(id: id, store: forecast, grid: viewModel, training: home.training, pane: layout.work,
                                   back: covers ? { place.back() } : nil)
                    .id(id)
            }
        case .week, .workout: EmptyView()
        }
    }
}

/// The plan against a week of rest, beside Home.
private struct PadHomeCompare: View {
    let store: XPForecastPhoneStore
    let size: CGSize
    let back: () -> Void

    var body: some View {
        let screen = store.week.map {
            XPForecastCompareScreen(payload: $0, calendar: store.calendar, pane: CGSize(width: size.width, height: size.height - 56))
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PadHomeBack(action: back)
                PadHomePageTitle(name: XPForecastCompareScreen.title)
                Spacer(minLength: 4)
                if let screen {
                    SectionLabel("By \(screen.endLabel)", colour: IronroadStyle.muted, size: PadPanes.Size.caption).lineLimit(1)
                }
            }
            if let screen {
                PadHomeFitted(scrolls: true) { _ in screen }
            } else {
                PadHomeUnread(load: store.weekLoad, what: "Reading your plan.") { Task { await store.refreshWeek() } }
            }
        }
    }
}

/// Before an account is connected: the shut gate, and the one way through it.
private struct PadHomeGate: View {
    @Environment(\.openConnection) private var openConnection

    var body: some View {
        GeometryReader { proxy in
            let isTall = proxy.size.height > proxy.size.width
            ZStack {
                Image(isTall ? "WorldClosedGate" : "WorldClosedGateWide").resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: isTall ? .top : .center)
                    .clipped()
                Color.black.opacity(0.36)
                VStack(spacing: 14) {
                    PixelIcon(rows: PhoneLogPixelArt.lock).frame(width: 64, height: 64)
                    Text(ConnectionCopy.promptTitle).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                    Button { openConnection() } label: {
                        Text(ConnectionCopy.promptAction).font(IronroadStyle.gameFont(size: 20)).padHomeBronzeButton(height: 50).frame(width: 200)
                    }
                    .buttonStyle(.plain)
                    .padHover(cornerRadius: 5)
                    .accessibilityIdentifier("phone.connect-prompt.action")
                }
                .padding(28)
                .frame(width: 320)
                .background(IronroadStyle.inset.opacity(0.86), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth) }
                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.56)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PadPanes.cornerRadius).strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
    }
}

/// Home's keys, by what stands in the work area. In the week the left and
/// right arrows move the chosen day and with Command the week, and T is today;
/// in a session the up and down arrows change exercise.
private struct PadHomeKeys: View {
    let home: PhoneHomeScreen
    let place: HomePlace
    let work: HomeWork
    /// The work area's, and whether the week in it has room for a breakdown.
    let size: CGSize
    let staysInWeek: Bool

    var body: some View {
        ZStack {
            if !place.path.isEmpty { key("Back", "[", .command) { back() } }
            if let store = home.forecast {
                switch work {
                case .month:
                    key("Day before", .leftArrow) { moveInMonth(-1, store) }
                    key("Day after", .rightArrow) { moveInMonth(1, store) }
                    key("Week before", .upArrow) { moveInMonth(-7, store) }
                    key("Week after", .downArrow) { moveInMonth(7, store) }
                    key("Next month", .rightArrow, .command) { Task { await store.showMonth(offset: store.monthOffset + 1) } }
                    key("Month before", .leftArrow, .command) {
                        if store.monthOffset > 0 { Task { await store.showMonth(offset: store.monthOffset - 1) } }
                    }
                case .session(let planID, let chosen):
                    if let session = store.session(planID: planID),
                       let shown = PadHomeSession.shownExerciseID(chosen, of: session, at: place, in: size) {
                        key("Exercise before", .upArrow) { moveExercise(-1, from: shown, in: session) }
                        key("Next exercise", .downArrow) { moveExercise(1, from: shown, in: session) }
                    }
                case .week:
                    key("Day before", .leftArrow) { move(-1, store) }
                    key("Day after", .rightArrow) { move(1, store) }
                    key("Week before", .leftArrow, .command) { PadHomeWeek.turn(-1, store: store, place: place) }
                    key("Next week", .rightArrow, .command) { PadHomeWeek.turn(1, store: store, place: place) }
                    key("Today", "t", []) { PadHomeWeek.showToday(store: store, place: place) }
                case .compare, .energy, .workout, .holding: EmptyView()
                }
            }
        }
    }

    private func key(_ words: String, _ key: KeyEquivalent, _ modifiers: EventModifiers = [], action: @escaping () -> Void) -> some View {
        Button(words, action: action).keyboardShortcut(key, modifiers: modifiers)
    }

    private func back() {
        if case .session = work { PadHomeSession.leave(place, size: size, staysInWeek: staysInWeek) } else { place.back() }
    }

    private func move(_ days: Int, _ store: XPForecastPhoneStore) {
        let tiles = store.weekModel.tiles
        guard let chosen = store.chosenTile, let now = tiles.firstIndex(where: { $0.id == chosen.id }),
              tiles.indices.contains(now + days) else { return }
        store.selectedDay = tiles[now + days].day.start
        place.close()
    }

    private func moveInMonth(_ days: Int, _ store: XPForecastPhoneStore) {
        let cells = store.monthModel.cells.filter(\.inMonth)
        guard let now = cells.firstIndex(where: { $0.day.start == place.monthDay }) ?? cells.firstIndex(where: \.isToday) ?? cells.indices.first
        else { return }
        // Past days with nothing done in them are stepped over.
        var next = now + days
        while cells.indices.contains(next), !cells[next].canBeChosen { next += days }
        if cells.indices.contains(next) { place.monthDay = cells[next].day.start }
    }

    private func moveExercise(_ steps: Int, from shown: String, in session: XPForecastSessionPayload) {
        let exercises = session.exercises
        guard let now = exercises.firstIndex(where: { $0.exerciseID == shown }), exercises.indices.contains(now + steps) else { return }
        place.choose(exerciseID: exercises[now + steps].exerciseID, planID: session.planID)
    }
}

#if DEBUG
/// Draws the page at another iPad's size, made smaller where it would not fit.
private struct PadHomePictureSize: ViewModifier {
    let size: CGSize?

    func body(content: Content) -> some View {
        if let size {
            GeometryReader { proxy in
                content
                    .frame(width: size.width, height: size.height)
                    .border(IronroadStyle.decay)
                    .scaleEffect(min(1, proxy.size.width / size.width, proxy.size.height / size.height), anchor: .topLeading)
            }
        } else {
            content
        }
    }
}
#endif
