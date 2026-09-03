import SwiftUI

@main
struct IronroadWatchApp: App {
    @WKApplicationDelegateAdaptor(IronroadWatchAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var notifications: WatchNotificationCoordinator

    init() {
        let settings = ConnectionSettings()
        let notifications = WatchNotificationCoordinator.shared
        notifications.configure(settings: settings)
        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        _notifications = StateObject(wrappedValue: notifications)
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchHomeScreen(
                    viewModel: viewModel,
                    settings: settings,
                    notifications: notifications
                )
            }
            .sheet(item: $notifications.presentedOutcome) { presentation in
                NavigationStack {
                    WatchWorkoutOutcomeScreen(
                        presentation: presentation,
                        coordinator: notifications
                    )
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
