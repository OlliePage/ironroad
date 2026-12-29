import IronroadCore
import SwiftUI

struct WatchWorkoutsRootScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var hub: WatchWorkoutHub
    /// Whether TRAIN stands among the cells.
    var showsTrain = false
    let onConnect: () -> Void

    var body: some View {
        GeometryReader { proxy in
            if settings.configuration != nil {
                ZStack {
                    WatchDashboardOverview(skills: hub.skills, results: hub.results,
                        notifications: notifications, size: proxy.size, showsTrain: showsTrain)
                    // Fixed along the foot, over the cells.
                    WatchResourceIsland(settings: settings, character: hub.character, skills: hub.skills, screenWidth: proxy.size.width)
                        .position(x: proxy.size.width / 2, y: WatchLauncherGeometry(size: proxy.size).statusY)
                }
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        brand.font(IronroadStyle.gameFont(size: 14))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if settings.configuration == nil {
                            WatchWorkoutPanel(title: "YOUR TRAINING", seed: 3_721) {
                                Text(settings.isSignedOut || settings.signInHasEnded ? ConnectionCopy.signInEndedOnWatch
                                     : "Sign in with Apple here, or on your iPhone. Your progress follows you.")
                                Button("Sign in", action: onConnect)
                                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                                    .accessibilityIdentifier("watch.workouts.connect")
                                if let message = settings.persistenceErrorMessage {
                                    Text(message).foregroundStyle(IronroadStyle.lagging)
                                }
                            }
                            NavigationLink("Settings", value: WatchOutcomeDestination.tab(.settings))
                                .buttonStyle(WatchWorkoutButtonStyle())
                                .accessibilityIdentifier("watch.workouts.settings")
                        } else {
                            WatchDashboardOverview(skills: hub.skills, results: hub.results,
                                notifications: notifications, size: proxy.size, showsTrain: showsTrain)
                            WatchResourceIsland(settings: settings, character: hub.character, skills: hub.skills, expanded: true)
                        }
                    }
                    .padding(.horizontal, 4).padding(.bottom, 9)
                }
                .scrollIndicators(.hidden)
            }
        }
        .ignoresSafeArea(.container,
            edges: settings.configuration != nil ? .all : .bottom)
        .background(WatchWorkoutStyle.background)
        .containerBackground(WatchWorkoutStyle.background.gradient, for: .navigation)
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar)
        .tint(WatchWorkoutStyle.gold)
        .accessibilityIdentifier("watch.workouts.root")
    }

    private var brand: some View {
        Text("IRONROAD").foregroundStyle(WatchWorkoutStyle.gold).allowsHitTesting(false)
    }

}

private struct WatchDashboardOverview: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var results: WatchResultStore
    @ObservedObject var notifications: WatchNotificationCoordinator
    let size: CGSize
    let showsTrain: Bool

    var body: some View {
        ZStack {
            dashboard
            if let status {
                let geometry = WatchLauncherGeometry(size: size)
                Text(status)
                    .font(.footnote).foregroundStyle(IronroadStyle.lagging)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .background { Capsule().fill(.black.opacity(0.85)) }
                    .allowsHitTesting(false)
                    .position(x: size.width / 2, y: geometry.statusY - geometry.statusHeight / 2 - 10)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var dashboard: some View {
        WatchWorkoutDashboard(size: size, headline: skills.hasLoadedOnce ? skills.headline : nil, unseenCount: results.unseenCount,
                              showsTrain: showsTrain)
    }

    private var status: String? {
        if skills.errorMessage != nil {
            return skills.hasLoadedOnce ? "Saved levels" : "Levels unavailable"
        }
        if !skills.hasLoadedOnce { return "Loading levels…" }
        if notifications.receiptSyncMessage != nil { return "Read status pending" }
        if results.failure != nil { return "Results need refresh" }
        return nil
    }
}

struct WatchWorkoutsListScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var hub: WatchWorkoutHub
    var train: WatchTrain?
    let onWorkout: (String) -> Void

    var body: some View {
        WatchMasterScreen(title: "History") {
            if let train { WatchKeptLifts(train: train) }
            WatchWaitingLifts(history: hub.history)
            WatchHistoryOutings(store: hub.outings)
            WatchDatedWorkouts(settings: settings, history: hub.history, onWorkout: onWorkout)
            if let message = notifications.receiptSyncMessage { Text(message) }
            Button(hub.isRefreshing ? "Refreshing…" : "Refresh") { Task { await hub.refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle()).disabled(hub.isRefreshing)
                .accessibilityIdentifier("watch.workouts.list.refresh")
            WatchOutingFootLine()
        }.refreshable { await hub.refresh() }.accessibilityIdentifier("watch.workouts.list")
    }

}

/// Lifts the server has and cannot pay, and where the player puts that right.
private struct WatchWaitingLifts: View {
    @ObservedObject var history: WatchWorkoutListViewModel

    var body: some View {
        ForEach(history.waiting) { lift in
            WatchMasterPanel {
                Text(lift.title).fixedSize(horizontal: false, vertical: true)
                Text(WorkoutLogCopy.sets(lift.setCount)).foregroundStyle(WatchMasterStyle.muted)
                Text(WorkoutLogCopy.giveWeightOnPhone).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("watch.train.waiting.\(lift.id)")
        }
    }
}

private struct WatchDatedWorkouts: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var history: WatchWorkoutListViewModel
    let onWorkout: (String) -> Void
    private var groups: [(date: Date, items: [WorkoutSummaryPayload])] {
        let calendar = Calendar.autoupdatingCurrent
        return Dictionary(grouping: history.workouts, by: { calendar.startOfDay(for: $0.endedAt) })
            .map { (date: $0.key, items: $0.value) }.sorted { $0.date > $1.date }
    }
    var body: some View {
        let identity = ReadRequestIdentity.current(settings)
        if history.workouts.isEmpty, history.waiting.isEmpty {
            Text(history.isLoading ? "Loading workouts…" : "No workouts yet.")
                .foregroundStyle(WatchMasterStyle.muted)
        }
        ForEach(groups, id: \.date) { group in
            Text(group.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(WatchMasterStyle.gold)
            ForEach(group.items) { workout in
                Button {
                    guard identity == .current(settings) else { return }
                    onWorkout(workout.id)
                } label: {
                    WatchMasterPanel {
                        HStack(spacing: 6) {
                            WatchMasterIcon(name: "NavLog")
                            Text(workout.title).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            Text(workout.endedAt.formatted(date: .omitted, time: .shortened))
                                .foregroundStyle(WatchMasterStyle.muted)
                            Spacer(minLength: 0)
                            Text("\(XPFormat.whole(workout.totalXPIncludingMuscleMemory)) XP").foregroundStyle(WatchMasterStyle.gold)
                        }
                        ComparisonLines(lines: ComparisonLine.lines(workout.comparison), size: 14, same: WatchMasterStyle.muted)
                    }
                }.buttonStyle(.plain).accessibilityIdentifier("watch.workouts.history.\(workout.id)")
            }
        }
        if let message = history.errorMessage {
            Text(message)
            if history.hasLoadedOnce { Text("Showing saved workouts.").foregroundStyle(WatchMasterStyle.muted) }
        }
        if let date = history.lastSuccessfulUpdate {
            Text("Recent workouts · updated \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
        }
    }
}

struct WatchSourceStatusCard: View {
    @ObservedObject var source: WatchScopedRead<WorkoutSyncPayload>
    var body: some View {
        WatchWorkoutPanel(title: "HEVY SYNC", seed: 3_723) {
            if let state = source.value {
                Text(Self.summary(state))
                if let date = state.lastCompletedSourceCheckAt {
                    Text("Hevy checked \(date.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(WatchWorkoutStyle.muted)
                }
                if let date = state.lastSuccessfulImportAt {
                    Text("Last import \(date.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(WatchWorkoutStyle.muted)
                }
            } else if source.isLoading {
                Text("Reading Hevy sync status…")
            } else {
                Text("Hevy sync status is not available yet.")
            }
            if let failure = source.failure {
                Text(failure.message).foregroundStyle(IronroadStyle.lagging)
                if source.value != nil { Text("Showing saved source status.").foregroundStyle(WatchWorkoutStyle.muted) }
            }
            if let error = source.cacheError { Text(error).foregroundStyle(IronroadStyle.lagging) }
        }
        .accessibilityIdentifier("watch.workouts.source-status")
    }

    static func summary(_ state: WorkoutSyncPayload) -> String {
        if !state.configured { return "Hevy isn't connected." }
        if let failure = state.failureCode { return failure.message }
        if state.failedCount > 0 { return "\(state.failedCount) imports need a server retry." }
        if state.queuedCount > 0 || state.processingCount > 0 {
            return "\(state.queuedCount) queued · \(state.processingCount) processing"
        }
        if state.bootstrapCompletedAt == nil { return "Ironroad is checking your workout history." }
        if state.scanPending { return "Ironroad is checking Hevy for workouts." }
        return "Ironroad checks Hevy automatically."
    }
}

private struct WatchRecentWorkouts: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var history: WatchWorkoutListViewModel
    let onWorkout: (String) -> Void

    var body: some View {
        let identity = ReadRequestIdentity.current(settings)
        WatchWorkoutPanel(title: "RECENT WORKOUTS", seed: 3_724) {
            if history.workouts.isEmpty {
                Text(history.isLoading ? "Loading workouts…"
                     : history.errorMessage == nil ? "No workouts yet." : "Workouts could not be loaded.")
                if history.errorMessage == nil && !history.isLoading {
                    Text("Imported workouts and their XP will appear here.")
                        .foregroundStyle(WatchWorkoutStyle.muted)
                }
            }
            ForEach(history.workouts.prefix(50)) { workout in
                Button {
                    guard identity == .current(settings) else { return }
                    onWorkout(workout.id)
                } label: {
                    WatchWorkoutRecordLabel(title: workout.title, date: workout.endedAt,
                        detail: "\(XPFormat.whole(workout.totalXPIncludingMuscleMemory)) workout XP",
                        comparison: ComparisonLine.lines(workout.comparison))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.workouts.history.\(workout.id)")
            }
            if let message = history.errorMessage {
                Text(message).foregroundStyle(IronroadStyle.lagging)
                if history.hasLoadedOnce { Text("Showing saved workouts.").foregroundStyle(WatchWorkoutStyle.muted) }
            }
            if let date = history.lastSuccessfulUpdate {
                Text("Saved \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(WatchWorkoutStyle.muted)
            }
            if let error = history.cacheError { Text(error).foregroundStyle(IronroadStyle.lagging) }
        }
    }
}

struct WatchResultsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var store: WatchResultStore
    let refresh: () async -> Void
    let onConnection: () -> Void

    var body: some View {
        let connection = WatchOutcomeConnectionIdentity.current(settings)
        WatchDestinationScaffold(title: "RESULTS", subtitle: "WORKOUT UPDATES",
                                 iconRows: WatchPixelArt.scroll, seed: 3_725, usesNativeList: true,
                                 usesWorkoutStyle: true, headerAssetName: "NavQuests") {
            if store.items.isEmpty {
                WatchWorkoutPanel(title: "YOUR RESULTS", seed: 3_726) {
                    Text(store.failure != nil ? "Results could not be loaded."
                         : store.isLoading || store.lastSuccessfulUpdate == nil ? "Loading results…" : "No new results.")
                }
            }
            if let count = store.unseenCount, count > 0 {
                WatchWorkoutPanel(title: "UNREAD RESULTS", seed: 3_727) {
                    Text("\(count) unread at last check. More appear as you view results.")
                }
            }
            ForEach(store.items) { item in
                Button {
                    Task {
                        guard connection == .current(settings) else { return }
                        await notifications.openResult(eventID: item.id, expectedConnection: connection)
                    }
                } label: {
                    WatchWorkoutRecordLabel(title: item.workoutOutcome?.workoutTitle ?? "Stats updated",
                        date: item.listedAt, detail: item.seenAt == nil ? "View result" : "View saved result")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch.results.\(item.id)")
            }
            if let failure = store.failure {
                WatchWorkoutPanel(title: "CONNECTION", seed: 3_728) {
                    Text(failure.message).foregroundStyle(IronroadStyle.lagging)
                    Button("Connection", action: onConnection)
                        .buttonStyle(WatchWorkoutButtonStyle())
                }
            }
            if let error = store.cacheError {
                WatchWorkoutPanel(title: "SAVED RESULTS", seed: 3_729) { Text(error) }
            }
            if let message = notifications.receiptSyncMessage {
                WatchWorkoutPanel(title: "RESULTS UPDATE", seed: 3_730) { Text(message) }
            }
            Button("Refresh") { Task { await refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle())
                .accessibilityIdentifier("watch.results.refresh")
        }
        .navigationTitle("Results")
        .tint(WatchWorkoutStyle.gold)
        .refreshable { await refresh() }
        .accessibilityIdentifier("watch.results.screen")
    }
}
