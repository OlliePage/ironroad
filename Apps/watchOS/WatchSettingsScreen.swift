import IronroadCore
import SwiftUI

struct WatchSettingsScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: WatchNotificationCoordinator
    @ObservedObject var source: WatchScopedRead<WorkoutSyncPayload>
    let outings: WatchOutingStore
    let refresh: () async -> Void

    var body: some View {
        WatchMasterScreen(title: "Settings") {
            WatchMasterPanel {
                HStack {
                    Text("WORLD").font(IronroadStyle.gameFont(size: 15))
                    Spacer()
                    Text(ServerWorld.world(matching: settings.serverURLString)?.name ?? "Unknown")
                        .foregroundStyle(WatchMasterStyle.gold)
                }
                Text(settings.configuration == nil ? "Not connected yet"
                     : settings.watchConnectionSource == .local ? "Signed in on this Watch" : "Configured from iPhone")
                    .foregroundStyle(WatchMasterStyle.muted)
            }
            // Nothing to say of Hevy to a player whose workouts do not come from it.
            if source.value?.configured != false {
                WatchMasterPanel {
                    status("Hevy", value: hevyStatus, healthy: source.failure == nil && source.value != nil && source.value?.failureCode == nil && source.value?.failedCount == 0)
                    if let value = source.value {
                        Text(WatchSourceStatusCard.summary(value)).foregroundStyle(WatchMasterStyle.muted)
                        if let date = value.lastCompletedSourceCheckAt { timestamp("Checked", date) }
                    }
                    if source.failure != nil && source.value != nil { Text("Showing saved Hevy status.").foregroundStyle(WatchMasterStyle.muted) }
                }
            }
            WatchMasterPanel {
                status("Fly.io server", value: serverStatus, healthy: source.failure == nil && source.lastSuccessfulUpdate != nil)
                if let failure = source.failure { Text(failure.message).foregroundStyle(WatchMasterStyle.muted) }
                if let date = source.lastSuccessfulUpdate { timestamp("Last successful read", date) }
            }
            WatchMasterPanel {
                status("iPhone", value: settings.isPhoneReachable.map { $0 ? "Reachable" : "Not reachable" } ?? "Waiting", healthy: settings.isPhoneReachable == true)
                if let date = settings.lastSuccessfulPhoneSync { timestamp("Last sync", date) }
                else { Text("No successful sync recorded").foregroundStyle(WatchMasterStyle.muted) }
                Button(settings.isRequestingPhoneConnection ? "Syncing…" : "Sync with iPhone") {
                    settings.requestPhoneConnectionSync()
                }.buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    .disabled(settings.isRequestingPhoneConnection)
                    .accessibilityIdentifier("watch.settings.force-sync")
                if let message = settings.watchConnectionSyncMessage { Text(message) }
                if let message = settings.persistenceErrorMessage { Text(message) }
            }
            WatchMasterPanel {
                Text("Alerts").foregroundStyle(WatchMasterStyle.gold)
                Text(notifications.authorizationState.displayName)
                Text(notifications.registrationState.displayName).foregroundStyle(WatchMasterStyle.muted)
                if notifications.authorizationState == .notDetermined {
                    Button("Enable alerts") { Task { await notifications.requestPermissionFromUser() } }
                        .accessibilityIdentifier("watch.settings.notifications.enable")
                }
                if notifications.registrationState.offersRetry(authorization: notifications.authorizationState) {
                    Button("Retry registration") { Task { await notifications.retryRegistration() } }
                        .accessibilityIdentifier("watch.settings.notifications.retry")
                }
                if let message = notifications.statusMessage { Text(message) }
            }
            .id("watch.settings.notifications")
            WatchOutingStatus(store: outings)
            WatchMasterPanel {
                Text("Sound").foregroundStyle(WatchMasterStyle.gold)
                Text(settings.soundsEnabled ? "On" : "Off")
                Text("Set on your iPhone.").foregroundStyle(WatchMasterStyle.muted)
            }
            WatchMasterPanel {
                Text("Watch face").foregroundStyle(WatchMasterStyle.gold)
                Text("Choose any stat")
                Text("Touch and hold your watch face, choose Edit, then Complications. Pick a slot, select Ironroad, then Stats, and choose any stat under Show. Older Watch software lists them one by one.")
                    .foregroundStyle(WatchMasterStyle.muted)
                Text("Open Ironroad once after updating to share your readings. A clock marks an older reading.")
                    .foregroundStyle(WatchMasterStyle.muted)
            }
            NavigationLink(value: WatchOutcomeDestination.connection) {
                WatchMasterRow(icon: "NavSettings", title: "Connection details")
            }.buttonStyle(.plain).accessibilityIdentifier("watch.settings.connection")
            Button("Refresh server status") { Task { await refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
            NavigationLink(value: WatchOutcomeDestination.whatsNew) {
                WatchMasterRow(icon: "NavSettings", title: "What's new", value: whatsNewDetail)
            }.buttonStyle(.plain).accessibilityIdentifier("watch.settings.whats-new")
            WatchMasterPanel {
                Text("Ironroad").foregroundStyle(WatchMasterStyle.gold)
                Text(AppBuildInfo.current.versionLabel)
                Text(AppBuildInfo.current.sourceLabel).foregroundStyle(WatchMasterStyle.muted)
            }
            .accessibilityIdentifier("watch.settings.app-version")
        }
        .task { await notifications.refreshAuthorizationAndRegistration() }
        .accessibilityIdentifier("watch.settings.screen")
    }

    private var hevyStatus: String {
        guard let value = source.value else { return "Unknown" }
        if source.failure != nil { return "Unverified · saved status" }
        if value.failureCode != nil || value.failedCount > 0 { return "Needs attention" }
        return value.lastCompletedSourceCheckAt == nil ? "Waiting for check" : "Configured"
    }
    private var serverStatus: String {
        if source.isLoading { return "Checking…" }
        if source.failure == .unauthorized { return "Key rejected" }
        if source.failure != nil { return "Unavailable" }
        return source.lastSuccessfulUpdate == nil ? "Not checked" : "Last read succeeded"
    }
    private var whatsNewDetail: String {
        ReleaseLog.current.releases.first?.displayDate ?? "Nothing yet"
    }
    private func status(_ title: String, value: String, healthy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(healthy ? Color(red: 0.58, green: 0.66, blue: 0.4) : WatchMasterStyle.muted).frame(width: 5, height: 5)
                Text(title).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(WatchMasterStyle.gold)
            }
            Text(value)
        }
    }
    private func timestamp(_ label: String, _ date: Date) -> some View {
        Text("\(label) · \(date.formatted(date: .abbreviated, time: .shortened))")
            .foregroundStyle(WatchMasterStyle.muted)
    }
}
