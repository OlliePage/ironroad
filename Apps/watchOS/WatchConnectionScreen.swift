import SwiftUI

/// Signs in on the Watch itself, and says how it is connected. While the iPhone
/// has a connection of the same player's the Watch follows that, and keeps the last
/// one saved for when the iPhone is away (`WatchConnectionOwnershipModel`).
struct WatchConnectionScreen: View {
    @ObservedObject var settings: ConnectionSettings
    let onSaved: () -> Void
    @StateObject private var signIn: WatchSignIn

    init(settings: ConnectionSettings, onSaved: @escaping () -> Void = {}) {
        self.settings = settings
        self.onSaved = onSaved
        _signIn = StateObject(wrappedValue: WatchSignIn(settings: settings))
    }

    var body: some View {
        WatchDestinationScaffold(title: "CONNECTION", subtitle: "SIGN IN",
                                 iconRows: InterfacePixelArt.gear, seed: 3_710,
                                 usesWorkoutStyle: true, headerAssetName: "NavSettings") {
            WatchSignInPanel(settings: settings, signIn: signIn)
            WatchWorkoutPanel(title: "AUTOMATIC SYNC", seed: 3_711) {
                Text(status)
                    .accessibilityIdentifier("watch.connection.status")
                Text(settings.phoneIsSomebodyElses ? ConnectionCopy.keepsToItsOwnSignIn
                     : "Make changes in Ironroad Settings on your iPhone. They sync to this Watch automatically.")
                    .foregroundStyle(WatchWorkoutStyle.muted)
                    .accessibilityIdentifier("watch.connection.phone")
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
            return "Not connected yet."
        }
        if settings.watchConnectionSource == .local, signIn.isSignedIn { return "Using this Watch's own sign-in." }
        if settings.watchConnectionSource == .local {
            return "Using your saved connection while waiting for iPhone settings."
        }
        return "Using the connection saved on your iPhone."
    }
}
