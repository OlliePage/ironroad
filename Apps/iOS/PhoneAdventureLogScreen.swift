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
    @StateObject private var logLiftsViewModel: PhoneLogLiftsViewModel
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
    @Environment(\.scenePhase) private var scenePhase
    @State private var isMounted = false
    @State private var managedRefreshTask: Task<Void, Never>?
    @State private var logTab: PhoneLogTab = .workouts
    @State private var selectedLift: LiftRecordPayload?
    /// An item or pet opened from Collections, shown inside the panel.
    @State private var collectionDetail: PhoneCollectionDetail?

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
        itemLog: PhoneItemLogStore? = nil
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
        _viewModel = StateObject(wrappedValue: viewModel)
        _logLiftsViewModel = StateObject(wrappedValue: PhoneLogLiftsViewModel(settings: settings))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PhoneDestinationBackground()

                List {
                    logTabSwitch
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 8, trailing: 2))

                    switch logTab {
                    case .workouts:
                        content
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                    case .lifts:
                        PhoneLogLiftsSection(model: logLiftsViewModel,
                                             openLift: { selectedLift = $0 }, diaries: diaries)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                    case .collections:
                        collections
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 2, bottom: 5, trailing: 2))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .refreshable {
                    switch logTab {
                    case .workouts, .lifts:
                        await beginRefresh()?.value
                        if logLiftsViewModel.hasLoadedOnce {
                            await logLiftsViewModel.refresh()
                        }
                    case .collections:
                        async let petRefresh: Void? = pets?.refresh()
                        async let itemRefresh: Void? = itemLog?.refresh()
                        _ = await (petRefresh, itemRefresh)
                    }
                }
                // Collections reads both stores when it is opened, once, rather
                // than from each section's row: a List row's task restarts
                // every time it scrolls back into view.
                .task(id: logTab) {
                    guard logTab == .collections else { return }
                    async let petRefresh: Void? = pets?.refresh()
                    async let itemRefresh: Void? = itemLog?.refresh()
                    _ = await (petRefresh, itemRefresh)
                }
                // Kept off the outer view: a second `.alert` beside the
                // removal alert on the same view would silence one of them.
                .alert("Drop not opened", isPresented: Binding(
                    get: { viewModel.dropErrorMessage != nil },
                    set: { if !$0 { viewModel.dropErrorMessage = nil } })) {
                        Button("OK", role: .cancel) { viewModel.dropErrorMessage = nil }
                    } message: { Text(viewModel.dropErrorMessage ?? "") }
            }
            .tint(IronroadStyle.figure)
            .containerBackground(.clear, for: .navigation)
            // The shell draws the header. Match the other root destinations:
            // an empty native bar adds a scroll-edge blur over the tab row.
            .toolbar(.hidden, for: .navigationBar)
            // One destination, outside the lazy List and its lift-row buttons.
            .navigationDestination(isPresented: Binding(
                get: { selectedLift != nil },
                set: { if !$0 { selectedLift = nil } }
            )) {
                if let selectedLift {
                    PhoneLiftRecordScreen(record: selectedLift, skill: selectedLift.skill, diaries: diaries)
                        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
                }
            }
        }
        .id(settings.configurationVersion)
        .preferredColorScheme(.dark)
        .inFrameDetail(item: $collectionDetail, identifier: "phone.adventure-log.collection.detail",
                       title: \.title) { detail in
            switch detail {
            case .item(let entry):
                PhoneItemLogDetail(entry: entry)
            case .pet(let card):
                PhonePetDetail(card: card, isActive: pets?.collection?.active == card.skill,
                               makeActive: { pets?.makeActive(card.skill) },
                               stopShowing: { pets?.makeActive(nil) },
                               close: { collectionDetail = nil })
            }
        }
        .sheet(item: $viewModel.openedDrop) { opened in
            PhoneWorkoutDropResultSheet(
                opened: opened,
                workoutTitle: viewModel.workouts.first { $0.id == opened.workoutID }?.title ?? "Workout"
            )
        }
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
            selectedLift = nil
            collectionDetail = nil
            guard managesLifecycle else { return }
            _ = beginRefresh()
            if logLiftsViewModel.hasLoadedOnce {
                Task { await logLiftsViewModel.refresh() }
            }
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
        .alert("Workout not removed", isPresented: Binding(
            get: { viewModel.removalErrorMessage != nil },
            set: { if !$0 { viewModel.removalErrorMessage = nil } })) {
                Button("OK", role: .cancel) { viewModel.removalErrorMessage = nil }
            } message: { Text(viewModel.removalErrorMessage ?? "") }
        .accessibilityIdentifier("phone.adventure-log.screen")
    }

    /// Workouts | Lifts | Collections, styled like `PhoneSkillLiftsSection`'s own filter
    /// bar. Workouts stays the default so nothing about the existing timeline
    /// changes for a player who never opens Lifts.
    private var logTabSwitch: some View {
        StoneTwoWaySwitch(
            tabs: LogCollectionsPresentation.showsTab(hasItemLog: itemLog != nil, hasPets: pets != nil)
                ? PhoneLogTab.allCases : [.workouts, .lifts],
            selection: $logTab,
            label: logTabLabel, identifier: { "phone.adventure-log.tab.\(logTabIdentifier($0))" }
        )
    }

    private func logTabLabel(_ tab: PhoneLogTab) -> String {
        switch tab {
        case .workouts: "WORKOUTS"
        case .lifts: "LIFTS"
        case .collections: "COLLECTIONS"
        }
    }

    private func logTabIdentifier(_ tab: PhoneLogTab) -> String {
        switch tab {
        case .workouts: "workouts"
        case .lifts: "lifts"
        case .collections: "collections"
        }
    }

    /// Collections opens straight onto the item collection, with Pets as a
    /// second section (audit 3 Oct 2026, F45). A missing store costs only
    /// its own section, which says so; `LogCollectionsPresentation` makes
    /// that decision and is tested on its own.
    @ViewBuilder
    private var collections: some View {
        ForEach(LogCollectionsPresentation.sections(hasItemLog: itemLog != nil, hasPets: pets != nil),
                id: \.self) { section in
            switch section {
            case .items:
                if let itemLog {
                    PhoneItemLogSection(store: itemLog) { collectionDetail = .item($0) }
                }
            case .pets:
                if let pets {
                    PhonePetsSection(store: pets) { collectionDetail = .pet($0) }
                        .padding(.top, 10)
                }
            case .unavailable(let part):
                PhoneCollectionNote(text: LogCollectionsPresentation.unavailableMessage(part))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.workouts.isEmpty,
           viewModel.isLoading || (viewModel.lastSuccessfulUpdate == nil && viewModel.errorMessage == nil) {
            PhoneLogLoadingPanel(label: "READING THE LOG...")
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
        } else if viewModel.workouts.isEmpty {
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
                    NavigationLink {
                        PhoneWorkoutDetailScreen(
                            summary: workout,
                            settings: settings,
                            xpFinalizationRevision: xpFinalizationRevision,
                            outcomeInbox: outcomeInbox,
                            detailRequest: detailRequest,
                            activityAnswerRequest: activityAnswerRequest,
                            onActivityAnswered: { await viewModel.refresh() },
                            currentXPPolicy: viewModel.xpPolicy?.finalizationPolicy
                        )
                        .phoneShellNavigationDepth(
                            PhoneShellNavigationDepth.firstPush
                        )
                    } label: {
                        PhoneWorkoutRow(workout: workout,
                            currentXPPolicy: viewModel.xpPolicy?.finalizationPolicy)
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()

                    if viewModel.drops.unopened(for: workout.id) != nil {
                        PhoneWorkoutDropButton(
                            workoutID: workout.id,
                            isOpening: viewModel.openingDropIDs.contains(workout.id)
                        ) {
                            Task {
                                if await viewModel.openDrop(workoutID: workout.id) { await dropDidOpen() }
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .phoneLogSurface(
                    colour: IronroadStyle.phoneRail,
                    border: IronroadStyle.phoneBronze.opacity(0.82),
                    seed: PhoneLogSeed.value(for: workout.id, base: 3_100)
                )
                .disabled(viewModel.removingIDs.contains(workout.id))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        Task {
                            if await viewModel.removeWorkout(id: workout.id) { await removalDidComplete() }
                        }
                    } label: { Label("Delete", systemImage: "trash") }
                    .tint(.red)
                    .accessibilityIdentifier("phone.workout.delete.\(workout.id)")
                }
            }
        }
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
        let work = Task { await viewModel.refresh() }
        managedRefreshTask = work
        return work
    }

    private func stopManagedRefresh() {
        managedRefreshTask?.cancel()
        managedRefreshTask = nil
        viewModel.suspendRefresh()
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
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.7)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 6)

            VStack(spacing: -2) {
                Text(workoutCount, format: .number)
                    .font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(IronroadStyle.cream)
                Text(workoutCount == 1 ? "ENTRY" : "ENTRIES")
                    .font(.system(size: 8, weight: .heavy))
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(title), \(workoutCount) \(workoutCount == 1 ? "entry" : "entries")"
        )
    }
}

private struct PhoneWorkoutRow: View {
    let workout: WorkoutSummaryPayload
    let currentXPPolicy: WorkoutXPFinalizationPolicy?

    private var outcomeCopy: RecoveryEnergyXPOutcomeCopy? {
        workout.recoveryEnergyXP?.copy(currentPolicy: currentXPPolicy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                PhoneLogIcon.journal
                    .frame(width: 42, height: 42)

                // The routine's own name, in its own case: in capitals it
                // wrapped to three lines (F41). The column takes the width
                // the XP badge leaves before the spacer does.
                VStack(alignment: .leading, spacing: 3) {
                    Text(workout.title)
                        .font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(IronroadStyle.figure)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    Text(PhoneLogFormat.workoutDate(workout.endedAt))
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.3)
                        .foregroundStyle(IronroadStyle.header)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    Text(metadata)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .layoutPriority(1)

                Spacer(minLength: 6)
                PhoneXPBadge(
                    xp: workout.totalXP,
                    state: workout.totalXP > 0 ? .awarded : .noAward
                )

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(IronroadStyle.header)
                    .padding(.top, 15)
            }

            // A Health award never had exercises to record; "summary only"
            // would suggest something is missing. An activity with no Hevy
            // record (stage 5, Task 3) is the same shape.
            if !workout.detailsAvailable, !DerivedAwards.isDerivedAwardID(workout.id),
               !ActivityAwards.isActivityAwardID(workout.id) {
                PhoneLogRecordFlag(
                    title: "SUMMARY ONLY",
                    colour: IronroadStyle.lagging
                )
            }

            PhoneWorkoutXPContext(debit: workout.recoveryEnergyDebit,
                                  outcome: workout.recoveryEnergyXP,
                                  currentXPPolicy: currentXPPolicy)

            PhoneAttributionGrid(
                attributions: workout.attributions,
                emptyMessage: outcomeCopy?.pendingHistoryExplanation
                    ?? (workout.totalXP > 0
                        ? "The saved award has no per-skill split."
                        : "No skill XP was awarded.")
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Opens exercises and set XP")
    }

    private var metadata: String {
        // A derived award — a workout recorded in Apple Health and scored on
        // this phone — carries no exercise rows and no duration on the
        // server, so "0 exercises · 0 min" would read as a defect rather
        // than what it is.
        // An activity with no Hevy record (stage 5, Task 3) never had
        // exercises either — it is always Health-founded once it has no
        // Hevy record at all (a Hevy record moves it under that workout's
        // own detail instead, owner decision 6).
        if DerivedAwards.isDerivedAwardID(workout.id) || ActivityAwards.isActivityAwardID(workout.id) {
            return "Recorded in Apple Health"
        }
        let exerciseNoun = workout.exerciseCount == 1 ? "exercise" : "exercises"
        var parts = ["\(workout.exerciseCount) \(exerciseNoun)"]
        if let duration = PhoneLogFormat.workoutDuration(
            startedAt: workout.startedAt,
            endedAt: workout.endedAt
        ) {
            parts.append(duration)
        }
        return parts.joined(separator: "  ·  ")
    }

    private var accessibilityLabel: String {
        var value = "\(workout.title), \(XPFormat.text(workout.totalXP)) XP, \(metadata)"
        if let outcomeCopy, outcomeCopy.isNeutral {
            value += ", \(outcomeCopy.headline), \(outcomeCopy.explanation)"
        } else if let debit = workout.recoveryEnergyDebit {
            value += ", Energy cost \(debit.cost)"
            if let outcomeCopy {
                value += ", \(outcomeCopy.headline), \(outcomeCopy.explanation)"
            }
        }
        if !workout.detailsAvailable { value += ", summary only" }
        return value
    }
}

struct PhoneWorkoutDetailScreen: View {
    let summary: WorkoutSummaryPayload
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    /// The deployment's policy now, passed down from the list that pushed
    /// this screen; nil (a push from elsewhere) uses the saved policy alone.
    private let currentXPPolicy: WorkoutXPFinalizationPolicy?
    private let outcomeInbox: PhoneOutcomeInbox?
    @StateObject private var viewModel: PhoneWorkoutDetailViewModel

    init(
        summary: WorkoutSummaryPayload,
        settings: ConnectionSettings,
        xpFinalizationRevision: Int,
        outcomeInbox: PhoneOutcomeInbox? = nil,
        detailRequest: (@Sendable (URL, String, String) async throws -> WorkoutDetailPayload)? = nil,
        activityAnswerRequest: (@Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload)? = nil,
        onActivityAnswered: (@MainActor () async -> Void)? = nil,
        currentXPPolicy: WorkoutXPFinalizationPolicy? = nil
    ) {
        self.summary = summary
        self.settings = settings
        self.xpFinalizationRevision = xpFinalizationRevision
        self.currentXPPolicy = currentXPPolicy
        self.outcomeInbox = outcomeInbox
        _viewModel = StateObject(
            wrappedValue: PhoneWorkoutDetailViewModel(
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
            PhoneDestinationBackground()

            ScrollView {
                LazyVStack(spacing: 10) {
                    PhoneLogHeroCard(
                        eyebrow: "WORKOUT",
                        title: viewModel.detail?.title ?? summary.title,
                        metadata: workoutMetadata,
                        xp: displayTotalXP,
                        icon: .journal,
                        seed: 3_400
                    )
                    if let outcomeInbox {
                        PhoneWorkoutResultButton(workoutID: summary.id,
                            settings: settings, inbox: outcomeInbox)
                    }
                    NavigationLink {
                        PhoneEquipmentDiscoveryDestination(settings: settings, workoutID: summary.id)
                    } label: {
                        HStack {
                            Text("Equipment found in this workout")
                                .font(IronroadStyle.gameFont(size: 14))
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .phoneLogSurface(colour: IronroadStyle.phoneRail,
                            border: IronroadStyle.phoneBronze, seed: 3_410)
                    }
                    .buttonStyle(.plain)
                    .phoneLinkIndicatorHidden()
                    .accessibilityIdentifier("phone.workout.equipment-finds")
                    detailContent
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .task(id: settings.configurationVersion) {
            await viewModel.refresh()
        }
        .onChange(of: xpFinalizationRevision) { _, _ in
            Task { await viewModel.refresh() }
        }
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

            PhoneWorkoutXPContext(debit: detail.recoveryEnergyDebit ?? summary.recoveryEnergyDebit,
                                  outcome: detail.recoveryEnergyXP ?? summary.recoveryEnergyXP,
                                  currentXPPolicy: currentXPPolicy)

            PhoneLogSectionTitle(title: "XP GAINED", detail: "SKILL SPLIT")
            PhoneAttributionPanel(
                attributions: ActivityReceiptLookup.mergedAttributions(detail.attributions, activities: detail.activities),
                emptyMessage: (detail.recoveryEnergyXP
                    ?? summary.recoveryEnergyXP)?.copy(currentPolicy: currentXPPolicy).pendingHistoryExplanation
                    ?? (detail.totalXP > 0
                        ? "This saved award does not include a per-skill split."
                        : "No skill XP was awarded for this workout."),
                seed: 3_402
            )

            PhoneLiftCountsPanel(workoutID: summary.id, settings: settings)

            // Stage 5, Task 3, owner decision 6: an activity with no Hevy
            // record carries its receipt on its own detail — this is that
            // entry's whole body, ahead of every other branch below (an
            // activity award is never a derived Health award or a legacy
            // summary, even though both share `detailsAvailable == false`).
            if let activity = detail.activity {
                PhoneLogSectionTitle(title: "ACTIVITY", detail: activity.evidenceLabel.uppercased())
                PhoneActivityReceiptView(receipt: activity) { answer in
                    guard let recordID = activity.question?.recordID else { return }
                    await viewModel.answerActivityQuestion(recordID: recordID, answer: answer)
                }
            }
            // The server marks every Health award detailsAvailable = false,
            // so it must be recognised before the legacy summary panel, or it
            // is described as predating detailed history.
            else if let kind = DerivedAwards.healthAwardKind(
                awardID: detail.id,
                skills: detail.attributions.compactMap { Skill(rawValue: $0.skill) }
            ) {
                PhoneLogMessagePanel(
                    title: "RECORDED IN APPLE HEALTH",
                    message: detail.detailMessage ?? healthAwardMessage(kind),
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
                ForEach(detail.exercises.sorted(by: { $0.index < $1.index })) { exercise in
                    // Owner decision 6: a Hevy row's receipt sits directly
                    // under the exercise it came from, not on an entry of
                    // its own.
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink {
                            PhoneExerciseDetailScreen(
                                exercise: exercise,
                                activityReceipt: activitiesByExercise[exercise.index]
                            )
                            .phoneShellNavigationDepth(
                                PhoneShellNavigationDepth.secondPush
                            )
                        } label: {
                            PhoneExerciseRow(
                                exercise: exercise,
                                activityReceipt: activitiesByExercise[exercise.index]
                            )
                        }
                        .buttonStyle(.plain)
                        .phoneLinkIndicatorHidden()

                        if let receipt = activitiesByExercise[exercise.index] {
                            PhoneActivityReceiptView(receipt: receipt) { answer in
                                guard let recordID = receipt.question?.recordID else { return }
                                await viewModel.answerActivityQuestion(recordID: recordID, answer: answer)
                            }
                        }
                    }
                }
            }
        } else if !summary.detailsAvailable {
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
                Task { await viewModel.refresh() }
            }
        }
    }

    private func healthAwardMessage(_ kind: HealthAwardKind) -> String {
        switch kind {
        case .mindfulSession:
            "Credited on this iPhone from a mindful session recorded in Apple Health. The session's details stayed on the phone."
        case .mobilitySession:
            "Credited on this iPhone from a mobility session recorded in Apple Health. The session's details stayed on the phone."
        case .recordedWorkout:
            "Scored on this iPhone from the heart rate of a workout recorded in Apple Health. The readings stayed on the phone."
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
        let base = viewModel.detail?.totalXP ?? summary.totalXP
        return base + (viewModel.detail?.activities ?? []).reduce(0) {
            $0 + ActivityReceiptLookup.creditedTotalXP($1)
        }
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
        return parts.joined(separator: "  ·  ")
    }
}

/// The result is a separately stored canonical receipt. A workout ID is only
/// a lookup key into the retained, scoped inbox; it never becomes an event ID.
private struct PhoneWorkoutResultButton: View {
    let workoutID: String
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var inbox: PhoneOutcomeInbox

    var body: some View {
        if let outcome = inbox.canonicalWorkout(for: workoutID,
            connection: .current(settings)) {
            let identity = inbox.presentationIdentity
            Button {
                inbox.open(outcome, identity: identity)
            } label: {
                HStack {
                    Text("View result")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(IronroadStyle.figure)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .phoneLogSurface(colour: IronroadStyle.phoneRail,
                    border: IronroadStyle.phoneBronze, seed: 3_409)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the stored workout result")
            .accessibilityIdentifier("phone.workout.view-result")
        }
    }
}

/// Both history rows and workout detail read the one shared outcome copy
/// (`RecoveryEnergyXPOutcomePayload.copy(currentPolicy:)`). An applied result
/// always shows what it paid; an outcome that applied nothing reads as an
/// ordinary award when it was saved neutral or the deployment is neutral
/// now, so a legacy row never says "Energy unavailable" beside a card that
/// says bonuses are off (audit F15/F42).
struct PhoneWorkoutXPContext: View {
    let debit: RecoveryEnergyWorkoutDebit?
    let outcome: RecoveryEnergyXPOutcomePayload?
    var currentXPPolicy: WorkoutXPFinalizationPolicy? = nil

    var body: some View {
        if let outcomeCopy = outcome?.copy(currentPolicy: currentXPPolicy), outcomeCopy.isNeutral {
            VStack(alignment: .leading, spacing: 4) {
                Text(outcomeCopy.headline)
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(IronroadStyle.cream)
                Text(outcomeCopy.explanation)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .phoneLogSurface(colour: IronroadStyle.well,
                             border: IronroadStyle.phoneBronze.opacity(0.62), seed: 3_399)
            .accessibilityElement(children: .combine)
        } else if let debit {
            PhoneWorkoutEnergyCost(debit: debit, outcome: outcome, currentXPPolicy: currentXPPolicy)
        }
    }
}

private struct PhoneWorkoutEnergyCost: View {
    let debit: RecoveryEnergyWorkoutDebit
    var outcome: RecoveryEnergyXPOutcomePayload?
    var currentXPPolicy: WorkoutXPFinalizationPolicy?

    init(
        debit: RecoveryEnergyWorkoutDebit,
        outcome: RecoveryEnergyXPOutcomePayload? = nil,
        currentXPPolicy: WorkoutXPFinalizationPolicy? = nil
    ) {
        self.debit = debit
        self.outcome = outcome
        self.currentXPPolicy = currentXPPolicy
    }

    var body: some View {
        HStack(spacing: 9) {
            RecoveryEnergyBootIcon()
                .frame(width: 29, height: 29)
            VStack(alignment: .leading, spacing: 2) {
                Text("ENERGY COST")
                    .font(.system(size: 8, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(IronroadStyle.header)
                Text("-\(debit.cost) Energy")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.levelUp)
            }
            Spacer(minLength: 4)
            if let resolvedOutcome, let outcomeCopy {
                // 10 and 11 points, matching the neutral panel above: the
                // 8-point note was unreadable (audit F42).
                VStack(alignment: .trailing, spacing: 2) {
                    Text(outcomeCopy.headline)
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(resolvedOutcome.colour)
                    Text(outcomeCopy.explanation)
                        .font(.system(size: 11))
                        .foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.62),
            seed: 3_399
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Workout Energy cost \(debit.cost). \(outcomeCopy.map { "\($0.headline). \($0.explanation)" } ?? "This earlier workout has no Energy XP outcome.")"
        )
    }

    private var resolvedOutcome: RecoveryEnergyXPOutcomePayload? {
        outcome
    }

    private var outcomeCopy: RecoveryEnergyXPOutcomeCopy? {
        outcome?.copy(currentPolicy: currentXPPolicy)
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

    private let workoutID: String
    private let settings: ConnectionSettings
    private var refreshGeneration = 0
    private let request: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload
    private let answerRequest: @Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload
    private let onAnswered: (@MainActor () async -> Void)?

    init(
        workoutID: String,
        settings: ConnectionSettings,
        request: @escaping @Sendable (URL, String, String) async throws -> WorkoutDetailPayload = PhoneActivityAPI.detail,
        answerRequest: @escaping @Sendable (URL, String, String, String, ActivityAnswer) async throws -> ActivityAnswerReceiptPayload = PhoneActivityAPI.answerQuestion,
        onAnswered: (@MainActor () async -> Void)? = nil
    ) {
        self.workoutID = workoutID
        self.settings = settings
        self.request = request
        self.answerRequest = answerRequest
        self.onAnswered = onAnswered
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration

        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }

        isLoading = true

        do {
            let payload = try await request(configuration.url, configuration.key, workoutID)
            guard generation == refreshGeneration else { return }
            detail = payload
            errorMessage = nil
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = PhoneAdventureLogError.message(for: error)
        }

        if generation == refreshGeneration {
            isLoading = false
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
        guard let configuration = settings.configuration else {
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            return
        }
        // Review fix (minor 12, PR #228, 28 Sep 2026): an empty write key
        // reached the server before, which answered 401 and left the phone
        // showing SkillsAPIError.unauthorised's generic message — the same
        // check `PhoneAdventureLogViewModel.openDrop` already makes before
        // its own write, with the same wording.
        guard !settings.appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Connect an app write key in Settings before answering."
            return
        }
        isAnsweringQuestion = true
        defer { isAnsweringQuestion = false }
        do {
            _ = try await answerRequest(configuration.url, configuration.key, settings.appWriteKey, recordID, answer)
            await refresh()
            await onAnswered?()
        } catch {
            errorMessage = PhoneAdventureLogError.message(for: error)
        }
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

    static func answerQuestion(
        _ url: URL, _ key: String, _ appWriteKey: String, _ recordID: String, _ answer: ActivityAnswer
    ) async throws -> ActivityAnswerReceiptPayload {
        try await SkillsAPIClient(baseURL: url, readKey: key, appWriteKey: appWriteKey)
            .answerActivityQuestion(recordID: recordID, answer: answer)
    }
}

private struct PhoneExerciseRow: View {
    let exercise: WorkoutExercisePayload
    /// The activity receipt sitting under this exercise, if any (owner
    /// decision 6) — folded into this row's own XP so it never contradicts
    /// the receipt beneath it (review fix, finding 1, PR #187).
    var activityReceipt: ActivityReceiptPayload?

    private var displayXP: Double {
        exercise.totalXP + ActivityReceiptLookup.creditedTotalXP(activityReceipt)
    }

    private var badgeState: PhoneXPBadge.State {
        if let activityReceipt, !activityReceipt.settled { return .pending }
        return displayXP > 0 ? .awarded : .noAward
    }

    var body: some View {
        HStack(spacing: 11) {
            PhoneLogIcon.exercise(templateID: exercise.templateID)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                // Hevy's own exercise name, in its own case (F41's rule).
                Text(exercise.title)
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                let setCount = exercise.sets.count
                let scoredCount = exercise.sets.filter(\.isScored).count
                Text("\(setCount) \(setCount == 1 ? "set" : "sets")  ·  \(scoredCount) scored")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .layoutPriority(1)

            Spacer(minLength: 6)
            PhoneXPBadge(xp: displayXP, state: badgeState)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze.opacity(0.82),
            seed: UInt64(3_500 + max(0, exercise.index))
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(exercise.title), \(exercise.sets.count) sets, \(XPFormat.text(displayXP)) XP"
        )
        .accessibilityHint("Opens set-by-set XP")
    }
}

private struct PhoneExerciseDetailScreen: View {
    let exercise: WorkoutExercisePayload
    var activityReceipt: ActivityReceiptPayload?

    private var displayXP: Double {
        exercise.totalXP + ActivityReceiptLookup.creditedTotalXP(activityReceipt)
    }

    private var displayAttributions: [WorkoutXPAttributionPayload] {
        ActivityReceiptLookup.mergedAttributions(
            exercise.attributions,
            activities: activityReceipt.map { [$0] }
        )
    }

    var body: some View {
        ZStack {
            PhoneDestinationBackground()

            ScrollView {
                LazyVStack(spacing: 10) {
                    PhoneLogHeroCard(
                        eyebrow: "EXERCISE \(exercise.index + 1)",
                        title: exercise.title,
                        metadata: "\(exercise.sets.count) \(exercise.sets.count == 1 ? "SET" : "SETS")",
                        xp: displayXP,
                        icon: .exercise(templateID: exercise.templateID),
                        seed: UInt64(3_600 + max(0, exercise.index))
                    )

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
                        ForEach(exercise.sets.sorted(by: { $0.index < $1.index })) { set in
                            NavigationLink {
                                PhoneSetDetailScreen(
                                    set: set,
                                    exerciseTitle: exercise.title,
                                    exerciseTemplateID: exercise.templateID
                                )
                                .phoneShellNavigationDepth(
                                    PhoneShellNavigationDepth.thirdPush
                                )
                            } label: {
                                PhoneSetRow(set: set)
                            }
                            .buttonStyle(.plain)
                            .phoneLinkIndicatorHidden()
                        }
                    }
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Exercise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct PhoneSetRow: View {
    let set: WorkoutSetPayload

    var body: some View {
        HStack(spacing: 11) {
            Text(set.index + 1, format: .number)
                .font(IronroadStyle.gameFont(size: 25))
                .foregroundStyle(set.isScored ? IronroadStyle.figure : IronroadStyle.subdued)
                .frame(width: 40, height: 40)
                .background(IronroadStyle.inset)
                .overlay {
                    Rectangle().stroke(IronroadStyle.phoneBronze.opacity(0.55), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(PhoneLogFormat.primaryMetric(set))
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.leading)

                Text(set.type.replacingOccurrences(of: "_", with: " ").uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 6)
            PhoneXPBadge(
                xp: set.totalXP,
                state: set.isScored
                    ? (set.totalXP > 0 ? .awarded : .noAward)
                    : .notScored
            )
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .black))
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Opens metrics and skill XP")
    }

    private var accessibilityLabel: String {
        let result = set.isScored
            ? "\(XPFormat.text(set.totalXP)) XP"
            : "not scored"
        return "Set \(set.index + 1), \(PhoneLogFormat.primaryMetric(set)), \(result)"
    }
}

struct PhoneSetDetailScreen: View {
    let set: WorkoutSetPayload
    let exerciseTitle: String
    var exerciseTemplateID: String?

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

private struct PhoneSetMetricPanel: View {
    let set: WorkoutSetPayload

    private var metrics: [PhoneLogMetric] {
        var values = [
            PhoneLogMetric(
                label: "SET TYPE",
                value: set.type.replacingOccurrences(of: "_", with: " ").uppercased()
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
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 135), spacing: 7)],
            spacing: 7
        ) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 3) {
                    Text(metric.label)
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.5)
                        .foregroundStyle(IronroadStyle.header)
                    Text(metric.value)
                        .font(IronroadStyle.gameFont(size: 19))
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

private enum PhoneLogIcon: View {
    case journal
    case pixels([String])
    case asset(String)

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
                .accessibilityHidden(true)
        case .pixels(let rows):
            PixelIcon(rows: rows)
        case .asset(let name):
            Image(name)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .accessibilityHidden(true)
        }
    }
}

private struct PhoneLogHeroCard: View {
    let eyebrow: String
    let title: String
    let metadata: String
    let xp: Double
    var xpState: PhoneXPBadge.State = .awarded
    let icon: PhoneLogIcon
    let seed: UInt64

    var body: some View {
        HStack(spacing: 13) {
            icon
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.header)
                // A workout's or an exercise's own name, in its own case
                // (F41's rule), beside a badge that never shrinks.
                Text(title)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                Text(metadata)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.leading)
            }
            .layoutPriority(1)

            Spacer(minLength: 6)
            PhoneXPBadge(
                xp: xp,
                state: xpState == .awarded && xp <= 0 ? .noAward : xpState,
                prominent: true
            )
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            seed: seed,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneXPBadge: View {
    enum State: Equatable {
        case awarded
        case noAward
        case notScored
        /// An activity receipt sits under this row but has not settled yet
        /// (review fix, finding 1, PR #187) — never "No XP awarded" for a
        /// row that is genuinely still waiting on a figure.
        case pending
    }

    let xp: Double
    let state: State
    var prominent = false

    var body: some View {
        VStack(alignment: .trailing, spacing: -2) {
            if state == .awarded {
                XPAmount(xp: xp, size: size, colour: valueColour)
            } else {
                Text(primaryText)
                    .font(IronroadStyle.gameFont(size: size.points))
                    .foregroundStyle(valueColour)
                    .lineLimit(1)
                    .fixedSize()
            }
            Text(secondaryText)
                .font(.system(size: 8, weight: .heavy))
                .tracking(0.55)
                .foregroundStyle(IronroadStyle.header)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var size: XPAmount.Size { prominent ? .headline : .row }

    private var primaryText: String {
        switch state {
        case .awarded: "+\(XPFormat.text(xp))"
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
        case .awarded: IronroadStyle.figure
        case .noAward: IronroadStyle.lagging
        case .notScored: IronroadStyle.subdued
        case .pending: IronroadStyle.subdued
        }
    }

    private var accessibilityLabel: String {
        switch state {
        case .awarded: "\(XPFormat.text(xp)) XP gained"
        case .noAward: "No XP awarded"
        case .notScored: "Not scored"
        case .pending: "XP pending"
        }
    }
}

private struct PhoneAttributionPanel: View {
    let attributions: [WorkoutXPAttributionPayload]
    let emptyMessage: String
    let seed: UInt64

    var body: some View {
        PhoneAttributionGrid(
            attributions: attributions,
            emptyMessage: emptyMessage
        )
        .padding(9)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.7),
            seed: seed
        )
    }
}

private struct PhoneAttributionGrid: View {
    let attributions: [WorkoutXPAttributionPayload]
    let emptyMessage: String

    var body: some View {
        if attributions.isEmpty {
            Text(emptyMessage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IronroadStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(emptyMessage)
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: TileLabelMetrics.minimumTileWidth), spacing: 6)],
                spacing: 6
            ) {
                ForEach(attributions) { attribution in
                    PhoneAttributionTile(attribution: attribution)
                }
            }
        }
    }
}

private struct PhoneAttributionTile: View {
    let attribution: WorkoutXPAttributionPayload

    var body: some View {
        HStack(spacing: 7) {
            if let skill = Skill(rawValue: attribution.skill) {
                SkillIcon(skill: skill)
                    .frame(width: 34, height: 34)
            } else {
                Text(String(attribution.displayName.prefix(1)).uppercased())
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                    .frame(width: 32, height: 32)
                    .background(IronroadStyle.inset)
            }

            TileLabel(name: attribution.displayName) {
                XPAmount(xp: attribution.xp, size: .tile, colour: IronroadStyle.figure)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .skillTileSurface(
            colour: IronroadStyle.skillStone,
            seed: PhoneLogSeed.value(for: attribution.skill, base: 4_000),
            cornerCut: 5
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(attribution.displayName), \(XPFormat.text(attribution.xp)) XP"
        )
    }
}

private struct PhoneLogSectionTitle: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
            Spacer(minLength: 8)
            Text(detail)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.55)
                .foregroundStyle(IronroadStyle.header)
        }
        .padding(.horizontal, 3)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneLogRecordFlag: View {
    let title: String
    let colour: Color

    var body: some View {
        Text(title)
            .font(.system(size: 8, weight: .heavy))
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

private struct PhoneLogLoadingPanel: View {
    let label: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.large)
                .tint(IronroadStyle.figure)
            Text(label)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.65),
            seed: 4_100
        )
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneLogStatusBanner: View {
    let title: String
    let message: String
    let colour: Color
    let seed: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.55)
                .foregroundStyle(colour)
            Text(message)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: colour.opacity(0.7),
            seed: seed
        )
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneLogMessagePanel: View {
    let title: String
    let message: String
    let icon: PhoneLogIcon
    let seed: UInt64
    let actionTitle: String?
    let action: (() -> Void)?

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
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(IronroadStyle.muted)
                .multilineTextAlignment(.center)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: seed &+ 1
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .phoneLogSurface(
            colour: IronroadStyle.well,
            border: IronroadStyle.phoneBronze.opacity(0.7),
            seed: seed
        )
        .accessibilityElement(children: .contain)
    }
}

private extension View {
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

/// The one way the iPhone draws an XP figure (app audit R2): `XPFormat`'s
/// whole, grouped digits in the game face at one of a fixed set of sizes,
/// never shrunk to make room for its neighbours — a title beside it wraps
/// instead. Callers choose the size, the sign, the unit and the colour; the
/// type style itself is not theirs to vary.
struct XPAmount: View {
    enum Size {
        /// A workout's or a skill's headline figure.
        case headline
        /// A list row's figure, beside the row's title.
        case row
        /// A receipt tile's figure, under its skill name (`TileLabel`).
        case tile
        /// A figure at the end of a one-line breakdown row.
        case caption

        var points: CGFloat {
            switch self {
            case .headline: 25
            case .row: 19
            case .tile: 16
            case .caption: 13
            }
        }
    }

    enum Sign {
        /// "+16,435": XP gained, the usual case.
        case gain
        /// "−120" (a true minus): XP lost, such as a night of atrophy.
        case loss
        /// "16,435": a running total.
        case none
    }

    /// The amount; a loss passes its magnitude with `sign: .loss`.
    let xp: Double
    var size: Size = .row
    var sign: Sign = .gain
    var showsUnit = false
    var colour: Color = IronroadStyle.progress

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: size.points))
            .foregroundStyle(colour)
            .shadow(color: .black, radius: 0, x: 1, y: 1)
            .lineLimit(1)
            .fixedSize()
    }

    var text: String {
        let prefix = switch sign {
        case .gain: "+"
        case .loss: "−"
        case .none: ""
        }
        return prefix + XPFormat.text(xp) + (showsUnit ? " XP" : "")
    }
}

/// A receipt tile's words (app audit F39): the name on its own line with
/// the value beneath it, so each has the tile's full text width and neither
/// has to shrink or truncate to make room for the other, as they did side
/// by side. The name is one line of small capitals; the longest skill name,
/// "CONDITIONING", needs about 76pt at `nameFontSize`, and the narrowest
/// tile's text column is `minimumTextWidth` (`TileLabelFitTests`).
struct TileLabel<Value: View>: View {
    let name: String
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name.uppercased())
                .font(.system(size: TileLabelMetrics.nameFontSize, weight: .heavy))
                .tracking(TileLabelMetrics.nameTracking)
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
            value()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `TileLabel`'s fixed measurements, outside the generic view so a test can
/// check every skill name against them (`TileLabelFitTests`).
enum TileLabelMetrics {
    static let nameFontSize: CGFloat = 9
    static let nameTracking: CGFloat = 0.3
    /// `PhoneAttributionGrid`'s narrowest tile; two still sit side by side in
    /// the Log receipt's grid (about 290pt) on a 375pt-wide iPhone.
    static let minimumTileWidth: CGFloat = 140
    /// That tile less its horizontal padding (2 × 8), its skill icon (34)
    /// and the spacing after it (7).
    static let minimumTextWidth: CGFloat = Self.minimumTileWidth - 16 - 34 - 7
}

/// The log's set metrics, dates and durations. XP goes through the shared
/// `XPFormat` (app audit PC2), drawn by `XPAmount`.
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

    static func workoutDuration(startedAt: Date?, endedAt: Date) -> String? {
        guard let startedAt else { return nil }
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

private enum PhoneLogSeed {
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

private enum PhoneLogPixelArt {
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
private struct PhoneWorkoutDropButton: View {
    let workoutID: String
    let isOpening: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                PhoneDropCasketIcon(isOpen: false)
                    .frame(width: 29, height: 29)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SESSION DROP")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(IronroadStyle.header)
                    Text("Unopened")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
                Spacer(minLength: 4)
                if isOpening {
                    ProgressView()
                        .tint(IronroadStyle.figure)
                } else {
                    Text("OPEN")
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .stoneSurface(
                            IronroadStyle.phoneSelectedTile,
                            border: IronroadStyle.phoneBronze,
                            cornerRadius: 3,
                            seed: 3_397
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(minHeight: 44)
            .phoneLogSurface(
                colour: IronroadStyle.well,
                border: IronroadStyle.phoneBronze.opacity(0.62),
                seed: 3_398
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isOpening)
        .accessibilityLabel(isOpening ? "Opening session drop" : "Unopened session drop")
        .accessibilityHint("Opens this workout's drop and adds it to your inventory")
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
    var reduceMotion = false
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
                                reduceMotion: reduceMotion || !animatesReveal, animatesContinuously: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// What a tapped drop held. A plain sheet on purpose: the richer casket
/// reveal belongs to a later reward-reveal node.
struct PhoneWorkoutDropResultSheet: View {
    let opened: OpenedWorkoutDrop
    let workoutTitle: String
    /// The bag's clue casket opens the same bundle under its own heading.
    var eyebrow = "SESSION DROP"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                PhoneDestinationBackground()

                ScrollView {
                    VStack(spacing: 10) {
                        header

                        if opened.items.isEmpty {
                            PhoneLogMessagePanel(
                                title: "NOTHING INSIDE",
                                message: "This workout's drop was empty.",
                                icon: .pixels(PhoneLogPixelArt.scroll),
                                seed: 3_395
                            )
                        } else {
                            ForEach(opened.items, id: \.itemID) { stack in
                                PhoneDropItemRow(stack: stack)
                            }
                        }

                        Text(opened.alreadyOpened
                             ? "Already opened. These items are in your inventory."
                             : "Added to your inventory.")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(IronroadStyle.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 3)
                            .padding(.top, 2)
                    }
                    .frame(maxWidth: 700)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Session drop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(IronroadStyle.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("phone.workout.drop.result.done")
                }
            }
        }
        .tint(IronroadStyle.figure)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.workout.drop.result")
    }

    private var header: some View {
        HStack(spacing: 13) {
            PhoneDropCasketIcon(isOpen: true, animatesReveal: false)
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow)
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.65)
                    .foregroundStyle(IronroadStyle.header)
                Text(workoutTitle)
                    .font(IronroadStyle.gameFont(size: 22))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                Text(opened.alreadyOpened ? "ALREADY OPENED" : "OPENED")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(IronroadStyle.muted)
            }

            Spacer(minLength: 6)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .phoneLogSurface(
            colour: IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            seed: 3_394,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }
}

struct PhoneDropItemRow: View {
    let stack: ItemStack

    private var name: String {
        ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue
    }

    /// A fragment's name alone does not say what it is for, so its examine
    /// line (which carries the five-to-unlock rule) sits under the name.
    private var detail: String? {
        ItemCatalog.item(stack.itemID)?.kind == .fragment ? ItemExamine.text(for: stack.itemID) : nil
    }

    var body: some View {
        HStack(spacing: 11) {
            // Quantity is written beside the name, so the art's own stack
            // badge is suppressed rather than shown twice.
            PhoneBagItemArt(stack: ItemStack(itemID: stack.itemID, quantity: 1))
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 4) {
                Text(name.uppercased())
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)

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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(name), \(stack.quantity). \($0)" } ?? "\(name), \(stack.quantity)")
    }
}

#if DEBUG
/// Developer-only proof of the drop strip on a simulator, with fixed demo
/// workouts and one unopened drop and no server. Launched with
/// `--ironroad-demo-drop-log`; release builds contain none of it.
struct PhoneWorkoutDropDemoScreen: View {
    @StateObject private var settings: ConnectionSettings
    private let model: PhoneAdventureLogViewModel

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
                  detailsAvailable: true)
        ])
        let listing = SessionDropsPayload(bundles: [
            .init(workoutID: "demo-legs", occurredAt: ended, state: .unopened, items: [
                .init(itemID: "fragment_iron_frame", quantity: 1), .init(itemID: "lamp_lesser", quantity: 1)
            ]),
            .init(workoutID: "demo-push", occurredAt: ended.addingTimeInterval(-172_800), state: .opened,
                  items: [.init(itemID: "lamp_lesser", quantity: 1)])
        ], fragmentSets: [])
        let cache = ReadSnapshotCache<WorkoutListPayload>.history(
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent("drop-demo-\(UUID().uuidString)")
        )
        _settings = StateObject(wrappedValue: settings)
        model = PhoneAdventureLogViewModel(
            settings: settings, cache: cache,
            request: { _, _ in workouts },
            removeRequest: { _, _, _, _ in },
            dropsRequest: { _, _ in listing },
            openDropRequest: { _, _, _, workoutID in
                try await Task.sleep(for: .milliseconds(600))
                let items = listing.bundles.first { $0.workoutID == workoutID }?.items ?? []
                return OpenDropsResponse(workoutID: workoutID, items: items, opened: true, duplicate: false)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("WORKOUT LOG · DEMO DATA · DEBUG")
                .font(.system(size: 9, weight: .heavy))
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

/// What Log > Collections has open inside the panel.
private enum PhoneCollectionDetail {
    case item(ItemLogEntryPayload)
    case pet(PetCollection.Card)

    var title: String {
        switch self {
        case .item(let entry): entry.name
        case .pet(let card): card.name
        }
    }
}
