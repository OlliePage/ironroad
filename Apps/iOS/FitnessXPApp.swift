import Foundation
import SwiftUI

@main
struct FitnessXPApp: App {
    @UIApplicationDelegateAdaptor(FitnessXPAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var energyStore: RecoveryEnergyStore
    private let runsLiveRefreshes: Bool

    init() {
        #if DEBUG
            let isUISmokeTest = ProcessInfo.processInfo.arguments.contains(
                "--fitnessxp-ui-smoke"
            )
            let settings = isUISmokeTest
                ? ConnectionSettings.preview()
                : ConnectionSettings()
        #else
            let isUISmokeTest = false
            let settings = ConnectionSettings()
        #endif
        runsLiveRefreshes = !isUISmokeTest

        #if DEBUG
            // Developer-only live demo bootstrap. A host-side script places
            // the read key in this simulator's sandbox without putting it in
            // source, a scheme, launch arguments or terminal output. The app
            // immediately moves it to Keychain and removes the one-use file.
            // Release builds contain none of this path.
            let demoKeyURL = FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            )[0].appendingPathComponent(".fitnessxp-live-demo-key")
            let environmentKey = ProcessInfo.processInfo.environment[
                "FITNESS_XP_LIVE_DEMO_KEY"
            ]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let oneUseFileKey = try? String(
                contentsOf: demoKeyURL,
                encoding: .utf8
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if ProcessInfo.processInfo.arguments.contains("--fitnessxp-live-demo"),
               let demoKey = [environmentKey, oneUseFileKey]
                   .compactMap({ $0 })
                   .first(where: { !$0.isEmpty }),
               !demoKey.isEmpty {
                settings.serverURLString = "https://fitness-xp.fly.dev"
                settings.readKey = demoKey
                if settings.save() {
                    if oneUseFileKey != nil {
                        try? FileManager.default.removeItem(at: demoKeyURL)
                    }
                }
            }
        #endif

        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: SkillGridViewModel(settings: settings))
        _energyStore = StateObject(
            wrappedValue: RecoveryEnergyStore(settings: settings)
        )
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains(
                    "--fitnessxp-demo-set-ledger"
                ) {
                    PhoneSkillSetLedgerDemoScreen(settings: settings)
                        .environmentObject(settings)
                        .preferredColorScheme(.dark)
                } else {
                    rootScreen
                }
            #else
                rootScreen
            #endif
        }
    }

    private var rootScreen: some View {
        PhoneRootScreen(
            viewModel: viewModel,
            settings: settings,
            energyStore: energyStore,
            runsLiveRefreshes: runsLiveRefreshes
        )
            .environmentObject(settings)
            .preferredColorScheme(.dark)
    }
}
