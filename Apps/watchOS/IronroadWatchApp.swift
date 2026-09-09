import IronroadCore
import SwiftUI

@main
struct IronroadWatchApp: App {
    @WKApplicationDelegateAdaptor(IronroadWatchAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var notifications: WatchNotificationCoordinator
    @StateObject private var workouts: WatchWorkoutHub
    @State private var outcomePath: [WatchOutcomeDestination] = []
    @State private var connectionRecovery: WatchOutcomePresentation?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let settings = ConnectionSettings()
        let notifications = WatchNotificationCoordinator.shared
        notifications.configure(settings: settings)
        let viewModel = SkillGridViewModel(settings: settings)
        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: viewModel)
        _notifications = StateObject(wrappedValue: notifications)
        _workouts = StateObject(wrappedValue: WatchWorkoutHub(settings: settings,
            notifications: notifications, skills: viewModel))
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $outcomePath) {
                WatchWorkoutsRootScreen(
                    settings: settings,
                    notifications: notifications,
                    hub: workouts,
                    onConnect: { connectionRecovery = nil; outcomePath = [.connection] }
                )
                .navigationDestination(for: WatchOutcomeDestination.self) { destination in
                    Group {
                    switch destination {
                    case .home:
                        WatchProgressHomeScreen(viewModel: viewModel, settings: settings,
                            workoutStore: workouts.history, refreshOverride: { await workouts.refresh() })
                    case .skills:
                        WatchSkillGridScreen(
                            viewModel: viewModel,
                            configurationVersion: settings.configurationVersion,
                            refresh: { await workouts.refresh() }
                        )
                    case .connection:
                        WatchConnectionScreen(settings: settings, onSaved: didSaveConnection)
                    case .settings:
                        WatchSettingsScreen(
                            connectionLabel: settings.configuration == nil ? "Not configured" : "Configured",
                            connectionColour: settings.configuration == nil ? IronroadStyle.muted : IronroadStyle.progress,
                            settings: settings, notifications: notifications)
                    case .results:
                        WatchResultsScreen(settings: settings, notifications: notifications,
                            store: workouts.results, refresh: { await workouts.refresh() },
                            onConnection: { connectionRecovery = nil; outcomePath.append(.connection) })
                    case .workouts:
                        WatchWorkoutsListScreen(settings: settings, notifications: notifications,
                            hub: workouts, onWorkout: { outcomePath.append(.workout($0)) })
                    case .journey:
                        WatchHomeScreen(viewModel: viewModel, settings: settings,
                            notifications: notifications, workoutStore: workouts.history,
                            refresh: { await workouts.refresh() }, permitsNativeBack: true)
                    case .workout(let id):
                        WatchWorkoutDetailScreen(workoutID: id, settings: settings,
                            resultID: workouts.results.result(for: id)?.id, onResult: openResult)
                            .id(ReadRequestIdentity.current(settings).scope + ":" + id)
                    }
                    }
                    .toolbar(.visible, for: .navigationBar)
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
                                if let id = captured.item.workoutOutcome?.workoutID {
                                    outcomePath = [.workout(id)]
                                } else { outcomePath = [.results] }
                            }
                        },
                        onConnection: { captured in
                            guard notifications.isCurrentRecovery(captured) else { return }
                            connectionRecovery = captured.presentation
                            notifications.presentedOutcome = nil
                            outcomePath = [.connection]
                        },
                        onWorkouts: { captured in
                            guard notifications.isCurrentRecovery(captured) else { return }
                            notifications.presentedOutcome = nil
                            outcomePath = []
                        }
                    )
                }
            }
            .preferredColorScheme(.dark)
            .task {
                workouts.setActive(scenePhase == .active)
                await notifications.refreshAuthorizationAndRegistration()
            }
            .onChange(of: scenePhase) { _, phase in
                workouts.setActive(phase == .active)
                if phase == .active {
                    Task { await notifications.refreshAuthorizationAndRegistration() }
                }
            }
            .onChange(of: settings.configurationVersion) { _, _ in
                // A detail from the previous profile cannot survive native setup
                // or a deliberately enabled companion transfer.
                outcomePath = []
            }
        }
        WKNotificationScene(controller: WatchLevelUpNotificationController.self,
                            category: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue)
    }

    private func openResult(_ eventID: String) {
        let expected = WatchOutcomeConnectionIdentity.current(settings)
        Task { await notifications.openResult(eventID: eventID, expectedConnection: expected) }
    }

    private func didSaveConnection() {
        let recovery = connectionRecovery
        connectionRecovery = nil
        outcomePath = []
        let expected = WatchOutcomeConnectionIdentity.current(settings)
        guard let recovery else { return }
        // Saving this form is the explicit native action selecting the new
        // connection for this result; a later profile change still retires it.
        switch recovery {
        case .connectionRequired(let id, let envelope), .unavailable(let id, let envelope):
            Task {
                guard notifications.presentedOutcome == nil else { return }
                await notifications.openResult(eventID: id, envelope: envelope, expectedConnection: expected)
            }
        case .canonical, .routeFallback: break
        }
    }
}
