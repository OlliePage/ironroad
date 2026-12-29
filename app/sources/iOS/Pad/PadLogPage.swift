import IronroadCore
import SwiftUI

/// The Adventure Log as this window shows it. Both layouts draw one place, so
/// a window dragged from one to the other stays where the player was.
struct AdventureLogPage: View {
    @ObservedObject var settings: ConnectionSettings
    let place: LogPlace
    let xpFinalizationRevision: Int
    let viewModel: PhoneAdventureLogViewModel
    let refresh: @MainActor () async -> Void
    let removed: @MainActor () async -> Void
    let dropOpened: @MainActor () async -> Void
    let openOutcomeInbox: () -> Void
    let outcomeInbox: PhoneOutcomeInbox
    let detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?
    let activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?
    let diaries: PhoneDiaryStore
    let pets: PhonePetStore
    let itemLog: PhoneItemLogStore
    let isActive: Bool
    @Environment(\.shellLayout) private var layout

    var body: some View {
        #if DEBUG
        if let samples = place.samples {
            page(settings: samples.settings, viewModel: samples.log, refresh: { await samples.log.refresh() },
                 removed: {}, dropOpened: {}, outcomeInbox: nil, detailRequest: samples.detail, answer: nil,
                 diaries: samples.diaries, pets: samples.pets, itemLog: samples.items)
                .task { await samples.load() }
                .environmentObject(samples.settings)
        } else {
            live
        }
        #else
        live
        #endif
    }

    private var live: some View {
        page(settings: settings, viewModel: viewModel, refresh: refresh, removed: removed, dropOpened: dropOpened,
             outcomeInbox: outcomeInbox, detailRequest: detailRequest, answer: activityAnswerRequest,
             diaries: diaries, pets: pets, itemLog: itemLog)
    }

    @ViewBuilder
    private func page(
        settings: ConnectionSettings, viewModel: PhoneAdventureLogViewModel,
        refresh: @escaping @MainActor () async -> Void, removed: @escaping @MainActor () async -> Void,
        dropOpened: @escaping @MainActor () async -> Void, outcomeInbox: PhoneOutcomeInbox?,
        detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?,
        answer: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?,
        diaries: PhoneDiaryStore, pets: PhonePetStore, itemLog: PhoneItemLogStore
    ) -> some View {
        if layout.style == .pad {
            PadLogPage(settings: settings, viewModel: viewModel, place: place,
                       xpFinalizationRevision: xpFinalizationRevision, refresh: refresh, removed: removed,
                       dropOpened: dropOpened, outcomeInbox: outcomeInbox, detailRequest: detailRequest,
                       activityAnswerRequest: answer, diaries: diaries, pets: pets, itemLog: itemLog, isActive: isActive)
        } else {
            PhoneAdventureLogScreen(settings: settings, xpFinalizationRevision: xpFinalizationRevision,
                                    unseenOutcomeCount: 0, openOutcomeInbox: openOutcomeInbox, viewModel: viewModel,
                                    refresh: refresh, removed: removed, dropOpened: dropOpened,
                                    outcomeInbox: outcomeInbox, detailRequest: detailRequest,
                                    activityAnswerRequest: answer, diaries: diaries, pets: pets, itemLog: itemLog,
                                    isActive: isActive, place: place)
        }
    }
}

/// The three tabs beside the page's title, where the title's row has room.
struct PadLogTitleSwitch: View {
    let place: LogPlace

    /// The title keeps its size beside it on the narrowest page that holds both.
    var body: some View {
        LogTabSwitch(place: place, showsCollections: true, isPad: true)
            .frame(minWidth: 320, idealWidth: 420, maxWidth: 420)
    }
}

/// The Log on an iPad: a list, what was chosen in it, and what was chosen in
/// that, as many side by side as the page has room for.
struct PadLogPage: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var viewModel: PhoneAdventureLogViewModel
    let place: LogPlace
    let xpFinalizationRevision: Int
    let refresh: @MainActor () async -> Void
    let removed: @MainActor () async -> Void
    let dropOpened: @MainActor () async -> Void
    let outcomeInbox: PhoneOutcomeInbox?
    let detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)?
    let activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)?
    let diaries: PhoneDiaryStore
    let pets: PhonePetStore
    let itemLog: PhoneItemLogStore
    let isActive: Bool
    @Environment(\.shellLayout) private var shell
    @Environment(LiveWorkoutStore.self) private var liveWorkout: LiveWorkoutStore?
    @FocusState private var isSearching: Bool

    var body: some View {
        GeometryReader { proxy in
            let layout = LogPageLayout(width: proxy.size.width, two: PadPanes.twoPanes, three: PadPanes.threePanes)
            // The foot of the page fades out, and an outline there must not.
            let height = max(0, proxy.size.height - ShellChrome.fadeHeight)
            let top: CGFloat = shell.titleHoldsSwitch ? 0 : 56
            ZStack(alignment: .topLeading) {
                switch place.tab {
                case .workouts: workouts(layout, height: height, top: top)
                case .lifts:
                    PadLogLifts(model: place.lifts(settings: settings), place: place, settings: settings, diaries: diaries,
                                layout: layout, height: height, top: top, isSearching: $isSearching, refresh: refreshAll)
                case .collections:
                    PadLogCollections(itemLog: itemLog, pets: pets, place: place, layout: layout,
                                      height: height, top: top, isActive: isActive)
                }
                if !shell.titleHoldsSwitch, !coversSwitch(layout) {
                    let width = place.tab == .collections || layout.columns == .one ? min(420, layout.list) : layout.list
                    LogTabSwitch(place: place, showsCollections: true, isPad: true, isNarrow: width < 310)
                        .frame(width: width)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .environment(\.logLook, look(layout))
            .padPageKeys(isActive && !isSearching) { shortcuts(layout) }
        }
        .environment(place)
        .id(settings.configurationVersion)
        .preferredColorScheme(.dark)
        .tint(IronroadStyle.figure)
        .padRefreshes(isActive) { await refreshBesideTheList() }
        .modifier(LogUpkeep(place: place, viewModel: viewModel, isActive: isActive, showDrop: showDrop))
        .modifier(WorkoutDeletionQuestion(store: place.deletion(settings: settings), deleted: wasDeleted))
        .onChange(of: viewModel.workouts.map(\.id), initial: true) { _, _ in
            place.settle(on: viewModel.workouts)
        }
        // Another key for the same account clears the choice and keeps the list.
        .onChange(of: place.selection.workoutID == nil) { _, isEmpty in
            if isEmpty { place.settle(on: viewModel.workouts) }
        }
        // The keyboard would stay over the lift that was found.
        .onChange(of: place.lift?.key) { isSearching = false }
        // A drop opened from the iPhone's list, or one whose answer came back
        // after the player had moved on, is shown beside its own workout.
        .onChange(of: place.drop?.chest.reveal.dropID, initial: true) { _, dropID in
            if let dropID { place.open(place.drop, over: viewModel.drops.row(of: dropID)) }
        }
        #if DEBUG
        .onChange(of: viewModel.drops, initial: true) { _, drops in
            guard let waiting = viewModel.workouts.lazy.compactMap({ drops.unopened(for: $0.id) }).first else { return }
            place.openWords { showDrop(waiting.workoutID) }
        }
        #endif
        .containerIdentifier("pad.log.page")
    }

    /// In one column a page that was opened covers the tabs too.
    private func coversSwitch(_ layout: LogPageLayout) -> Bool {
        guard layout.columns == .one else { return false }
        return switch place.tab {
        case .workouts: place.selection.isOpened
        case .lifts: place.isLiftOpened
        case .collections: false
        }
    }

    private func look(_ layout: LogPageLayout) -> LogLook {
        LogLook(isPad: true, opening: .inPane, isCompact: layout.isCompact)
    }

    // MARK: - Workouts

    @ViewBuilder
    private func workouts(_ layout: LogPageLayout, height: CGFloat, top: CGFloat) -> some View {
        if viewModel.workouts.isEmpty {
            ScrollView {
                VStack(spacing: 10) {
                    UnsentWorkoutRows(logged: [])
                    WaitingWorkoutRows(waiting: viewModel.waiting)
                    state.padding(.top, 44)
                }
                .frame(maxWidth: 440).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await refresh() }
            .padding(.top, top)
        } else {
            let covered = layout.columns == .one && place.selection.isOpened
            PadLogWorkoutList(viewModel: viewModel, settings: settings, place: place, layout: layout,
                              refresh: refreshAll, showDrop: showDrop, delete: ask)
                .frame(width: layout.list + (layout.columns == .one ? 0 : layout.reach), height: height - top)
                .offset(y: top)
                .opacity(covered ? 0 : 1)
                .allowsHitTesting(!covered)
                .zIndex(2)
            if layout.columns != .one || covered, let id = place.selection.workoutID,
               let summary = place.summary(of: id, in: viewModel.workouts) {
                PadLogWorkout(summary: summary, settings: settings, place: place,
                              model: place.detail(of: id, settings: settings, request: detailRequest,
                                                  answerRequest: activityAnswerRequest) { await viewModel.refresh() },
                              xpFinalizationRevision: xpFinalizationRevision, outcomeInbox: outcomeInbox,
                              layout: layout, height: height)
                    .id(id)
                    .offset(x: layout.columns == .one ? 0 : layout.list + layout.gap)
                    .zIndex(1)
                // Always here, so that a drop whose answer is late still finds
                // somewhere to be shown.
                Color.clear
                    .sealedRewardDetail(Bindable(place).drop, identifier: "phone.adventure-log.drop", isActive: isActive,
                                        settings: settings, itemLog: itemLog, unseen: Bindable(place).unseenDrops)
                    .padding(PadPanes.outlineWidth)
                    .frame(width: layout.workout(hasInspector: false), height: height)
                    .clipShape(RoundedRectangle(cornerRadius: PadPanes.cornerRadius))
                    .offset(x: layout.columns == .one ? 0 : layout.list + layout.gap)
                    .allowsHitTesting(place.drop != nil)
                    .zIndex(3)
            }
        }
    }

    @ViewBuilder
    private var state: some View {
        if viewModel.isLoading || (viewModel.lastSuccessfulUpdate == nil && viewModel.errorMessage == nil) {
            PhoneLogLoadingPanel(label: "READING THE LOG...")
        } else if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
            PhoneConnectPrompt()
        } else if let errorMessage = viewModel.errorMessage {
            PhoneLogMessagePanel(title: "LOG UNAVAILABLE", message: errorMessage, icon: .pixels(PhoneLogPixelArt.lock),
                                 seed: 3_001, actionTitle: "TRY AGAIN") { Task { await refresh() } }
        } else if viewModel.waiting.isEmpty, liveWorkout?.unsent.isEmpty != false {
            PhoneLogMessagePanel(title: "NO WORKOUTS YET", message: "Complete a workout and it will appear here.",
                                 icon: .journal, seed: 3_002)
        }
    }

    private func showDrop(_ dropID: String) {
        guard let drop = viewModel.sealedReward(for: dropID, opened: dropOpened) else {
            // The drop has gone, so a shut chest of its own could never be opened.
            if place.drop?.chest.reveal.dropID == dropID { place.drop = nil }
            return
        }
        place.open(drop, over: viewModel.drops.row(of: dropID))
    }

    private func ask(toDelete id: String) { Task { await place.deletion(settings: settings).ask(.one(id: id)) } }

    private func wasDeleted(_ id: String) {
        viewModel.workoutWasDeleted(id: id)
        if let chest = place.drop?.chest.reveal, chest.isShut, viewModel.drops.row(of: chest.dropID) == id { place.drop = nil }
        outcomeInbox?.workoutWasDeleted(id)
        Task { await removed() }
    }

    private func refreshAll() async {
        await refresh()
        await refreshBesideTheList()
    }

    /// The lifts, and whatever stands open beside its row.
    private func refreshBesideTheList() async {
        await place.refreshLifts()
        await place.refreshOpen()
    }

    // MARK: - Keys

    @ViewBuilder
    private func shortcuts(_ layout: LogPageLayout) -> some View {
        // With one column the list stands alone until a row is opened.
        let isAlone = layout.columns == .one
        Button("") { step(-1, isAlone: isAlone) }.keyboardShortcut(.upArrow, modifiers: [])
        Button("") { step(1, isAlone: isAlone) }.keyboardShortcut(.downArrow, modifiers: [])
        if place.tab == .lifts {
            Button("Search lifts") {
                // The field is in the list, which an open lift covers there.
                if isAlone { place.closeLift() }
                isSearching = true
            }
            .keyboardShortcut("f", modifiers: .command)
        }
        Button("") { escape() }.keyboardShortcut(.escape, modifiers: [])
    }

    private func step(_ steps: Int, isAlone: Bool) {
        switch place.tab {
        case .workouts:
            let ids = viewModel.workouts.map(\.id)
            let open = isAlone && !place.selection.isOpened ? nil : place.selection.workoutID
            if let row = LogArrowKeys.row(steps, from: open, in: ids) { place.open(.workout(ids[row])) }
        case .lifts:
            let all = LogLiftsPresentation.merge(place.lifts(settings: settings).payloads)
            func lifts(_ query: String) -> [LiftRecordPayload] {
                LogLiftsPresentation.rows(all, query: query, diaries: diaries.book).map(\.lift)
            }
            let shown = lifts(place.liftQuery)
            // Until one is opened the most-done lift of all stands in the pane, whatever the search leaves.
            let open = isAlone && !place.isLiftOpened ? nil : (place.lift ?? lifts("").first)?.key
            if let row = LogArrowKeys.row(steps, from: open, in: shown.map(\.key)) { place.openLift(shown[row]) }
        case .collections: break
        }
    }

    private func escape() {
        switch place.tab {
        case .workouts: place.drop = nil
        case .collections: place.collectionDetail = nil
        case .lifts: break
        }
    }
}

/// The workouts, newest first. It reaches across the gap beside it, so that
/// the open one can be joined to its pane.
private struct PadLogWorkoutList: View {
    @ObservedObject var viewModel: PhoneAdventureLogViewModel
    @ObservedObject var settings: ConnectionSettings
    let place: LogPlace
    let layout: LogPageLayout
    let refresh: @MainActor () async -> Void
    let showDrop: (String) -> Void
    let delete: (String) -> Void
    @Environment(\.logLook) private var look

    private var neck: CGFloat? { layout.columns == .one ? nil : layout.gap }

    private var accountScope: String {
        settings.configuration == nil ? "" : settings.accountScope
    }

    var body: some View {
        ScrollViewReader { list in
            List {
                Group {
                    if let errorMessage = viewModel.errorMessage {
                        PhoneLogStatusBanner(title: "SHOWING LAST LOADED RESULTS", message: errorMessage,
                                             colour: IronroadStyle.lagging, seed: 3_003)
                            .listRowInsets(insets)
                    }
                    UnsentWorkoutRows(logged: viewModel.workouts, insets: insets)
                    WaitingWorkoutRows(waiting: viewModel.waiting, insets: insets)
                    ForEach(viewModel.workouts) { workout in
                        card(workout)
                            .listRowInsets(insets)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                // Without the destructive role, which takes the row
                                // away before the question is answered.
                                Button("Delete") { delete(workout.id) }
                                    .tint(.red)
                                    .accessibilityIdentifier("phone.workout.delete.\(workout.id)")
                            }
                            .contextMenu {
                                Button("Open") { place.open(.workout(workout.id)) }
                                Divider()
                                Button("Delete", role: .destructive) { delete(workout.id) }
                            }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .hidingTopScrollEdgeEffect()
            .contentMargins(.vertical, 0, for: .scrollContent)
            .refreshable { await refresh() }
            .mask(PhonePanelViewportFade())
            .onAppear { if let id = place.selection.workoutID, place.selection.isOpened { list.scrollTo(id) } }
            // An arrow key can choose one that is out of sight. Back opens none,
            // and leaves the list where it was.
            .onChange(of: place.selection.workoutID) { _, id in
                if let id, place.selection.isOpened { withAnimation(.easeOut(duration: 0.15)) { list.scrollTo(id) } }
            }
        }
        .containerIdentifier("pad.log.list")
    }

    private var insets: EdgeInsets {
        EdgeInsets(top: 0, leading: 0, bottom: layout.isCompact ? 10 : 12,
                   trailing: neck == nil ? 0 : layout.reach)
    }

    private func card(_ workout: WorkoutSummaryPayload) -> some View {
        let waiting = viewModel.drops.unopened(for: workout.id)
        return PadLogWorkoutCard(
            workout: workout, accountScope: accountScope,
            isChosen: neck != nil && place.selection.workoutID == workout.id, neck: neck,
            drop: waiting.map { waiting in
                PhoneWorkoutDropButton(workoutID: workout.id,
                                       isOpening: viewModel.openingDropIDs.contains(waiting.workoutID)) {
                    showDrop(waiting.workoutID)
                }
            }
        ) { place.open(.workout(workout.id)) }
    }
}
