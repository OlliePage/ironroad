import IronroadCore
import SwiftUI

@main
struct IronroadWatchApp: App {
    @WKApplicationDelegateAdaptor(IronroadWatchAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var notifications: WatchNotificationCoordinator
    @State private var outcomePath: [WatchOutcomeDestination] = []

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
            NavigationStack(path: $outcomePath) {
                WatchHomeScreen(
                    viewModel: viewModel,
                    settings: settings,
                    notifications: notifications
                )
                .navigationDestination(for: WatchOutcomeDestination.self) { destination in
                    switch destination {
                    case .skills:
                        WatchSkillGridScreen(
                            viewModel: viewModel,
                            configurationVersion: settings.configurationVersion
                        )
                    }
                }
            }
            .sheet(item: $notifications.presentedOutcome) { presentation in
                NavigationStack {
                    WatchWorkoutOutcomeScreen(
                        presentation: presentation,
                        coordinator: notifications,
                        onAction: { captured in
                            guard let action = notifications.storedAction(for: captured) else { return }
                            notifications.presentedOutcome = nil
                            switch action {
                            case .viewLevels, .viewSkill:
                                // Repeated View levels keeps Skills open.
                                outcomePath = [.skills]
                            case .viewWorkout, .openLoot:
                                break
                            }
                        }
                    )
                }
            }
            .preferredColorScheme(.dark)
        }
        WKNotificationScene(controller: WatchLevelUpNotificationController.self,
                            category: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue)
    }
}
