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
    @State private var connectionRecoveryScope: String?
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
                    case .tab(.home):
                        WatchProgressHomeScreen(viewModel: viewModel, settings: settings,
                            workoutStore: workouts.history, refreshOverride: { await workouts.refresh() })
                    case .tab(.skills):
                        WatchSkillGridScreen(
                            viewModel: viewModel,
                            configurationVersion: settings.configurationVersion,
                            refresh: { await workouts.refresh() }
                        )
                    case .connection:
                        WatchConnectionScreen(settings: settings, onSaved: didSaveConnection)
                    case .tab(.settings):
                        WatchSettingsScreen(
                            connectionLabel: settings.configuration == nil ? "Not configured" : "Configured",
                            connectionColour: settings.configuration == nil ? IronroadStyle.muted : IronroadStyle.progress,
                            settings: settings, notifications: notifications)
                    case .results:
                        WatchResultsScreen(settings: settings, notifications: notifications,
                            store: workouts.results, refresh: { await workouts.refresh() },
                            onConnection: { connectionRecovery = nil; outcomePath.append(.connection) })
                    case .tab(.adventureLog):
                        WatchWorkoutsListScreen(settings: settings, notifications: notifications,
                            hub: workouts, onWorkout: { outcomePath.append(.workout($0)) })
                    case .tab(.inventory):
                        WatchInventoryScreen(model: workouts.equipment,
                            refresh: { await workouts.refreshEquipment() })
                    case .tab(.wornEquipment):
                        WatchEquipmentScreen(model: workouts.equipment,
                            refresh: { await workouts.refreshEquipment() })
                    case .tab(.quests):
                        WatchQuestsScreen()
                    case .energy:
                        WatchEnergyDetailScreen(settings: settings)
                    case .tab(.map), .tab(.bag):
                        Text("Map movement and battles are available in Ironroad on iPhone.")
                            .navigationTitle("Ironroad")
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
                                outcomePath = [.tab(.skills)]
                            case .viewWorkout, .openLoot:
                                if let id = captured.item.workoutOutcome?.workoutID {
                                    outcomePath = [.workout(id)]
                                } else { outcomePath = [.results] }
                            }
                        },
                        onConnection: { captured in
                            guard notifications.isCurrentRecovery(captured) else { return }
                            connectionRecovery = captured.presentation
                            connectionRecoveryScope = ReadRequestIdentity.current(settings).scope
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
                settings.requestPhoneConnectionSync()
                workouts.setActive(scenePhase == .active)
                await notifications.refreshAuthorizationAndRegistration()
            }
            .onChange(of: scenePhase) { _, phase in
                workouts.setActive(phase == .active)
                if phase == .active {
                    settings.requestPhoneConnectionSync()
                    Task { await notifications.refreshAuthorizationAndRegistration() }
                }
            }
            .onChange(of: settings.configurationVersion) { _, _ in
                // Retire navigation from the old account before handling the
                // latest automatically-synced iPhone configuration.
                didSaveConnection()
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
        let recoveryScope = connectionRecoveryScope
        connectionRecovery = nil
        connectionRecoveryScope = nil
        outcomePath = []
        let expected = WatchOutcomeConnectionIdentity.current(settings)
        let currentScope = ReadRequestIdentity.current(settings).scope
        guard let recovery, settings.configuration != nil,
              recoveryScope == "unconfigured" || recoveryScope == currentScope else { return }
        // Initial setup may recover the selected notification, but an automatic
        // account switch must never replay a result from the previous account.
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
