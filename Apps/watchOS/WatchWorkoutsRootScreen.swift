import IronroadCore
import SwiftUI

struct WatchWorkoutsRootScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var hub: WatchWorkoutHub
    let onConnect: () -> Void
    let onWorkout: (String) -> Void

    var body: some View {
        List {
            if settings.configuration == nil {
                Section {
                    Text("Your workouts and levels, directly on this Watch.")
                        .font(.footnote)
                    Button("Connect this Watch", action: onConnect)
                        .accessibilityIdentifier("watch.workouts.connect")
                    if let message = settings.persistenceErrorMessage {
                        Text(message).font(.footnote)
                    }
                }
            } else {
                Section {
                    NavigationLink(value: WatchOutcomeDestination.skills) {
                        WatchStatsSummary(skills: hub.skills)
                    }
                    .accessibilityIdentifier("watch.workouts.stats")
                    NavigationLink(value: WatchOutcomeDestination.results) {
                        WatchResultsLabel(store: hub.results)
                    }
                    .accessibilityIdentifier("watch.workouts.results")
                }
                WatchSourceStatusCard(source: hub.source)
                WatchRecentWorkouts(settings: settings, history: hub.history, onWorkout: onWorkout)
                if let message = notifications.receiptSyncMessage {
                    Section { Text(message).font(.footnote) }
                }
                Button(hub.isRefreshing ? "Refreshing…" : "Refresh") {
                    Task { await hub.refresh() }
                }
                .disabled(hub.isRefreshing)
                .accessibilityIdentifier("watch.workouts.refresh")
            }
            NavigationLink("Settings", value: WatchOutcomeDestination.settings)
                .accessibilityIdentifier("watch.workouts.settings")
        }
        .navigationTitle("Workouts")
        .refreshable { await hub.refresh() }
        .accessibilityIdentifier("watch.workouts.root")
    }
}

private struct WatchStatsSummary: View {
    @ObservedObject var skills: SkillGridViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Stats", systemImage: "chart.bar.fill")
            if skills.hasLoadedOnce {
                Text("Total level \(skills.totalLevel)")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.levelUp)
            } else { Text("Open your skill levels").font(.footnote) }
            if skills.errorMessage != nil {
                Text(skills.hasLoadedOnce ? "Saved Stats · retry to update" : "Stats could not be updated")
                    .font(.footnote)
            }
        }
    }
}

private struct WatchResultsLabel: View {
    @ObservedObject var store: WatchResultStore
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("Results", systemImage: "bell.badge")
            if let count = store.unseenCount {
                Text("\(count) unread at last check").font(.footnote)
            } else { Text("Workout results and Stats updates").font(.footnote) }
        }
    }
}

struct WatchSourceStatusCard: View {
    @ObservedObject var source: WatchScopedRead<WorkoutSyncPayload>
    var body: some View {
        Section {
            if let state = source.value {
                Text(Self.summary(state)).font(.footnote)
                if let date = state.lastCompletedSourceCheckAt {
                    Text("Hevy checked \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote)
                }
                if let date = state.lastSuccessfulImportAt {
                    Text("Last import \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote)
                }
            } else if source.isLoading {
                Text("Reading Hevy sync status…").font(.footnote)
            } else {
                Text("Hevy sync status is not available yet.").font(.footnote)
            }
            if let failure = source.failure {
                Text(failure.message).font(.footnote)
                if source.value != nil { Text("Showing saved source status.").font(.footnote) }
            }
            if let error = source.cacheError { Text(error).font(.footnote) }
        } header: { Text("Hevy sync") }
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
        Section {
            if history.workouts.isEmpty {
                Text(history.isLoading ? "Loading workouts…"
                     : history.errorMessage == nil ? "No imported workouts yet." : "Workouts could not be loaded.")
                    .font(.footnote)
                if history.errorMessage == nil && !history.isLoading {
                    Text("Imported workouts and their XP will appear here.")
                        .font(.footnote)
                }
            }
            ForEach(history.workouts.prefix(50)) { workout in
                Button {
                    guard identity == .current(settings) else { return }
                    onWorkout(workout.id)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workout.title).font(.headline)
                        Text(workout.endedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.footnote)
                        Text("\(workout.totalXP.formatted(.number.precision(.fractionLength(0...1)))) workout XP")
                            .font(.footnote)
                    }
                }
                .accessibilityIdentifier("watch.workouts.history.\(workout.id)")
            }
            if let message = history.errorMessage {
                Text(message).font(.footnote)
                if history.hasLoadedOnce { Text("Showing saved workouts.").font(.footnote) }
            }
            if let date = history.lastSuccessfulUpdate {
                Text("Saved \(date.formatted(date: .abbreviated, time: .shortened))").font(.footnote)
            }
            if let error = history.cacheError { Text(error).font(.footnote) }
        } header: { Text("Recent workouts") }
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
        List {
            if store.items.isEmpty {
                Text(store.failure != nil ? "Results could not be loaded."
                     : store.isLoading || store.lastSuccessfulUpdate == nil ? "Loading results…" : "No new results.")
                    .font(.footnote)
            }
            if let count = store.unseenCount, count > 0 {
                Text("\(count) unread at last check. More appear as you view results.").font(.footnote)
            }
            ForEach(store.items) { item in
                Button {
                    Task {
                        guard connection == .current(settings) else { return }
                        await notifications.openResult(eventID: item.id, expectedConnection: connection)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.workoutOutcome?.workoutTitle ?? "Stats updated").font(.headline)
                        Text(item.finalizedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.footnote)
                        Text(item.seenAt == nil ? "View result" : "View saved result").font(.footnote)
                    }
                }
                .accessibilityIdentifier("watch.results.\(item.id)")
            }
            if let failure = store.failure {
                Text(failure.message).font(.footnote)
                Button("Connection", action: onConnection)
            }
            if let error = store.cacheError { Text(error).font(.footnote) }
            if let message = notifications.receiptSyncMessage { Text(message).font(.footnote) }
            Button("Refresh") { Task { await refresh() } }
                .accessibilityIdentifier("watch.results.refresh")
        }
        .navigationTitle("Results")
        .refreshable { await refresh() }
        .accessibilityIdentifier("watch.results.screen")
    }
}
