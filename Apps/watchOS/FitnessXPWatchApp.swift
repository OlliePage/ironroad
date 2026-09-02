import SwiftUI

@main
struct FitnessXPWatchApp: App {
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel

    init() {
        let settings = ConnectionSettings()
        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchHomeScreen(
                    viewModel: viewModel,
                    settings: settings
                )
            }
            .preferredColorScheme(.dark)
        }
    }
}
