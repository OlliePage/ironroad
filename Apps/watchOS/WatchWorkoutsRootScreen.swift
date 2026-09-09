import IronroadCore
import SwiftUI

struct WatchWorkoutsRootScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var hub: WatchWorkoutHub
    let onConnect: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    Text("IRONROAD")
                        .font(IronroadStyle.gameFont(size: 14))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 7)
                    if settings.configuration == nil {
                        WatchWorkoutPanel(title: "YOUR TRAINING", seed: 3_721) {
                            Text("Your workouts and levels, directly on this Watch.")
                            Button("Connect this Watch", action: onConnect)
                                .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                                .accessibilityIdentifier("watch.workouts.connect")
                            if let message = settings.persistenceErrorMessage {
                                Text(message).foregroundStyle(IronroadStyle.lagging)
                            }
                        }
                        NavigationLink("Settings", value: WatchOutcomeDestination.settings)
                            .buttonStyle(WatchWorkoutButtonStyle())
                            .accessibilityIdentifier("watch.workouts.settings")
                    } else {
                        WatchDashboardOverview(skills: hub.skills, results: hub.results,
                            width: max(154, min(206, proxy.size.width - 8)))
                        if let message = notifications.receiptSyncMessage {
                            Text(message).font(.footnote).foregroundStyle(IronroadStyle.lagging)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button(hub.isRefreshing ? "Refreshing…" : "Refresh") {
                            Task { await hub.refresh() }
                        }
                        .buttonStyle(WatchWorkoutButtonStyle())
                        .disabled(hub.isRefreshing)
                        .accessibilityIdentifier("watch.workouts.refresh")
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, dynamicTypeSize > .large ? 0 : 9)
                .padding(.bottom, 9)
            }
            .scrollIndicators(.hidden)
        }
        .ignoresSafeArea(.container, edges: dynamicTypeSize > .large ? .bottom : .all)
        .background(WatchWorkoutStyle.background)
        .containerBackground(WatchWorkoutStyle.background.gradient, for: .navigation)
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar)
        .tint(WatchWorkoutStyle.gold)
        .accessibilityIdentifier("watch.workouts.root")
    }
}

private struct WatchDashboardOverview: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var results: WatchResultStore
    let width: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            WatchWorkoutDashboard(width: width,
                totalLevel: skills.hasLoadedOnce ? skills.totalLevel : nil,
                unseenCount: results.unseenCount)
            if skills.errorMessage != nil {
                Text(skills.hasLoadedOnce ? "Saved levels · refresh to update" : "Levels could not be updated")
                    .font(.footnote).foregroundStyle(IronroadStyle.lagging)
            } else if !skills.hasLoadedOnce {
                Text("Loading your levels…").font(.footnote).foregroundStyle(WatchWorkoutStyle.muted)
            }
            if let failure = results.failure {
                Text(failure.message).font(.footnote).foregroundStyle(IronroadStyle.lagging)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct WatchWorkoutsListScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var hub: WatchWorkoutHub
    let onWorkout: (String) -> Void

    var body: some View {
        WatchDestinationScaffold(title: "WORKOUTS", subtitle: "IRONROAD",
            iconRows: WatchPixelArt.weight, seed: 3_720, usesNativeList: true,
            usesWorkoutStyle: true, headerAssetName: "NavLog") {
            WatchSourceStatusCard(source: hub.source)
            WatchRecentWorkouts(settings: settings, history: hub.history, onWorkout: onWorkout)
            if let message = notifications.receiptSyncMessage {
                WatchWorkoutPanel(title: "RESULTS UPDATE", seed: 3_722) {
                    Text(message).foregroundStyle(IronroadStyle.lagging)
                }
            }
            Button(hub.isRefreshing ? "Refreshing…" : "Refresh") {
                Task { await hub.refresh() }
            }
            .buttonStyle(WatchWorkoutButtonStyle())
            .disabled(hub.isRefreshing)
            .accessibilityIdentifier("watch.workouts.list.refresh")
        }
        .navigationTitle("Workouts")
        .tint(WatchWorkoutStyle.gold)
        .refreshable { await hub.refresh() }
        .accessibilityIdentifier("watch.workouts.list")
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
        if !state.configured { return "Hevy import is not configured on this server." }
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
                     : history.errorMessage == nil ? "No imported workouts yet." : "Workouts could not be loaded.")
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
                        detail: "\(workout.totalXP.formatted(.number.precision(.fractionLength(0...1)))) workout XP")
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
                        date: item.finalizedAt, detail: item.seenAt == nil ? "View result" : "View saved result")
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
