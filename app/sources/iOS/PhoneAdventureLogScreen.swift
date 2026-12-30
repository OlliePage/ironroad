import Combine
import IronroadCore
import SwiftUI
import UIKit

/// The phone's read-only, server-recorded workout history.
///
/// History is deliberately presented from the immutable scoring payloads. The
/// app never asks Hevy for a workout and never recalculates historical XP.
struct PhoneAdventureLogScreen: View {
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    let unseenOutcomeCount: Int
    let openOutcomeInbox: () -> Void
    /// Nil when the caller has no diaries store to share (every existing
    /// call site) — the Lifts list then simply marks nothing
    /// (it-diaries-polish task 3).
    var diaries: PhoneDiaryStore?
    private let pets: PhonePetStore?
    private let itemLog: PhoneItemLogStore?
    @StateObject private var viewModel: PhoneAdventureLogViewModel
    private let managesLifecycle: Bool
    private let outcomeInbox: PhoneOutcomeInbox?
    private let refreshAction: @MainActor () async -> Void
    private let removalDidComplete: @MainActor () async -> Void
    private let dropDidOpen: @MainActor () async -> Void
    /// Stage 5, Task 3: lets a `--ironroad-demo-activity-receipts` fixture
    /// (and tests) replace the workout-detail and "Same activity?" network
    /// calls without a server. `nil` in production, where
    /// `PhoneWorkoutDetailScreen`'s own defaults reach the real API.
    private let detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?
    private let activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?
    /// False while the shell keeps the Log mounted behind another tab.
    private let isActive: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LiveWorkoutStore.self) private var liveWorkout: LiveWorkoutStore?
    @Environment(PhoneBestiaryStore.self) private var bestiary: PhoneBestiaryStore?
    @State private var isMounted = false
    @State private var managedRefreshTask: Task<Void, Never>?
    /// What is open. The shell shares it with the iPad's page, so a window
    /// made narrower or wider keeps the player's place.
    private let sharedPlace: LogPlace?
    @State private var ownPlace: LogPlace
    private var place: LogPlace { sharedPlace ?? ownPlace }
    private var logLiftsViewModel: PhoneLogLiftsViewModel { place.lifts(settings: settings) }

    init(
        settings: ConnectionSettings,
        xpFinalizationRevision: Int = 0,
        unseenOutcomeCount: Int,
        openOutcomeInbox: @escaping () -> Void,
        permitsRefresh: @escaping @MainActor () -> Bool = { true },
        outcomeInbox: PhoneOutcomeInbox? = nil,
        diaries: PhoneDiaryStore? = nil,
        pets: PhonePetStore? = nil,
        itemLog: PhoneItemLogStore? = nil
    ) {
        self.init(settings: settings, xpFinalizationRevision: xpFinalizationRevision,
                  unseenOutcomeCount: unseenOutcomeCount, openOutcomeInbox: openOutcomeInbox,
                  viewModel: PhoneAdventureLogViewModel(settings: settings, permitsRefresh: permitsRefresh),
                  managesLifecycle: true, outcomeInbox: outcomeInbox, diaries: diaries,
                  pets: pets, itemLog: itemLog)
    }

    init(
        settings: ConnectionSettings,
        xpFinalizationRevision: Int = 0,
        unseenOutcomeCount: Int,
        openOutcomeInbox: @escaping () -> Void,
        viewModel: PhoneAdventureLogViewModel,
        managesLifecycle: Bool = false,
        refresh: (@MainActor () async -> Void)? = nil,
        removed: (@MainActor () async -> Void)? = nil,
        dropOpened: (@MainActor () async -> Void)? = nil,
        outcomeInbox: PhoneOutcomeInbox? = nil,
        detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)? = nil,
        activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)? = nil,
        diaries: PhoneDiaryStore? = nil,
        pets: PhonePetStore? = nil,
        itemLog: PhoneItemLogStore? = nil,
        isActive: Bool = true,
        initialTab: PhoneLogTab = .workouts,
        place: LogPlace? = nil
    ) {
        self.settings = settings
        self.xpFinalizationRevision = xpFinalizationRevision
        self.unseenOutcomeCount = unseenOutcomeCount
        self.openOutcomeInbox = openOutcomeInbox
        self.managesLifecycle = managesLifecycle
        self.outcomeInbox = outcomeInbox
        self.diaries = diaries
        self.pets = pets
        self.itemLog = itemLog
        self.refreshAction = refresh ?? { await viewModel.refresh() }
        self.removalDidComplete = removed ?? refresh ?? { await viewModel.refresh() }
        self.dropDidOpen = dropOpened ?? {}
        self.detailRequest = detailRequest
        self.activityAnswerRequest = activityAnswerRequest
        self.isActive = isActive
        sharedPlace = place
        _ownPlace = State(initialValue: LogPlace(tab: initialTab))
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        NavigationStack(path: Binding(get: { place.path }, set: { place.path = $0 })) {
            ZStack {
                PhoneDestinationBackground()

                // Pinned above the List, as Challenges does: the first row of a
                // List sits on its top edge, where the system draws a scroll-edge
                // blur (TestFlight build 3581, 8 Oct 2026).
                VStack(spacing: 0) {
                    logTabSwitch
                        .padding(EdgeInsets(top: 5, leading: 2, bottom: 8, trailing: 2))

                    if place.tab == .collections {
                        collections
                    } else {
                        List {
                            if place.tab == .workouts {
                                UnsentWorkoutRows(logged: viewModel.workouts, insets: EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                WaitingWorkoutRows(waiting: viewModel.waiting, insets: EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                content
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                            } else {
                                PhoneLogLiftsSection(model: logLiftsViewModel, openLift: { place.openLift($0) },
                                                     diaries: diaries, keptQuery: Bindable(place).liftQuery)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.hidden)
                        .hidingTopScrollEdgeEffect()
                        .refreshable {
                            await beginRefresh()?.value
                            if logLiftsViewModel.hasLoadedOnce {
                                await logLiftsViewModel.refresh()
                            }
                        }
                    }
                }
            }
            .collectionDetail(Bindable(place).collectionDetail, pets: pets)
            .sealedRewardDetail(Bindable(place).stackedDrop, identifier: "phone.adventure-log.drop", isActive: isActive,
                                settings: settings, itemLog: itemLog, unseen: Bindable(place).unseenDrops)
            .tint(IronroadStyle.figure)
            .containerBackground(.clear, for: .navigation)
            // The shell draws the header. Match the other root destinations:
            // an empty native bar adds a scroll-edge blur over the tab row.
            .toolbar(.hidden, for: .navigationBar)
            // One destination, outside the lazy List and its lift-row buttons.
            .navigationDestination(for: LogRoute.self) { page(for: $0) }
        }
        .environment(\.logLook, LogLook.iPhone.with(\.opening, .inStack))
        .id(settings.configurationVersion)
        .preferredColorScheme(.dark)
        .modifier(LogUpkeep(place: place, viewModel: viewModel, isActive: isActive, showDrop: showDrop))
        .modifier(WorkoutDeletionQuestion(store: place.deletion(settings: settings), deleted: wasDeleted))
        .onAppear {
            guard managesLifecycle else { return }
            isMounted = true
            viewModel.resumeRefresh()
            _ = beginRefresh()
        }
        .onDisappear {
            guard managesLifecycle else { return }
            isMounted = false
            stopManagedRefresh()
        }
        .onChange(of: settings.configurationVersion) { _, _ in
            place.clear()
            guard managesLifecycle else { return }
            _ = beginRefresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard managesLifecycle, isMounted else { return }
            if phase == .active {
                viewModel.resumeRefresh()
                _ = beginRefresh()
            } else {
                stopManagedRefresh()
            }
        }
        .onChange(of: xpFinalizationRevision) { _, _ in
            guard managesLifecycle else { return }
            _ = beginRefresh()
        }
        .accessibilityIdentifier("phone.adventure-log.screen")
    }

    /// A page over the list. The row it came from may have gone since, so what
    /// it shows is what was opened rather than what the list now holds.
    @ViewBuilder
    private func page(for route: LogRoute) -> some View {
        switch route {
        case .workout(let id):
            if let summary = place.summary(of: id, in: viewModel.workouts) {
                PhoneWorkoutDetailScreen(
                    summary: summary,
                    settings: settings,
                    xpFinalizationRevision: xpFinalizationRevision,
                    outcomeInbox: outcomeInbox,
                    viewModel: detailModel(for: id)
                )
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            }
        case .lift:
            if let lift = place.lift {
                PhoneLiftRecordScreen(record: lift, skill: lift.skill, diaries: diaries)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            }
        case .skill(let id, _), .exercise(let id, _, _), .set(let id, _, _, _):
            LogInnerPage(route: route, model: detailModel(for: id))
        }
    }

    private func detailModel(for id: String) -> PhoneWorkoutDetailViewModel {
        place.detail(of: id, settings: settings, request: detailRequest, answerRequest: activityAnswerRequest) {
            await viewModel.refresh()
        }
    }

    /// Workouts stays the default so nothing about the timeline changes for a
    /// player who never opens Lifts.
    private var logTabSwitch: some View {
        LogTabSwitch(place: place, showsCollections:
            LogCollectionsPresentation.showsTab(hasItemLog: itemLog != nil, hasPets: pets != nil))
    }

    /// Not in the List: a lazy grid draws only the cards in sight, but not
    /// inside a List row.
    private var collections: some View {
        ScrollView {
            PhoneLogCollections(itemLog: itemLog, pets: pets, open: { place.collectionDetail = $0 })
                .padding(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
        }
        .scrollIndicators(.hidden)
        .hidingTopScrollEdgeEffect()
        // The shell keeps the Log mounted, so appearing happens only once.
        .task(id: isActive) { if isActive { await refreshCollections() } }
        .refreshable { await refreshCollections() }
    }

    private func refreshCollections() async {
        async let petRefresh: Void? = pets?.refresh()
        async let itemRefresh: Void? = itemLog?.refresh()
        async let bestiaryRefresh: Void? = bestiary?.refresh()
        _ = await (petRefresh, itemRefresh, bestiaryRefresh)
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.workouts.isEmpty,
           viewModel.isLoading || (viewModel.lastSuccessfulUpdate == nil && viewModel.errorMessage == nil) {
            PhoneLogLoadingPanel(label: "READING THE LOG...")
        } else if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage),
                  viewModel.workouts.isEmpty
        {
            PhoneConnectPrompt()
        } else if let errorMessage = viewModel.errorMessage,
                  viewModel.workouts.isEmpty
        {
            PhoneLogMessagePanel(
                title: "LOG UNAVAILABLE",
                message: errorMessage,
                icon: .pixels(PhoneLogPixelArt.lock),
                seed: 3_001,
                actionTitle: "TRY AGAIN"
            ) {
                _ = beginRefresh()
            }
        } else if viewModel.workouts.isEmpty, viewModel.waiting.isEmpty, liveWorkout?.unsent.isEmpty != false {
            PhoneLogMessagePanel(
                title: "NO WORKOUTS YET",
                message: "Complete a workout and it will appear here.",
                icon: .journal,
                seed: 3_002
            )
        } else {
            if let errorMessage = viewModel.errorMessage {
                PhoneLogStatusBanner(
                    title: "SHOWING LAST LOADED RESULTS",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: 3_003
                )
            }

            ForEach(viewModel.workouts) { workout in
                // The card is drawn here rather than by the row so a drop's
                // button can sit inside it as the link's sibling: a button
                // nested in a navigation link's label does not reliably get
                // its own taps.
                VStack(alignment: .leading, spacing: 10) {
                    NavigationLink(value: LogRoute.workout(workout.id)) {
                        PhoneWorkoutRow(workout: workout, accountScope: settings.configuration == nil ? "" : settings.accountScope)
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()
                    .accessibilityIdentifier("phone.workout.row.\(workout.id)")

                    if let waiting = viewModel.drops.unopened(for: workout.id) {
                        PhoneWorkoutDropButton(
                            workoutID: workout.id,
                            isOpening: viewModel.openingDropIDs.contains(waiting.workoutID)
                        ) { showDrop(waiting.workoutID) }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .phoneLogSurface(
                    colour: IronroadStyle.phoneRail,
                    border: IronroadStyle.phoneBronze.opacity(0.82),
                    seed: PhoneLogSeed.value(for: workout.id, base: 3_100)
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // Without the destructive role, which takes the row away
                    // before the question is answered.
                    Button { ask(toDelete: workout.id) } label: { Label("Delete", systemImage: "trash") }
                    .tint(.red)
                    .accessibilityIdentifier("phone.workout.delete.\(workout.id)")
                }
            }
        }
    }

    private func ask(toDelete id: String) { Task { await place.deletion(settings: settings).ask(.one(id: id)) } }

    private func wasDeleted(_ id: String) {
        viewModel.workoutWasDeleted(id: id)
        outcomeInbox?.workoutWasDeleted(id)
        Task { await removalDidComplete() }
    }

    /// Shows a drop inside the panel: sealed until the player taps it, or
    /// already open if the bag has its items.
    private func showDrop(_ dropID: String) {
        place.drop = viewModel.sealedReward(for: dropID, opened: dropDidOpen)
    }

    private func beginRefresh() -> Task<Void, Never>? {
        guard managesLifecycle else {
            // The app owns the operation in its coordinator. This task only
            // joins a manual request; this view cannot retire that shared model.
            return Task { await refreshAction() }
        }
        guard isMounted, scenePhase == .active else { return nil }
        managedRefreshTask?.cancel()
        viewModel.cancelRefresh()
        let work = Task { _ = await viewModel.refresh() }
        managedRefreshTask = work
        return work
    }

    private func stopManagedRefresh() {
        managedRefreshTask?.cancel()
        managedRefreshTask = nil
        viewModel.suspendRefresh()
    }
}

/// What both the iPhone's Log and the iPad's look after while they are open.
struct LogUpkeep: ViewModifier {
    let place: LogPlace
    @ObservedObject var viewModel: PhoneAdventureLogViewModel
    let isActive: Bool
    let showDrop: (String) -> Void

    func body(content: Content) -> some View {
        content
            // The same drop can be opened from the workout's result while its
            // chest waits here, still sealed: show what the bag now holds.
            .onChange(of: viewModel.drops) { _, drops in
                if let chest = place.drop?.chest.reveal, chest.isShut, !drops.isUnopened(chest.dropID) {
                    showDrop(chest.dropID)
                }
            }
            // The Log opens on its list. A chest that is opening or open stays,
            // so its items are there to come back to.
            .onChange(of: isActive) { _, active in
                guard !active else { return }
                place.collectionDetail = nil
                if place.drop?.chest.reveal.isShut == true { place.drop = nil }
            }
            // The lifts stay as they were read until a workout comes or goes.
            .onChange(of: viewModel.workouts.map(\.id)) { before, _ in
                if !before.isEmpty { Task { await place.refreshLifts() } }
            }
            #if DEBUG
            .onChange(of: viewModel.workouts.map(\.id), initial: true) { _, _ in
                place.openWords(workouts: viewModel.workouts)
            }
            #endif
    }
}

/// Workouts | Lifts | Collections, styled like the approved lift-record concept.
struct LogTabSwitch: View {
    let place: LogPlace
    let showsCollections: Bool
    var isPad = false
    /// Its tiles are only just wide enough for their words above a narrow list.
    var isNarrow = false

    var body: some View {
        StoneTwoWaySwitch(
            tabs: showsCollections ? [.workouts, .lifts, .collections] : [.workouts, .lifts],
            selection: Binding(get: { place.tab }, set: { tab in
                if !isPad, tab != place.tab { place.choosePhoneTab() }
                place.tab = tab
            }),
            font: IronroadStyle.font(.label, size: isPad ? (isNarrow ? 15 : 17) : 14),
            label: {
                switch $0 {
                case .workouts: "WORKOUTS"
                case .lifts: "LIFTS"
                case .collections: "COLLECTIONS"
                }
            },
            identifier: {
                switch $0 {
                case .workouts: "phone.adventure-log.tab.workouts"
                case .lifts: "phone.adventure-log.tab.lifts"
                case .collections: "phone.adventure-log.tab.collections"
                }
            },
            tileHeight: isPad ? 44 : 32
        )
    }
}

/// A page inside a workout, drawn from the workout's own read.
struct LogInnerPage: View {
    let route: LogRoute
    @ObservedObject var model: PhoneWorkoutDetailViewModel
    /// How deep the workout itself lies: one page into the Log, further into a skill.
    var workoutDepth = PhoneShellNavigationDepth.firstPush

    private var depth: Int { depthInLog + workoutDepth - PhoneShellNavigationDepth.firstPush }

    private var depthInLog: Int {
        switch route {
        case .workout, .lift: PhoneShellNavigationDepth.firstPush
        case .skill, .exercise(workout: _, _, under: nil): PhoneShellNavigationDepth.secondPush
        case .exercise, .set(workout: _, exercise: _, _, under: nil): PhoneShellNavigationDepth.thirdPush
        case .set: PhoneShellNavigationDepth.fourthPush
        }
    }

    var body: some View {
        page.phoneShellNavigationDepth(depth)
            // The workout's own page reads it, and does not when this one was
            // laid over it from the start.
            .onChange(of: model.isLoading, initial: true) { _, isLoading in
                if !isLoading, isUnread { read() }
            }
    }

    private var isUnread: Bool { model.detail == nil && model.errorMessage == nil }
    private func read() { Task { if !model.isLoading { await model.refresh() } } }

    private func exercise(_ index: Int) -> WorkoutExercisePayload? {
        model.detail?.exercises.first { $0.index == index }
    }

    @ViewBuilder
    private var page: some View {
        if case .skill(_, let skill) = route, let detail = model.detail {
            PhoneWorkoutSkillSourcesScreen(detail: detail, skill: skill, depth: depth)
        } else if case .exercise(_, let index, let under) = route, let detail = model.detail, let exercise = exercise(index) {
            PhoneExerciseDetailScreen(
                exercise: exercise, activityReceipt: ActivityReceiptLookup.byExerciseIndex(in: detail)[index],
                workout: detail, depth: depth, under: under
            )
        } else if case .set(_, let exerciseIndex, let index, _) = route, let detail = model.detail,
                  let exercise = exercise(exerciseIndex), let set = exercise.sets.first(where: { $0.index == index }) {
            let best = detail.presentableNewBest(forExercise: exerciseIndex)
            PhoneSetDetailScreen(set: set, exerciseTitle: exercise.title, exerciseTemplateID: exercise.templateID,
                                 newBest: best?.set.index == index ? best : nil)
        } else if model.isLoading || isUnread {
            PhoneLogLoadingPanel(label: "OPENING WORKOUT...").padding(12)
        } else if model.detail == nil, let errorMessage = model.errorMessage {
            PhoneLogMessagePanel(title: "WORKOUT UNAVAILABLE", message: errorMessage, icon: .pixels(PhoneLogPixelArt.lock),
                                 seed: 3_404, actionTitle: "TRY AGAIN") { read() }
                .padding(12)
        } else {
            // The workout was read again and no longer holds it.
            PhoneLogMessagePanel(
                title: "WORKOUT UNAVAILABLE", message: "Open this workout again from your current Log.",
                icon: .pixels(PhoneLogPixelArt.lock), seed: 3_404
            )
            .padding(12)
        }
    }
}

extension View {
    /// The Log pins its tabs above the List, so the List's own top edge has
    /// nothing to soften; the iOS 26 effect would only blur the first card.
    @ViewBuilder func hidingTopScrollEdgeEffect() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}

private struct PhoneAdventureLogHero: View {
    let workoutCount: Int
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 13) {
            PhoneLogIcon.journal
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)

                Text(subtitle)
                    .font(IronroadStyle.font(.label))
                    .tracking(0.7)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 6)

            VStack(spacing: -2) {
                IronroadStyle.numberText(CountFormat.whole(workoutCount), size: 25)
                    .foregroundStyle(IronroadStyle.cream)
                Text(workoutCount == 1 ? "ENTRY" : "ENTRIES")
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.5)
                    .foregroundStyle(IronroadStyle.header)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            seed: 3_000,
            shadow: true
        )
    }
}

struct PhoneWorkoutRow: View {
    let workout: WorkoutSummaryPayload
    var accountScope: String = ""
    var sheenStore: PhonePersonalBestSheenStore = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                PhoneLogIcon.journal
                    .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(workout.title)
                            .font(IronroadStyle.gameFont(size: 20))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(IronroadStyle.figure)
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                            .multilineTextAlignment(.leading)
                        if PhoneNewBestPresentation.approvedArtworkAvailable, workout.hasNewBest {
                            PhoneNewBestRosette(size: 22).padding(.vertical, -1)
                        }
                        if let holder = workout.medal { MedalMark(medal: holder.medal, isCoin: true, size: 22).padding(.vertical, -1) }
                    }

                    Text(PhoneLogFormat.workoutDate(workout.endedAt))
                        .font(IronroadStyle.font(.label))
                        .tracking(0.3)
                        .foregroundStyle(IronroadStyle.header)
                        .multilineTextAlignment(.leading)

                    if !metadata.isEmpty {
                        IronroadStyle.numberText(metadata, size: 15)
                            .foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                PhoneXPBadge(
                    xp: workout.totalXPIncludingMuscleMemory,
                    state: workout.totalXP > 0 ? .awarded : .noAward
                )
                .fixedSize()

                if let badge = workout.logBadge { LogBadgeMark(badge: badge) }

                PhoneLinkChevron()
                    .foregroundStyle(IronroadStyle.header)
                    .padding(.top, 15)
            }

            WorkoutBestSetLine(workout: workout, showsRosette: false)
            // Under the name, and as wide as the row.
            ComparisonLines(lines: ComparisonLine.lines(workout.comparison), size: 16)
                .padding(.leading, 52)
                .padding(.top, -4)

            // A Health award never had exercises to record; "summary only"
            // would suggest something is missing. An activity with no Hevy
            // record (stage 5, Task 3) is the same shape.
            if isSummaryOnly {
                PhoneLogRecordFlag(
                    title: "SUMMARY ONLY",
                    colour: IronroadStyle.lagging
                )
            }

            PhoneWorkoutXPContext(debit: workout.recoveryEnergyDebit,
                                  outcome: workout.recoveryEnergyXP, bonuses: workout.bonuses,
                                  drinks: workout.drinks, workoutID: workout.id)

            // Ollie, 10 Oct 2026: replay adjustment lines never show on a
            // row; the workout detail keeps them inside a fold.
            PhoneWorkoutHistoryChanges(outcome: workout.recoveryEnergyXP, adjustments: nil)

            PhoneAttributionGrid(
                attributions: workout.attributions,
                bonus: workout.bonusAttributions,
                emptyMessage: emptyMessage
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(PhonePersonalBestSheen(workoutID: workout.id, hasNewBest: workout.hasNewBest, accountScope: accountScope, store: sheenStore))
    }

    var isSummaryOnly: Bool {
        !workout.detailsAvailable && ActivityReceipts.recordingApp(entryID: workout.id) == nil
    }

    var emptyMessage: String {
        workout.recoveryEnergyXP?.pendingHistoryExplanation
            ?? (workout.totalXP > 0
                ? "The saved award has no per-skill split."
                : "No skill XP was awarded.")
    }

    var metadata: String {
        var parts = [workout.countedLine].compactMap { $0 }
        if let duration = PhoneLogFormat.workoutDuration(
            startedAt: workout.startedAt,
            endedAt: workout.endedAt
        ) {
            parts.append(duration)
        }
        // The app's name fills the line beside the XP figure, so how long it
        // took goes beneath rather than after a dot.
        return parts.joined(separator: ActivityReceipts.recordingApp(entryID: workout.id) == nil ? "  ·  " : "\n")
    }
}

struct PhoneWorkoutDetailScreen: View {
    /// What the opener passes now. Home passes its latest workout, which can
    /// become another one while this page is open.
    private let passedSummary: WorkoutSummaryPayload
    @State private var openedSummary: WorkoutSummaryPayload
    /// The workout this page was opened for, as last read.
    private var summary: WorkoutSummaryPayload {
        passedSummary.id == openedSummary.id ? passedSummary : openedSummary
    }
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    private let outcomeInbox: PhoneOutcomeInbox?
    private let foldsExpandedInitially: Bool
    /// This page's own depth in the shell stack; everything it opens goes one deeper.
    private let depth: Int
    // SwiftUI can reconstruct this value with the old summary after settings change.
    // State retains the scope that originally mounted this destination.
    @State private var originScope: String
    @StateObject private var viewModel: PhoneWorkoutDetailViewModel
    @Environment(\.logLook) private var look

    /// `viewModel` is a read somebody else keeps, so that it outlives this page.
    init(
        summary: WorkoutSummaryPayload,
        settings: ConnectionSettings,
        xpFinalizationRevision: Int,
        outcomeInbox: PhoneOutcomeInbox? = nil,
        viewModel: PhoneWorkoutDetailViewModel? = nil,
        detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)? = nil,
        activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)? = nil,
        onActivityAnswered: (@MainActor () async -> Void)? = nil,
        foldsExpandedInitially: Bool = false,
        depth: Int = PhoneShellNavigationDepth.firstPush
    ) {
        _originScope = State(initialValue: ReadRequestIdentity.current(settings).scope)
        self.depth = depth
        passedSummary = summary
        _openedSummary = State(initialValue: summary)
        self.settings = settings
        self.xpFinalizationRevision = xpFinalizationRevision
        self.outcomeInbox = outcomeInbox
        self.foldsExpandedInitially = foldsExpandedInitially
        _viewModel = StateObject(
            wrappedValue: viewModel ?? PhoneWorkoutDetailViewModel(
                workoutID: summary.id,
                settings: settings,
                request: detailRequest ?? PhoneActivityAPI.detail,
                answerRequest: activityAnswerRequest ?? PhoneActivityAPI.answerQuestion,
                onAnswered: onActivityAnswered
            )
        )
    }

    var body: some View {
        ZStack {
            if !look.isPad { PhoneDestinationBackground() }

            if isOriginCurrent {
                ScrollView {
                    LazyVStack(spacing: look.size(10, look.isCompact ? 10 : 12)) {
                        PhoneLogHeroCard(
                            eyebrow: "WORKOUT",
                            title: viewModel.detail?.title ?? summary.title,
                            metadata: workoutMetadata,
                            xp: displayTotalXP,
                            logBadge: recordingApp == .ironroad ? nil : recordingApp,
                            icon: .journal,
                            seed: 3_400,
                            // The list has the counts until the page has been read.
                            comparison: ComparisonLine.lines(viewModel.detail.map(\.comparison) ?? summary.comparison, now: .now)
                        )
                        if let outcomeInbox {
                            PhoneWorkoutResultButton(workoutID: summary.id,
                                settings: settings, inbox: outcomeInbox, originScope: originScope)
                        }
                        detailContent
                        if viewModel.detail?.historyAdjustments?.isEmpty == false || watchForge != nil {
                            PhoneWorkoutDetailsFold(adjustments: viewModel.detail?.historyAdjustments ?? [],
                                                    watchForge: watchForge,
                                                    expanded: foldsExpandedInitially)
                        }
                    }
                    .modifier(PhoneLogColumn(sides: CGFloat(TileLabelMetrics.screenContentPadding)))
                }
                .scrollIndicators(.hidden)
                .padLogScroll(.workout(summary.id))
                .refreshable { await refreshIfCurrent() }
            } else {
                PhoneLogMessagePanel(
                    title: "WORKOUT UNAVAILABLE",
                    message: "Open this workout again from your current Log.",
                    icon: .pixels(PhoneLogPixelArt.lock),
                    seed: 3_404
                )
                .padding(.horizontal, CGFloat(TileLabelMetrics.screenContentPadding))
            }
        }
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: settings.configurationVersion) {
            await refreshIfCurrent()
        }
        .onChange(of: passedSummary) { _, latest in
            if latest.id == openedSummary.id { openedSummary = latest }
        }
        .onChange(of: xpFinalizationRevision) { _, _ in
            Task { await refreshIfCurrent() }
        }
    }

    private var isOriginCurrent: Bool {
        settings.configuration != nil && ReadRequestIdentity.current(settings).scope == originScope
    }

    private var watchForge: (() -> Void)? {
        guard let outcomeInbox, let forged = viewModel.forged else { return nil }
        return { outcomeInbox.presentedDetail = .forgeAgain(forged) }
    }

    private func refreshIfCurrent() async {
        guard isOriginCurrent else { return }
        await viewModel.refresh()
    }

    @ViewBuilder
    private var detailContent: some View {
        if let detail = viewModel.detail {
            if let errorMessage = viewModel.errorMessage {
                PhoneLogStatusBanner(
                    title: "SHOWING LAST LOADED DETAIL",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: 3_401
                )
            }

            PhoneWorkoutNewBests(detail: detail, depth: depth + 1)
            PhoneWorkoutShortfalls(detail: detail, depth: depth + 1)
            PhoneWorkoutMedals(medals: detail.medals ?? [])

            PhoneWorkoutXPContext(debit: detail.recoveryEnergyDebit ?? summary.recoveryEnergyDebit,
                                  outcome: detail.recoveryEnergyXP ?? summary.recoveryEnergyXP,
                                  bonuses: detail.bonuses,
                                  drinks: detail.drinks ?? summary.drinks, workoutID: detail.id)

            if detail.sourceRemoved == true {
                Text(detail.detailMessage ?? "This entry was removed. Its original result is preserved here.")
                    .ironroadText(.body, size: 15).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PhoneWorkoutHistoryChanges(outcome: detail.recoveryEnergyXP, adjustments: nil)

            PhoneLogSectionTitle(title: "XP GAINED", detail: "TAP A SKILL")
            PhoneAttributionPanel(
                attributions: ActivityReceiptLookup.mergedAttributions(detail.attributions, activities: detail.activities),
                bonus: detail.bonusAttributions,
                sourcesDetail: detail,
                sourcesDepth: depth + 1,
                emptyMessage: (detail.recoveryEnergyXP
                    ?? summary.recoveryEnergyXP)?.pendingHistoryExplanation
                    ?? (detail.totalXP > 0
                        ? "This saved award does not include a per-skill split."
                        : "No skill XP was awarded for this workout."),
                seed: 3_402
            )

            // Stage 5, Task 3, owner decision 6: an activity with no Hevy
            // record carries its receipt on its own detail — this is that
            // entry's whole body, ahead of every other branch below (an
            // activity award is never a derived Health award or a legacy
            // summary, even though both share `detailsAvailable == false`).
            if let activity = detail.activity {
                PhoneLogSectionTitle(title: "ACTIVITY", detail: activity.evidenceLabel.uppercased())
                PhoneActivityReceiptView(receipt: activity, bonus: detail.bonusAttributions, workingOpen: true,
                                         isAnswered: viewModel.isAnsweringQuestion) { answer in
                    guard isOriginCurrent, let recordID = activity.question?.recordID else { return }
                    await viewModel.answerActivityQuestion(recordID: recordID, answer: answer)
                }
            }
            // The server marks every Health award detailsAvailable = false,
            // so it must be recognised before the legacy summary panel, or it
            // is described as predating detailed history.
            else if let kind = detail.healthAwardKind {
                PhoneLogMessagePanel(
                    title: "RECORDED IN APPLE HEALTH",
                    message: detail.detailMessage ?? HealthAwardCopy.credited(kind),
                    icon: .pixels(PhoneLogPixelArt.scroll),
                    seed: 3_403
                )
            } else if !detail.detailsAvailable {
                legacySummaryPanel(message: detail.detailMessage)
            } else if detail.exercises.isEmpty {
                PhoneLogMessagePanel(
                    title: detail.totalXP > 0 ? "NO EXERCISE DETAIL" : "NO XP AWARDED",
                    message: detail.detailMessage
                        ?? "No exercise or set rows were stored for this workout.",
                    icon: .pixels(PhoneLogPixelArt.scroll),
                    seed: 3_403
                )
            } else {
                PhoneLogSectionTitle(
                    title: "EXERCISES",
                    detail: "\(detail.exercises.count) RECORDED"
                )

                let activitiesByExercise = ActivityReceiptLookup.byExerciseIndex(in: detail)
                let shortfalls = FinishRecordGroup.shortfalls(detail)
                PhoneLogRows { ForEach(detail.exercises.sorted(by: { $0.index < $1.index })) { exercise in
                    // Owner decision 6: a Hevy row's receipt sits directly
                    // under the exercise it came from, not on an entry of
                    // its own.
                    VStack(alignment: .leading, spacing: 8) {
                        PhoneLogLink(route: .exercise(workout: detail.id, exercise.index, under: nil)) {
                            PhoneExerciseDetailScreen(
                                exercise: exercise,
                                activityReceipt: activitiesByExercise[exercise.index],
                                workout: detail,
                                depth: depth + 1
                            )
                            .phoneShellNavigationDepth(depth + 1)
                        } label: {
                            PhoneExerciseRow(
                                exercise: exercise,
                                activityReceipt: activitiesByExercise[exercise.index],
                                newBest: PhoneNewBestPresentation.evidence(in: detail, for: exercise),
                                shortfall: shortfalls.first { $0.id == exercise.index }
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("phone.workout.exercise.\(exercise.index)")

                        if let receipt = activitiesByExercise[exercise.index] {
                            PhoneActivityReceiptView(receipt: receipt, workingOpen: look.isPad && look.width >= 384,
                                                     isAnswered: viewModel.isAnsweringQuestion) { answer in
                                guard isOriginCurrent, let recordID = receipt.question?.recordID else { return }
                                await viewModel.answerActivityQuestion(recordID: recordID, answer: answer)
                            }
                        }
                    }
                } }
            }
        } else if !summary.detailsAvailable, ActivityReceipts.recordingApp(entryID: summary.id) == nil {
            if viewModel.isLoading {
                PhoneLogLoadingPanel(label: "OPENING SAVED SUMMARY...")
            }
            legacySummaryPanel(message: nil)
            if let errorMessage = viewModel.errorMessage {
                PhoneLogStatusBanner(
                    title: "DETAIL CHECK FAILED",
                    message: errorMessage,
                    colour: IronroadStyle.lagging,
                    seed: 3_406
                )
            }
        } else if viewModel.isLoading {
            PhoneLogLoadingPanel(label: "OPENING WORKOUT...")
        } else if let errorMessage = viewModel.errorMessage {
            PhoneLogMessagePanel(
                title: "WORKOUT UNAVAILABLE",
                message: errorMessage,
                icon: .pixels(PhoneLogPixelArt.lock),
                seed: 3_404,
                actionTitle: "TRY AGAIN"
            ) {
                Task { await refreshIfCurrent() }
            }
        }
    }

    private func legacySummaryPanel(message: String?) -> some View {
        PhoneLogMessagePanel(
            title: "SUMMARY-ONLY RECORD",
            message: message
                ?? "This XP award predates detailed workout history. The XP is real, but exercise and set rows will not be invented.",
            icon: .pixels(PhoneLogPixelArt.scroll),
            seed: 3_405
        )
    }

    /// The hero card's total, with every Hevy-held activity's credited XP
    /// folded back in (review fix, finding 1, PR #187) — otherwise the
    /// workout total contradicts a row that shows its own receipt's figure.
    private var displayTotalXP: Double {
        PhoneWorkoutHeroTotal.xp(summary: summary, detail: viewModel.detail)
    }

    // A newer, unknown badge supersedes the row just as a recognised one does.
    private var recordingApp: LogBadge? {
        (viewModel.detail?.badge ?? summary.badge).flatMap(LogBadge.init(rawValue:))
    }

    private var workoutMetadata: String {
        let endedAt = viewModel.detail?.endedAt ?? summary.endedAt
        let startedAt = viewModel.detail?.startedAt ?? summary.startedAt
        var parts = [PhoneLogFormat.workoutDate(endedAt)]
        if let duration = PhoneLogFormat.workoutDuration(
            startedAt: startedAt,
            endedAt: endedAt
        ) {
            parts.append(duration.uppercased())
        }
        // Under the XP, our own app icon looks like part of the reward.
        if recordingApp == .ironroad {
            parts.append(ActivityReceiptCopy.recordedInIronroad.message.uppercased())
        }
        // The date fills an iPhone's line, and a dot would be left hanging.
        return parts.joined(separator: look.isPad ? "  ·  " : "\n")
    }
}

/// The result is a separately stored canonical receipt. A workout ID is only
/// a lookup key into the retained, scoped inbox; it never becomes an event ID.
private struct PhoneWorkoutResultButton: View {
    let workoutID: String
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var inbox: PhoneOutcomeInbox
    let originScope: String
    @Environment(\.logLook) private var look

    var body: some View {
        if PhoneOutcomeConnectionIdentity.current(settings).readScope == originScope,
           let outcome = inbox.canonicalWorkout(for: workoutID, connection: .current(settings)) {
            let identity = inbox.presentationIdentity
            Button {
                guard PhoneOutcomeConnectionIdentity.current(settings).readScope == originScope else { return }
                inbox.open(outcome, identity: identity)
            } label: {
                HStack {
                    Text("View result")
                        .font(IronroadStyle.font(.link, size: look.size(14, 18)))
                    Spacer(minLength: 8)
                    PhoneLinkChevron()
                }
                .foregroundStyle(IronroadStyle.figure)
                .padding(.horizontal, 14)
                .frame(minHeight: look.size(48, 46))
                .phoneLogSurface(colour: IronroadStyle.phoneRail,
                    border: IronroadStyle.phoneBronze.opacity(look.size(1, 0.55)), seed: 3_409)
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 5)
            .accessibilityIdentifier("phone.workout.view-result")
        }
    }
}

/// Both history rows and workout detail use the policy saved with that workout.
/// Current Energy settings cannot turn an old evidence result into an
/// immediate award, or add an Energy prerequisite to an immediate award.
struct PhoneWorkoutXPContext: View {
    let debit: RecoveryEnergyWorkoutDebit?
    let outcome: RecoveryEnergyXPOutcomePayload?
    var bonuses: [SessionBonus] = []
    var drinks: [WorkoutDrinkPayload]? = nil
    /// Whose Whetstone lines to show, read apart from the workout.
    var workoutID: String? = nil
    @Environment(\.logLook) private var look

    var body: some View {
        ForEach(bonuses) { PhoneBonusWeekendReceiptLine(bonus: $0) }
        ForEach(drinks ?? [], id: \.itemID) { PhoneWorkoutDrinkLine(drink: $0) }
        if let workoutID { PhoneWhetstonePayments(workoutID: workoutID) }
        if hasReceipt { receipt }
    }

    /// Whether the receipt has anything in it, so that a row leaves no gap for
    /// one that has not.
    private var hasReceipt: Bool {
        guard outcome?.finalizationPolicy != .immediateNeutral else { return false }
        return debit != nil || outcome?.hasEstimatedOrProvisionalEnergyReceipt == true
            || (outcome?.status != .pending && outcome?.receiptCopy.explanation != nil)
    }

    private var receipt: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let outcome, outcome.finalizationPolicy == .immediateNeutral {
                // The row's own processing line covers an immediate award.
                EmptyView()
            } else if let debit {
                PhoneWorkoutEnergyCost(debit: debit, outcome: outcome)
            } else if let outcome, outcome.hasEstimatedOrProvisionalEnergyReceipt {
                outcomeNotice(outcome)
            }
            // Pending copy belongs to the empty XP breakdown in row/detail.
            // This context owns explanations of settled outcomes only.
            if outcome?.status != .pending, outcome?.finalizationPolicy != .immediateNeutral,
               let note = outcome?.receiptCopy.explanation {
                Text(note)
                    .font(IronroadStyle.gameFont(size: look.size(11, 15)))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.workout.energy-note")
            }
        }
    }

    private func outcomeNotice(_ outcome: RecoveryEnergyXPOutcomePayload) -> some View {
        HStack {
            Spacer(minLength: 4)
            PhoneWorkoutMultiplier(outcome: outcome)
        }
        .padding(10)
        .logSlab(seed: 3_399)
    }
}

/// A drink from the bag this workout used, drawn as the bonus weekend's line is.
private struct PhoneWorkoutDrinkLine: View {
    let drink: WorkoutDrinkPayload
    @Environment(\.logLook) private var look

    var body: some View {
        if let line = ItemDrinking.usedLine(for: drink) {
            HStack {
                Text(line.name.uppercased()).font(IronroadStyle.font(.label, size: look.size(11, 15))).lineLimit(1)
                Spacer()
                Text(line.effect).font(IronroadStyle.gameFont(size: look.size(17, 18)))
            }
            .foregroundStyle(IronroadStyle.header)
            .padding(10)
            .stoneSurface(IronroadStyle.well, border: IronroadStyle.phoneBronze, cornerRadius: 4, seed: 3_398)
            .accessibilityIdentifier("phone.workout.drink")
        }
    }
}

/// A small "XP" caption over the multiplier that applied, mirroring the
/// "ENERGY COST" pair beside it. The multiplier is the whole Energy receipt.
private struct PhoneWorkoutMultiplier: View {
    let outcome: RecoveryEnergyXPOutcomePayload
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("WORKOUT XP")
                .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                .tracking(look.size(0.8, 0.3))
                .foregroundStyle(IronroadStyle.header)
            Text(outcome.multiplierLabel)
                .font(IronroadStyle.gameFont(size: look.size(15, 18)))
                .foregroundStyle(outcome.multiplierColour)
        }
        .accessibilityIdentifier("phone.workout.energy-multiplier")
    }
}

private struct PhoneWorkoutEnergyCost: View {
    let debit: RecoveryEnergyWorkoutDebit
    var outcome: RecoveryEnergyXPOutcomePayload?
    @Environment(\.logLook) private var look

    init(
        debit: RecoveryEnergyWorkoutDebit,
        outcome: RecoveryEnergyXPOutcomePayload? = nil
    ) {
        self.debit = debit
        self.outcome = outcome
    }

    var body: some View {
        HStack(spacing: 9) {
            RecoveryEnergyBootIcon()
                .frame(width: look.size(29, 32), height: look.size(29, 32))
            VStack(alignment: .leading, spacing: 2) {
                Text("ENERGY COST")
                    .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                    .tracking(look.size(0.8, 0.3))
                    .foregroundStyle(IronroadStyle.header)
                Text("-\(debit.cost) Energy")
                    .font(IronroadStyle.gameFont(size: look.size(15, 18)))
                    .foregroundStyle(IronroadStyle.levelUp)
            }
            Spacer(minLength: 4)
            if let resolvedOutcome {
                PhoneWorkoutMultiplier(outcome: resolvedOutcome)
            }
        }
        .padding(.horizontal, look.size(10, 12))
        .padding(.vertical, look.size(7, 6))
        .logSlab(seed: 3_399)
    }

    private var resolvedOutcome: RecoveryEnergyXPOutcomePayload? {
        outcome
    }
}

/// Internal, not private: `PhoneActivityReceiptPresentationTests` (Task 3)
/// constructs this directly, with injected closures, to verify the "Same
/// activity?" answer round trip without driving a real SwiftUI button tap.
@MainActor
final class PhoneWorkoutDetailViewModel: ObservableObject {
    @Published private(set) var detail: WorkoutDetailPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isAnsweringQuestion = false
    /// This workout's result, once read, if its XP went through the forge.
    @Published private(set) var forged: WorkoutOutcomePayload?

    let workoutID: String
    private let settings: ConnectionSettings
    private var refreshGeneration = 0
    private var answerGeneration = 0
    private var activeIdentity: ReadRequestIdentity?
    private var configurationObservation: AnyCancellable?
    private let request: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload
    private let answerRequest: @Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload
    private let resultRequest: @Sendable (URL, String, String) async throws -> WorkoutOutcomePayload
    private let onAnswered: (@MainActor () async -> Void)?

    init(
        workoutID: String,
        settings: ConnectionSettings,
        request: @escaping @Sendable (URL, String, String) async throws -> WorkoutDetailPayload = PhoneActivityAPI.detail,
        answerRequest: @escaping @Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload = PhoneActivityAPI.answerQuestion,
        resultRequest: @escaping @Sendable (URL, String, String) async throws -> WorkoutOutcomePayload = PhoneActivityAPI.result,
        onAnswered: (@MainActor () async -> Void)? = nil
    ) {
        self.resultRequest = resultRequest
        self.workoutID = workoutID
        self.settings = settings
        self.request = request
        self.answerRequest = answerRequest
        self.onAnswered = onAnswered
        configurationDidChange()
        configurationObservation = settings.readIdentityChanges.sink { [weak self] identity in
            // Only retire data here: saving still owns refresh triggers.
            self?.configurationDidChange(identity: identity)
        }
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        configurationDidChange()
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let identity = ReadRequestIdentity.current(settings)

        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        isLoading = true
        defer {
            if generation == refreshGeneration, identity == activeIdentity { isLoading = false }
        }

        do {
            let payload = try await request(configuration.url, configuration.key, workoutID)
            guard accepts(identity), generation == refreshGeneration else { return }
            detail = payload
            errorMessage = nil
            // The page is complete without it, so it is read last and a failure says nothing.
            isLoading = false
            guard let resultID = payload.resultID, forged?.id != resultID,
                  let result = try? await resultRequest(configuration.url, configuration.key, resultID),
                  accepts(identity), generation == refreshGeneration else { return }
            forged = (result.kinetics?.eligibleUnits ?? 0) > 0 ? result : nil
        } catch {
            guard accepts(identity), generation == refreshGeneration else { return }
            errorMessage = PhoneAdventureLogError.message(for: error)
        }
    }

    /// Answers a pending "Same activity?" question, then reloads the detail
    /// so the resolved card and its updated receipt replace the stale one.
    /// Review fix (finding 6, PR #228, 28 Sep 2026): a Separate answer
    /// founds a new activity that belongs on the Adventure Log list — and,
    /// once findings 2/6 are fixed there, resolving any question can move
    /// which rows list at all — so `onAnswered` also refreshes the list
    /// this detail was pushed from, not only this screen's own detail.
    func answerActivityQuestion(recordID: String, answer: ActivityAnswer) async {
        guard !Task.isCancelled else { return }
        configurationDidChange()
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            return
        }
        // Review fix (minor 12, PR #228, 28 Sep 2026): an empty write key
        // reached the server before, which answered 401 and left the phone
        // showing SkillsAPIError.unauthorised's generic message — the same
        // check `PhoneAdventureLogViewModel.openDrop` already makes before
        // its own write, with the same wording.
        let writeKey = settings.appWriteKey
        guard !writeKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = ConnectionCopy.needsFullAccess(to: "answer this question")
            return
        }
        let identity = ReadRequestIdentity.current(settings)
        answerGeneration &+= 1
        let generation = answerGeneration
        isAnsweringQuestion = true
        defer { if generation == answerGeneration { isAnsweringQuestion = false } }
        do {
            _ = try await answerRequest(configuration.url, configuration.key, writeKey, recordID, answer)
            guard accepts(identity), generation == answerGeneration else { return }
            await refresh()
            guard accepts(identity), generation == answerGeneration else { return }
            await onAnswered?()
        } catch SkillsAPIError.conflict {
            // Answered already, on another device: show how it stands.
            guard accepts(identity), generation == answerGeneration else { return }
            await refresh()
            guard accepts(identity), generation == answerGeneration else { return }
            await onAnswered?()
        } catch {
            guard accepts(identity), generation == answerGeneration else { return }
            errorMessage = PhoneAdventureLogError.message(for: error)
        }
    }

    private func configurationDidChange(identity: ReadRequestIdentity? = nil) {
        let identity = identity ?? ReadRequestIdentity.current(settings)
        guard identity != activeIdentity else { return }
        let changedScope = identity.scope != activeIdentity?.scope
        activeIdentity = identity
        refreshGeneration &+= 1
        answerGeneration &+= 1
        isLoading = false
        isAnsweringQuestion = false
        if changedScope {
            detail = nil
            forged = nil
            errorMessage = nil
        }
    }

    private func accepts(_ identity: ReadRequestIdentity) -> Bool {
        !Task.isCancelled && identity == activeIdentity && identity == .current(settings)
    }
}

/// The real network calls behind `PhoneWorkoutDetailViewModel`'s two
/// closures, shared so every construction site (production and a
/// `--ironroad-demo-activity-receipts` fixture) references the same default
/// rather than each repeating the client call.
enum PhoneActivityAPI {
    static func detail(_ url: URL, _ key: String, _ id: String) async throws -> WorkoutDetailPayload {
        try await SkillsAPIClient(baseURL: url, readKey: key).workout(id: id)
    }

    /// Read on its own, not through the inbox, which would take an old result
    /// for one the player has yet to see.
    static func result(_ url: URL, _ key: String, _ eventID: String) async throws -> WorkoutOutcomePayload {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ironroad-demo-activity-receipts") { return TrainLogBoards.fullBodyResult }
        #endif
        return try await WorkoutOutcomeClient(baseURL: url, readKey: key).outcome(eventID: eventID)
    }

    static func answerQuestion(
        _ url: URL, _ key: String, _ appWriteKey: String, _ recordID: String, _ answer: ActivityAnswer
    ) async throws -> ActivityAnswerReceiptPayload {
        try await SkillsAPIClient(baseURL: url, readKey: key, appWriteKey: appWriteKey)
            .answerActivityQuestion(recordID: recordID, answer: answer)
    }
}

struct PhoneExerciseRow: View {
    let exercise: WorkoutExercisePayload
    /// The activity receipt sitting under this exercise, if any (owner
    /// decision 6) — folded into this row's own XP so it never contradicts
    /// the receipt beneath it (review fix, finding 1, PR #187).
    var activityReceipt: ActivityReceiptPayload?
    var newBest: WorkoutNewBestPayload?
    /// What of it fell short of last time, or was left out.
    var shortfall: FinishRecordGroup?
    @Environment(\.logLook) private var look

    private var displayXP: Double {
        exercise.totalXP + ActivityReceiptLookup.creditedTotalXP(activityReceipt)
    }

    private var badgeState: PhoneXPBadge.State {
        if let activityReceipt, !activityReceipt.settled { return .pending }
        return displayXP > 0 ? .awarded : .noAward
    }

    private var setsLine: String {
        let setCount = exercise.sets.count
        let scoredCount = exercise.sets.filter(\.isScored).count
        return "\(setCount) \(setCount == 1 ? "set" : "sets")  ·  \(scoredCount) scored"
    }

    private var titleAndXP: some View {
        HStack(spacing: 11) {
            PhoneLogIcon.exercise(templateID: exercise.templateID)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.title.uppercased())
                    .font(IronroadStyle.gameFont(size: 19))
                    .lineLimit(2)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)

                Text(setsLine)
                    .font(IronroadStyle.font(.body))
                    .foregroundStyle(IronroadStyle.muted)
            }

            Spacer(minLength: 6)
            PhoneXPBadge(xp: displayXP, state: badgeState)
            PhoneLinkChevron()
                .foregroundStyle(IronroadStyle.header)
        }
    }

    var body: some View {
        if look.isPad {
            PadLogExerciseRow(picture: .exercise(templateID: exercise.templateID), title: exercise.title,
                              setsLine: setsLine, badge: PhoneXPBadge(xp: displayXP, state: badgeState), newBest: newBest,
                              shortfall: shortfall)
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            titleAndXP
            if let newBest { PhoneNewBestEvidenceLine(evidence: newBest) }
            if let shortfall { PhoneShortfallLine(group: shortfall) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.82),
            seed: UInt64(3_500 + max(0, exercise.index))
        )
        .contentShape(Rectangle())
    }
}

struct PhoneExerciseDetailScreen: View {
    let exercise: WorkoutExercisePayload
    var activityReceipt: ActivityReceiptPayload?
    /// The workout it belongs to: its skill figures then match the cards on
    /// that workout's skill pages to the XP.
    var workout: WorkoutDetailPayload? = nil
    /// Where this page sits in the stack; its sets go one deeper.
    var depth = PhoneShellNavigationDepth.secondPush
    /// The skill whose sources it was opened from, if it was.
    var under: Skill? = nil
    @Environment(\.logLook) private var look

    private var setDepth: Int { depth + 1 }

    private var newBest: PresentableNewBest? { workout?.presentableNewBest(forExercise: exercise.index) }

    private var displayXP: Double {
        if workout != nil { return displayAttributions.reduce(0) { $0 + $1.xp } }
        return exercise.totalXP + ActivityReceiptLookup.creditedTotalXP(activityReceipt)
    }

    private var displayAttributions: [WorkoutXPAttributionPayload] {
        if let workout { return WorkoutSkillXPSources.exerciseFigures(detail: workout, exerciseIndex: exercise.index) }
        return ActivityReceiptLookup.mergedAttributions(
            exercise.attributions,
            activities: activityReceipt.map { [$0] }
        )
    }

    var body: some View {
        ZStack {
            if !look.isPad { PhoneDestinationBackground() }

            ScrollView {
                LazyVStack(spacing: look.size(10, look.isCompact ? 9 : 12)) {
                    PhoneLogHeroCard(
                        eyebrow: "EXERCISE \(exercise.index + 1)",
                        title: exercise.title,
                        metadata: "\(exercise.sets.count) \(exercise.sets.count == 1 ? "SET" : "SETS")",
                        xp: displayXP,
                        icon: .exercise(templateID: exercise.templateID),
                        seed: UInt64(3_600 + max(0, exercise.index))
                    )
                    if let newBest { PhoneNewBestCard(item: newBest) }
                    if let shortfall = FinishRecordGroup.shortfalls(workout).first(where: { $0.id == exercise.index }) {
                        PhoneExerciseShortfall(group: shortfall)
                    }

                    PhoneLogSectionTitle(title: "XP GAINED", detail: "SKILL SPLIT")
                    PhoneAttributionPanel(
                        attributions: displayAttributions,
                        emptyMessage: displayXP > 0
                            ? "This exercise has no saved per-skill split."
                            : "No skill XP was awarded for this exercise.",
                        seed: UInt64(3_650 + max(0, exercise.index))
                    )

                    PhoneLogSectionTitle(
                        title: "SETS",
                        detail: "TAP FOR XP SOURCE"
                    )

                    if exercise.sets.isEmpty {
                        PhoneLogMessagePanel(
                            title: "NO SET DETAIL",
                            message: "No sets were stored for this exercise.",
                            icon: .pixels(PhoneLogPixelArt.scroll),
                            seed: 3_699
                        )
                    } else {
                        PhoneLogRows { ForEach(exercise.sets.sorted(by: { $0.index < $1.index })) { set in
                            let setBest = newBest?.set.index == set.index ? newBest : nil
                            let route = LogRoute.set(workout: workout?.id ?? "", exercise: exercise.index, set.index, under: under)
                            if look.isPad {
                                PadLogSet(route: route, set: set, isNewBest: setBest != nil)
                            } else {
                                PhoneLogLink(route: route) {
                                    PhoneSetDetailScreen(
                                        set: set,
                                        exerciseTitle: exercise.title,
                                        exerciseTemplateID: exercise.templateID,
                                        newBest: setBest
                                    )
                                    .phoneShellNavigationDepth(setDepth)
                                } label: {
                                    PhoneSetRow(set: set, isNewBest: setBest != nil)
                                }
                                .buttonStyle(.plain)
                            }
                        } }
                    }
                }
                .modifier(PhoneLogColumn())
            }
            .scrollIndicators(.hidden)
            .padLogScroll(.exercise(workout: workout?.id ?? "", exercise.index, under: under))
        }
        .navigationTitle("Exercise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// Where one skill tile on a workout came from: the exercises (and any
/// activity or muscle-memory bonus) whose XP adds up to the tile, largest first.
struct PhoneWorkoutSkillSourcesScreen: View {
    let detail: WorkoutDetailPayload
    let skill: Skill
    /// This page's depth in the shell stack; an exercise it opens goes one deeper.
    let depth: Int
    @Environment(\.logLook) private var look

    private var sources: WorkoutSkillXPSources { WorkoutSkillXPSources(detail: detail, skill: skill) }

    var body: some View {
        let sources = sources
        let exercises = Dictionary(uniqueKeysWithValues: detail.exercises.map { ($0.index, $0) })
        let receipts = ActivityReceiptLookup.byExerciseIndex(in: detail)
        ZStack {
            if !look.isPad { PhoneDestinationBackground() }

            ScrollView {
                LazyVStack(spacing: look.size(10, 12)) {
                    PhoneLogHeroCard(
                        eyebrow: "SKILL",
                        title: skill.displayName,
                        metadata: sources.totalExercises == 0
                            ? ActivityReceiptCopy.fromThisActivity.message.uppercased()
                            : "FROM \(sources.contributingExercises) OF \(sources.totalExercises) "
                                + (sources.totalExercises == 1 ? "EXERCISE" : "EXERCISES"),
                        xp: Double(sources.displayTotalXP),
                        icon: .skill(skill),
                        seed: PhoneLogSeed.value(for: skill.rawValue, base: 3_900)
                    )
                    .accessibilityIdentifier("phone.workout.skill-sources.hero")

                    PhoneLogSectionTitle(title: "XP SOURCES", detail: "LARGEST FIRST")

                    PhoneLogRows { ForEach(sources.lines) { line in
                        if case .exercise(let index, _, _) = line.kind, let exercise = exercises[index] {
                            PhoneLogLink(route: .exercise(workout: detail.id, index, under: skill)) {
                                PhoneExerciseDetailScreen(
                                    exercise: exercise, activityReceipt: receipts[index],
                                    workout: detail, depth: depth + 1, under: skill
                                )
                                .phoneShellNavigationDepth(depth + 1)
                            } label: {
                                PhoneSkillSourceCard(line: line, skill: skill, templateID: exercise.templateID,
                                                     isNewBest: detail.presentableNewBest(forExercise: index) != nil)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("phone.workout.skill-source.\(line.id)")
                        } else {
                            PhoneSkillSourceCard(line: line, skill: skill, templateID: nil)
                                .accessibilityIdentifier("phone.workout.skill-source.\(line.id)")
                        }
                    } }
                }
                .modifier(PhoneLogColumn())
            }
            .scrollIndicators(.hidden)
            .padLogScroll(.skill(workout: detail.id, skill))
        }
        .accessibilityIdentifier("phone.workout.skill-sources")
        .navigationTitle(skill.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// One source on a skill's list, in the set row's card style with the
/// exercise's picture where the set number sits. Only an exercise opens
/// anything, so only an exercise draws a chevron.
private struct PhoneSkillSourceCard: View {
    let line: WorkoutSkillXPSource
    let skill: Skill
    let templateID: String?
    var isNewBest = false
    @Environment(\.logLook) private var look

    private var isExercise: Bool {
        if case .exercise = line.kind { true } else { false }
    }

    private var isMuscleMemory: Bool { line.kind == .muscleMemory }

    private var detailLine: String {
        let share = "\(line.sharePercent)% OF \(skill.displayName.uppercased())"
        switch line.kind {
        case .exercise(_, _, let setCount): return "\(setCount) \(setCount == 1 ? "SET" : "SETS"), \(share)"
        case .activity: return "ACTIVITY, \(share)"
        case .muscleMemory: return "BONUS, \(share)"
        }
    }

    private var picture: PhoneLogIcon {
        isExercise ? .exercise(templateID: templateID) : .skill(skill)
    }

    var body: some View {
        if look.isPad {
            PadLogSourceCard(picture: picture, title: line.title, detailLine: detailLine,
                             xp: Double(line.displayXP), isNewBest: isNewBest, opensExercise: isExercise,
                             isMuscleMemory: isMuscleMemory)
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: 11) {
            picture
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(line.title)
                        .font(IronroadStyle.gameFont(size: 19))
                        .lineLimit(2)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.leading)
                    if isNewBest { PhoneNewBestRosette(size: 20) }
                }

                Text(detailLine)
                    .font(IronroadStyle.font(.label, size: 12))
                    .lineLimit(1)
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.muted)
            }

            Spacer(minLength: 6)
            PhoneXPBadge(xp: Double(line.displayXP), state: .awarded)
            if isExercise {
                PhoneLinkChevron()
                    .foregroundStyle(IronroadStyle.header)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.82),
            seed: PhoneLogSeed.value(for: line.id, base: 3_950)
        )
        // The tiles' green muscle-memory edge, drawn on this card's rounded
        // outline rather than the tile's cut corners.
        .overlay {
            if isMuscleMemory {
                RoundedRectangle(cornerRadius: 5)
                    .inset(by: 1)
                    .stroke(IronroadStyle.progress, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The set's type as its row and its page name it.
extension WorkoutSetPayload {
    var typeLabel: String { type.replacingOccurrences(of: "_", with: " ").uppercased() }
    var badge: PhoneXPBadge {
        PhoneXPBadge(xp: totalXP, state: isScored ? (totalXP > 0 ? .awarded : .noAward) : .notScored)
    }
}

private struct PhoneSetRow: View {
    let set: WorkoutSetPayload
    var isNewBest = false

    var body: some View {
        HStack(spacing: 11) {
            IronroadStyle.numberText(CountFormat.whole(set.index + 1), size: 25)
                .foregroundStyle(set.isScored ? IronroadStyle.figure : IronroadStyle.subdued)
                .frame(width: 40, height: 40)
                .background(IronroadStyle.inset)
                .overlay {
                    Rectangle().stroke(IronroadStyle.phoneBronze.opacity(0.55), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    IronroadStyle.numberText(PhoneLogFormat.primaryMetric(set), size: 18)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.leading)
                    if isNewBest { PhoneNewBestRosette(size: 20) }
                }

                HStack(spacing: 8) {
                    Text(set.typeLabel)
                        .foregroundStyle(IronroadStyle.header)
                    if isNewBest {
                        Text(LiftRecordCopy.newBestMark)
                            .foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("phone.workout.set.\(set.index).new-best")
                    }
                }
                .font(IronroadStyle.font(.label, size: 12))
                .lineLimit(1)
                .tracking(0.45)
            }

            Spacer(minLength: 6)
            set.badge
            PhoneLinkChevron()
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: set.isScored ? IronroadStyle.phoneRail : IronroadStyle.well,
            border: set.isScored
                ? IronroadStyle.phoneBronze.opacity(0.82)
                : IronroadStyle.subdued.opacity(0.55),
            seed: UInt64(3_700 + max(0, set.index))
        )
        .contentShape(Rectangle())
    }
}

struct PhoneSetDetailScreen: View {
    let set: WorkoutSetPayload
    let exerciseTitle: String
    var exerciseTemplateID: String?
    /// The best this set made, when it made one.
    var newBest: PresentableNewBest?

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                LazyVStack(spacing: 10) {
                    PhoneLogHeroCard(
                        eyebrow: "SET \(set.index + 1)",
                        title: exerciseTitle,
                        metadata: PhoneLogFormat.primaryMetric(set),
                        xp: set.totalXP,
                        xpState: set.isScored
                            ? (set.totalXP > 0 ? .awarded : .noAward)
                            : .notScored,
                        icon: .exercise(templateID: exerciseTemplateID),
                        seed: UInt64(3_800 + max(0, set.index))
                    )
                    if let newBest { PhoneNewBestCard(item: newBest) }
                    PhoneSetXPSource(set: set)
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Set \(set.index + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// What was recorded for one set and what it earned: the rest of its page, and
/// what its row opens to show in an iPad's pane.
struct PhoneSetXPSource: View {
    let set: WorkoutSetPayload

    var body: some View {
        PhoneLogSectionTitle(title: "SET METRICS", detail: "AS RECORDED")
        PhoneSetMetricPanel(set: set)

        if set.isScored {
            PhoneLogSectionTitle(title: "XP GAINED", detail: "EXACT SPLIT")
            PhoneAttributionPanel(
                attributions: set.attributions,
                emptyMessage: "The set was scored, but no skill XP was awarded.",
                seed: UInt64(3_850 + max(0, set.index))
            )
        } else {
            PhoneLogMessagePanel(
                title: "SET NOT SCORED",
                message: set.message
                    ?? "This set did not meet the scoring rules, so it awarded no XP.",
                icon: .pixels(PhoneLogPixelArt.lock),
                seed: UInt64(3_860 + max(0, set.index))
            )
        }
    }
}

private struct PhoneSetMetricPanel: View {
    let set: WorkoutSetPayload
    @Environment(\.logLook) private var look

    private var metrics: [PhoneLogMetric] {
        var values = [
            PhoneLogMetric(
                label: "SET TYPE",
                value: set.typeLabel
            )
        ]
        if let weight = set.weightKilograms {
            values.append(.init(label: "WEIGHT", value: "\(PhoneLogFormat.number(weight)) kg"))
        }
        if let repetitions = set.repetitions {
            values.append(.init(label: "REPETITIONS", value: PhoneLogFormat.number(repetitions)))
        }
        if let distance = set.distanceMetres {
            values.append(.init(label: "DISTANCE", value: "\(PhoneLogFormat.number(distance)) m"))
        }
        if let duration = set.durationSeconds {
            values.append(.init(label: "DURATION", value: PhoneLogFormat.duration(duration)))
        }
        if let rpe = set.rpe {
            values.append(.init(label: "RPE", value: PhoneLogFormat.number(rpe)))
        }
        return values
    }

    var body: some View {
        if look.isPad { PadLogTileGrid { ForEach(metrics) { PadLogMetric(label: $0.label, value: $0.value) } } } else { panel }
    }

    private var panel: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 135), spacing: 7)],
            spacing: 7
        ) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 3) {
                    Text(metric.label)
                        .font(IronroadStyle.font(.label, size: 12))
                        .tracking(0.5)
                        .foregroundStyle(IronroadStyle.header)
                    IronroadStyle.numberText(metric.value, size: 19)
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .stoneSurface(
                    IronroadStyle.inset,
                    border: IronroadStyle.phoneBronze.opacity(0.56),
                    cornerRadius: 3,
                    seed: PhoneLogSeed.value(for: metric.label, base: 3_900)
                )
            }
        }
        .padding(9)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.7),
            seed: 3_899
        )
    }
}

private struct PhoneLogMetric: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

enum PhoneLogIcon: View {
    case journal
    case pixels([String])
    case asset(String)
    case skill(Skill)

    static func exercise(templateID: String?) -> PhoneLogIcon {
        ExercisePicture.assetName(templateID: templateID).map(PhoneLogIcon.asset)
            ?? .pixels(InterfacePixelArt.lift)
    }

    @ViewBuilder
    var body: some View {
        switch self {
        case .journal:
            Image("NavLog")
                .resizable()
                .interpolation(.none)
                .scaledToFit()
        case .pixels(let rows):
            PixelIcon(rows: rows)
        case .asset(let name):
            Image(name)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
        case .skill(let skill):
            SkillIcon(skill: skill)
        }
    }
}

private struct PhoneLogHeroCard: View {
    let eyebrow: String
    let title: String
    let metadata: String
    let xp: Double
    var xpState: PhoneXPBadge.State = .awarded
    /// The app the workout came from, on a workout's own page.
    var logBadge: LogBadge?
    let icon: PhoneLogIcon
    let seed: UInt64
    /// How a workout stands beside the last one.
    var comparison: [ComparisonLine] = []
    @Environment(\.logLook) private var look

    private var badge: PhoneXPBadge {
        PhoneXPBadge(xp: xp, state: xpState == .awarded && xp <= 0 ? .noAward : xpState, prominent: true)
    }

    var body: some View {
        if look.isPad {
            PadLogHero(icon: icon, eyebrow: eyebrow.uppercased(), title: title.uppercased(), metadata: metadata, badge: badge,
                       logBadge: logBadge, comparison: comparison)
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading
            // As wide as the card has room for, under the name.
            ComparisonLines(lines: comparison, size: 15).padding(.leading, 67)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            seed: seed,
            shadow: true
        )
    }

    private var heading: some View {
        HStack(spacing: 13) {
            icon
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow.uppercased())
                    .font(IronroadStyle.font(.label, size: 12))
                    .lineLimit(1)
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.header)
                Text(title.uppercased())
                    .font(IronroadStyle.gameFont(size: 22))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                IronroadStyle.numberText(metadata, size: 14)
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                badge
                if let logBadge { LogBadgeMark(badge: logBadge) }
            }
            .fixedSize()
        }
    }
}

struct PhoneXPBadge: View {
    enum State: Equatable {
        case awarded
        case noAward
        case notScored
        /// An activity receipt sits under this row but has not settled yet
        /// (review fix, finding 1, PR #187) — never "No XP awarded" for a
        /// row that is genuinely still waiting on a figure.
        case pending
    }

    /// Its two lines, for a card that sets each on the same line as its own words.
    enum Part { case both, figure, caption }

    let xp: Double
    let state: State
    var prominent = false
    var part = Part.both
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .trailing, spacing: look.size(-2, 1)) {
            if part != .caption {
                IronroadStyle.numberText(primaryText, size: prominent ? look.size(25, look.isCompact ? 24 : 28)
                                         : look.size(19, look.isCompact ? 19 : 21))
                    .foregroundStyle(valueColour)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            if part != .figure {
                Text(secondaryText)
                    .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                    .tracking(0.55)
                    .foregroundStyle(IronroadStyle.header)
            }
        }
    }

    func showing(_ part: Part) -> PhoneXPBadge {
        var copy = self
        copy.part = part
        return copy
    }

    private var primaryText: String {
        switch state {
        case .awarded: "+\(XPFormat.whole(xp))"
        case .noAward: "NO XP"
        case .notScored: "NOT"
        case .pending: "XP"
        }
    }

    private var secondaryText: String {
        switch state {
        case .awarded: "XP"
        case .noAward: "AWARDED"
        case .notScored: "SCORED"
        case .pending: "PENDING"
        }
    }

    private var valueColour: Color {
        switch state {
        case .awarded: look.isPad ? IronroadStyle.progress : IronroadStyle.figure
        case .noAward: IronroadStyle.lagging
        case .notScored: IronroadStyle.subdued
        case .pending: IronroadStyle.subdued
        }
    }
}

struct PhoneAttributionPanel: View {
    let attributions: [WorkoutXPAttributionPayload]
    var bonus: [WorkoutXPAttributionPayload]? = nil
    /// Set only on a workout's own page: its tiles open the list of exercises
    /// that earned the skill. An exercise's and a set's tiles stay plain.
    var sourcesDetail: WorkoutDetailPayload? = nil
    var sourcesDepth = PhoneShellNavigationDepth.secondPush
    let emptyMessage: String
    let seed: UInt64
    @Environment(\.logLook) private var look

    private var grid: PhoneAttributionGrid {
        PhoneAttributionGrid(
            attributions: attributions,
            bonus: bonus,
            sourcesDetail: sourcesDetail,
            sourcesDepth: sourcesDepth,
            emptyMessage: emptyMessage
        )
    }

    var body: some View {
        if look.isPad {
            grid
        } else {
            grid
                .padding(CGFloat(TileLabelMetrics.panelPadding))
                .phoneLogSurface(
                    colour: IronroadStyle.well,
                    border: IronroadStyle.phoneBronze.opacity(0.7),
                    seed: seed
                )
        }
    }
}

struct PhoneAttributionGrid: View {
    let attributions: [WorkoutXPAttributionPayload]
    var bonus: [WorkoutXPAttributionPayload]? = nil
    var sourcesDetail: WorkoutDetailPayload? = nil
    var sourcesDepth = PhoneShellNavigationDepth.secondPush
    let emptyMessage: String
    @Environment(\.logLook) private var look

    var body: some View {
        if attributions.isEmpty {
            Text(emptyMessage)
                .font(IronroadStyle.font(.body, size: 16))
                .foregroundStyle(IronroadStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            if look.isPad {
                PadLogTileGrid { tiles }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: CGFloat(TileLabelMetrics.gridMinimum)),
                                      spacing: CGFloat(TileLabelMetrics.gridSpacing))],
                    spacing: CGFloat(TileLabelMetrics.gridSpacing)
                ) {
                    tiles
                }
            }
        }
    }

    private var tiles: some View {
        ForEach(WorkoutSkillTileFigure.figures(attributions: attributions, bonus: bonus)) { figure in
            let tile = PhoneAttributionTile(
                attribution: figure.attribution, isMuscleMemoryBoosted: figure.isMuscleMemoryBoosted)
            if let detail = sourcesDetail, let skill = Skill(rawValue: figure.attribution.skill),
               WorkoutSkillXPSources.hasSources(detail: detail, skill: skill) {
                PhoneLogLink(route: .skill(workout: detail.id, skill)) {
                    PhoneWorkoutSkillSourcesScreen(detail: detail, skill: skill, depth: sourcesDepth)
                        .phoneShellNavigationDepth(sourcesDepth)
                } label: {
                    tile
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.workout.skill-tile.\(skill.rawValue)")
            } else {
                tile
            }
        }
    }
}

private struct PhoneAttributionTile: View {
    let attribution: WorkoutXPAttributionPayload
    var isMuscleMemoryBoosted = false
    @Environment(\.logLook) private var look

    var body: some View {
        if look.isPad {
            PadLogSkillTile(attribution: attribution, isMuscleMemoryBoosted: isMuscleMemoryBoosted)
        } else {
            stoneTile
        }
    }

    private var stoneTile: some View {
        HStack(spacing: CGFloat(TileLabelMetrics.iconGap)) {
            if let skill = Skill(rawValue: attribution.skill) {
                SkillIcon(skill: skill)
                    .frame(width: CGFloat(TileLabelMetrics.iconWidth), height: CGFloat(TileLabelMetrics.iconWidth))
            } else {
                Text(String(attribution.displayName.prefix(1)).uppercased())
                    .font(IronroadStyle.gameFont(size: 18))
                    .lineLimit(1)
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(width: CGFloat(TileLabelMetrics.iconWidth), height: CGFloat(TileLabelMetrics.iconWidth))
                    .background(IronroadStyle.inset)
            }

            TileLabel(name: attribution.displayName.uppercased()) {
                XPAmount(value: attribution.xp, size: .medium, showsUnit: false, colour: IronroadStyle.figure)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, CGFloat(TileLabelMetrics.tileHorizontalPadding))
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: PhoneLogSeed.value(for: attribution.skill, base: 4_000),
            cornerCut: 5
        )
        .muscleMemoryEdge(isMuscleMemoryBoosted, cornerCut: 5)
    }
}

struct PhoneLogSectionTitle: View {
    let title: String
    let detail: String
    @Environment(\.logLook) private var look

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
            Spacer(minLength: 8)
            Text(detail)
                .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                .tracking(0.55)
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(.horizontal, look.size(3, 0))
        .padding(.top, 4)
    }
}

struct PhoneLogRecordFlag: View {
    let title: String
    let colour: Color
    @Environment(\.logLook) private var look

    var body: some View {
        Text(title)
            .font(IronroadStyle.font(.label, size: look.size(12, 15)))
            .tracking(0.6)
            .foregroundStyle(colour)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(IronroadStyle.inset)
            .overlay {
                RoundedRectangle(cornerRadius: 2)
                    .stroke(colour.opacity(0.55), lineWidth: 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PhoneLogLoadingPanel: View {
    let label: String
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.large)
                .tint(IronroadStyle.figure)
            Text(label)
                .font(IronroadStyle.gameFont(size: look.size(16, 18)))
                .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.65),
            seed: 4_100
        )
    }
}

struct PhoneLogStatusBanner: View {
    let title: String
    let message: String
    let colour: Color
    let seed: UInt64
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                .tracking(0.55)
                .foregroundStyle(colour)
            Text(message)
                .padLogFont(16)
                .font(IronroadStyle.font(.body))
                .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: colour.opacity(0.7),
            seed: seed
        )
    }
}

struct PhoneLogMessagePanel: View {
    let title: String
    let message: String
    let icon: PhoneLogIcon
    let seed: UInt64
    let actionTitle: String?
    let action: (() -> Void)?
    @Environment(\.logLook) private var look

    init(
        title: String,
        message: String,
        icon: PhoneLogIcon,
        seed: UInt64,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.icon = icon
        self.seed = seed
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 8) {
            icon
                .frame(width: 48, height: 48)
            Text(title)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .multilineTextAlignment(.center)
            Text(message)
                .font(IronroadStyle.font(.body, size: 18))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(IronroadStyle.gameFont(size: look.size(16, 18)))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, look.size(16, 24))
                        .padding(.vertical, look.size(8, 13))
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: seed &+ 1
                        )
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 3)
                .padding(.top, look.size(0, 4))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.7),
            seed: seed
        )
    }
}

extension View {
    func phoneLogSurface(
        colour: Color,
        border: Color,
        seed: UInt64,
        shadow: Bool = false
    ) -> some View {
        stoneSurface(
            colour,
            border: border,
            cornerRadius: 5,
            seed: seed,
            shadow: shadow
        )
    }
}

/// Number and date text for the log. XP itself is `XPFormat.whole`.
enum PhoneLogFormat {
    static func number(_ value: Double) -> String {
        value.formatted(
            .number
                .grouping(.automatic)
                .precision(.fractionLength(0...2))
        )
    }

    static func workoutDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .weekday(.abbreviated)
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        ).uppercased()
    }

    /// Nil under a minute: an older Apple Health award stores its end as its
    /// start, and "0 min" would read as a fault.
    static func workoutDuration(startedAt: Date?, endedAt: Date) -> String? {
        guard let startedAt, endedAt.timeIntervalSince(startedAt) >= 60 else { return nil }
        let seconds = max(0, Int(endedAt.timeIntervalSince(startedAt).rounded()))
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        if hours > 0 { return "\(hours) hr \(minutes) min" }
        return "\(minutes) min"
    }

    static func duration(_ seconds: Double) -> String {
        let totalSeconds = max(0, Int(seconds.rounded()))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let remainder = totalSeconds % 60
        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(remainder))"
        }
        return "\(minutes):\(twoDigits(remainder))"
    }

    static func primaryMetric(_ set: WorkoutSetPayload) -> String {
        if let weight = set.weightKilograms, let repetitions = set.repetitions {
            return "\(number(weight)) kg  ×  \(number(repetitions))"
        }
        if let repetitions = set.repetitions {
            return "\(number(repetitions)) reps"
        }
        if let distance = set.distanceMetres, let seconds = set.durationSeconds {
            return "\(number(distance)) m  ·  \(duration(seconds))"
        }
        if let distance = set.distanceMetres {
            return "\(number(distance)) m"
        }
        if let seconds = set.durationSeconds {
            return duration(seconds)
        }
        return set.isScored ? "Scored set" : "Unscored set"
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

enum PhoneLogSeed {
    static func value(for string: String, base: UInt64) -> UInt64 {
        var hash = base
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}

private enum PhoneAdventureLogError {
    static func message(for error: Error) -> String {
        (error as? SkillsAPIError)?.errorDescription
            ?? error.localizedDescription
    }
}

enum PhoneLogPixelArt {
    static let scroll = [
        "................", "....kkkkkkkk....", "...ksssssssskk..",
        "..kstttttttttsk.", "..kstkkkkkkktsk.", "..kstttttttttsk.",
        "..kstkkkkkkktsk.", "..kstttttttttsk.", "..kstkkkkkkktsk.",
        "..kstttttttttsk.", ".kkstttttttttsk..", "ksttttttttttsk..",
        ".kkkkkkkkkkkkk...", "................", "................", "................"
    ]

    static let lock = [
        "................", ".....kkkkkk.....", "....kssssssk....",
        "...ksttttttsk...", "...kstkkkktsk...", "...kstk..ktsk...",
        "..kkkkkkkkkkkk..", ".kBBBBBBBBBBBBk.", ".kBBBBByyBBBBBk.",
        ".kBBBBByyBBBBBk.", ".kBBBBByyBBBBBk.", ".kBBBBBBBBBBBBk.",
        "..kkkkkkkkkkkk..", "................", "................", "................"
    ]
}

/// A session's drop, still shut, drawn in the Energy strip's language. It
/// never names what is inside: the spec's drops are opened, not revealed, and
/// the tap is the reason to come back to the app after training.
struct PhoneWorkoutDropButton: View {
    let workoutID: String
    let isOpening: Bool
    let open: () -> Void
    @Environment(\.logLook) private var look

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                PhoneDropCasketIcon(isOpen: false)
                    .frame(width: look.size(29, 32), height: look.size(29, 32))
                VStack(alignment: .leading, spacing: 2) {
                    Text("LOOT BOX")
                        .font(IronroadStyle.font(.label, size: look.size(12, 15)))
                        .tracking(look.size(0.8, 0.3))
                        .foregroundStyle(IronroadStyle.header)
                    Text("Unopened")
                        .font(IronroadStyle.gameFont(size: look.size(15, 18)))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
                Spacer(minLength: 4)
                if isOpening {
                    ProgressView()
                        .tint(IronroadStyle.figure)
                } else {
                    Text("OPEN")
                        .font(IronroadStyle.gameFont(size: look.size(16, 18)))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, look.size(14, 17))
                        .padding(.vertical, look.size(5, 12))
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: 3_397
                        )
                }
            }
            .padding(.horizontal, look.size(10, 12))
            .padding(.vertical, look.size(7, 6))
            .frame(minHeight: look.size(44, 58))
            .logSlab(seed: 3_398)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
        .disabled(isOpening)
        .accessibilityIdentifier("phone.workout.drop.\(workoutID)")
    }
}

/// The canonical loot casket (`LootCasketArt`), reused as the generic
/// session-drop casket and the clue scroll's casket in the bag. Closed and
/// opened share one body registration, so the casket stays put when a drop
/// opens and only the lid and the gold light change. The older base and lid
/// pair is a different drawing that would jump on opening.
struct PhoneDropCasketIcon: View {
    let isOpen: Bool
    /// Plays the light's reveal (the moment of opening). Rows in a list of
    /// past drops pass false and show the lit casket as a still image.
    var animatesReveal = true

    var body: some View {
        // The lit base carries the molten gold itself; the haze and motes of
        // the diary celebration's reveal rise over it, clipped to the icon's
        // square so nothing bleeds into the row's text beside it.
        ZStack {
            Image(isOpen ? LootCasketArt.lidless : LootCasketArt.closed)
                .resizable()
                .scaledToFit()
            if isOpen {
                RewardLightView(opening: .roadwardenBase, layer: .haze, isOpen: true,
                                still: !animatesReveal, animatesContinuously: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

struct PhoneDropItemRow: View {
    let stack: ItemStack

    private var name: String {
        ItemCatalog.name(of: stack.itemID)
    }

    var body: some View {
        HStack(spacing: 11) {
            // Quantity is written beside the name, so the art's own stack
            // badge is suppressed rather than shown twice.
            PhoneBagItemArt(stack: ItemStack(itemID: stack.itemID, quantity: 1))
                .frame(width: 42, height: 42)

            Text(name.uppercased())
                .font(IronroadStyle.gameFont(size: 19))
                .lineLimit(2)
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 6)

            Text("× \(stack.quantity)")
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.cream)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.82),
            seed: PhoneLogSeed.value(for: stack.itemID.rawValue, base: 3_390)
        )
    }
}

#if DEBUG
/// Developer-only proof of the drop strip on a simulator, with fixed demo
/// workouts and no server: one with its own drop unopened, one already opened,
/// and one whose run still has its drop to open. Launched with
/// `--ironroad-demo-drop-log`; release builds contain none of it.
struct PhoneWorkoutDropDemoScreen: View {
    @StateObject private var settings: ConnectionSettings
    private let model: PhoneAdventureLogViewModel

    /// `--ironroad-demo-drop-delay=<seconds>` leaves time to go Back while the chest opens.
    private nonisolated static var answerDelay: Duration {
        let prefix = "--ironroad-demo-drop-delay="
        let seconds = CommandLine.arguments.first { $0.hasPrefix(prefix) }.flatMap { Double($0.dropFirst(prefix.count)) }
        return .seconds(seconds ?? 0.6)
    }

    init() {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://demo.invalid"
        settings.readKey = "demo-read"
        settings.appWriteKey = "demo-write"
        let ended = Date(timeIntervalSince1970: 1_800_000_000)
        let workouts = WorkoutListPayload(workouts: [
            .init(id: "demo-legs", title: "Leg day", startedAt: ended.addingTimeInterval(-3_900),
                  endedAt: ended, exerciseCount: 4,
                  attributions: [.init(skill: .quads, xp: 412), .init(skill: .glutes, xp: 238)],
                  detailsAvailable: true),
            .init(id: "demo-push", title: "Push day", startedAt: ended.addingTimeInterval(-176_400),
                  endedAt: ended.addingTimeInterval(-172_800), exerciseCount: 3,
                  attributions: [.init(skill: .chest, xp: 356), .init(skill: .triceps, xp: 121)],
                  detailsAvailable: true),
            .init(id: "demo-full", title: "Full body", startedAt: ended.addingTimeInterval(-262_800),
                  endedAt: ended.addingTimeInterval(-259_200), exerciseCount: 5,
                  attributions: [.init(skill: .back, xp: 298), .init(skill: .endurance, xp: 164)],
                  detailsAvailable: true)
        ])
        let listing = SessionDropsPayload(bundles: [
            .init(workoutID: "demo-legs", occurredAt: ended, state: .unopened, items: [
                .init(itemID: "fragment_iron_frame", quantity: 1), .init(itemID: "lamp_lesser", quantity: 1)
            ]),
            .init(workoutID: "demo-push", occurredAt: ended.addingTimeInterval(-172_800), state: .opened,
                  items: [.init(itemID: "lamp_lesser", quantity: 1)]),
            .init(workoutID: "activity-demo-run", parentWorkoutID: "demo-full", occurredAt: ended.addingTimeInterval(-259_200),
                  state: .unopened, items: [.init(itemID: "fragment_moor_palette", quantity: 1)]),
            .init(workoutID: "demo-full", occurredAt: ended.addingTimeInterval(-259_200), state: .opened,
                  items: [.init(itemID: "lamp_lesser", quantity: 1)])
        ], fragmentSets: [])
        let cache = ReadSnapshotCache<WorkoutListPayload>.history(
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent("drop-demo-\(UUID().uuidString)")
        )
        _settings = StateObject(wrappedValue: settings)
        model = PhoneAdventureLogViewModel(
            settings: settings, cache: cache,
            request: { _, _ in workouts },
            dropsRequest: { _, _ in listing },
            openDropRequest: { _, _, _, workoutID in
                try await Task.sleep(for: Self.answerDelay)
                let items = listing.bundles.first { $0.workoutID == workoutID }?.items ?? []
                return OpenDropsResponse(workoutID: workoutID, items: items, opened: true, duplicate: false)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("WORKOUT LOG · DEMO DATA · DEBUG")
                .font(IronroadStyle.font(.label, size: 12))
                .tracking(0.6)
                .foregroundStyle(IronroadStyle.levelUp)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(IronroadStyle.phoneFrame)
            PhoneAdventureLogScreen(settings: settings, unseenOutcomeCount: 0, openOutcomeInbox: {},
                                    viewModel: model, managesLifecycle: true)
        }
        .background(IronroadStyle.phoneFrame)
    }
}
#endif


struct PhoneEnergyCheckRow: View {
    let check: RecoveryEnergyCheckPayload
    @Environment(\.logLook) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            IronroadStyle.numberText(check.historyLine, size: look.size(15, 16))
                .foregroundStyle(check.historyColour)
                .fixedSize(horizontal: false, vertical: true)
            Text(check.checkedAt.formatted(date: .abbreviated, time: .shortened))
                .font(IronroadStyle.font(.label, size: look.size(12, 15))).foregroundStyle(IronroadStyle.muted)
            if check.includesLaterProgression == true {
                Text("Includes related activity and later progression changes.")
                    .ironroadText(.body, size: look.size(13, 15)).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .logSlab(seed: 3_398)
    }
}

/// Ollie, 10 Oct 2026: replay adjustment lines (Progression, Award, Decay)
/// sit two folds deep at the bottom of the workout detail, both closed, so
/// they are never seen without asking for them. The forge, which plays again
/// and pays nothing, is in the first fold.
private struct PhoneWorkoutDetailsFold: View {
    let adjustments: [WorkoutHistoryAdjustmentPayload]
    let watchForge: (() -> Void)?
    @State private var detailsExpanded: Bool
    @State private var adjustmentsExpanded: Bool

    init(adjustments: [WorkoutHistoryAdjustmentPayload], watchForge: (() -> Void)?, expanded: Bool) {
        self.adjustments = adjustments
        self.watchForge = watchForge
        _detailsExpanded = State(initialValue: expanded)
        _adjustmentsExpanded = State(initialValue: expanded)
    }

    var body: some View {
        PhoneFoldSection(title: "WORKOUT DETAILS", isExpanded: $detailsExpanded, seed: 3_420,
                         toggleIdentifier: "phone.workout.details") {
            VStack(spacing: 12) {
                if let watchForge {
                    Button("Watch the forge again", action: watchForge)
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.workout.forge-again")
                }
                if !adjustments.isEmpty {
                    PhoneFoldSection(title: "XP ADJUSTMENTS", isExpanded: $adjustmentsExpanded, seed: 3_421,
                                     toggleIdentifier: "phone.workout.adjustments") {
                        VStack(alignment: .leading, spacing: 8) {
                            PhoneWorkoutHistoryChanges(outcome: nil, adjustments: adjustments)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

struct PhoneWorkoutHistoryChanges: View {
    let outcome: RecoveryEnergyXPOutcomePayload?
    let adjustments: [WorkoutHistoryAdjustmentPayload]?
    @Environment(\.logLook) private var look
    var body: some View {
        ForEach(outcome?.energyChecks ?? []) { PhoneEnergyCheckRow(check: $0) }
        ForEach(adjustments ?? []) { change in
            VStack(alignment: .leading, spacing: 3) {
                IronroadStyle.numberText("\(change.kind == "decay" ? "Atrophy" : change.kind == "award" ? "Award" : "Progression") adjustment · \(EnergyHistoryPresentation.signedXP(change.xpChange)) XP", size: look.size(15, 16))
                    .foregroundStyle(EnergyHistoryPresentation.colour(change.xpChange))
                    .fixedSize(horizontal: false, vertical: true)
                Text(change.occurredAt.formatted(date: .abbreviated, time: .shortened))
                    .font(IronroadStyle.font(.label, size: look.size(12, 15))).foregroundStyle(IronroadStyle.muted)
            }
        }
    }
}

extension WorkoutDetailPayload {
    var healthAwardKind: HealthAwardKind? {
        DerivedAwards.healthAwardKind(awardID: id, skills: attributions.compactMap { Skill(rawValue: $0.skill) })
    }

    /// Whether its page lists exercises, rather than a receipt or a line about
    /// why there are none.
    var listsExercises: Bool {
        activity == nil && healthAwardKind == nil && detailsAvailable && !exercises.isEmpty
    }
}

/// The hero card's total. Before the detail loads it is the list row's own
/// total, which already carries activity credit and muscle memory, so the
/// figure does not jump when the detail arrives.
enum PhoneWorkoutHeroTotal {
    static func xp(summary: WorkoutSummaryPayload, detail: WorkoutDetailPayload?) -> Double {
        // Muscle memory is in the tiles, so it is in the total too (Ollie, 10 Oct).
        detail?.totalXPIncludingMuscleMemory ?? summary.totalXPIncludingMuscleMemory
    }
}
