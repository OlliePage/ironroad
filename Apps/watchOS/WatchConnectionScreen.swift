import SwiftUI

/// iPhone owns configuration entry. This screen reports automatic sync while
/// the Watch keeps using its last securely saved connection for direct reads.
struct WatchConnectionScreen: View {
    @ObservedObject var settings: ConnectionSettings
    let onSaved: () -> Void

    init(settings: ConnectionSettings, onSaved: @escaping () -> Void = {}) {
        self.settings = settings
        self.onSaved = onSaved
    }

    var body: some View {
        WatchDestinationScaffold(title: "CONNECTION", subtitle: "IPHONE SETTINGS",
                                 iconRows: InterfacePixelArt.gear, seed: 3_710,
                                 usesWorkoutStyle: true, headerAssetName: "NavSettings") {
            WatchWorkoutPanel(title: "AUTOMATIC SYNC", seed: 3_711) {
                Text(status)
                    .accessibilityIdentifier("watch.connection.status")
                Text("Make changes in Ironroad Settings on your iPhone. They sync to this Watch automatically.")
                    .foregroundStyle(WatchWorkoutStyle.muted)
                if settings.configuration != nil {
                    Text("Your workouts and levels stay available on this Watch when your iPhone is away.")
                        .foregroundStyle(WatchWorkoutStyle.muted)
                }
                Button(settings.isRequestingPhoneConnection ? "Checking iPhone…" : "Refresh from iPhone") {
                    settings.requestPhoneConnectionSync()
                }
                .buttonStyle(WatchWorkoutButtonStyle())
                .disabled(settings.isRequestingPhoneConnection)
                .accessibilityIdentifier("watch.connection.refresh")
            }
            if let message = settings.persistenceErrorMessage ?? settings.watchConnectionSyncMessage {
                WatchWorkoutPanel(title: "SYNC STATUS", seed: 3_712) {
                    Text(message)
                        .accessibilityIdentifier("watch.connection.message")
                }
            }
        }
        .navigationTitle("Connection")
        .tint(WatchWorkoutStyle.gold)
        .accessibilityIdentifier("watch.connection.screen")
        .task { settings.requestPhoneConnectionSync() }
        .onChange(of: settings.configurationVersion) { _, _ in
            if settings.configuration != nil { onSaved() }
        }
    }

    private var status: String {
        if settings.isSignedOut || settings.signInHasEnded { return ConnectionCopy.signInEndedOnWatch }
        if settings.configuration == nil {
            return "Open Ironroad on your iPhone and save your connection in Settings."
        }
        if settings.watchConnectionSource == .local {
            return "Using your saved connection while waiting for iPhone settings."
        }
        return "Using the connection saved on your iPhone."
    }
}
